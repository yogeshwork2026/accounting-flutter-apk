// Round 170: (1) tab bars scroll sideways on the phone – a drag on the tab row scrolls it (the app-wide tab swipe no
// longer takes it), also with a slightly slanted finger; a swipe elsewhere still changes the tab.
// (2) Dashboard › Today's Sales card right after Day Book (amount, qty, products); (3) its page: products, qty, the
// parties that bought them, and the Single date / Date range / Month filters asking the server for the right dates.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/logic.dart' show today;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/dashboard.dart' show DashboardPage;
import 'package:plywood_accounts/pages/today_sales.dart' show TodaySalesPage;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

const _tabs = [
  ['all', 'All entries (120)'],
  ['payment', 'Payment (14)'],
  ['receipt', 'Receipt (33)'],
  ['sales', 'Sales (51)'],
  ['purchase', 'Purchase (12)'],
  ['general', 'General Entry (10)'],
];

final asked = <Map<String, String>>[];
MockClient server() => MockClient((req) async {
      dynamic data = {};
      final p = req.url.path;
      if (p.endsWith('/reports/today-sales')) {
        asked.add(req.url.queryParameters);
        data = {
          'amount': 7900, 'bills': 3, 'parties': 2, 'products': 3, 'qty': 55, 'qtyPcs': 15, 'qtySqft': 40,
          'returns': {'count': 1, 'amount': 900},
          'rows': [
            {
              'pid': 'p1', 'name': '18mm BWP', 'unit': 'Sheet', 'cat': 'Plywood', 'qty': 5, 'amount': 5340, 'bills': 2,
              'parties': [
                {'id': 'a', 'name': 'Amit Traders', 'qty': 3, 'amount': 3540, 'docs': [{'id': 'c1', 'no': 'GST-1', 'kind': 'challan', 'date': today(), 'qty': 3}]},
                {'id': 'b', 'name': 'Bharat Ply', 'qty': 2, 'amount': 1800, 'docs': [{'id': 'c2', 'no': 'CASH-1', 'kind': 'challan', 'date': today(), 'qty': 2}]},
              ],
            },
            {
              'pid': 'p2', 'name': 'Laminate', 'unit': 'Sq.Ft', 'cat': '', 'qty': 40, 'amount': 2360, 'bills': 1,
              'parties': [
                {'id': 'a', 'name': 'Amit Traders', 'qty': 40, 'amount': 2360, 'docs': [{'id': 'c1', 'no': 'GST-1', 'kind': 'challan', 'date': today(), 'qty': 40}]},
              ],
            },
          ],
          if (req.url.queryParameters['year'] != null)
            'months': [for (var i = 1; i <= 12; i++) {'month': '${req.url.queryParameters['year']}-${i.toString().padLeft(2, '0')}', 'label': '', 'bills': i == 12 ? 4 : 0, 'amount': i == 12 ? 9000 : 0}],
        };
      } else if (p.endsWith('/reports/day-book')) {
        data = {'total': 7, 'rows': []};
      } else if (p.endsWith('/reports/dashboard')) {
        data = {
          'receivable': {'gst': 0, 'cash': 0, 'total': 0}, 'payable': {'gst': 0, 'cash': 0, 'total': 0}, 'banks': [],
          'sale': 0, 'saleCount': 0, 'purchase': 0, 'purchaseCount': 0, 'receipts': 0, 'payments': 0, 'cash': 0,
          'gstNet': 0, 'gstOutput': 0, 'gstInput': 0, 'stockValue': 0, 'stockQtyPcs': 0, 'stockQtySqft': 0, 'products': 0,
          'dueDebtors': {'due': {'count': 0, 'amount': 0, 'parties': []}, 'locked': {'count': 0, 'amount': 0, 'parties': []}},
          'counts': {}, 'pendingActions': {},
        };
      }
      return http.Response(jsonEncode({'status': true, 'data': data}), 200, headers: {'content-type': 'application/json'});
    });

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 200));
  }
}

void phoneView(WidgetTester t, {bool phone = true}) {
  debugDefaultTargetPlatformOverride = phone ? TargetPlatform.android : TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  t.view.physicalSize = phone ? const Size(360, 1600) : const Size(1400, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

/// a phone page with a Day Book like tab row, inside the app-wide swipe and a page that scrolls up / down; Android's
/// own start distance (8)
Widget tabsPage(ValueNotifier<String> tab) => MaterialApp(
      theme: buildTheme(),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(gestureSettings: const DeviceGestureSettings(touchSlop: 8)),
        child: SwipeTabs(child: child!),
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: ValueListenableBuilder<String>(
            valueListenable: tab,
            builder: (_, v, _) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const SizedBox(height: 40),
              TabsBar(v: v, c: (x) => tab.value = x, o: _tabs),
              Container(key: const ValueKey('body'), height: 3000, color: const Color(0xFFEEEEEE)),
            ]),
          ),
        ),
      ),
    );

double tabX(WidgetTester t, String label) => t.getTopLeft(find.text(label)).dx;

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    Api.clearCache();
    asked.clear();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.db = {'parties': [], 'challans': [], 'products': [], 'vouchers': [], 'purchases': [], 'settings': [{'id': 'co', 'name': 'Shop'}]};
  });

  testWidgets('phone: a sideways drag on the tab row scrolls it and does not change the tab', (t) async {
    phoneView(t);
    final tab = ValueNotifier('all');
    await t.pumpWidget(tabsPage(tab));
    await t.pumpAndSettle();
    final x0 = tabX(t, 'General Entry (10)');
    expect(x0, greaterThan(360), reason: 'the last tab starts off the screen');
    // a flat drag to the left on the tab row, and one with the finger a little slanted (30 px down on 120 px sideways)
    final y = t.getCenter(find.text('All entries (120)')).dy;
    await t.dragFrom(Offset(200, y), const Offset(-160, 0));
    await t.pumpAndSettle();
    expect(tab.value, 'all', reason: 'the drag scrolled the tabs, it did not switch to the next tab');
    final x1 = tabX(t, 'General Entry (10)');
    expect(x1, lessThan(x0 - 100));
    await t.dragFrom(Offset(250, y), const Offset(-120, 30));
    await t.pumpAndSettle();
    expect(tab.value, 'all');
    expect(tabX(t, 'General Entry (10)'), lessThan(x1 - 40), reason: 'a slightly slanted drag still scrolls the tab row');
    // every tab can be reached and picked
    for (var i = 0; i < 6 && t.getCenter(find.text('General Entry (10)')).dx > 300; i++) {
      await t.dragFrom(Offset(300, y), const Offset(-250, 0));
      await t.pumpAndSettle();
    }
    expect(tab.value, 'all');
    await t.tap(find.text('General Entry (10)'));
    await t.pumpAndSettle();
    expect(tab.value, 'general');
    expect(tabX(t, 'General Entry (10)'), lessThan(360));
    // scroll back to the first tab
    for (var i = 0; i < 4; i++) {
      await t.dragFrom(Offset(60, y), const Offset(280, 0));
      await t.pumpAndSettle();
    }
    expect(tab.value, 'general');
    expect(tabX(t, 'All entries (120)'), greaterThanOrEqualTo(0));
    expect(t.takeException(), isNull);
  });

  testWidgets('phone: a swipe on the page (not on the tab row) still opens the next tab, and the open tab scrolls into view', (t) async {
    phoneView(t);
    final tab = ValueNotifier('all');
    await t.pumpWidget(tabsPage(tab));
    await t.pumpAndSettle();
    for (final want in ['payment', 'receipt', 'sales', 'purchase', 'general']) {
      await t.flingFrom(t.getCenter(find.byKey(const ValueKey('body'))), const Offset(-200, 0), 1200);
      await t.pumpAndSettle();
      expect(tab.value, want);
    }
    final x = tabX(t, 'General Entry (10)');
    expect(x, greaterThanOrEqualTo(0));
    expect(x, lessThan(360), reason: 'the open tab is in view');
    expect(t.takeException(), isNull);
  });

  testWidgets('phone: a pill row (Seg) scrolls sideways too', (t) async {
    phoneView(t);
    var v = 'a';
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      builder: (ctx, child) => MediaQuery(data: MediaQuery.of(ctx).copyWith(gestureSettings: const DeviceGestureSettings(touchSlop: 8)), child: SwipeTabs(child: child!)),
      home: Scaffold(body: SingleChildScrollView(child: Column(children: [
        StatefulBuilder(builder: (_, ss) => Seg(v: v, c: (x) => ss(() => v = x), o: const [['a', 'Negative Stock (95)'], ['b', 'Incomplete Dealers (267)'], ['c', 'Incomplete Products (40)']])),
        const SizedBox(height: 1400),
      ]))),
    ));
    await t.pumpAndSettle();
    final x0 = t.getTopLeft(find.text('Incomplete Products (40)')).dx;
    await t.dragFrom(Offset(250, t.getCenter(find.text('Negative Stock (95)')).dy), const Offset(-150, 8));
    await t.pumpAndSettle();
    expect(t.getTopLeft(find.text('Incomplete Products (40)')).dx, lessThan(x0 - 80));
    expect(v, 'a');
  });

  for (final phone in [true, false]) {
    testWidgets("Dashboard: Today's Sales card right after Day Book (${phone ? 'phone' : 'computer'})", (t) async {
      await http.runWithClient(() async {
        phoneView(t, phone: phone);
        await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: SingleChildScrollView(child: DashboardPage(PageArgs())))));
        await settle(t);
        final card = find.text("Today's Sales");
        expect(card, findsOneWidget);
        expect(find.text('₹7,900.00').evaluate().isNotEmpty || find.textContaining('7,900').evaluate().isNotEmpty, isTrue);
        expect(find.textContaining('Qty 15 pcs · 40 sq.ft'), findsOneWidget);
        expect(find.textContaining('3 products · 3 bills'), findsOneWidget);
        // right after Day Book: on the same row to its right (computer) / the next card (phone, two to a row)
        final db = t.getTopLeft(find.text('Day Book').first), ts = t.getTopLeft(card);
        if (phone) {
          expect(ts.dy >= db.dy - 2, isTrue);
        } else {
          expect((ts.dy - db.dy).abs(), lessThan(4));
          expect(ts.dx, greaterThan(db.dx));
          expect(ts.dx, lessThan(t.getTopLeft(find.text('Stock in godown')).dx));
        }
        expect(asked.any((q) => q['from'] == today() && q['to'] == today()), isTrue);
        expect(t.takeException(), isNull);
        await t.pump(const Duration(seconds: 5));
      }, server);
    });

    testWidgets("Today's Sales page: products, qty, parties, filters (${phone ? 'phone' : 'computer'})", (t) async {
      await http.runWithClient(() async {
        phoneView(t, phone: phone);
        await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: TodaySalesPage(PageArgs(nav: {'date': today()}))))));
        await settle(t);
        expect(asked.last['from'], today());
        expect(asked.last['to'], today());
        expect(find.text('18mm BWP'), findsOneWidget);
        expect(find.text('5 Sheet'), findsOneWidget);
        expect(find.text('Laminate'), findsOneWidget);
        expect(find.text('40 Sq.Ft'), findsWidgets);
        expect(find.text('Amit Traders'), findsNWidgets(2));
        expect(find.text('Bharat Ply'), findsOneWidget);
        expect(find.textContaining('GST-1'), findsWidgets);
        expect(find.text('15 pcs · 40 sq.ft'), findsOneWidget);
        if (!phone) expect(find.text('Sale returns'), findsOneWidget); // the phone's card strip builds it when scrolled to
        // tap a product: its parties fold away
        await t.tap(find.text('Laminate'));
        await t.pump();
        expect(find.text('Amit Traders'), findsOneWidget);
        if (!phone) {
          // Month view: asks for the whole month and the year's month totals
          await t.tap(find.text('Month view'));
          await settle(t);
          final q = asked.last;
          expect(q['year'], today().substring(0, 4));
          expect(q['from'], '${today().substring(0, 8)}01');
          expect(q['to']!.substring(0, 8), today().substring(0, 8));
          expect(find.text('Dec'), findsOneWidget);
          await t.tap(find.text('Date range'));
          await settle(t);
          expect(asked.last['from'], '${today().substring(0, 8)}01');
          expect(asked.last['to'], today());
        }
        expect(t.takeException(), isNull);
        await t.pump(const Duration(seconds: 5));
      }, server);
    });
  }
}
