// Round 178: Saved party rates – a party opens to the categories in which its rates were changed (a saved rate
// different from the product's default rate), a category to its changed products. Share, Edit and Delete at both
// levels, working on the selected category / product only.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart' show stpHidden;
import 'package:plywood_accounts/core/party_rates.dart';
import 'package:plywood_accounts/pages/party_rates.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart' show navKey;
import 'round168_test.dart' as r168;

M book() => {
      ...r168.book(),
      'cats': [{'id': 'c1', 'name': 'Plywood'}, {'id': 'c2', 'name': 'Hardware'}, {'id': 'c3', 'name': 'Laminates'}],
      'products': [
        {'id': 'x1', 'cid': 'c1', 'name': 'Gurjan Ply 18mm', 'unit': 'Pcs', 'gst': 18, 'sell': 100},
        {'id': 'x2', 'cid': 'c1', 'name': 'BWP Ply 12mm', 'unit': 'Pcs', 'gst': 18, 'sell': 80},
        {'id': 'x3', 'cid': 'c2', 'name': 'Hinges SS', 'unit': 'Pcs', 'gst': 18, 'sell': 40},
        {'id': 'x4', 'cid': 'c3', 'name': 'Ved 260', 'unit': 'Pcs', 'gst': 18, 'sell': 809},
        {'id': 'x5', 'cid': 'c3', 'name': 'Ved 261', 'unit': 'Pcs', 'gst': 18, 'sell': 809},
      ],
    };

List<M> rows() => [
      {'id': 'r1', 'party': 'a', 'pid': 'x1', 'rateInc': 92},             // Plywood: changed
      {'id': 'r2', 'party': 'a', 'pid': 'x2', 'rateInc': 80},             // Plywood: same as default → not shown
      {'id': 'r3', 'party': 'a', 'pid': 'x3', 'rateExc': 40},             // Hardware: same → the category is not shown
      {'id': 'r4', 'party': 'a', 'pid': 'x4', 'rateInc': 581.97},         // Laminates: changed
      {'id': 'r5', 'party': 'a', 'pid': 'x5', 'rateInc': 809, 'rateExc': 700}, // Laminates: Excl. changed
    ];

Future<void> open(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(400, 1400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: SizedBox(height: 1300, child: w))));
  await r168.settle(t);
}


void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.db = book();
    store.full = true;
    stpHidden = () => false;
    r168.rateRows = rows();
    PartyRates.setForTest(r168.rateRows);
    r168.sent.clear();
    Api.clearCache();
  });

  test('a changed rate = a saved rate different from the default rate', () {
    final ch = changedRatesOf('a').map((r) => r['id']).toList();
    expect(ch, ['r1', 'r4', 'r5']);
    expect(changedCatsOf('a').map((g) => '${g['name']}:${(g['rows'] as List).length}').toList(), ['Laminates:2', 'Plywood:1']);
  });

  testWidgets('party → only its changed categories, each with Share / Edit / Delete; a category → only its changed products', (t) async {
    await http.runWithClient(() async {
      await open(t, const PartyRatesOfParty(party: 'a'));
      expect(find.byKey(const ValueKey('prCat-c3')), findsOneWidget);
      expect(find.byKey(const ValueKey('prCat-c1')), findsOneWidget);
      expect(find.byKey(const ValueKey('prCat-c2')), findsNothing, reason: 'Hardware has no changed rate');
      for (final k in ['Share', 'Edit', 'Delete']) {
        expect(find.byKey(ValueKey('prCat-c3$k')), findsOneWidget);
      }
      expect(find.textContaining('2 categories · 3 products'), findsOneWidget);
      expect(find.text('Gurjan Ply 18mm'), findsNothing, reason: 'no product list at the first level');
      // a category → its changed products only
      await t.tap(find.byKey(const ValueKey('prCat-c1')));
      await r168.settle(t);
      final ps = t.state<PartyRatesOfPartyState>(find.byType(PartyRatesOfParty).last);
      expect(ps.rowsOf('c1').map((r) => r['id']).toList(), ['r1']);
      expect(find.text('Gurjan Ply 18mm'), findsOneWidget);
      expect(find.text('BWP Ply 12mm'), findsNothing, reason: 'its rate is the default rate');
      for (final k in ['Share', 'Edit', 'Delete']) {
        expect(find.byKey(ValueKey('prRate-r1-$k')), findsOneWidget);
      }
      await t.pump(const Duration(seconds: 5));
    }, r168.server);
  });

  testWidgets('Delete of a category removes only that category\'s changed rates', (t) async {
    await http.runWithClient(() async {
      await open(t, const PartyRatesOfParty(party: 'a'));
      final st = t.state<PartyRatesOfPartyState>(find.byType(PartyRatesOfParty));
      final g = changedCatsOf('a').firstWhere((g) => g['cid'] == 'c3');
      final f = st.removeCat(g);
      await r168.settle(t, 3);
      await t.tap(find.text('Remove').last);
      await f;
      await r168.settle(t);
      final del = r168.sent.where((x) => x.contains('/bulk-delete')).single;
      expect(del, contains('"r4"'));
      expect(del, contains('"r5"'));
      expect(del, isNot(contains('"r1"')));
      expect(del, isNot(contains('"r2"')));
      await t.pump(const Duration(seconds: 5));
    }, r168.server);
  });

  testWidgets('Edit of a category: only its changed products, ticked with their saved rates; "All" gives one rate to them', (t) async {
    await http.runWithClient(() async {
      await open(t, const PartyRatesOfParty(party: 'a'));
      t.state<PartyRatesOfPartyState>(find.byType(PartyRatesOfParty)).editCat(changedCatsOf('a').firstWhere((g) => g['cid'] == 'c3'));
      await r168.settle(t);
      final ed = t.state<PartyRateEditorState>(find.byType(PartyRateEditor));
      expect(ed.productList.map((p) => p['id']).toList(), ['x4', 'x5']);
      expect(ed.sel.keys.toSet(), {'x4', 'x5'});
      expect(ed.sel['x5'], {'inc': '809', 'exc': '700'});
      expect(find.byKey(const ValueKey('preCatFixed')), findsOneWidget);
      expect(find.byKey(const ValueKey('preCat')), findsNothing);
      expect(ed.changedRows, isEmpty, reason: 'nothing changed yet');
      ed.setRate('x4', 'inc', '600');
      expect(ed.changedRows.map((r) => '${r['product']}:${r['rateInc']}').toList(), ['x4:600']);
      ed.setAll(true);
      ed.setState(() => ed.allInc = '650');
      expect(ed.changedRows.map((r) => '${r['product']}:${r['rateInc']}').toSet(), {'x4:650', 'x5:650'}, reason: 'only this category');
      await t.pump(const Duration(seconds: 5));
    }, r168.server);
  });

  testWidgets('a product\'s Delete removes only that product', (t) async {
    await http.runWithClient(() async {
      await open(t, const PartyRatesOfParty(party: 'a', cat: 'c3'));
      expect(find.byKey(const ValueKey('propCatName')), findsOneWidget);
      final st = t.state<PartyRatesOfPartyState>(find.byType(PartyRatesOfParty));
      final f = st.remove(st.rowsOf('c3').first);
      await r168.settle(t, 3);
      await t.tap(find.text('Remove').last);
      await f;
      await r168.settle(t);
      expect(r168.sent.where((x) => x.startsWith('DELETE')).single, contains('r4'));
      await t.pump(const Duration(seconds: 5));
    }, r168.server);
  });
}
