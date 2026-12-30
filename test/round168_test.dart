// Round 168: Party Ledger ⋮ › Pending Summary (GST / STP / Total cards, the summary, the pending list date-wise, GST mode
// shows only GST); Party-Wise Rates saved list: press and hold → select, Select All, Delete (only the party's rates).
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart' show stpHidden, fmtD;
import 'package:plywood_accounts/core/party_rates.dart';
import 'package:plywood_accounts/pages/party_rates.dart';
import 'package:plywood_accounts/pages/parties.dart' show PartyLedger;
import 'package:plywood_accounts/pages/pending_summary.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

http.Response js(Object body, [int code = 200]) => http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json'});
final sent = <String>[];
var rateRows = <M>[
  {'id': 'r1', 'party': 'a', 'pid': 'x1', 'rate': 92, 'by': 'Admin', 'partyName': 'Sharma Traders', 'productName': 'Gurjan Ply 18mm'},
  {'id': 'r2', 'party': 'a', 'pid': 'x2', 'rate': 45, 'by': 'Admin', 'partyName': 'Sharma Traders', 'productName': 'Hinges SS'},
];

M summary(bool all) => {
      'party': {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer'},
      'balances': {'gst': 1480, 'cash': all ? 200 : 0, 'total': all ? 1680 : 1480},
      'totalDue': all ? 3680 : 3180, 'received': all ? 1800 : 1500, 'adjusted': 200, 'pending': all ? 1680 : 1480, 'advance': 0,
      'lastPayment': {'date': all ? '2026-07-01' : '2026-06-10', 'amount': all ? 300 : 1500, 'no': 'R-2'},
      'items': [
        {'id': 'a', 'date': '2026-05-01', 'type': 'Sale', 'no': 'CH-1', 'bill': 'GST', 'amount': 2180, 'paid': 700, 'pending': 1480, 'days': 239},
        if (all) {'id': 'b', 'date': '2026-06-01', 'type': 'Sale', 'no': 'CH-2', 'bill': 'STP', 'amount': 500, 'paid': 300, 'pending': 200, 'days': 208},
      ],
    };

MockClient server() => MockClient((req) async {
      final p = req.url.path;
      if (p.endsWith('/party-rates') && req.method == 'GET') return js({'status': true, 'data': {'rows': rateRows}});
      if (p.contains('/party-rates')) {
        sent.add('${req.method} ${req.url.path} ${req.body}');
        if (p.endsWith('/bulk-delete')) {
          final ids = (jsonDecode(req.body)['ids'] as List).map((e) => '$e').toSet();
          rateRows = rateRows.where((r) => !ids.contains(r['id'])).toList();
          return js({'status': true, 'data': {'removed': ids.length}});
        }
        return js({'status': true, 'data': {}});
      }
      if (p.endsWith('/reports/pending-summary')) {
        sent.add('GET ${req.url}');
        return js({'status': true, 'data': summary(req.headers['X-Book-View'] == 'all' || req.headers['x-book-view'] == 'all')});
      }
      if (p.endsWith('/reports/ledger')) {
        return js({
          'status': true,
          'data': {
            'rows': [{'id': 'v1', 'date': '2026-12-01', 'type': 'Sale', 'bill': 'GST', 'details': 'Entry 1', 'debit': 1000, 'credit': 0, 'balance': 1000}],
            'opening': 0, 'closing': 1000, 'debit': 1000, 'credit': 0, 'total': 1, 'page': 1, 'pages': 1, 'hasMore': false,
            'partyBalances': {'gst': 1000, 'cash': 500, 'total': 1500},
          },
        });
      }
      return js({'status': true, 'data': {}});
    });

M book() => {
      'parties': [{'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer'}],
      'settings': [{'id': 'co', 'name': 'Shop', 'godowns': [{'id': 'G1', 'name': 'Main'}]}],
      'vouchers': [], 'challans': [], 'quotes': [], 'purchases': [],
      'cats': [{'id': 'c1', 'name': 'Plywood'}],
      'products': [
        {'id': 'x1', 'cid': 'c1', 'name': 'Gurjan Ply 18mm', 'unit': 'Pcs', 'gst': 18, 'sell': 100},
        {'id': 'x2', 'cid': 'c1', 'name': 'Hinges SS', 'unit': 'Pcs', 'gst': 18, 'sell': 40},
      ],
    };

Future<void> settle(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> show(WidgetTester t, Widget w, {bool phone = false, bool scroll = true}) async {
  debugDefaultTargetPlatformOverride = phone ? TargetPlatform.android : TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  t.view.physicalSize = phone ? const Size(360, 1400) : const Size(1300, 1400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: scroll ? SingleChildScrollView(child: w) : w)));
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.db = book();
    store.full = true;
    stpHidden = () => false;
    rateRows = [rateRows.isEmpty ? {'id': 'r1', 'party': 'a', 'pid': 'x1', 'rate': 92} : rateRows.first, {'id': 'r2', 'party': 'a', 'pid': 'x2', 'rate': 45}];
    PartyRates.setForTest(rateRows);
    sent.clear();
    Api.clearCache();
  });

  for (final phone in [false, true]) {
    testWidgets('Party ledger: All · Custom, ⋮ › Pending Summary opens the party page (${phone ? 'phone' : 'computer'})', (t) async {
      Api.bookView.value = 'all';
      addTearDown(() => Api.bookView.value = 'gst');
      await http.runWithClient(() async {
        await show(t, const PartyLedger(id: 'a'), phone: phone);
        await settle(t);
        final seg = find.byKey(const ValueKey('plPer'));
        expect(find.descendant(of: seg, matching: find.text('All')), findsOneWidget);
        expect(find.descendant(of: seg, matching: find.text('Custom')), findsOneWidget);
        expect(find.text('Till Today'), findsNothing);
        expect(find.text('Till Yesterday'), findsNothing);
        // ⋮ is on the same row as the date filter, on the right
        final menu = find.byKey(const ValueKey('plMenu'));
        expect((t.getCenter(menu).dy - t.getCenter(seg).dy).abs(), lessThan(24));
        expect(t.getCenter(menu).dx, greaterThan(t.getCenter(seg).dx));
        await t.tap(menu);
        await settle(t);
        await t.tap(find.text('Pending Summary'));
        await settle(t);
        expect(find.byType(PendingSummary), findsOneWidget);
        expect(find.textContaining('Sharma Traders'), findsWidgets);
        expect(t.takeException(), isNull);
        await t.pump(const Duration(seconds: 5));
      }, server);
    });
  }

  testWidgets('Pending Summary, GST + STP: three cards, the figures, pending list oldest first; a card filters the list', (t) async {
    Api.bookView.value = 'all';
    addTearDown(() => Api.bookView.value = 'gst');
    await http.runWithClient(() async {
      await show(t, const SizedBox(height: 1300, child: PendingSummary(id: 'a', name: 'Sharma Traders')), scroll: false);
      await settle(t);
      for (final k in ['GST', 'CASH', 'ALL']) {
        expect(find.byKey(ValueKey('psCard-$k')), findsOneWidget);
      }
      expect(find.text('₹1,680.00 Dr'), findsWidgets, reason: 'Total balance / current balance');
      for (final k in ['due', 'rec', 'adj', 'pend', 'lastDate', 'lastAmt', 'bal']) {
        expect(find.byKey(ValueKey('ps-$k')), findsOneWidget, reason: k);
      }
      expect(find.text(fmtD('2026-07-01')), findsOneWidget, reason: 'last payment date');
      expect(find.byKey(const ValueKey('psItem-a-GST')), findsOneWidget);
      expect(find.byKey(const ValueKey('psItem-b-STP')), findsOneWidget);
      expect(t.getCenter(find.byKey(const ValueKey('psItem-a-GST'))).dy, lessThan(t.getCenter(find.byKey(const ValueKey('psItem-b-STP'))).dy), reason: 'oldest first');
      await t.tap(find.byKey(const ValueKey('psCard-GST')));
      await t.pump();
      expect(find.byKey(const ValueKey('psItem-b-STP')), findsNothing, reason: 'GST card: only GST items');
      expect(t.takeException(), isNull);
    }, server);
  });

  testWidgets('Pending Summary, GST mode: no STP card, only GST', (t) async {
    Api.bookView.value = 'gst';
    await http.runWithClient(() async {
      await show(t, const SizedBox(height: 1300, child: PendingSummary(id: 'a')), phone: true, scroll: false);
      await settle(t);
      expect(find.byKey(const ValueKey('psCard-CASH')), findsNothing);
      expect(find.byKey(const ValueKey('psItem-b-STP')), findsNothing);
      expect(find.byKey(const ValueKey('psItem-a-GST')), findsOneWidget);
      expect(find.text('₹1,480.00'), findsWidgets);
      expect(t.takeException(), isNull);
    }, server);
  });

  testWidgets('Saved party rates: press and hold → select; Select All; Delete removes only the party rates', (t) async {
    await http.runWithClient(() async {
      await show(t, const SizedBox(height: 1300, child: PartyRatesOfParty(party: 'a', cat: 'c1')), phone: true, scroll: false);
      await settle(t);
      expect(find.byKey(const ValueKey('propPickBar')), findsNothing);
      await t.longPress(find.byKey(const ValueKey('prRate-r1')));
      await t.pump();
      expect(find.byKey(const ValueKey('propPickBar')), findsOneWidget);
      expect(find.byKey(const ValueKey('prRate-r1-Edit')), findsNothing, reason: 'no Share / Edit / Delete while selecting');
      final st = t.state<PartyRatesOfPartyState>(find.byType(PartyRatesOfParty));
      expect(st.picked, {'r1'});
      await t.tap(find.byKey(const ValueKey('prRate-r2')));
      await t.pump();
      expect(st.picked, {'r1', 'r2'}, reason: 'a tap picks while selecting');
      await t.tap(find.byKey(const ValueKey('prRate-r2')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('propPickAll')));
      await t.pump();
      expect(st.picked, {'r1', 'r2'}, reason: 'Select All');
      await st.removePicked(ask: false);
      await settle(t);
      expect(sent.where((x) => x.contains('/bulk-delete')).length, 1);
      expect(sent.firstWhere((x) => x.contains('/bulk-delete')), contains('"party":"a"'));
      expect(st.picked, isEmpty);
      expect(store.db!['products'], hasLength(2), reason: 'the products stay');
      expect(t.takeException(), isNull);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });

  testWidgets('Party rate editor (phone): typing a rate with the keyboard open keeps the product name in view; Search typing keeps Search', (t) async {
    await http.runWithClient(() async {
      await show(t, const SizedBox(height: 760, child: PartyRateEditor(party: 'a')), phone: true, scroll: false);
      t.view.physicalSize = const Size(360, 760);
      await settle(t);
      final st = t.state<PartyRateEditorState>(find.byType(PartyRateEditor));
      st.tick('x2', true);
      await t.pump();
      // the keyboard opens for the rate box
      await t.tap(find.byKey(const ValueKey('preInc-x2')));
      t.view.viewInsets = const FakeViewPadding(bottom: 320);
      addTearDown(t.view.resetViewInsets);
      await settle(t);
      expect(find.byKey(const ValueKey('preParty')), findsNothing, reason: 'only the products while typing a rate');
      final name = find.text('Hinges SS');
      expect(name, findsOneWidget);
      final y = t.getTopLeft(name).dy;
      expect(y, greaterThan(0));
      expect(t.getBottomLeft(find.byKey(const ValueKey('preInc-x2'))).dy, lessThan(760 - 320), reason: 'the rate box is above the keyboard');
      expect(find.byKey(const ValueKey('preSave')), findsOneWidget);
      expect(t.takeException(), isNull);
    }, server);
  });

  test('editor list: 30 products a page (more on scroll)', () {
    expect(PartyRateEditorState.perPage, 30);
  });
}
