// Round 177: Incomplete Dealers keeps its order after a dealer is saved (the book changes → the list is not reloaded
// in the server's order); a dealer that is complete now leaves, the others stay where they were.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart' show isPersonal;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/pending_actions.dart' show PendingActionsPage, keepOrder;
import 'package:plywood_accounts/ui/theme.dart';

M d(String id, String name, int miss) => {'id': id, 'name': name, 'type': 'Customer', 'missing': [for (var i = 0; i < miss; i++) 'm$i']};
late List<M> serverRows;
int calls = 0;

MockClient server() => MockClient((req) async {
      if (req.url.path.endsWith('/reports/pending-actions')) {
        calls++;
        return http.Response(jsonEncode({'status': true, 'data': {'counts': {'negativeStock': 0, 'incompleteDealers': serverRows.length, 'incompleteProducts': 0}, 'incompleteDealers': serverRows}}), 200, headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'status': true, 'data': {}}), 200, headers: {'content-type': 'application/json'});
    });

List<String> namesOnScreen(WidgetTester t) => [
      for (final e in find.textContaining(RegExp(r'^Dealer [A-Z]')).evaluate()) ((e.widget as Text).data ?? (e.widget as Text).textSpan?.toPlainText() ?? '').split(' ·').first,
    ];

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    Api.clearCache();
    ctl.me = {'role': 'admin', 'name': 'Admin'};
    store.db = {'parties': [], 'cats': [], 'products': [], 'challans': [], 'purchases': [], 'vouchers': [], 'quotes': [], 'settings': [{'id': 'co', 'name': 'Shop'}]};
    calls = 0;
  });

  test('keepOrder: same order, changed details, complete rows go, new rows at the end', () {
    final screen = [d('1', 'A', 3), d('2', 'B', 3), d('3', 'C', 1)];
    final fresh = [d('3', 'C', 1), d('1', 'A', 1), d('4', 'D', 5)]; // server order: most missing first; B is complete now
    final out = keepOrder(screen, fresh);
    expect(out.map((x) => x['id']).toList(), ['1', '3', '4']);
    expect(asList(out.first['missing']).length, 1, reason: 'A has its new details');
  });

  testWidgets('after a save (book changed) the list keeps its order; only the completed dealer leaves', (t) async {
    await http.runWithClient(() async {
      t.view.physicalSize = const Size(420, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      serverRows = [d('1', 'Dealer A', 3), d('2', 'Dealer B', 2), d('3', 'Dealer C', 1)];
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: PendingActionsPage(PageArgs(nav: {'tab': 'dealers'}))))));
      for (var i = 0; i < 4; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await t.pump();
      }
      expect(namesOnScreen(t), ['Dealer A', 'Dealer B', 'Dealer C']);
      // Dealer C gets more details missing (sorts first on the server), Dealer B is complete now
      serverRows = [d('3', 'Dealer C', 5), d('1', 'Dealer A', 3)];
      final before = calls;
      store.emitDataChanged(true);
      for (var i = 0; i < 4; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await t.pump();
      }
      expect(calls, greaterThan(before), reason: 'the new details are fetched');
      expect(namesOnScreen(t), ['Dealer A', 'Dealer C'], reason: 'same order as before, B gone');
      expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'no spinner over the list');
    }, server);
  });

  test('Personal category, also other spellings and Hindi (same rule as the server)', () {
    for (final a in ['Personal', 'PERSONAL A/c', 'Staff Personal', 'Personel', 'Persnal', 'PersonalAc', 'पर्सनल', 'निजी']) {
      expect(isPersonal({'group': a}), isTrue, reason: a);
    }
    for (final a in ['Bikaner', 'Persons Traders', 'Retail', '']) {
      expect(isPersonal({'group': a}), isFalse, reason: a);
    }
  });
}
