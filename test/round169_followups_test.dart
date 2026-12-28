// Round 169 follow-ups: Stock Journal – a Category before each Product, the Source quantity fills the Destination,
// and a note when the two sides differ in unit or quantity (allowed, as in Tally).
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl;
import 'package:plywood_accounts/app/shell.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/stock_journal.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

http.Response js(Object body, [int code = 200]) => http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json'});
final sent = <String>[];
var refreshed = 0;

final j1 = <String, dynamic>{
  'id': 'j1', 'no': 'SJ-1', 'date': '2026-12-28', 'note': 'Grade B sorting', 'by': 'Admin',
  'lines': [
    {'id': 'l1', 'pid': 'a', 'name': 'Ply 18mm', 'unit': 'Pcs', 'gd': 'G1', 'side': 'out', 'qty': 10, 'rate': 1000, 'amt': 10000},
    {'id': 'l2', 'pid': 'b', 'name': 'Ply 18mm Grade B', 'unit': 'Pcs', 'gd': 'G1', 'side': 'in', 'qty': 10, 'rate': 1000, 'amt': 10000},
  ],
  'outQty': 10, 'inQty': 10, 'outValue': 10000, 'inValue': 10000,
};

MockClient server() => MockClient((req) async {
      final p = req.url.path;
      if (p.contains('/stock-journals')) {
        sent.add('${req.method} ${req.url.path} ${req.body}');
        if (req.method == 'GET') return js({'status': true, 'data': {'rows': [j1], 'total': 1, 'page': 1, 'pageSize': 500, 'nextNo': 'SJ-2'}});
        if (req.method == 'DELETE') return js({'status': true, 'data': {'id': 'j1'}});
        return js({'status': true, 'data': {...j1, 'no': req.method == 'POST' ? 'SJ-2' : 'SJ-1'}}, req.method == 'POST' ? 201 : 200);
      }
      // the book read again after a save (store.up)
      if (p.endsWith('/data')) return js({'status': true, 'data': book()});
      return js({'status': true, 'data': {}});
    });

/// Ply 18mm: 100 opening @ 1000 (and 10 moved out by SJ-1), Grade B: 10 in by SJ-1, Laminate: 50 @ 400
M book() => {
      'parties': [],
      'settings': [{'id': 'co', 'name': 'Shop', 'obDate': '2026-04-01', 'godowns': [{'id': 'G1', 'name': 'Main'}]}],
      'vouchers': [], 'challans': [], 'quotes': [],
      'purchases': [
        {'id': 'o1', 'date': '2026-04-01', 'pid': 'a', 'qty': 100, 'amt': 100000, 'adj': true, 'ob': true, 'rate': 1000},
        {'id': 'o2', 'date': '2026-04-01', 'pid': 'l', 'qty': 50, 'amt': 20000, 'adj': true, 'ob': true, 'rate': 400},
        {'id': 'l1', 'date': '2026-12-28', 'pid': 'a', 'qty': -10, 'amt': -10000, 'adj': true, 'gd': 'G1', 'sj': 'j1', 'sjNo': 'SJ-1', 'rate': 1000},
        {'id': 'l2', 'date': '2026-12-28', 'pid': 'b', 'qty': 10, 'amt': 10000, 'adj': true, 'gd': 'G1', 'sj': 'j1', 'sjNo': 'SJ-1', 'rate': 1000},
      ],
      'cats': [{'id': 'c1', 'name': 'Plywood'}, {'id': 'c2', 'name': 'Laminate'}],
      'products': [
        {'id': 'a', 'cid': 'c1', 'name': 'Ply 18mm', 'unit': 'Pcs', 'gst': 18},
        {'id': 'b', 'cid': 'c1', 'name': 'Ply 18mm Grade B', 'unit': 'Pcs', 'gst': 18},
        {'id': 'l', 'cid': 'c2', 'name': 'Laminate 1mm', 'unit': 'Pcs', 'gst': 18},
      ],
    };

Future<void> settle(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> show(WidgetTester t, Widget w, {bool phone = false}) async {
  debugDefaultTargetPlatformOverride = phone ? TargetPlatform.android : TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  t.view.physicalSize = phone ? const Size(400, 2400) : const Size(1400, 1600);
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
    sent.clear();
    Api.clearCache();
    sjRefresh = () async => refreshed++;
  });

  testWidgets('Category before Product; the Source qty fills the Destination qty until it is typed there', (t) async {
    final old = FlutterError.onError;
    FlutterError.onError = (d) => d.toString().contains('overflowed') ? null : old?.call(d);
    addTearDown(() => FlutterError.onError = old);
    await http.runWithClient(() async {
      await show(t, StockJournalForm(key: const ValueKey('f1'), init: {'id': 'j9', 'no': 'SJ-9', 'date': '2026-12-28', 'lines': [
        {'pid': 'a', 'gd': 'G1', 'side': 'out', 'qty': 0},
        {'pid': 'b', 'gd': 'G1', 'side': 'in', 'qty': 0},
      ]}, done: () {}));
      await settle(t);
      expect(find.byWidgetPredicate((w) => w is Fld && w.l == 'Category'), findsNWidgets(2), reason: 'one Category box per line, before Product');
      final qty = find.descendant(of: find.byWidgetPredicate((w) => w is Fld && w.l == 'Qty (Pcs)'), matching: find.byType(EditableText));
      await t.enterText(qty.at(0), '7');
      await settle(t);
      expect((t.widget(qty.at(1)) as EditableText).controller.text, '7', reason: 'Destination filled from Source');
      expect(find.text('Same as Source · change it if needed'), findsOneWidget);
      // typed by hand on the Destination: the Source no longer changes it, and the different quantity is pointed out
      await t.enterText(qty.at(1), '6');
      await settle(t);
      await t.enterText(qty.at(0), '8');
      await settle(t);
      expect((t.widget(qty.at(1)) as EditableText).controller.text, '6');
      expect(find.byKey(const ValueKey('sjMixNote')), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
      debugDefaultTargetPlatformOverride = null;
    }, server);
  });
}
