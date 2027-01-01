import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ironpin/data/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('diagnostic: Android-style recovery during a real store transaction',
      () async {
    final dir = await Directory.systemTemp.createTemp('ironpin-tx-probe-');
    final p = '${dir.path}/ironpin.db';
    // noIsolate keeps the native registry in this process, like the static
    // Android plugin registry. Separate factories model the UI and worker
    // Dart clients; MarketStore supplies the real open/configure/schema path.
    final uiFactory = createDatabaseFactoryFfi(noIsolate: true);
    final workerFactory = createDatabaseFactoryFfi(noIsolate: true);
    MarketStore? ui;
    MarketStore? worker;
    try {
      ui = await MarketStore.open(dbPath: p, factory: uiFactory);
      final entered = Completer<void>();
      final release = Completer<void>();
      Object? transactionError;
      final transaction = ui.db.transaction((tx) async {
        await tx.insert('settings', {'key': 'probe', 'value': 'before'});
        entered.complete();
        await release.future;
      }).catchError((e) {
        transactionError = e;
      });
      await entered.future.timeout(const Duration(seconds: 5));

      // Android returns recoveredInTransaction=true for this reopen and the
      // pinned sqflite_common sends this forced ROLLBACK. FFI does not expose
      // that flag, so issue the same protocol operation explicitly.
      await ui.db.devInvokeMethod<Object?>('execute', <String, Object?>{
        'sql': 'ROLLBACK',
        'sqlArguments': <Object?>[],
        'id': (ui.db as dynamic).id,
        'transactionId': -1,
        'inTransaction': false,
      });
      worker = await MarketStore.open(dbPath: p, factory: workerFactory)
          .timeout(const Duration(seconds: 5));
      release.complete();
      await transaction.timeout(const Duration(seconds: 5));
      print('REAL_STORE_TRANSACTION_ERROR=$transactionError');
      print('REAL_STORE_WORKER_ROWS=${await worker.settingsMap()}');
      expect(transactionError, isNotNull);
      expect(transactionError.toString(), contains('COMMIT'));
      expect(transactionError.toString(), contains('no transaction is active'));
    } finally {
      await worker?.close();
      await ui?.close();
      await dir.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(seconds: 30)));
}
