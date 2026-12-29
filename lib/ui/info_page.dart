import 'package:flutter/material.dart';
import '../data/app_logger.dart';
import '../data/controller.dart';
import '../data/sources.dart';
import '../domain/market.dart';
import 'common.dart';
import 'finder_panel.dart';
import 'prices_page.dart';
import 'backup_panel.dart';
import 'visual_help.dart';

class InfoPage extends StatefulWidget {
  final MarketController c;
  const InfoPage({super.key, required this.c});
  @override
  State<InfoPage> createState() => _InfoPageState();
}

class _InfoPageState extends State<InfoPage> {
  final _sheetTick = ValueNotifier<int>(0);

  // The open section sheet follows the controller AND local setState: the
  // city/search/platform filters live inside the section closures.
  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _sheetTick.value++;
  }

  @override
  void dispose() {
    _sheetTick.dispose();
    super.dispose();
  }

  String query = '', platform = '';
  bool exporting = false;

  Future<void> _pickCustomSkipHours(
      BuildContext context, MarketController c) async {
    final ctl = TextEditingController(text: '${c.skipScannedHours}');
    String? err;
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
            title: const Text('تعیین بازه رد کردن (X ساعت)'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                    'عدد صحیح بین ۱ تا ۱۶۸ ساعت وارد کنید. منابعی که کمتر از X ساعت پیش اسکن شده باشند تا پایان این بازه رد می‌شوند.'),
                const SizedBox(height: 10),
                TextField(
                  controller: ctl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'تعداد ساعت (X)',
                    errorText: err,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('لغو')),
              FilledButton(
                onPressed: () async {
                  final parsed = number(ctl.text)?.round();
                  if (parsed == null || parsed < 1 || parsed > 168) {
                    update(() => err = 'عدد بین ۱ تا ۱۶۸ ساعت وارد کنید.');
                    return;
                  }
                  await c.setSkipScannedHours(parsed);
                  if (ctx.mounted) Navigator.pop(ctx);
                  if (mounted) setState(() {});
                },
                child: const Text('ذخیره'),
              ),
            ],
          ),
        ),
      );
    } finally {
      ctl.dispose();
    }
  }
  Future<void> exportLogs() async {
    setState(() => exporting = true);
    try {
      final destination = await AppLogger.instance.export(summary: {
        'windowDays': widget.c.discoveryDays,
        'pricesWindow': widget.c.pricesWindow,
        'rangeWindow': widget.c.rangeWindow,
        'chartWindow': widget.c.chartWindow,
        'city':
            widget.c.selectedCity.isEmpty ? 'همه شهرها' : widget.c.selectedCity,
        'enabledSources': widget.c.enabled.length,
        'registeredRows': widget.c.quotes.length,
        'storedRows': await widget.c.store.latestCount(),
        'visibleRows': widget.c.candidateCount,
        'historyRows': await widget.c.store.historyCount(),
        'lastError': AppLogger.instance.lastError ?? 'ندارد',
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(destination == null
                ? 'خروجی لغو شد.'
                : 'فایل‌های Markdown در پوشه انتخاب‌شده ذخیره شدند.')));
      }
    } catch (e, stack) {
      AppLogger.instance.capture(e, stack, section: 'export');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'خروجی ذخیره نشد؛ پوشه دیگری را انتخاب کنید و فضای خالی را بررسی کنید.')));
      }
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  Future<void> addSource() async {
    final text = TextEditingController();
    String? error;
    try {
      await showDialog<void>(
          context: context,
          builder: (ctx) => StatefulBuilder(
              builder: (ctx, update) => AlertDialog(
                      title: const Text('افزودن کانال عمومی'),
                      content:
                          Column(mainAxisSize: MainAxisSize.min, children: [
                        const Text(
                            'فقط صفحه عمومی؛ ورود/دعوت خصوصی و API حدسی استفاده نمی‌شود. روبیکا ممکن است فقط معرفی کانال بدهد.'),
                        TextField(
                            controller: text,
                            decoration: const InputDecoration(
                                labelText: 'مثال: rubika.ir/TahamtanIron')),
                        if (error != null)
                          Text(error!,
                              style: const TextStyle(color: Colors.red))
                      ]),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('لغو')),
                        FilledButton(
                            onPressed: () async {
                              try {
                                final raw = text.text.trim();
                                await widget.c.addPublicSource(
                                    raw.contains('://') ? raw : 'https://$raw');
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (mounted) setState(() {});
                              } catch (e) {
                                if (ctx.mounted) {
                                  update(() => error = e is FormatException
                                      ? e.message
                                      : 'افزودن منبع انجام نشد.');
                                }
                              }
                            },
                            child: const Text('افزودن به منابع فعال'))
                      ])));
    } finally {
      text.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final city = c.selectedCity;
    final qNorm = query.isEmpty ? '' : latin(query);
    final cityPattern = city.isEmpty
        ? null
        : RegExp(
            '(?<![آ-یA-Za-z])${RegExp.escape(latin(city))}(?![آ-یA-Za-z])');
    final cityUrls = city.isEmpty
        ? const <String>{}
        : <String>{
            for (final e in c.availableEndpoints)
              if (e.sellerCity == city)
                e.url.replaceAll('/s/', '/').toLowerCase()
          };
    bool inCity(Map row) {
      if (city.isEmpty) return true;
      final explicit = latin([
        row['city'],
        row['coverage'],
        row['owner'],
        row['name'],
        row['title']
      ].whereType<String>().join(' '));
      if (cityPattern!.hasMatch(explicit)) return true;
      final url = '${row['url'] ?? ''}'.replaceAll('/s/', '/').toLowerCase();
      return cityUrls.contains(url);
    }

    final offices = sellers
        .where((s) =>
            (city.isEmpty || s['city'] == city) &&
            (qNorm.isEmpty || latin(s.values.join(' ')).contains(qNorm)))
        .toList()
      ..sort((a, b) =>
          (a['city'] == 'مشهد' ? 0 : 1).compareTo(b['city'] == 'مشهد' ? 0 : 1));
    final sites = (c.registry['sources'] as List? ?? [])
        .where((s) =>
            inCity(s) &&
            (qNorm.isEmpty ||
                latin('${s['name']} ${s['coverage']}').contains(qNorm)))
        .toList();
    // One card per name: routes that share a name — the same seller on two
    // networks — are shown under that single name, each with its own switch.
    final grouped = <String, List<SourceEndpoint>>{};
    for (final e in c.availableEndpoints.where((e) =>
        (qNorm.isEmpty || latin('${e.name} ${e.url}').contains(qNorm)) &&
        (city.isEmpty || e.sellerCity == city))) {
      (grouped[e.name] ??= []).add(e);
    }
    // سه گروه خواسته‌شده پشت یک منوی کشویی: منابع کشف‌شده، منابع داخلی و آدرس‌ها.
    List<Widget> discoveredSection() => [
          if (c.externalScanMode)
            infoBox('حالت خارجی',
                'هوش جستجوگر ۲ روی گوشی خاموش است؛ منابع از سرور دریافت می‌شوند.')
          else
            _LazyExpansionTile(
                title: const Text('هوش جستجوگر ۲ و فهرست منابع کشف‌شده'),
                builder: () => [FinderPanel(c: c)]),
        ];
    List<Widget> internalSection() => [
          OutlinedButton.icon(
              onPressed: c.busy ? null : addSource,
              icon: const Icon(Icons.add_link),
              label: const Text('افزودن کانال عمومی')),
          const SizedBox(height: 8),
          // Sources that share one name — the same seller on two networks — are
          // one card: the name is written once and each route keeps its own
          // switch, status and link underneath it.
          for (final entry in grouped.entries)
            Card(
                margin: const EdgeInsets.only(bottom: 3),
                child: _LazyExpansionTile(
                    storageKey: 'source:${entry.key}',
                    dense: true,
                    visualDensity: const VisualDensity(vertical: -4),
                    tilePadding: const EdgeInsets.symmetric(horizontal: 10),
                    leading: Icon(Icons.circle,
                        size: 8,
                        color: entry.value
                                .every((e) => c.enabled.contains(e.id))
                            ? teal
                            : entry.value.any((e) => c.enabled.contains(e.id))
                                ? Colors.orange
                                : muted),
                    title: Text(entry.key,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12)),
                    subtitle: entry.value.length == 1
                        ? null
                        : Text('${fmt(entry.value.length)} منبع با همین نام',
                            style: const TextStyle(fontSize: 10, color: muted)),
                    childrenPadding: const EdgeInsets.symmetric(horizontal: 12),
                    builder: () => [
                          for (final e in entry.value) ...[
                            if (entry.value.length > 1)
                              Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(e.url,
                                      style: const TextStyle(
                                          fontSize: 10, color: teal))),
                            Align(
                                alignment: Alignment.centerRight,
                                child: Text(
                                    '${c.states[e.id]?['message'] ?? 'هنوز آزموده نشده'}',
                                    style: const TextStyle(fontSize: 11))),
                            if (c.states[e.id]?['success_at'] != null)
                              Text(
                                  'آخرین دریافت موفق: ${dateLabel(DateTime.tryParse('${c.states[e.id]!['success_at']}'))}',
                                  style: const TextStyle(
                                      fontSize: 10, color: muted)),
                            Text('شهر دفتر: ${e.sellerCity}',
                                style: const TextStyle(
                                    fontSize: 10, color: muted)),
                            TextButton(
                                onPressed: () => openLink(context, e.url),
                                child: const Text('باز کردن منبع',
                                    style: TextStyle(fontSize: 11))),
                          ]
                        ])),
          const SizedBox(height: 25),
        ];
    List<Widget> addressesSection() => [
          const Text('فروشندگان بر اساس شهر',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
          const Text('شهر بدون داده، فروشندهٔ فرضی ندارد.',
              style: TextStyle(fontSize: 11, color: muted)),
          const SizedBox(height: 12),
          if (offices.isEmpty)
            const Text('داده‌ای در این فیلتر ثبت نشده.',
                style: TextStyle(fontSize: 12, color: muted)),
          for (final s in offices)
            Card(
                margin: const EdgeInsets.only(bottom: 3),
                child: _LazyExpansionTile(
                    dense: true,
                    visualDensity: const VisualDensity(vertical: -4),
                    title: Text('${s['name']} • ${s['city']}',
                        style: const TextStyle(fontSize: 12)),
                    childrenPadding: const EdgeInsets.symmetric(horizontal: 12),
                    builder: () => [
                          Text(s['address']!,
                              style:
                                  const TextStyle(fontSize: 11, height: 1.7)),
                          Text(s['status']!,
                              style:
                                  const TextStyle(fontSize: 10, color: muted)),
                          Wrap(children: [
                            TextButton.icon(
                                onPressed: () => openLink(context, s['url']!),
                                icon: const Icon(Icons.language, size: 16),
                                label: const Text('سایت')),
                            if (s['phone']!.isNotEmpty)
                              TextButton.icon(
                                  onPressed: () =>
                                      openLink(context, 'tel:${s['phone']}'),
                                  icon: const Icon(Icons.phone_outlined,
                                      size: 16),
                                  label: Text(s['phone']!))
                          ])
                        ])),
          const SizedBox(height: 24),
          Text('فهرست تحقیق منابع • ${fmt(sites.length)} مدخل',
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
          const Text('ثبت فهرست ≠ اتصال فعال.',
              style: TextStyle(fontSize: 11, color: muted)),
          for (final s in sites)
            Card(
                child: _LazyExpansionTile(
                    title: Text(s['name'],
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.bold)),
                    dense: true,
                    visualDensity: const VisualDensity(vertical: -4),
                    childrenPadding: const EdgeInsets.all(16),
                    builder: () => [
                          Text(s['priority'],
                              style:
                                  const TextStyle(fontSize: 10, color: muted)),
                          Align(
                              alignment: Alignment.centerRight,
                              child: Text(s['coverage'],
                                  style: const TextStyle(
                                      fontSize: 12, height: 1.8))),
                          const SizedBox(height: 8),
                          Text(s['note'],
                              style:
                                  const TextStyle(fontSize: 12, height: 1.8)),
                          TextButton.icon(
                              onPressed: () => openLink(context, s['url']),
                              icon: const Icon(Icons.open_in_new, size: 17),
                              label: const Text('بازکردن منبع'))
                        ])),
          const SizedBox(height: 24),
          const Text('پیام‌رسان‌های ایران و راه‌های فروش',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
          const Text('کانال، حساب فروش و واسطه جدا هستند؛ فیلتر شهر همین‌جا هم اعمال می‌شود.',
              style: TextStyle(fontSize: 11, color: muted)),
          selectField(
              'پیام‌رسان',
              platform,
              {
                '': 'همه پیام‌رسان‌ها',
                for (final ch in c.registry['other_channels'] as List? ?? [])
                  '${ch['platform']}': '${ch['platform']}'
              },
              (v) => setState(() => platform = v)),
          const SizedBox(height: 10),
          for (final ch in (c.registry['other_channels'] as List? ?? []).where(
              (x) =>
                  (platform.isEmpty || x['platform'] == platform) &&
                  (city.isEmpty || (x['city'] ?? 'نامشخص') == city) &&
                  (qNorm.isEmpty ||
                      latin('${x['owner']} ${x['url']}').contains(qNorm))))
            Card(
                margin: const EdgeInsets.only(bottom: 3),
                child: _LazyExpansionTile(
                    dense: true,
                    visualDensity: const VisualDensity(vertical: -4),
                    title: Text('${ch['owner']} • ${ch['platform']}',
                        style: const TextStyle(fontSize: 12)),
                    childrenPadding: const EdgeInsets.symmetric(horizontal: 12),
                    builder: () => [
                          Text(
                              '${ch['city'] ?? 'نامشخص'} • ${ch['kind'] ?? 'لینک معرفی‌شده'}\n${ch['status']}',
                              style:
                                  const TextStyle(fontSize: 11, height: 1.7)),
                          TextButton(
                              onPressed: () => openLink(context, ch['url']),
                              child: const Text('بازکردن منبع'))
                        ])),
          _LazyExpansionTile(
              title: const Text('کانال‌های تلگرام تحقیق'),
              builder: () => [
                    for (final ch
                        in (c.registry['telegram_channels'] as List? ?? [])
                            .where((x) => inCity(x)))
                      ListTile(
                          title: Text('${ch['owner']} / ${ch['handle']}',
                              style: const TextStyle(fontSize: 12)),
                          subtitle: Text(
                              '${ch['coverage']}\n${ch['status']} • مشاهده تحقیق: ${ch['latest_visible_date']}',
                              style: const TextStyle(fontSize: 10)),
                          trailing: const Icon(Icons.open_in_new, size: 16),
                          onTap: () => openLink(context, ch['url']))
                  ]),
          _LazyExpansionTile(
              title: const Text('لینک‌های محصول و کارخانه'),
              builder: () => [
                    for (final p in (c.registry['product_pages'] as List? ?? [])
                        .where((x) => inCity(x)))
                      ListTile(
                          title: Text(p['title'],
                              style: const TextStyle(fontSize: 12)),
                          subtitle: Text(p['group'],
                              style: const TextStyle(fontSize: 10)),
                          trailing: const Icon(Icons.open_in_new, size: 16),
                          onTap: () => openLink(context, p['url']))
                  ]),
        ];
    return ListView(padding: const EdgeInsets.all(20), children: [
      const Text('اطلاعات و منابع',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      const Text('نشانی فروشنده، منشأ نرخ و سلامت اتصال',
          style: TextStyle(color: muted, fontSize: 12)),
      ExpansionTile(
          dense: true,
          title: const Text('دریافت دستی، داده و نگهداری',
              style: TextStyle(fontSize: 12)),
          children: [
            Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(children: [
                  Expanded(
                      child: DropdownButtonFormField<String>(
                          value: c.externalScanMode ? 'external' : 'internal',
                          decoration: const InputDecoration(
                              labelText: 'روش دریافت قیمت'),
                          items: const [
                            DropdownMenuItem(
                                value: 'internal',
                                child: Text('داخلی — اسکنرهای روی گوشی')),
                            DropdownMenuItem(
                                value: 'external',
                                child: Text('خارجی — منابع کشف‌شده از سرور')),
                          ],
                          onChanged: c.busy || c.transferring
                              ? null
                              : (mode) async {
                                  if (mode == null) return;
                                  try {
                                    await c.setScanMode(mode == 'external');
                                    if (mounted) setState(() {});
                                  } catch (_) {
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                            content: Text(
                                                'تغییر حالت هنگام اجرای اسکن ممکن نیست.')));
                                  }
                                })),
                  const SizedBox(width: 4),
                  const HelpBadge(topic: 'sources', size: 17),
                ])),
            if (c.externalScanMode)
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: infoBox('منابع سرور آیرون‌پین',
                      'هوش جستجوگر ۲ روی گوشی غیرفعال است؛ منابع جدید اول دریافت می‌شوند.')),
            SwitchListTile(
                title: const Text('مود رد کردن منابع اسکن‌شده تا X ساعت'),
                subtitle: const Text(
                    'منابع اسکن‌شده در X ساعت اخیر رد می‌شوند؛ پس از X ساعت از منبع اول خوانده می‌شود.'),
                value: c.skipScannedMode,
                onChanged: c.busy || c.transferring
                    ? null
                    : (value) async {
                        await c.setSkipScannedMode(value);
                        if (mounted) setState(() {});
                      }),
            if (c.skipScannedMode) ...[
              Builder(builder: (ctx) {
                final hourChoices = ({
                  1,
                  2,
                  3,
                  4,
                  6,
                  8,
                  12,
                  24,
                  48,
                  c.skipScannedHours,
                }.toList()
                  ..sort());
                final activeIds = c.externalScanMode
                    ? c.scannedAtMap.keys
                    : c.enabled;
                final freshCount = c.countFreshScanned(activeIds);
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<int>(
                              value: c.skipScannedHours,
                              decoration: const InputDecoration(
                                  labelText: 'بازه زمانی رد کردن (X ساعت)'),
                              items: hourChoices
                                  .map((h) => DropdownMenuItem(
                                        value: h,
                                        child: Text('${fmt(h)} ساعت'),
                                      ))
                                  .toList(),
                              onChanged: c.busy || c.transferring
                                  ? null
                                  : (hours) async {
                                      if (hours == null) return;
                                      await c.setSkipScannedHours(hours);
                                      if (mounted) setState(() {});
                                    },
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'تعیین ساعت دلخواه (X)',
                            onPressed: c.busy || c.transferring
                                ? null
                                : () => _pickCustomSkipHours(ctx, c),
                            icon: const Icon(Icons.edit_outlined),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      infoBox(
                        'وضعیت مود ${fmt(c.skipScannedHours)} ساعته',
                        c.externalScanMode
                            ? '${fmt(freshCount)} منبع سرور اخیراً اسکن شده‌اند؛ نوسازی بعدی فقط باقی‌مانده‌ها را می‌خواند.'
                            : '${fmt(freshCount)} از ${fmt(c.enabled.length)} منبع اسکن شده‌اند؛ ادامه از منبع بعدی.',
                      ),
                    ],
                  ),
                );
              }),
            ],
            if (c.skipScannedMode || c.externalScanMode)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                child: OutlinedButton.icon(
                  onPressed: c.busy || c.transferring
                      ? null
                      : () async {
                          await c.refresh(forceAll: true);
                          if (!context.mounted) return;
                          final reason = c.refreshBlockedReason;
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                              content: Text(reason.isEmpty
                                  ? 'نوسازی کامل همه منابع از ابتدا انجام شد.'
                                  : reason)));
                        },
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('نوسازی کامل از ابتدا (بدون رد کردن)'),
                ),
              ),
            SwitchListTile(
                title: const Text('اسکن دوره‌ای در پس‌زمینه'),
                subtitle: const Text('اختیاری؛ Android زمان دقیق را تضمین نمی‌کند'),
                value: c.autoRefresh,
                onChanged: c.busy
                    ? null
                    : (value) async {
                        try {
                          await c.setAuto(value);
                          if (mounted) setState(() {});
                        } catch (_) {
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                              content: Text(
                                  'زمان‌بندی پس‌زمینه در این دستگاه فعال نشد.')));
                        }
                      }),
            if (c.autoRefresh)
              Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: DropdownButtonFormField<int>(
                      value: c.scanIntervalMinutes,
                      decoration: const InputDecoration(
                          labelText: 'فاصلهٔ پیشنهادی اسکن'),
                      items: const [15, 30, 60]
                          .map((minutes) => DropdownMenuItem(
                              value: minutes, child: Text('$minutes دقیقه')))
                          .toList(),
                      onChanged: (minutes) async {
                        if (minutes == null) return;
                        await c.setScanInterval(minutes);
                        if (mounted) setState(() {});
                      })),
            if (c.autoRefresh)
              Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(c.lastBackgroundScan == null
                      ? 'هنوز اسکن پس‌زمینه‌ای ثبت نشده است.'
                      : 'آخرین اسکن پس‌زمینه: ${dateLabel(DateTime.tryParse(c.lastBackgroundScan!))} • ${fmt(c.lastBackgroundScanCount)} منبع موفق')),
          ]),
      ExpansionTile(
          dense: true,
          title: const Text('تحلیل خودکار تصاویر پست‌ها',
              style: TextStyle(fontSize: 12)),
          children: [
            Padding(
                padding: const EdgeInsets.all(16),
                child: Text(c.photosScanned == 0 && c.photoReport.isEmpty
                    ? 'در این اجرا تصویری برای خواندن پیدا نشد.'
                    : 'تصاویر خوانده‌شده در این اجرا: ${fmt(c.photosScanned)}'
                        '${c.photoReport.isEmpty ? '' : ' • ${c.photoReport}'}')),
          ]),
      SwitchListTile(
          title: const Text('ثبت لاگ محصولات و منابع'),
          subtitle: const Text('پیش‌فرض خاموش؛ سقف ۱ مگابایت'),
          value: c.loggingEnabled,
          onChanged: (value) async {
            await c.setLogging(value);
            if (mounted) setState(() {});
          }),
      ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('لاگ Markdown و مسیر فایل‌ها'),
          children: [
            SelectableText(AppLogger.instance.directoryPath,
                style: const TextStyle(fontSize: 11)),
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('لاگ تشخیصی است؛ محتوای کامل پیام ذخیره نمی‌شود.',
                    style: TextStyle(fontSize: 11))),
            if (AppLogger.instance.lastError != null)
              const Text(
                  'ثبت لاگ با خطا روبه‌رو شده؛ فضای خالی و دسترسی پوشه را بررسی کنید.',
                  style: TextStyle(color: Colors.red)),
            OutlinedButton.icon(
                onPressed: exporting ? null : exportLogs,
                icon: const Icon(Icons.folder_open),
                label: Text(exporting
                    ? 'در حال خروجی…'
                    : 'ذخیره فایل‌های .md در پوشه دلخواه')),
          ]),
      BackupPanel(c: c),
      const SizedBox(height: 10),
      TextField(
          decoration: const InputDecoration(
              labelText: 'جستجو در فروشندگان و منابع',
              prefixIcon: Icon(Icons.search)),
          onChanged: (v) => setState(() => query = v)),
      Row(children: [
        Expanded(
            child: OutlinedButton.icon(
                onPressed: () async {
                  final v = await showSearch<String?>(
                      context: context, delegate: CitySearch(c.cities));
                  if (v != null) {
                    await c.setCity(v);
                    if (mounted) setState(() {});
                  }
                },
                icon: const Icon(Icons.location_on_outlined),
                label: Text(city.isEmpty
                    ? 'شهر سراسری: تمام شهرها'
                    : 'شهر سراسری: $city'))),
        const SizedBox(width: 4),
        const HelpBadge(topic: 'city_scope', size: 17),
      ]),
      const SizedBox(height: 10),
      Container(
          decoration: BoxDecoration(
              border: Border.all(color: muted.withOpacity(.35)),
              borderRadius: BorderRadius.circular(10)),
          child: windowChip('بازه زمانی جستجو و ثبت', c.discoveryDays,
              (days) async {
            await c.setDiscoveryDays(days);
            if (mounted) setState(() {});
          })),
      Text(
          'بازه فعال زبانه‌ها: قیمت ${windowText(c.pricesWindow)} • '
          'رنج‌گیری ${windowText(c.rangeWindow)} • '
          'نمودار ${windowText(c.chartWindow)}',
          style: const TextStyle(fontSize: 11, color: muted)),
      const Text('شهر فقط فیلتر نمایش است؛ دریافت منابع مستقل از آن است.',
          style: TextStyle(fontSize: 11, color: muted)),
      const SizedBox(height: 6),
      Row(children: [
        const Expanded(
            child: Text('منابع و آدرس‌ها',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold))),
        const HelpBadge(topic: 'sources', size: 16),
        PopupMenuButton<String>(
            tooltip: 'منابع کشف‌شده، منابع داخلی و آدرس‌ها',
            onSelected: (key) {
              final sections = <String, List<Widget> Function()>{
                'discovered': discoveredSection,
                'internal': internalSection,
                'addresses': addressesSection,
              };
              final build = sections[key];
              if (build == null) return;
              showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (ctx) => SafeArea(
                      child: ConstrainedBox(
                          constraints: BoxConstraints(
                              maxHeight: MediaQuery.of(ctx).size.height * 0.85),
                          child: SingleChildScrollView(
                              key: const Key('info-section-sheet'),
                              padding: const EdgeInsets.all(14),
                              child: ListenableBuilder(
                                  listenable:
                                      Listenable.merge([widget.c, _sheetTick]),
                                  builder: (ctx2, child) => Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: build()))))));
            },
            itemBuilder: (_) => const [
                  PopupMenuItem(
                      value: 'discovered', child: Text('منابع کشف‌شده')),
                  PopupMenuItem(value: 'internal', child: Text('منابع داخلی')),
                  PopupMenuItem(value: 'addresses', child: Text('آدرس‌ها')),
                ],
            child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('باز کردن', style: TextStyle(fontSize: 12, color: teal)),
                  Icon(Icons.arrow_drop_down, size: 20, color: teal),
                ]))),
      ]),
      const SizedBox(height: 20),
      TextButton(
          onPressed: () => showLicensePage(
              context: context, applicationName: 'IronPin'),
          child: const Text('مجوزهای نرم‌افزار و داده')),
      const SizedBox(height: 18),
    ]);
  }
}

class _LazyExpansionTile extends StatefulWidget {
  final String? storageKey;
  final Widget title;
  final Widget? subtitle;
  final Widget? leading;
  final bool dense;
  final VisualDensity? visualDensity;
  final EdgeInsetsGeometry? tilePadding;
  final EdgeInsetsGeometry? childrenPadding;
  final List<Widget> Function() builder;

  const _LazyExpansionTile({
    this.storageKey,
    required this.title,
    this.subtitle,
    this.leading,
    this.dense = false,
    this.visualDensity,
    this.tilePadding,
    this.childrenPadding,
    required this.builder,
  });

  @override
  State<_LazyExpansionTile> createState() => _LazyExpansionTileState();
}

class _LazyExpansionTileState extends State<_LazyExpansionTile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final stored = widget.storageKey == null
        ? null
        : PageStorage.maybeOf(context)?.readState(context,
            identifier: PageStorageKey(widget.storageKey!));
    final open = _expanded || stored == true;
    return ExpansionTile(
      key:
          widget.storageKey == null ? null : PageStorageKey(widget.storageKey!),
      dense: widget.dense,
      visualDensity: widget.visualDensity,
      tilePadding: widget.tilePadding,
      childrenPadding: widget.childrenPadding,
      leading: widget.leading,
      title: widget.title,
      subtitle: widget.subtitle,
      onExpansionChanged: (v) {
        if (_expanded != v) setState(() => _expanded = v);
      },
      children: open ? widget.builder() : const <Widget>[],
    );
  }
}
