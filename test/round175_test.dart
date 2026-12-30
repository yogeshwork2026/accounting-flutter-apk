// Round 175: Today's Sales calls the server only when the page opens, the dates / search change, or a SALE changed
// (the server's sales change number, X-Sales-Rev / live nudge). Opening a category or product asks once; folding and
// opening again, other changes in the app (a receipt, the 30-second check…) and redraws ask nothing.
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
String salesRev = 'B.1';

MockClient server() => MockClient((req) async {
      dynamic data = {};
      final p = req.url.path, q = req.url.queryParameters;
      if (p.endsWith('/reports/today-sales')) {
        asked.add(q);
        final totals = {'amount': 7900, 'bills': 3, 'parties': 2, 'products': 3, 'qty': 55, 'qtyPcs': 15, 'qtySqft': 40, 'returns': {'count': 0, 'amount': 0}};
        if (q['level'] == 'totals') {
          data = totals;
        } else if (q['level'] == 'products') {
          data = {'rows': [{'pid': 'p1', 'name': '18mm BWP', 'unit': 'Sheet', 'qty': 5, 'qtyPcs': 5, 'qtySqft': 0, 'amount': 5340, 'bills': 2, 'parties': 2}], 'total': 1, 'page': 1, 'pages': 1, 'pageSize': 10};
        } else if (q['level'] == 'bills') {
          data = {'rows': [{'id': 'c1', 'no': 'GST-1', 'date': today(), 'party': 'a', 'partyName': 'Amit Traders', 'unit': 'Sheet', 'qty': 3, 'amount': 3540}], 'total': 1, 'page': 1, 'pages': 1, 'pageSize': 10};
        } else {
          data = {...totals, 'rows': [{'id': 'k1', 'name': 'Plywood', 'qty': 5, 'qtyPcs': 5, 'qtySqft': 0, 'amount': 5340, 'products': 1, 'bills': 2}], 'total': 1, 'page': 1, 'pages': 1, 'pageSize': 10};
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
      return http.Response(jsonEncode({'status': true, 'data': data}), 200, headers: {'content-type': 'application/json', 'x-sales-rev': salesRev});
    });

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 200));
  }
}

void view(WidgetTester t) {
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  t.view.physicalSize = const Size(360, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

List<Map<String, String>> sales({String? level}) => asked.where((q) => q['level'] == level).toList();

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    Api.clearCache();
    Api.salesRev.value = null;
    asked.clear();
    salesRev = 'B.1';
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.db = {'parties': [], 'challans': [], 'products': [], 'vouchers': [], 'purchases': [], 'settings': [{'id': 'co', 'name': 'Shop'}]};
  });

  testWidgets('page: calls only on open, a date change and a sale change; nothing for other changes or taps', (t) async {
    await http.runWithClient(() async {
      view(t);
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: TodaySalesPage(PageArgs(nav: {'date': today()}))))));
      await settle(t);
      expect(sales().length, 1, reason: 'opening the page: one call');
      expect(Api.salesRev.value, 'B.1');
      // open a category and a product: one call each
      await t.tap(find.text('Plywood'));
      await settle(t);
      await t.tap(find.text('18mm BWP'));
      await settle(t);
      expect(sales(level: 'products').length, 1);
      expect(sales(level: 'bills').length, 1);
      // fold and open again, redraw: nothing new
      await t.tap(find.text('18mm BWP'));
      await t.pump();
      await t.tap(find.text('18mm BWP'));
      await settle(t);
      // other changes in the app (a receipt saved, the 30-second check, the book loading): no call
      for (var i = 0; i < 3; i++) {
        store.emitDataChanged(true);
        await settle(t);
      }
      expect(asked.length, 3, reason: 'no call for changes that are not sales: $asked');
      expect(find.text('Amit Traders'), findsOneWidget, reason: 'what was open stays open');
      // a sale changed (this phone or another): the page and the lists that are open load again, still open
      salesRev = 'B.2';
      Api.noteSalesRev('B.2');
      await settle(t);
      expect(sales().length, 2);
      expect(sales(level: 'products').length, 2);
      expect(sales(level: 'bills').length, 2);
      expect(find.text('Amit Traders'), findsOneWidget);
      // the same sales number again (from those answers): nothing more
      await settle(t);
      expect(asked.length, 6);
      debugDefaultTargetPlatformOverride = null;
      expect(t.takeException(), isNull);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });

  testWidgets('Dashboard card: asked once; again only when a sale changed', (t) async {
    await http.runWithClient(() async {
      view(t);
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: SingleChildScrollView(child: DashboardPage(PageArgs())))));
      await settle(t);
      expect(sales(level: 'totals').length, 1);
      store.emitDataChanged(true);
      await settle(t);
      store.emitDataChanged(true);
      await settle(t);
      expect(sales(level: 'totals').length, 1, reason: 'no call for a change that is not a sale');
      salesRev = 'B.2';
      Api.noteSalesRev('B.2');
      await settle(t);
      expect(sales(level: 'totals').length, 2);
      debugDefaultTargetPlatformOverride = null;
      expect(t.takeException(), isNull);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });
}
