// Round 160: Party Summary (Summary / Sold / Purchased, date range, Party Ledger), and the Party Details challan list
// (From / To on one row, 20 at a time).
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/logic.dart' show stpHidden;
import 'package:plywood_accounts/pages/party_summary.dart' show PartySummary;
import 'package:plywood_accounts/pages/details.dart' show DetailPage;
import 'round156_test.dart' as r156;

http.Response js(Object body, [int code = 200]) => http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json'});

final asked = <Uri>[];
Uri items() => asked.lastWhere((u) => u.path.endsWith('/party-summary/items'));

MockClient server() => MockClient((req) async {
      asked.add(req.url);
      final p = req.url.path, q = req.url.queryParameters;
      if (p.endsWith('/reports/party-summary')) {
        return js({'status': true, 'data': {
          'party': {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer', 'code': 'DEB-001', 'mobile': '9111274464', 'group': 'Bikaner'},
          'overview': {'lastSale': '2026-12-03', 'lastPurchase': '', 'lastReceipt': '2026-11-30', 'lastPayment': '', 'sales': 12, 'salesAmount': 45000, 'returns': 0, 'purchases': 0, 'purchaseAmount': 0, 'received': 3000, 'paid': 0},
          'salesMonths': [
            {'month': '2026-11', 'label': 'Nov 2026', 'count': 5, 'amount': 20000},
            {'month': '2026-12', 'label': 'Dec 2026', 'count': 7, 'amount': 25000},
          ],
          'purchaseMonths': [],
        }});
      }
      if (p.endsWith('/reports/party-summary/items')) {
        final level = q['level'], pg = int.parse(q['page'] ?? '1');
        if (level == 'categories') {
          return js({'status': true, 'data': {'rows': [{'id': 'c2', 'name': 'Laminate', 'qty': 8, 'products': 1, 'unit': 'Pcs', 'date': '2026-12-03'}], 'total': 1, 'page': 1, 'pages': 1, 'pageSize': 20, 'qty': 8, 'amt': 6448}});
        }
        if (level == 'products') {
          return js({'status': true, 'data': {'rows': [{'pid': 'p1', 'name': '7857 SMT', 'unit': 'Pcs', 'qty': 8, 'date': '2026-12-03', 'rate': 806}], 'total': 1, 'page': 1, 'pages': 1, 'pageSize': 20, 'qty': 8}});
        }
        // documents: 25 in all, 20 a page
        final rows = [for (var i = (pg - 1) * 20; i < (pg == 1 ? 20 : 25); i++) {'kind': 'challan', 'id': 'ch$i', 'no': '${5445 - i}', 'date': '2026-11-26', 'qty': 5, 'rate': 876, 'bill': 'CASH'}];
        return js({'status': true, 'data': {'rows': rows, 'total': 25, 'page': pg, 'pages': 2, 'pageSize': 20, 'qty': 125, 'product': {'id': 'p1', 'name': '7857 SMT', 'unit': 'Pcs'}}});
      }
      if (p.endsWith('/challans')) {
        final pg = int.parse(q['page'] ?? '1');
        final rows = [for (var i = (pg - 1) * 20; i < (pg == 1 ? 20 : 30); i++) {'id': 'c$i', 'no': 'CH-$i', 'date': '2026-12-01', 'party': 'a', 'bill': 'CASH', 'status': 'Approved', 'total': 100, 'items': []}];
        return js({'status': true, 'data': {'rows': rows, 'total': 30, 'page': pg, 'pageSize': 20, 'pages': 2}});
      }
      return js({'status': true, 'data': {}});
    });

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'a1'};
    store.db = r156.book();
    store.full = true;
    stpHidden = () => false;
    asked.clear();
  });

  for (final phone in [false, true]) {
    testWidgets('Party Summary: overview, month-wise, Sold drill-down with paging (${phone ? 'phone' : 'desktop'})', (t) async {
      await http.runWithClient(() async {
        await r156.show(t, PartySummary(id: phone ? 'b' : 'a', name: 'Sharma Traders'), phone: phone, h: 2600);
        await r156.settle(t);
        expect(find.text('Sharma Traders'), findsWidgets);
        expect(find.text('Last Sales Date'), findsOneWidget);
        expect(find.text('Last Purchase Date'), findsOneWidget);
        expect(find.text('Last Receipt Date'), findsOneWidget);
        expect(find.text('Number of Sales Invoices'), findsOneWidget);
        expect(find.text('12'), findsWidgets);
        // round 162: Sales / Purchases closed at first, the total on the heading line; tap to open
        expect(find.text('Nov 2026'), findsNothing);
        expect(find.text('Sales'), findsOneWidget);
        expect(find.text('₹45,000.00'), findsWidgets);
        expect(find.textContaining('month-wise'), findsNothing);
        expect(find.textContaining('9111'), findsNothing);
        await t.tap(find.byKey(const ValueKey('ps-sales')));
        await r156.settle(t);
        expect(find.text('Nov 2026'), findsOneWidget);
        expect(find.text('Dec 2026'), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('ps-ov')));
        await r156.settle(t);
        expect(find.text('Last Sales Date'), findsNothing, reason: 'Overview closes too');
        expect(find.textContaining('Party Ledger'), phone ? findsNothing : findsWidgets, reason: 'beside the dates (an icon on a phone)');
        // Sold → category → product → its challans
        await t.tap(find.text('Sold'));
        await r156.settle(t);
        expect(items().queryParameters['level'], 'categories');
        expect(items().queryParameters['side'], 'sold');
        await t.tap(find.text('Laminate'));
        await r156.settle(t);
        expect(items().queryParameters['cat'], 'c2');
        expect(find.textContaining('Rate ₹806'), findsOneWidget);
        await t.tap(find.text('7857 SMT'));
        await r156.settle(t);
        expect(items().queryParameters['pid'], 'p1');
        expect(find.text('5445'), findsOneWidget);
        expect(find.textContaining('Sold: '), findsWidgets);
        expect(asked.where((u) => u.path.endsWith('/items') && u.queryParameters['level'] == 'docs').map((u) => u.queryParameters['page']).toSet().contains('1'), isTrue);
        // scrolled to the end → page 2 comes
        await t.scrollUntilVisible(find.text('${5445 - 24}'), 400, scrollable: find.byType(Scrollable).first, maxScrolls: 40);
        await r156.settle(t);
        expect(asked.any((u) => u.path.endsWith('/items') && u.queryParameters['page'] == '2'), isTrue);
        // the date range filters the lists too
        await t.ensureVisible(find.text('Purchased'));
        await t.pump();
        await t.tap(find.text('Purchased'));
        await r156.settle(t);
        expect(items().queryParameters['side'], 'purchased');
        debugDefaultTargetPlatformOverride = null;
      }, server);
    });
  }

  for (final phone in [false, true]) {
    testWidgets('Party Details: From / To on one row, challans 20 at a time (${phone ? 'phone' : 'desktop'})', (t) async {
      await http.runWithClient(() async {
        await r156.show(t, DetailPage(kind: 'debtor', row: {'id': phone ? 'b' : 'a', 'name': 'Sharma Traders', 'type': 'Customer'}), phone: phone, h: 2400);
        await r156.settle(t);
        final ch = asked.where((u) => u.path.endsWith('/challans')).toList();
        expect(ch, isNotEmpty);
        expect(ch.first.queryParameters['pageSize'], '20');
        expect(find.text('From'), findsOneWidget);
        expect(find.text('To'), findsOneWidget);
        final a = t.getTopLeft(find.text('From')), b = t.getTopLeft(find.text('To'));
        expect((a.dy - b.dy).abs() < 2, isTrue, reason: 'From and To on one row');
        expect(find.text('Party Summary'), findsWidgets);
        expect(find.text('CH-0'), findsOneWidget);
        await t.scrollUntilVisible(find.text('CH-25'), 400, scrollable: find.byType(Scrollable).first, maxScrolls: 60);
        await r156.settle(t);
        expect(asked.any((u) => u.path.endsWith('/challans') && u.queryParameters['page'] == '2'), isTrue);
        debugDefaultTargetPlatformOverride = null;
      }, server);
    });
  }
}
