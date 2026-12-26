// Round 163: Product Summary (Summary with Overview / Sales / Purchase, Customers and Suppliers → documents, paged)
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
import 'package:plywood_accounts/ui/widgets.dart' show ModalPage, navKey;
import 'package:plywood_accounts/ui/theme.dart' show buildTheme;
import 'package:plywood_accounts/pages/product_summary.dart' show ProductSummary, ProductSummaryState;
import 'round156_test.dart' as r156;

http.Response js(Object body, [int code = 200]) => http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json'});

final asked = <Uri>[];

MockClient server() => MockClient((req) async {
      asked.add(req.url);
      final p = req.url.path, q = req.url.queryParameters;
      if (p.endsWith('/reports/product-summary')) {
        return js({'status': true, 'data': {
          'product': {'id': 'x1', 'name': '1025 Sf', 'code': 'PROD-003', 'cat': 'Pvc Moulding', 'unit': 'Pcs', 'hsn': '3916', 'gst': 18, 'sell': 33},
          'overview': {'stock': -22, 'avgCost': 0.38, 'netSales': 29997, 'salesQty': 44, 'lastSale': '2026-08-13', 'lastRate': 701, 'minRate': 651, 'maxRate': 701, 'invoices': 13, 'purchaseAmt': 500, 'purchaseQty': 10, 'lastPurchase': '2026-07-01', 'lastPurchaseRate': 50},
          'salesMonths': [{'month': '2026-08', 'label': 'Aug 2026', 'qty': 37, 'amount': 25937, 'rate': 701, 'count': 9}],
          'purchaseMonths': [{'month': '2026-07', 'label': 'Jul 2026', 'qty': 10, 'amount': 500, 'rate': 50, 'count': 1}],
        }});
      }
      if (p.endsWith('/reports/product-summary/items')) {
        final pg = int.parse(q['page'] ?? '1');
        if (q['level'] == 'docs') {
          return js({'status': true, 'data': {'rows': [{'kind': 'challan', 'id': 'c1', 'no': '5445', 'date': '2026-08-13', 'qty': 29, 'rate': 701, 'bill': 'CASH'}], 'total': 1, 'page': 1, 'pages': 1, 'qty': 29}});
        }
        final rows = [for (var i = (pg - 1) * 20; i < (pg == 1 ? 20 : 25); i++) {'id': 'p$i', 'name': i == 0 ? 'Shree Ram Treding Company' : 'Customer $i', 'qty': 29 - i, 'date': '2026-08-13', 'rate': 701}];
        return js({'status': true, 'data': {'rows': rows, 'total': 25, 'page': pg, 'pages': 2, 'qty': 400}});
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
    testWidgets('Product Summary: overview, month-wise rates, customers → challans (${phone ? 'phone' : 'desktop'})', (t) async {
      await http.runWithClient(() async {
        await r156.show(t, ProductSummary(id: phone ? 'x2' : 'x1', name: '1025 Sf'), phone: phone, h: 3000);
        await r156.settle(t);
        expect(find.text('1025 Sf'), findsWidgets);
        // round 164: one line-by-line list, each detail once
        for (final k in ['In Stock', 'Selling Price (SP) incl. GST', 'Selling Price (SP) excl. GST', 'Cost Price (CP)', 'Stock Value', 'Product Code', 'Category', 'Unit', 'HSN', 'GST', 'Total Net Sales', 'Min Rate', 'Max Rate', 'No of Invoices']) {
          expect(find.text(k), findsOneWidget, reason: k);
        }
        expect(find.text('PROD-003'), findsOneWidget);
        expect(find.text('Pvc Moulding'), findsOneWidget);
        // ⋮ beside the dates: Edit, Adjust Stock, Price, Share Stock, Delete
        await t.tap(find.byKey(const ValueKey('psMore')));
        await r156.settle(t);
        for (final k in ['Edit', 'Product Ledger', 'Adjust Stock', 'Share Stock', 'Delete']) {
          expect(find.text(k), findsOneWidget, reason: k);
        }
        await t.tapAt(const Offset(5, 5));
        await r156.settle(t);
        expect(find.text('Aug 2026'), findsNothing); // Sales closed at first
        await t.tap(find.byKey(const ValueKey('prs-sales')));
        await r156.settle(t);
        expect(find.text('Aug 2026'), findsOneWidget);
        expect(find.textContaining('Rate ₹701'), findsWidgets);
        await t.tap(find.text('Customers'));
        await r156.settle(t);
        expect(find.text('Shree Ram Treding Company'), findsOneWidget);
        expect(find.text('29 pcs'), findsOneWidget);
        final u = asked.lastWhere((u) => u.path.endsWith('/product-summary/items'));
        expect(u.queryParameters['side'], 'customers');
        expect(u.queryParameters['pageSize'], '20');
        await t.tap(find.text('Shree Ram Treding Company'));
        await r156.settle(t);
        final d = asked.lastWhere((u) => u.path.endsWith('/product-summary/items'));
        expect(d.queryParameters['level'], 'docs');
        expect(d.queryParameters['party'], 'p0');
        expect(find.text('5445'), findsOneWidget);
        // round 164: Back steps: the customer → the Customers list → the Summary tab → leaves
        final st = t.state<ProductSummaryState>(find.byType(ProductSummary));
        expect(st.stepBack(), isTrue);
        await r156.settle(t);
        expect(find.text('Shree Ram Treding Company'), findsOneWidget);
        expect(find.text('5445'), findsNothing);
        expect(st.stepBack(), isTrue);
        await r156.settle(t);
        expect(find.text('Total Net Sales'), findsOneWidget);
        expect(st.stepBack(), isFalse);
      }, server);
    });
  }

  testWidgets('round 164: phone Back steps inside the page, the header Back leaves at once', (t) async {
    await http.runWithClient(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      t.view.physicalSize = const Size(400, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: const Scaffold(body: Text('HOME'))));
      Future<void> open() async {
        navKey.currentState!.push(MaterialPageRoute(builder: (_) => const ModalPage(title: 'PS', child: ProductSummary(id: 'x3', name: '1025 Sf'))));
        await r156.settle(t);
        await t.tap(find.text('Customers'));
        await r156.settle(t);
        expect(find.text('Shree Ram Treding Company'), findsOneWidget);
      }

      await open();
      // the phone's Back (the route's maybePop): back to the Summary tab, the page stays
      await navKey.currentState!.maybePop();
      await r156.settle(t);
      expect(find.text('Total Net Sales'), findsOneWidget);
      await navKey.currentState!.maybePop();
      await r156.settle(t);
      expect(find.text('HOME'), findsOneWidget);
      // the header's Back: leaves at once, whatever was opened inside
      await open();
      await t.tap(find.byTooltip('Back'));
      await r156.settle(t);
      expect(find.byType(ProductSummary), findsNothing);
      expect(find.text('HOME'), findsOneWidget);
    }, server);
  });
}
