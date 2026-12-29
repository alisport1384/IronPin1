import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ironpin/data/store.dart';

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
  });

  test('a fresh database opens normally', () async {
    final dir = await Directory.systemTemp.createTemp('ironpin-open-');
    addTearDown(() => dir.delete(recursive: true));
    final p = '${dir.path}/ironpin.db';
    final store = await MarketStore.open(
        dbPath: p, factory: databaseFactoryFfi);
    await store.close();
    expect(File(p).existsSync(), true);
  });

  test('a database file that is not SQLite fails with a typed error',
      () async {
    final dir = await Directory.systemTemp.createTemp('ironpin-open-');
    addTearDown(() => dir.delete(recursive: true));
    final p = '${dir.path}/ironpin.db';
    await File(p).writeAsBytes(List<int>.filled(4096, 0x41)); // 'AAAA...'
    await expectLater(
      MarketStore.open(dbPath: p, factory: databaseFactoryFfi),
      throwsA(isA<MarketStoreOpenException>()),
    );
    // The corrupt main file is never truncated or deleted by the ladder.
    expect(await File(p).length(), 4096);
  });

  test('a healthy database next to junk sidecars still opens', () async {
    // The "process killed after a sync write" case: main file is fine,
    // the journals next to it are not. The ladder must either let SQLite
    // replay/ignore them or move them aside — never touch the main file.
    final dir = await Directory.systemTemp.createTemp('ironpin-open-');
    addTearDown(() => dir.delete(recursive: true));
    final p = '${dir.path}/ironpin.db';
    var store = await MarketStore.open(
        dbPath: p, factory: databaseFactoryFfi);
    await store.close();
    await File('$p-wal').writeAsBytes(List<int>.filled(128, 0x42));
    await File('$p-shm').writeAsBytes(List<int>.filled(128, 0x43));
    store = await MarketStore.open(dbPath: p, factory: databaseFactoryFfi);
    final latest = await store.latest();
    expect(latest, isA<List>());
    await store.close();
    expect(File(p).existsSync(), true);
  });

  test('a corrupt database with junk sidecars fails typed and keeps the main file',
      () async {
    // SQLite itself removes unreadable sidecars while reporting the failure,
    // so the ladder can only guarantee the things that matter to the user:
    // a typed, explainable error and the untouched main file.
    final dir = await Directory.systemTemp.createTemp('ironpin-open-');
    addTearDown(() => dir.delete(recursive: true));
    final p = '${dir.path}/ironpin.db';
    await File(p).writeAsBytes(List<int>.filled(4096, 0x41));
    await File('$p-wal').writeAsBytes(List<int>.filled(128, 0x42));
    await expectLater(
      MarketStore.open(dbPath: p, factory: databaseFactoryFfi),
      throwsA(isA<MarketStoreOpenException>()),
    );
    expect(File(p).existsSync(), true);
    expect(await File(p).length(), 4096);
  });
}
