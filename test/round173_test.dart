// Round 173: Today's Sales redesign.
// (1) Dashboard card: Qty large, then Products, Amount, Bills; asks the server for the figures only.
// (2) Page: the date once with Qty on its right; Products before Parties; Category → Products → Bills, collapsed at
//     first; every list 10 at a time, the next 10 when scrolled down; the figures of the whole period.
import 'dart:convert';

import 'package:flutter/foundation.dart';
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

final asked = <Map<String, String>>[];
int nCats = 2;
int delayMs = 0; // round 174: a slow server (the answer comes while the page is still being scrolled)

M0 pageOf(List<M0> rows, Map<String, String> q) {
  final ps = int.parse(q['pageSize'] ?? '10'), p = int.parse(q['page'] ?? '1');
  final pages = (rows.length / ps).ceil().clamp(1, 1 << 30);
  return {'rows': rows.skip((p - 1) * ps).take(ps).toList(), 'total': rows.length, 'page': p, 'pages': pages, 'pageSize': ps};
}

typedef M0 = Map<String, dynamic>;

MockClient server() => MockClient((req) async {
      dynamic data = {};
      final p = req.url.path, q = req.url.queryParameters;
      if (delayMs > 0) await Future.delayed(Duration(milliseconds: delayMs));
      if (p.endsWith('/reports/today-sales')) {
        asked.add(q);
        final totals = {
          'amount': 7900, 'bills': 3, 'parties': 2, 'products': 3, 'qty': 55, 'qtyPcs': 15, 'qtySqft': 40,
          'returns': {'count': 0, 'amount': 0},
          if (q['year'] != null) 'months': [for (var i = 1; i <= 12; i++) {'month': '${q['year']}-${i.toString().padLeft(2, '0')}', 'label': '', 'bills': i == 12 ? 4 : 0, 'amount': i == 12 ? 9000 : 0}],
        };
        if (q['level'] == 'totals') {
          data = totals;
        } else if (q['level'] == 'products') {
          data = pageOf([
            {'pid': 'p1', 'name': '18mm BWP', 'unit': 'Sheet', 'qty': 5, 'qtyPcs': 5, 'qtySqft': 0, 'amount': 5340, 'bills': 2, 'parties': 2},
          ], q);
        } else if (q['level'] == 'bills') {
          data = pageOf([
            {'id': 'c1', 'no': 'GST-2026-27-0001', 'kind': 'challan', 'bill': 'GST', 'date': today(), 'party': 'a', 'partyName': 'Amit Traders', 'unit': 'Sheet', 'qty': 3, 'amount': 3540},
            {'id': 'c2', 'no': 'CASH-2026-27-0002', 'kind': 'challan', 'bill': 'CASH', 'date': today(), 'party': 'b', 'partyName': 'Bharat Ply', 'unit': 'Sheet', 'qty': 2, 'amount': 1800},
          ], q);
        } else {
          final cats = [
            if (nCats == 2) ...[
              {'id': 'k2', 'name': 'Laminates', 'qty': 40, 'qtyPcs': 0, 'qtySqft': 40, 'amount': 2360, 'products': 1, 'bills': 1},
              {'id': 'k1', 'name': 'Plywood', 'qty': 5, 'qtyPcs': 5, 'qtySqft': 0, 'amount': 5340, 'products': 1, 'bills': 2},
            ] else
              for (var i = 0; i < nCats; i++) {'id': 'K$i', 'name': 'Category ${i.toString().padLeft(2, '0')}', 'qty': i + 1, 'qtyPcs': i + 1, 'qtySqft': 0, 'amount': 100, 'products': 1, 'bills': 1},
          ];
          data = {...totals, ...pageOf(cats, q)};
        }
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

void view(WidgetTester t, {bool phone = true, double h = 1600}) {
  debugDefaultTargetPlatformOverride = phone ? TargetPlatform.android : TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  t.view.physicalSize = phone ? Size(360, h) : Size(1400, h + 200);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Future<void> openPage(WidgetTester t) async {
  await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: TodaySalesPage(PageArgs(nav: {'date': today()}))))));
  await settle(t);
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    Api.clearCache();
    asked.clear();
    nCats = 2;
    delayMs = 0;
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.db = {'parties': [], 'challans': [], 'products': [], 'vouchers': [], 'purchases': [], 'settings': [{'id': 'co', 'name': 'Shop'}]};
  });

  for (final phone in [true, false]) {
    final dev = phone ? 'phone' : 'computer';
    testWidgets("Dashboard card: Qty large, then Products, Amount, Bills ($dev)", (t) async {
      await http.runWithClient(() async {
        view(t, phone: phone);
        await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: SingleChildScrollView(child: DashboardPage(PageArgs())))));
        await settle(t);
        expect(find.text("Today's Sales"), findsOneWidget);
        final qty = find.text('Qty 15 pcs · 40 sq.ft');
        expect(qty, findsOneWidget, reason: 'the qty is the big value of the card');
        final sub = find.textContaining('3 products');
        expect(sub, findsOneWidget);
        final s = (sub.evaluate().first.widget as Text).data!;
        expect(s, '3 products\nAmount ₹7,900.00 · 3 bills');
        expect(t.getTopLeft(qty).dy, lessThan(t.getTopLeft(sub).dy));
        expect(asked.where((q) => q['level'] == 'totals' && q['from'] == today()).isNotEmpty, isTrue, reason: 'the card asks for the figures only');
        debugDefaultTargetPlatformOverride = null; // Flutter 3.47 checks it before the tear-downs
        expect(t.takeException(), isNull);
        await t.pump(const Duration(seconds: 5));
      }, server);
    });

    testWidgets("Page: date once with Qty on its right, Products before Parties, Category → Products → Bills ($dev)", (t) async {
      await http.runWithClient(() async {
        view(t, phone: phone);
        await openPage(t);
        // the date once, the qty on the same line to its right
        final date = find.textContaining('Today · ');
        expect(date, findsOneWidget);
        final qty = find.byKey(const ValueKey('tsQty'));
        expect((qty.evaluate().first.widget as Text).data, 'Qty 15 pcs · 40 sq.ft');
        expect((t.getCenter(qty).dy - t.getCenter(date).dy).abs(), lessThan(6));
        expect(t.getCenter(qty).dx, greaterThan(t.getCenter(date).dx));
        // Products card before Parties
        final pr = find.text('Products'), pa = find.text('Parties');
        expect(pr, findsOneWidget);
        expect(pa, findsOneWidget);
        expect(t.getTopLeft(pr).dx, lessThan(t.getTopLeft(pa).dx));
        // categories with their qty, collapsed
        expect(find.text('Laminates'), findsOneWidget);
        expect(find.text('Plywood'), findsOneWidget);
        expect(find.text('5 pcs'), findsOneWidget);
        expect(find.text('40 sq.ft'), findsOneWidget);
        expect(find.text('18mm BWP'), findsNothing, reason: 'collapsed at first');
        expect(asked.first['pageSize'], '10');
        // a category → its products with the qty
        await t.tap(find.text('Plywood'));
        await settle(t);
        expect(asked.last['level'], 'products');
        expect(asked.last['cat'], 'k1');
        expect(find.text('18mm BWP'), findsOneWidget);
        expect(find.text('5 Sheet'), findsOneWidget);
        // a product → the bills it was sold in
        await t.tap(find.text('18mm BWP'));
        await settle(t);
        expect(asked.last['level'], 'bills');
        expect(asked.last['pid'], 'p1');
        // round 174: each challan shows its party, its date and the qty of this product
        expect(find.text('Amit Traders'), findsOneWidget);
        expect(find.textContaining('GST-2026-27-0001'), findsOneWidget);
        expect(find.text('3 Sheet'), findsOneWidget);
        expect(find.byKey(const ValueKey('tsBill-c2')), findsOneWidget);
        // fold the category again
        await t.tap(find.text('Plywood'));
        await t.pump();
        expect(find.text('18mm BWP'), findsNothing);
        debugDefaultTargetPlatformOverride = null; // Flutter 3.47 checks it before the tear-downs
        expect(t.takeException(), isNull);
        await t.pump(const Duration(seconds: 5));
      }, server);
    });

    testWidgets("Page: 10 categories at a time, the next 10 when scrolled down; the figures stay those of the whole period ($dev)", (t) async {
      nCats = 25;
      await http.runWithClient(() async {
        view(t, phone: phone, h: 700);
        await openPage(t);
        final first = asked.where((q) => q['level'] == null).toList();
        expect(first.first['page'], '1');
        expect(find.byKey(const ValueKey('tsCat-K0')), findsOneWidget);
        expect(find.byKey(const ValueKey('tsCat-K24')), findsNothing, reason: 'not all at once');
        for (var i = 0; i < 12 && find.byKey(const ValueKey('tsCat-K24')).evaluate().isEmpty; i++) {
          await t.drag(find.byType(SingleChildScrollView).first, const Offset(0, -900));
          await settle(t);
        }
        expect(find.byKey(const ValueKey('tsCat-K24')), findsOneWidget);
        final pages = asked.where((q) => q['level'] == null).map((q) => q['page']).toList();
        expect(pages, containsAllInOrder(['1', '2', '3']));
        expect(pages.where((p) => p == '1').length, 1, reason: 'page 1 is not asked again while scrolling');
        expect(find.textContaining('All 25 records shown'), findsOneWidget);
        expect((find.byKey(const ValueKey('tsQty')).evaluate().first.widget as Text).data, 'Qty 15 pcs · 40 sq.ft');
        debugDefaultTargetPlatformOverride = null; // Flutter 3.47 checks it before the tear-downs
        expect(t.takeException(), isNull);
        await t.pump(const Duration(seconds: 5));
      }, server);
    });
  }

  for (final phone in [true, false]) {
    testWidgets("round 174: a slow server and a lot of scrolling never show a category twice (${phone ? 'phone' : 'computer'})", (t) async {
      nCats = 25;
      delayMs = 400;
      await http.runWithClient(() async {
        view(t, phone: phone, h: 700);
        await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: TodaySalesPage(PageArgs(nav: {'date': today()}))))));
        for (var i = 0; i < 40; i++) {
          await t.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
          await t.pump(const Duration(milliseconds: 60));
          // keep scrolling down (and a little up) while pages are on their way
          if (find.byType(SingleChildScrollView).evaluate().isNotEmpty) await t.drag(find.byType(SingleChildScrollView).first, Offset(0, i.isEven ? -500 : 60));
        }
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 900)));
        await t.pump(const Duration(milliseconds: 300));
        final ex = t.takeException();
        expect(ex, isNull, reason: 'a category shown twice has the same key twice');
        final names = find.textContaining('Category ').evaluate().map((e) => (e.widget as Text).data).toList();
        expect(names.toSet().length, names.length, reason: 'each category once: $names');
        final pages = asked.where((q) => q['level'] == null).map((q) => q['page']).toList();
        expect(pages.toSet().length, pages.length, reason: 'no page asked twice: $pages');
        debugDefaultTargetPlatformOverride = null;
        await t.pump(const Duration(seconds: 5));
      }, server);
    });
  }

  testWidgets('Page (computer): Month view asks for the whole month and the year', (t) async {
    await http.runWithClient(() async {
      view(t, phone: false);
      await openPage(t);
      await t.tap(find.text('Month view'));
      await settle(t);
      final q = asked.last;
      expect(q['year'], today().substring(0, 4));
      expect(q['from'], '${today().substring(0, 8)}01');
      expect(q['page'], '1');
      expect(find.text('Dec'), findsOneWidget);
      await t.tap(find.text('Date range'));
      await settle(t);
      expect(asked.last['from'], '${today().substring(0, 8)}01');
      expect(asked.last['to'], today());
      debugDefaultTargetPlatformOverride = null; // Flutter 3.47 checks it before the tear-downs
      expect(t.takeException(), isNull);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });
}
