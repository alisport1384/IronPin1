import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ironpin/data/store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('diagnostic: non-shared connection during active transaction', () async {
    final dir = await Directory.systemTemp.createTemp('ironpin-conn-probe-');
    final p = '${dir.path}/ironpin.db';
    final uiFactory = createDatabaseFactoryFfi(noIsolate: true);
    final workerFactory = createDatabaseFactoryFfi(noIsolate: true);
    MarketStore? ui;
    Database? worker;
    final release = Completer<void>();
    try {
      ui = await MarketStore.open(dbPath: p, factory: uiFactory);
      final entered = Completer<void>();
      Object? transactionError;
      final transaction = ui.db.transaction((tx) async {
        await tx.insert('settings', {'key': 'probe', 'value': 'before'});
        entered.complete();
        await release.future;
      }).catchError((e) => transactionError = e);
      await entered.future.timeout(const Duration(seconds: 5));
      worker = await workerFactory.openDatabase(p,
          options: OpenDatabaseOptions(singleInstance: false));
      print('WORKER_JOURNAL=${await worker.rawQuery('PRAGMA journal_mode')}');
      print('WORKER_BUSY_BEFORE=${await worker.rawQuery('PRAGMA busy_timeout')}');
      await worker.rawQuery('PRAGMA busy_timeout=5000');
      print('WORKER_BUSY_AFTER=${await worker.rawQuery('PRAGMA busy_timeout')}');
      print('WORKER_OPENED');
      unawaited(Future<void>.delayed(const Duration(seconds: 1), () {
        if (!release.isCompleted) release.complete();
      }));
      final started = DateTime.now();
      try {
        await worker.insert('settings', {'key': 'worker', 'value': 'yes'},
            conflictAlgorithm: ConflictAlgorithm.replace)
            .timeout(const Duration(seconds: 8));
        print('WORKER_WROTE');
      } catch (e) {
        print('WORKER_ERROR_AFTER=${DateTime.now().difference(started).inMilliseconds}ms: $e');
      }
      release.complete();
      await transaction.timeout(const Duration(seconds: 8));
      print('TRANSACTION_ERROR=$transactionError');
      print('UI_ROWS=${await ui.settingsMap()}');
      print('WORKER_ROWS=${await worker.query('settings')}');
      expect(transactionError, isNull);
    } finally {
      if (!release.isCompleted) release.complete();
      await worker?.close();
      await ui?.close();
      await dir.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(seconds: 40)));
}
