import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ironpin/data/controller.dart';
import 'package:ironpin/data/store.dart';
import 'package:ironpin/ui/info_page.dart';

/// The info tab: there is no disabled source anywhere in the app — every
/// endpoint (registered, added by hand, found by هوش جستجوگر ۲) is always
/// enabled and always scanned; sources that share one name are shown under
/// that single name.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  testWidgets(
      'sources can never be disabled; one name groups its routes under '
      'a single card', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    // Real database work runs outside the fake-async test zone.
    final store = await t.runAsync(() => MarketStore.open(
        dbPath: inMemoryDatabasePath, factory: databaseFactoryFfi));
    final c = MarketController(store!);
    c.autoRefresh = false;
    addTearDown(() async {
      c.dispose();
      await store.close();
    });
    await t.pumpWidget(MaterialApp(home: Scaffold(body: InfoPage(c: c))));
    await t.pumpAndSettle();

    // منابع داخلی پشت منوی کشویی تب اطلاعات پنهان شده است.
    await t.scrollUntilVisible(find.text('باز کردن'), 250,
        scrollable: find.byType(Scrollable).first, maxScrolls: 40);
    await t.tap(find.text('باز کردن'));
    await t.pumpAndSettle();
    await t.tap(find.text('منابع داخلی'));
    await t.pumpAndSettle();
    final sheetScroll = find.descendant(
        of: find.byKey(const Key('info-section-sheet')),
        matching: find.byType(Scrollable));

    final allIds = c.availableEndpoints.map((e) => e.id).toSet();
    expect(allIds, isNotEmpty);

    // Every source the app knows is enabled — there is no «all off» anymore,
    // and no per-source switch exists inside the sheet either.
    expect(c.enabled.toSet(), allIds,
        reason: 'every available endpoint must stay enabled');
    expect(find.text('همه خاموش'), findsNothing);
    expect(find.text('همه روشن'), findsNothing);
    expect(
        find.descendant(
            of: find.byKey(const Key('info-section-sheet')),
            matching: find.byType(SwitchListTile)),
        findsNothing);
    // Sources sharing a name are one card, named once, with both routes.
    final sameName = find.text('بنیان فولاد قوام مشهد');
    await t.scrollUntilVisible(sameName, 300,
        scrollable: sheetScroll, maxScrolls: 100);
    expect(sameName, findsOneWidget,
        reason: 'same-named sources must be displayed under one name');
    await t.tap(sameName);
    await t.pumpAndSettle();
    expect(find.textContaining('منبع با همین نام'), findsOneWidget);
    expect(find.textContaining('t.me/s/BonyanFouladGhavam'), findsOneWidget);
    expect(
        find.textContaining('eitaa.com/bonyanfouladghavam2'), findsOneWidget);
    expect(find.text('باز کردن منبع'), findsNWidgets(2),
        reason: 'each route keeps its own link under the shared name');
    expect(t.takeException(), isNull);
  });

}
