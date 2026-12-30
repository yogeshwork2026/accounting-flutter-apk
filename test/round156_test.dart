// Round 156: Party-Wise Product Rates (Product Inventory page, challan form fills the party's rate) and, on the computer,
// the GST Party / STP Party / Both Party tabs of Debtors & Creditors in the Search row.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl, GROUPS;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart' show stpHidden, pagesOf;
import 'package:plywood_accounts/core/party_rates.dart';
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/doc.dart' show DocForm, devPartyPick, devTypeRate;
import 'package:plywood_accounts/pages/party_rates.dart';
import 'package:plywood_accounts/pages/parties.dart' show PartyLedger;
import 'package:plywood_accounts/pages/reports_more.dart' show DebtorsCreditorsPage;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

http.Response js(Object body, [int code = 200]) => http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json'});

final rateRows = <M>[
  {'id': 'r1', 'party': 'a', 'pid': 'x1', 'rate': 92, 'by': 'Admin', 'partyName': 'Sharma Traders', 'productName': 'Gurjan Ply 18mm'},
];
final sent = <String>[];

MockClient server() => MockClient((req) async {
      final p = req.url.path;
      if (p.endsWith('/party-rates') && req.method == 'GET') return js({'status': true, 'data': {'rows': rateRows}});
      if (p.contains('/party-rates')) {
        sent.add('${req.method} ${req.body}');
        return js({'status': true, 'data': {}});
      }
      if (p.endsWith('/reports/ledger')) {
        final q = req.url.queryParameters, to = q['to'] ?? '';
        return js({
          'status': true,
          'data': {
            'rows': [
              {'id': 'v1', 'date': '2026-12-01', 'type': 'Sale', 'bill': 'GST', 'details': 'Entry 1', 'debit': 1000, 'credit': 0, 'balance': 1000},
            ],
            'opening': 0, 'closing': 1000, 'debit': 1000, 'credit': 0, 'total': 1, 'page': 1, 'pages': 1, 'hasMore': false,
            'partyBalances': {'gst': 1000, 'cash': 500, 'total': 1500},
            if (to.isNotEmpty) 'rangeBalances': {'gst': 700, 'cash': 200, 'total': 900, 'to': to},
          },
        });
      }
      if (p.endsWith('/reports/debtors-creditors')) {
        return js({
          'status': true,
          'data': {
            'rows': [], 'total': 0, 'page': 1, 'pages': 1, 'pageSize': 30,
            'summary': {'recvTotal': 0, 'payTotal': 0, 'recvCount': 0, 'payCount': 0, 'groups': [], 'sides': {'recv': 0, 'pay': 0, 'all': 0}, 'sidesAll': {'parties': 0}, 'shown': {'recv': 0, 'pay': 0, 't': 0}},
          },
        });
      }
      return js({'status': true, 'data': {}});
    });

M book() => {
      'parties': [
        {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer'},
        {'id': 'b', 'name': 'Shah Plywood', 'type': 'Customer'},
      ],
      'settings': [
        {'id': 'co', 'name': 'Shop', 'godowns': [{'id': 'G1', 'name': 'Main'}], 'gst': '08ABCDE1234F1Z5'},
      ],
      'vouchers': [],
      'challans': [],
      'quotes': [],
      'purchases': [],
      'cats': [
        {'id': 'c1', 'name': 'Plywood'},
        {'id': 'c2', 'name': 'Hardware'},
      ],
      'products': [
        {'id': 'x1', 'cid': 'c1', 'name': 'Gurjan Ply 18mm', 'unit': 'Pcs', 'gst': 18, 'sell': 100, 'hsn': '4412', 'sqft': ''},
        {'id': 'x2', 'cid': 'c2', 'name': 'Hinges SS', 'unit': 'Pcs', 'gst': 18, 'sell': 40, 'hsn': '8302', 'sqft': ''},
      ],
    };

Future<void> settle(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> show(WidgetTester t, Widget w, {bool phone = false, double h = 1400}) async {
  debugDefaultTargetPlatformOverride = phone ? TargetPlatform.android : TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  t.view.physicalSize = phone ? Size(360, h) : Size(1300, h);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: w))));
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.db = book();
    store.full = true;
    stpHidden = () => false;
    PartyRates.setForTest(rateRows);
    sent.clear();
  });

  test('menu: Product Inventory › Party-Wise Product Rates, the Admin only', () {
    final g = GROUPS.firstWhere((x) => x[0] == 'Product Inventory');
    expect((g[1] as List).contains('Party-Wise Product Rates'), isTrue);
    expect(pagesOf({'role': 'admin'}).contains('Party-Wise Product Rates'), isTrue);
    expect(pagesOf({'role': 'manager', 'perms': ['r45', 'v.product', 'v.challan', 'a.challan']}).contains('Party-Wise Product Rates'), isFalse);
  });

  test('the party rate is found by party + product only', () {
    expect(PartyRates.rateOf('a', 'x1'), 92);
    expect(PartyRates.rateOf('A', 'X1'), 92, reason: 'ids without case');
    expect(PartyRates.rateOf('b', 'x1'), isNull, reason: 'another party: none');
    expect(PartyRates.rateOf('a', 'x2'), isNull, reason: 'another product: none');
    expect(PartyRates.rateOfNamed(maps(store.db!['parties']), 'Sharma Traders', 'x1'), 92, reason: 'the AI forms name the party');
    expect(PartyRates.rateOfNamed(maps(store.db!['parties']), 'Shah Plywood', 'x1'), isNull);
  });

  for (final phone in [false, true]) {
    testWidgets('Party-Wise Product Rates (round 167): party → its own page (category, All products, ticked rows, Back / Save at the bottom); saved list → party page with ⋮ (${phone ? 'phone' : 'computer'})', (t) async {
      await http.runWithClient(() async {
        await show(t, const PartyRatesPage(PageArgs()), phone: phone, h: 1400);
        await settle(t);
        expect(find.textContaining('Select Party', findRichText: true), findsWidgets);
        expect(find.textContaining('Saved party rates · 1'), findsOneWidget);
        // picking a party opens its own page
        t.state<PartyRatesPageState>(find.byType(PartyRatesPage)).pickParty('a');
        await settle(t);
        expect(find.byType(PartyRateEditor), findsOneWidget);
        expect(find.byKey(const ValueKey('preParty')), findsOneWidget);
        expect(find.text('Sharma Traders'), findsWidgets);
        expect(find.byKey(const ValueKey('preSave')), findsOneWidget);
        expect(find.byKey(const ValueKey('preBack')), findsOneWidget);
        expect(find.text('Rate set'), findsOneWidget, reason: 'Gurjan Ply already has a rate for Sharma Traders');
        expect(find.textContaining('PROD'), findsNothing, reason: 'no product code under the name');
        final st = t.state<PartyRateEditorState>(find.byType(PartyRateEditor));
        // Back / Save stay at the bottom of the screen
        final h = t.view.physicalSize.height;
        expect(t.getBottomLeft(find.byKey(const ValueKey('preSave'))).dy, greaterThan(h - 120));
        // category + "All products of this category"
        st.setCat('c2');
        await t.pump();
        expect(st.productList.map((p) => p['id']).toList(), ['x2']);
        expect(find.byKey(const ValueKey('preAll')), findsOneWidget);
        await t.tap(find.textContaining('All products of'));
        await t.pump();
        st.setState(() => st.allExc = '35');
        expect(st.changedRows.map((r) => '${r['product']}::${r['rateExc']}').toList(), ['x2::35']);
        st.setState(() => st.allCat = false);
        st.setCat('');
        await t.pump();
        // a configured product is prefilled; left as it is, it is not sent again
        st.tick('x1', true);
        expect(st.sel['x1'], {'inc': '92', 'exc': ''});
        expect(st.changedRows, isEmpty);
        st.tick('x2', true);
        st.setRate('x2', 'exc', '35');
        st.setRate('x1', 'exc', '80');
        await t.pump();
        expect(find.byKey(const ValueKey('preInc-x2')), findsOneWidget);
        expect(find.byKey(const ValueKey('preExc-x2')), findsOneWidget);
        expect(t.takeException(), isNull, reason: 'ticked');
        await st.saveAll();
        await settle(t);
        expect(sent.single, startsWith('POST '));
        final body = jsonDecode(sent.single.substring(5)) as Map;
        expect(body['party'], 'a');
        expect((body['rows'] as List).map((r) => '${r['product']}:${r['rateInc']}:${r['rateExc']}').toSet(), {'x1:92:80', 'x2::35'});
        expect(st.sel, isEmpty);
        // round 168: a successful save goes to the party's saved list; Back from there → the first page
        expect(find.byType(PartyRateEditor), findsNothing);
        expect(find.byType(PartyRatesOfParty), findsOneWidget);
        await t.binding.handlePopRoute();
        await settle(t);
        expect(find.byType(PartyRatesOfParty), findsNothing);
        expect(find.byType(PartyRatesPage), findsOneWidget);
        // round 178: the saved list: a party opens its categories (changed rates only), a category its products,
        // each with Share / Edit / Delete
        sent.clear();
        await t.tap(find.byKey(const ValueKey('prParty-a')));
        await settle(t);
        expect(find.byType(PartyRatesOfParty), findsOneWidget);
        expect(find.byKey(const ValueKey('prCat-c1')), findsOneWidget);
        expect(find.byKey(const ValueKey('prCat-c2')), findsNothing, reason: 'no changed rate in Hardware');
        await t.tap(find.byKey(const ValueKey('prCat-c1')));
        await settle(t);
        expect(find.byKey(const ValueKey('prRate-r1-Edit')), findsOneWidget);
        expect(find.textContaining('Incl. GST'), findsWidgets);
        final ps = t.state<PartyRatesOfPartyState>(find.byType(PartyRatesOfParty).last);
        await ps.saveEdit(ps.rowsOf('c1').single, '95', '81');
        await settle(t);
        expect(sent.single, startsWith('PUT '));
        expect(sent.single, contains('"rateInc":"95"'));
        expect(sent.single, contains('"rateExc":"81"'));
        expect(ps.rowsOf('c2'), isEmpty, reason: 'only its own category');
        // Back goes one page back each time: products → categories → the first page
        await t.binding.handlePopRoute();
        await settle(t);
        expect(find.byType(PartyRatesOfParty), findsOneWidget);
        expect(find.byKey(const ValueKey('prCat-c1')), findsOneWidget);
        await t.binding.handlePopRoute();
        await settle(t);
        expect(find.byType(PartyRatesOfParty), findsNothing);
        expect(find.byType(PartyRatesPage), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pump(const Duration(seconds: 5));
      }, server);
    });
  }

  testWidgets('New Challan: the party\'s own rate is filled; another party gets the default rate; a typed rate stays', (t) async {
    await http.runWithClient(() async {
      await show(t, const DocForm(kind: 'challan'), h: 3200);
      await settle(t);
      expect(devPartyPick(party: 'a', pid: 'x1'), '92', reason: 'Sharma Traders × Gurjan Ply → ₹92');
      await t.pump();
      // the party changes after the product: the filled rate follows the party
      devPartyPick(party: 'b');
      await t.pump();
      expect(devPartyPick(), '100', reason: 'Shah Plywood → the default rate ₹100');
      devPartyPick(party: 'a');
      await t.pump();
      expect(devPartyPick(), '92', reason: 'back to Sharma Traders → ₹92');
      // a product with no party rate keeps its default rate even for Sharma Traders
      expect(devPartyPick(pid: 'x2'), '40');
      // a rate typed by hand is not changed by a party change
      devPartyPick(pid: 'x1');
      devTypeRate(0, '97');
      await t.pump();
      devPartyPick(party: 'b');
      await t.pump();
      expect(devPartyPick(), '97');
      t.takeException();
      await t.pump(const Duration(seconds: 5));
    }, server);
  });

  testWidgets('Quotation: the party rate is not used (default rate)', (t) async {
    await http.runWithClient(() async {
      await show(t, const DocForm(kind: 'quote'), h: 3200);
      await settle(t);
      expect(devPartyPick(party: 'a', pid: 'x1'), '100');
      t.takeException();
      await t.pump(const Duration(seconds: 5));
    }, server);
  });

  testWidgets('Debtors & Creditors (computer): GST Party / STP Party / Both Party are in the Search row, no row of their own', (t) async {
    Api.bookView.value = 'all';
    await http.runWithClient(() async {
      await show(t, DebtorsCreditorsPage(const PageArgs(nav: {'group': '', 'tab': 'recv', 'to': '2026-12-05'})), h: 900);
      await settle(t);
      final bar = find.byKey(const ValueKey('dcAcctBar'));
      expect(find.descendant(of: find.byKey(const ValueKey('dcToolbar')), matching: bar), findsOneWidget, reason: 'inside the Search row');
      final search = t.getRect(find.byType(SearchIn).first), b = t.getRect(bar), filter = t.getRect(find.byKey(const ValueKey('dcFilter')));
      expect((b.center.dy - search.center.dy).abs() < 1.5, isTrue, reason: 'same line: $b / $search');
      expect((b.height - search.height).abs() < 1.5, isTrue, reason: 'as tall as the Search box: ${b.height} / ${search.height}');
      expect(b.left > search.right && b.right < filter.left, isTrue, reason: 'Search · tabs · Filter');
      for (final k in ['gst', 'stp', 'both']) {
        final r = t.getRect(find.byKey(ValueKey('dcAcct-$k')));
        expect(r.top >= b.top && r.bottom <= b.bottom, isTrue, reason: '$k inside the bar');
      }
      expect(t.takeException(), isNull);
      await t.pump(const Duration(seconds: 5));
      debugDefaultTargetPlatformOverride = null;
    }, server);
  });

  testWidgets('Debtors & Creditors (phone): the tabs keep their own row under Search, as before', (t) async {
    Api.bookView.value = 'all';
    await http.runWithClient(() async {
      await show(t, DebtorsCreditorsPage(const PageArgs(nav: {'group': '', 'tab': 'recv', 'to': '2026-12-06'})), phone: true, h: 900);
      await settle(t);
      final bar = find.byKey(const ValueKey('dcAcctBar'));
      expect(find.descendant(of: find.byKey(const ValueKey('dcToolbar')), matching: bar), findsNothing);
      expect(t.getRect(bar).top >= t.getRect(find.byKey(const ValueKey('dcToolbar'))).bottom, isTrue);
      expect(t.takeException(), isNull);
      await t.pump(const Duration(seconds: 5));
      debugDefaultTargetPlatformOverride = null;
    }, server);
  });

  testWidgets('Party ledger: All = complete balance; All · Custom only; an entry on top keeps it; another menu page → back to All', (t) async {
    Api.bookView.value = 'all';
    await http.runWithClient(() async {
      await show(t, const PartyLedger(id: 'a'), h: 1200);
      await settle(t);
      bool shows(String x) => find.textContaining(x).evaluate().isNotEmpty;
      expect(shows('₹1,500.00 Dr'), isTrue, reason: 'All: complete Total balance');
      expect(shows('₹500.00 Dr'), isTrue, reason: 'All: complete STP balance');
      expect(find.byKey(const ValueKey('plAsOn-ALL')), findsNothing);
      // round 168: Till Today / Till Yesterday are gone (All · Custom); ⋮ on the same row
      expect(find.text('Till Yesterday'), findsNothing);
      expect(find.text('Till Today'), findsNothing);
      expect(find.byKey(const ValueKey('plMenu')), findsOneWidget);
      // round 167: Custom – a calendar (a pop-up) over the ledger keeps the dates; round 178: a page on top keeps them too
      await t.tap(find.descendant(of: find.byKey(const ValueKey('plPer')), matching: find.text('Custom')));
      await settle(t);
      expect(find.byKey(const ValueKey('plFrom')), findsOneWidget);
      showDialog(context: navKey.currentContext!, builder: (_) => const AlertDialog(content: Text('calendar')));
      await settle(t);
      navKey.currentState!.pop();
      await settle(t);
      expect(find.byKey(const ValueKey('plFrom')), findsOneWidget, reason: 'still Custom after the calendar closed');
      navKey.currentState!.push(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('entry'))));
      await settle(t);
      navKey.currentState!.pop();
      await settle(t);
      // round 178: a page opened over the ledger (an entry, its Edit) and closed → the ledger is as it was (Custom stays)
      expect(find.byKey(const ValueKey('plFrom')), findsOneWidget, reason: 'back from an entry: the dates stay');
      // another page opens (the menu) → the ledger is back to All
      ctl.pageKey++;
      ctl.notifyListeners();
      await settle(t);
      expect(shows('₹1,500.00 Dr'), isTrue, reason: 'back to the default: All');
      expect(find.byKey(const ValueKey('plAsOn-ALL')), findsNothing);
      expect(t.takeException(), isNull);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });
}
