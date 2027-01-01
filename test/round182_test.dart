// Round 182: party-wise fixed rates on every challan (new, edited, rates loaded late, unit changed), and the
// Incomplete Dealers list keeping its rows in place after a party is updated.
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
import 'package:plywood_accounts/core/logic.dart' show stpHidden;
import 'package:plywood_accounts/core/party_rates.dart';
import 'package:plywood_accounts/pages/doc.dart' show DocForm, devPartyPick, devTypeRate, relLine, autoLineRv;
import 'package:plywood_accounts/pages/pending_actions.dart' show keepOrder;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

http.Response js(Object body, [int code = 200]) => http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json'});

var rateRows = <M>[
  {'id': 'r1', 'party': 'a', 'pid': 'x1', 'rate': 92},
];

MockClient server() => MockClient((req) async {
      if (req.url.path.endsWith('/party-rates') && req.method == 'GET') return js({'status': true, 'data': {'rows': rateRows}});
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
      'vouchers': [], 'challans': [], 'quotes': [], 'purchases': [],
      'cats': [{'id': 'c1', 'name': 'Plywood'}],
      'products': [
        {'id': 'x1', 'cid': 'c1', 'name': 'Gurjan Ply 18mm', 'unit': 'Pcs', 'alt': 'Box', 'af': 10, 'gst': 18, 'sell': 100, 'hsn': '4412', 'sqft': ''},
        {'id': 'x2', 'cid': 'c1', 'name': 'Hinges SS', 'unit': 'Pcs', 'gst': 18, 'sell': 40, 'hsn': '8302', 'sqft': ''},
      ],
    };

Future<void> settle(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> show(WidgetTester t, Widget w) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  t.view.physicalSize = const Size(1300, 3200);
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
    rateRows = [{'id': 'r1', 'party': 'a', 'pid': 'x1', 'rate': 92}];
    PartyRates.setForTest(rateRows);
  });

  testWidgets('second challan for the same party and product: the fixed rate again', (t) async {
    await http.runWithClient(() async {
      for (var k = 0; k < 2; k++) {
        await show(t, DocForm(key: ValueKey('c$k'), kind: 'challan'));
        await settle(t);
        expect(devPartyPick(party: 'a', pid: 'x1'), '92', reason: 'challan ${k + 1}');
        await t.pumpWidget(const SizedBox());
      }
      t.takeException();
    }, server);
  });

  testWidgets('edit an existing challan: a default (selling price) rate becomes the fixed rate, a typed rate stays', (t) async {
    await http.runWithClient(() async {
      final init = <String, dynamic>{
        'id': 'ch1', 'date': '2026-12-30', 'bill': 'CASH', 'party': 'a',
        'items': [
          {'pid': 'x1', 'gd': 'G1', 'uu': 'Pcs', 'qty': 2, 'rate': 100, 'gst': 18},
          {'pid': 'x2', 'gd': 'G1', 'uu': 'Pcs', 'qty': 1, 'rate': 40, 'gst': 18},
          {'pid': 'x1', 'gd': 'G1', 'uu': 'Pcs', 'qty': 1, 'rate': 97, 'gst': 18},
        ],
      };
      await show(t, DocForm(kind: 'challan', init: init));
      await settle(t);
      expect(devPartyPick(i: 0), '92', reason: 'the selling price ₹100 on the old challan → the fixed rate ₹92');
      expect(devPartyPick(i: 1), '40', reason: 'no fixed rate for this product → unchanged');
      expect(devPartyPick(i: 2), '97', reason: 'a rate typed by hand stays');
      t.takeException();
      await t.pump(const Duration(seconds: 5));
    }, server);
  });

  testWidgets('the party rates come after the product was picked: the fixed rate replaces the default', (t) async {
    await http.runWithClient(() async {
      PartyRates.setForTest([]);
      rateRows = [];
      Api.clearCache();
      await show(t, const DocForm(kind: 'challan'));
      await settle(t);
      expect(devPartyPick(party: 'a', pid: 'x1'), '100');
      rateRows = [{'id': 'r1', 'party': 'a', 'pid': 'x1', 'rate': 92}];
      PartyRates.setForTest(rateRows);
      await t.pump();
      expect(devPartyPick(), '92');
      t.takeException();
      await t.pump(const Duration(seconds: 5));
    }, server);
  });

  test('relLine keeps an automatic rate automatic in the new unit; autoLineRv converts', () {
    final db = book();
    final l = <String, dynamic>{'pid': 'x1', 'gd': 'G1', 'uu': 'Pcs', 'uq': '2', 'rm': 'u', 'rv': '100', '_rv': '100', '_src': 'sell', '_srcv': 100};
    final n = relLine(db, l, 'uu', 'Box');
    expect(n['rv'], '1000');
    expect(n['_rv'], '1000', reason: 'still filled by itself');
    expect(autoLineRv(maps(db['products'])[0], n, 92), '920', reason: 'the party rate per Pcs shown per Box');
    final typed = relLine(db, {...l, 'rv': '97'}, 'uu', 'Box');
    expect(typed['_rv'], '100', reason: 'a typed rate stays typed');
  });

  test('Incomplete Dealers: a party that is complete now keeps its place, marked complete', () {
    final screen = <M>[
      {'id': '1', 'name': 'A', 'missing': ['GST number or URP', 'Account Name']},
      {'id': '2', 'name': 'B', 'missing': ['Account Name']},
      {'id': '3', 'name': 'C', 'missing': ['Account Name']},
    ];
    final fresh = <M>[
      {'id': '3', 'name': 'C', 'missing': ['Account Name']},
      {'id': '1', 'name': 'A', 'missing': ['Account Name']},
    ];
    final out = keepOrder(screen, fresh, keepDone: true);
    expect(out.map((r) => r['id']).toList(), ['1', '2', '3'], reason: 'same order as on screen');
    expect(out[0]['missing'], ['Account Name'], reason: 'the updated party has its new details');
    expect(out[1]['_done'], true);
    expect(out[1]['missing'], isEmpty);
    expect(keepOrder(screen, fresh).map((r) => r['id']).toList(), ['1', '3'], reason: 'other lists: as before');
  });

  testWidgets('GrowList keep: the rows already drawn stay when the count goes down', (t) async {
    final sc = ScrollController();
    Widget list(int n) => MaterialApp(home: Scaffold(body: SingleChildScrollView(controller: sc, child: GrowList(key: const ValueKey('g'), keep: true, count: n, item: (_, i) => SizedBox(height: 50, child: Text('row $i'))))));
    await t.pumpWidget(list(100));
    for (var i = 0; i < 6; i++) {
      sc.jumpTo(sc.position.maxScrollExtent);
      await t.pump();
      await t.pump();
    }
    final before = sc.offset;
    expect(before, greaterThan(50 * 40));
    await t.pumpWidget(list(99));
    await t.pump();
    expect(sc.offset, greaterThan(before - 60), reason: 'the scroll place stays (only the one removed row less)');
  });
}
