import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ironpin/data/store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
// Test-only bridge to the FFI native handler. The Android plugin has the same
// process-wide single-instance registry and transaction-id protocol.
// ignore: implementation_imports
import 'package:sqflite_common_ffi/src/sqflite_import.dart'
    show FfiMethodCall, buildDatabaseFactory;
// ignore: implementation_imports
import 'package:sqflite_common_ffi/src/database_factory_ffi_io.dart'
    show ffiMethodCallHandleNoIsolate;

class _AndroidRegistryProbe {
  _AndroidRegistryProbe(this.recoverOnSecondOpen);

  final bool recoverOnSecondOpen;
  int? nativeId;
  int openCount = 0;
  final secondOpen = Completer<void>();
  final secondNativeCall = Completer<void>();

  void complete(Completer<void> completer) {
    if (!completer.isCompleted) completer.complete();
  }

  DatabaseFactory factory() => buildDatabaseFactory(
    invokeMethod: (String method, [Object? arguments]) async {
      print(
        'BRIDGE $method ${arguments is Map ? arguments['id'] : null} ${arguments is Map ? arguments['sql'] : null}',
      );
      if (method == 'openDatabase') {
        openCount++;
        if (openCount == 2) complete(secondOpen);
        if (openCount > 1 && recoverOnSecondOpen) {
          return <String, Object?>{
            'id': nativeId,
            'recovered': true,
            'recoveredInTransaction': true,
          };
        }
        final result = await ffiMethodCallHandleNoIsolate(
          FfiMethodCall(method, arguments),
        );
        nativeId = (result as Map)['id'] as int?;
        return result;
      }
      if (openCount > 1) complete(secondNativeCall);
      return ffiMethodCallHandleNoIsolate(FfiMethodCall(method, arguments));
    },
  );
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
  });

  test(
    'concurrent default-single-instance open preserves the owner COMMIT',
    () async {
      final dir = await Directory.systemTemp.createTemp('ironpin-reopen-');
      final p = '${dir.path}/ironpin.db';
      final registry = _AndroidRegistryProbe(true);
      MarketStore? ui;
      MarketStore? worker;
      final release = Completer<void>();
      try {
        ui = await MarketStore.open(dbPath: p, factory: registry.factory());
        final entered = Completer<void>();
        Object? transactionError;
        final transaction = ui.db.transaction((tx) async {
          await tx.insert('settings', {
            'key': 'server-data',
            'value': 'received',
          });
          registry.complete(entered);
          await release.future;
        });
        await entered.future.timeout(const Duration(seconds: 5));

        final opening = MarketStore.open(
          dbPath: p,
          factory: registry.factory(),
        );
        await registry.secondOpen.future.timeout(const Duration(seconds: 5));
        // In the old implementation the next native call is the forced ROLLBACK.
        // With rollback disabled it is the queued open configuration. Either way,
        // release only after that call has been observed, making the ordering
        // deterministic instead of relying on a sleep.
        await registry.secondNativeCall.future.timeout(
          const Duration(seconds: 5),
        );
        release.complete();
        try {
          await transaction.timeout(const Duration(seconds: 5));
        } catch (e) {
          transactionError = e;
        }
        worker = await opening.timeout(const Duration(seconds: 5));

        expect(transactionError, isNull);
        expect((await ui.settingsMap())['server-data'], 'received');
        expect((await worker.settingsMap())['server-data'], 'received');
      } finally {
        if (!release.isCompleted) release.complete();
        await worker?.close();
        await ui?.close();
        await dir.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(seconds: 40)),
  );

  test(
    'close and reopen preserves data without server access',
    () async {
      final dir = await Directory.systemTemp.createTemp('ironpin-reopen-');
      final p = '${dir.path}/ironpin.db';
      final registry = _AndroidRegistryProbe(false);
      MarketStore? store;
      try {
        store = await MarketStore.open(dbPath: p, factory: registry.factory());
        await store.db.insert('settings', {
          'key': 'offline-data',
          'value': 'kept',
        });
        await store.close();
        store = await MarketStore.open(dbPath: p, factory: registry.factory());
        expect((await store.settingsMap())['offline-data'], 'kept');
      } finally {
        await store?.close();
        await dir.delete(recursive: true);
      }
    },
    timeout: const Timeout(Duration(seconds: 40)),
  );
}
