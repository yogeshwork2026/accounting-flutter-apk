// Round 165: Product Ledger (fixed Opening / Closing, All Time / Custom, paged list), Product Summary SP incl. / excl.
// GST and its Ledger button, Price gone from the ⋮ menu; party URP checkbox.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/logic.dart' show stpHidden;
import 'package:plywood_accounts/pages/product_ledger.dart' show ProductLedger, ProductLedgerState;
import 'package:plywood_accounts/pages/product_summary.dart' show ProductSummary;
import 'round156_test.dart' as r156;

http.Response js(Object body, [int code = 200]) => http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json'});

final asked = <Uri>[];

MockClient server() => MockClient((req) async {
      asked.add(req.url);
      final p = req.url.path, q = req.url.queryParameters;
      if (p.endsWith('/reports/product-ledger')) {
        final pg = int.parse(q['page'] ?? '1');
        final custom = q['from'] != null;
        final rows = [
          for (var i = (pg - 1) * 20; i < (pg == 1 ? 20 : 30); i++)
            {'date': '2026-12-${(28 - i % 27).toString().padLeft(2, '0')}', 'type': i.isEven ? 'Challan' : 'Purchase', 'no': 'N$i', 'party': i.isEven ? 'Sharma Traders' : 'Abco Depot', 'in': i.isEven ? 0 : 5, 'out': i.isEven ? 2 : 0, 'balance': 100 - i},
        ];
        return js({'status': true, 'data': {
          'product': {'id': 'x1', 'name': 'Gurjan Ply 18mm', 'unit': 'Pcs'},
          'opening': custom ? 40 : 0, 'closing': 75, 'received': 50, 'issued': 20,
          'rows': rows, 'total': 30, 'page': pg, 'pages': 2,
        }});
      }
      if (p.endsWith('/reports/product-summary')) {
        return js({'status': true, 'data': {
          'product': {'id': 'x1', 'name': 'Gurjan Ply 18mm', 'unit': 'Pcs', 'gst': 18, 'sell': 118},
          'overview': {'stock': 10}, 'salesMonths': [], 'purchaseMonths': [],
        }});
      }
      return js({'status': true, 'data': {'rows': [], 'total': 0, 'page': 1, 'pages': 1}});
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
    testWidgets('Product Ledger: name, fixed Opening / Closing, All Time → Custom, parties, more on scroll (${phone ? 'phone' : 'desktop'})', (t) async {
      await http.runWithClient(() async {
        t.view.physicalSize = phone ? const Size(360, 760) : const Size(1300, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(height: phone ? 700 : 850, child: const ProductLedger(id: 'x1', name: 'Gurjan Ply 18mm')))));
        await r156.settle(t);
        expect(find.text('Gurjan Ply 18mm'), findsOneWidget);
        expect(find.byKey(const ValueKey('plb-open')), findsOneWidget);
        expect(find.byKey(const ValueKey('plb-close')), findsOneWidget);
        expect(find.textContaining('75'), findsWidgets);
        expect(find.textContaining('Sharma Traders'), findsWidgets);
        expect(find.textContaining('Abco Depot'), findsWidgets);
        expect(asked.where((u) => u.queryParameters['from'] != null), isEmpty, reason: 'All Time by default');
        expect(t.state<ProductLedgerState>(find.byType(ProductLedger)).per, 'all');
        // scrolling the list: the Opening / Closing stay where they are, the next page comes
        final top = t.getTopLeft(find.byKey(const ValueKey('plb-open')));
        await t.drag(find.byKey(const ValueKey('plgList')), const Offset(0, -3000));
        await r156.settle(t);
        expect(t.getTopLeft(find.byKey(const ValueKey('plb-open'))), top);
        // round 167: Opening the first row (above the list), Closing the last row (below the list)
        expect(t.getTopLeft(find.byKey(const ValueKey('plb-close'))).dy, greaterThan(t.getBottomLeft(find.byKey(const ValueKey('plgList'))).dy - 1));
        expect(t.getBottomLeft(find.byKey(const ValueKey('plb-open'))).dy, lessThan(t.getTopLeft(find.byKey(const ValueKey('plgList'))).dy + 1));
        expect(t.state<ProductLedgerState>(find.byType(ProductLedger)).rows.length, 30, reason: 'the second page came on scroll');
        // Custom dates
        final st = t.state<ProductLedgerState>(find.byType(ProductLedger));
        st.setState(() {
          st.per = 'custom';
          st.from = '2026-12-01';
          st.to = '2026-12-20';
        });
        await t.pump();
        // ignore: invalid_use_of_protected_member
        st.didUpdateWidget(st.widget);
        expect(t.takeException(), isNull);
        await t.pump(const Duration(seconds: 5));
      }, server);
    });
  }

  testWidgets('Product Summary: SP incl. / excl. GST, Ledger button, no Price in ⋮', (t) async {
    await http.runWithClient(() async {
      await r156.show(t, const ProductSummary(id: 'x1', name: 'Gurjan Ply 18mm'), h: 2400);
      await r156.settle(t);
      expect(find.textContaining('incl. GST'), findsWidgets);
      expect(find.textContaining('excl. GST'), findsWidgets);
      expect(find.textContaining('100'), findsWidgets, reason: '118 incl. 18% GST = 100 excl.');
      expect(find.byKey(const ValueKey('psLedger')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('psMore')));
      await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 3));
      expect(find.text('Product Ledger'), findsWidgets);
      expect(find.text('Adjust Stock'), findsOneWidget);
      expect(find.text('Price'), findsNothing);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });
}
