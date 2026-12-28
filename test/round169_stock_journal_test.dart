// Round 169: Stock Journal (Alt + F7) – the list page, the voucher form (Source / Destination, rates worked out, the
// stock check, Save / Update / Delete), Alt + F7 in the desktop app, and the stock maths of the book.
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
    refreshed = 0;
    sjRefresh = () async => refreshed++;
  });

  test('the book counts journal lines: stock, godown stock, average cost and the Edit-product target', () {
    final db = book();
    expect(stockQty(db, 'a'), 90);
    expect(stockQty(db, 'b'), 10);
    expect(stockQty(db, 'b', 'G1'), 10);
    expect(avg(db, 'b'), 1000);
    // a new target stock on Edit product / Adjust replaces the stock and keeps what the journal moved
    expect(txnNetRows(db, 'a'), -10);
    expect(txnNetRows(db, 'b'), 10);
    expect(txnNetIndex(db)['a'], -10);
  });

  for (final phone in [false, true]) {
    testWidgets('list page shows the journal; tapping it opens the voucher (${phone ? 'phone' : 'computer'})', (t) async {
      final old = FlutterError.onError;
      FlutterError.onError = (d) => d.toString().contains('overflowed') ? null : old?.call(d);
      addTearDown(() => FlutterError.onError = old);
      await http.runWithClient(() async {
        await show(t, const StockJournalPage(PageArgs()), phone: phone);
        await settle(t);
        expect(find.textContaining('SJ-1'), findsWidgets);
        expect(find.textContaining('Ply 18mm × 10'), findsWidgets);
        expect(find.textContaining('Grade B sorting'), findsWidgets);
        expect(sent.any((s) => s.startsWith('GET /api/stock-journals')), isTrue);
        await t.pump(const Duration(seconds: 5));
        debugDefaultTargetPlatformOverride = null;
      debugDefaultTargetPlatformOverride = null;
      }, server);
    });

    testWidgets('voucher form: Source / Destination, rate worked out, Update sends the lines (${phone ? 'phone' : 'computer'})', (t) async {
      final old = FlutterError.onError;
      FlutterError.onError = (d) => d.toString().contains('overflowed') ? null : old?.call(d);
      addTearDown(() => FlutterError.onError = old);
      var closed = false;
      await http.runWithClient(() async {
        await show(t, StockJournalForm(init: j1, done: () => closed = true), phone: phone);
        await settle(t);
        expect(find.textContaining('Source (Consumption)'), findsOneWidget);
        expect(find.textContaining('Destination (Production)'), findsOneWidget);
        // the stock shown is the stock without this journal (an edit): Ply 100 → 90, Grade B 0 → 10
        expect(find.textContaining('100 Pcs → 90 Pcs'), findsOneWidget);
        expect(find.textContaining('0 Pcs → 10 Pcs'), findsOneWidget);
        expect(find.textContaining('Value out ₹10,000.00 · Value in ₹10,000.00'), findsOneWidget);
        await t.tap(find.text('Update'));
        await settle(t, 30);
        final put = sent.firstWhere((s) => s.startsWith('PUT /api/stock-journals/j1'));
        final body = jsonDecode(put.substring(put.indexOf('{'))) as Map;
        expect(body['date'], '2026-12-28');
        expect(body['note'], 'Grade B sorting');
        expect((body['lines'] as List).map((l) => '${l['pid']}:${l['side']}:${(l['qty'] as num).toInt()}').toList(), ['a:out:10', 'b:in:10']);
        expect(closed, isTrue);
      expect(refreshed, 1);
        expect(refreshed, 1, reason: 'the stock is read again after the save');
        await t.pump(const Duration(seconds: 5));
        debugDefaultTargetPlatformOverride = null;
      debugDefaultTargetPlatformOverride = null;
      }, server);
    });
  }

  testWidgets('new voucher: Save with no product is refused; a Manager may not take stock below zero', (t) async {
    final old = FlutterError.onError;
    FlutterError.onError = (d) => d.toString().contains('overflowed') ? null : old?.call(d);
    addTearDown(() => FlutterError.onError = old);
    await http.runWithClient(() async {
      await show(t, StockJournalForm(done: () {}));
      await settle(t);
      expect(find.textContaining('SJ-2'), findsOneWidget, reason: 'the next number is shown');
      await t.tap(find.text('Save'));
      await settle(t);
      expect(find.textContaining('Add at least one product'), findsWidgets);
      expect(sent.where((s) => s.startsWith('POST')), isEmpty);
      await t.pump(const Duration(seconds: 5));
      debugDefaultTargetPlatformOverride = null;
    }, server);
    // a Manager with the Product Add tick: 200 of Laminate (50 in stock) out → refused before it is sent
    ctl.me = {'role': 'manager', 'name': 'M', 'id': 'u2', 'perms': ['r45', 'a.product', 'v.product', 'e.product']};
    await http.runWithClient(() async {
      await show(t, StockJournalForm(key: const ValueKey('mgr'), init: {...j1, 'id': 'j9', 'lines': [{'pid': 'l', 'gd': 'G1', 'side': 'out', 'qty': 0}]}, done: () {}));
      await settle(t);
      final qty = find.descendant(of: find.byWidgetPredicate((w) => w is Fld && w.l == 'Qty (Pcs)'), matching: find.byType(EditableText));
      await t.enterText(qty.first, '200');
      await settle(t);
      await t.tap(find.text('Update'));
      await settle(t);
      expect(find.textContaining('Only 50 Pcs of Laminate 1mm'), findsWidgets);
      expect(sent.where((s) => s.startsWith('PUT')), isEmpty);
      await t.pump(const Duration(seconds: 5));
      debugDefaultTargetPlatformOverride = null;
    }, server);
  });

  testWidgets('Delete asks first, then deletes the journal', (t) async {
    final old = FlutterError.onError;
    FlutterError.onError = (d) => d.toString().contains('overflowed') ? null : old?.call(d);
    addTearDown(() => FlutterError.onError = old);
    var closed = false;
    await http.runWithClient(() async {
      await show(t, StockJournalForm(init: j1, done: () => closed = true));
      await settle(t);
      await t.tap(find.text('Delete').first);
      await settle(t);
      expect(find.textContaining('Delete stock journal SJ-1?'), findsOneWidget);
      await t.tap(find.text('Delete').last);
      await settle(t, 30);
      expect(sent.any((s) => s.startsWith('DELETE /api/stock-journals/j1')), isTrue);
      expect(closed, isTrue);
      expect(refreshed, 1);
      await t.pump(const Duration(seconds: 5));
      debugDefaultTargetPlatformOverride = null;
    }, server);
  });

  testWidgets('desktop app: Alt + F7 opens the Stock Journal; the Create list and the shortcuts list have it', (t) async {
    final old = FlutterError.onError;
    FlutterError.onError = (d) => d.toString().contains('overflowed') ? null : old?.call(d);
    addTearDown(() => FlutterError.onError = old);
    await http.runWithClient(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      t.view.physicalSize = const Size(2400, 1400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: const Scaffold(body: Shell())));
      await settle(t);
      expect(createList(ctl.me).any((c) => c[0] == 'stockjournal'), isTrue);
      expect(KEY_GROUPS.expand((g) => g.$2).any((k) => k[0] == 'Alt + F7'), isTrue);
      await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.f7);
      await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await settle(t);
      expect(find.byType(StockJournalForm), findsOneWidget);
      expect(find.textContaining('Source (Consumption)'), findsOneWidget);
      // the menu has the page (Product Inventory)
      expect(ctl.allowed().contains('Stock Journal'), isTrue);
      debugDefaultTargetPlatformOverride = null;
      await t.pump(const Duration(seconds: 5));
      debugDefaultTargetPlatformOverride = null;
    }, server);
  });
}
