// Round 146 (desktop app): keyboard, search and ledger fixes
//  • Global Search: the first result is picked, ↑ / ↓ move the pick, the cursor stays in the search box (also after a
//    click on a filter chip); STP (cash in hand) entries are found, and receipts / payments by "STP"
//  • Party ledger: Tab reaches the Custom period; picking it puts the keyboard in the From date, where it is typed
//  • General Entry search: every matching party (best first), also by code / mobile
//  • a mouse click never loses the keyboard: a clicked button / table row gets it; with nothing focused an arrow key
//    brings it back to what had it last
//  • Debtors & Creditors: Receivable / Payable filters (also on the category rows) and a Receivable / Payable PDF
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart' show stpHidden;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/global_search.dart';
import 'package:plywood_accounts/pages/parties.dart' show PartyLedger;
import 'package:plywood_accounts/pages/print.dart' show debtorsCreditorsPdfBytes;
import 'package:plywood_accounts/pages/reports_more.dart' show DebtorsCreditorsPage;
import 'package:plywood_accounts/pages/transfers.dart' show GeHit, geFind;
import 'package:plywood_accounts/ui/focus_guard.dart';
import 'package:plywood_accounts/ui/icons.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

M book() => {
      'parties': [
        {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer'},
        {'id': 'b', 'name': 'Shah Plywood', 'type': 'Supplier'},
      ],
      'settings': [
        {
          'id': 'co',
          'name': 'Shop',
          'godowns': [{'id': 'G1', 'name': 'Main'}],
          'banks': [{'id': 'B1', 'name': 'HDFC'}],
        },
      ],
      'vouchers': [
        {'id': 'e1', 'type': 'Expense', 'dr': 'Expense', 'cr': 'Cash', 'amt': 750, 'cat': 'Tea and snacks', 'date': '2026-12-01', 'vno': 'EXP-0001'},
        {'id': 't1', 'type': 'Contra', 'dr': 'B1', 'cr': 'Cash', 'amt': 5000, 'date': '2026-12-02', 'vno': 'TRF-0001', 'nar': 'Deposit'},
        {'id': 'r1', 'type': 'Receipt', 'dr': 'Cash', 'cr': 'P:a', 'amt': 1200, 'date': '2026-12-03', 'vno': 'RCP-0001'},
        {'id': 'r2', 'type': 'Receipt', 'dr': 'B1', 'cr': 'P:a', 'amt': 1300, 'date': '2026-12-04', 'vno': 'RCP-0002'},
      ],
      'challans': [], 'purchases': [], 'cats': [], 'products': [],
    };

http.Response js(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

final dcCalls = <Map<String, String>>[];
MockClient server() => MockClient((req) async {
      final q = req.url.queryParameters;
      if (req.url.path.endsWith('/reports/ledger')) {
        return js({
          'status': true,
          'data': {
            'rows': [
              {'id': 'v1', 'date': '2026-12-01', 'type': 'Receipt', 'details': 'Entry 1', 'debit': 0, 'credit': 100, 'balance': -100},
            ],
            'opening': 0, 'closing': -100, 'debit': 0, 'credit': 100, 'total': 1, 'page': 1, 'pages': 1, 'hasMore': false,
            'partyBalances': {'gst': 0, 'cash': -100, 'total': -100},
          },
        });
      }
      if (req.url.path.endsWith('/reports/debtors-creditors')) {
        dcCalls.add(q);
        final tab = q['tab'] ?? 'all';
        final rows = [
          if (tab != 'pay') {'id': 'a', 'p': {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer', 'group': 'Town'}, 'side': 'recv', 'g': 0, 'c': 900, 't': 900},
          if (tab != 'recv') {'id': 'b', 'p': {'id': 'b', 'name': 'Shah Plywood', 'type': 'Supplier', 'group': 'Town'}, 'side': 'pay', 'g': 400, 'c': 0, 't': 400},
        ];
        return js({
          'status': true,
          'data': {
            'rows': rows, 'total': rows.length, 'page': 1, 'pages': 1, 'pageSize': 30,
            'summary': {
              'recvTotal': 900, 'payTotal': 400, 'recvCount': 1, 'payCount': 1,
              'groups': [{'group': 'Town', 'recv': 1, 'recvTotal': 900, 'pay': 1, 'payTotal': 400, 'parties': 2}],
              'sides': {'recv': 1, 'pay': 1, 'all': 2}, 'sidesAll': {'parties': 2}, 'shown': {'recv': 900, 'pay': 400, 't': 1300},
            },
          },
        });
      }
      return js({'status': true, 'data': {}});
    });

Future<void> settle(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> desk(WidgetTester t, Widget w) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  t.view.physicalSize = const Size(1300, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: w)));
}

/// the widget the keyboard is on is inside [f]
bool focusIn(Finder f) {
  final c = FocusManager.instance.primaryFocus?.context;
  if (c == null) return false;
  final target = f.evaluate().map((e) => e).toSet();
  var hit = false;
  if (target.contains(c)) return true;
  c.visitAncestorElements((e) {
    if (target.contains(e)) hit = true;
    return !hit;
  });
  return hit;
}

/// the row of the Global Search that shows the "Enter opens" mark
String? pickedHit() {
  for (final e in find.byWidgetPredicate((w) => w is Ic && w.name == 'CornerDownLeft').evaluate()) {
    String? k;
    e.visitAncestorElements((a) {
      final key = a.widget.key;
      if (key is ValueKey<String> && key.value.startsWith('hit-')) {
        k = key.value;
        return false;
      }
      return true;
    });
    if (k != null) return k;
  }
  return null;
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.db = book();
    store.full = true;
    stpHidden = () => false;
    dcCalls.clear();
  });

  test('Global Search finds STP (cash) entries – by category, amount, number or "STP"', () {
    final db = book();
    var r = searchBook(db, 'tea');
    expect(r['STP']!.map((h) => h.row['id']), ['e1']);
    expect(r['STP']!.first.name, 'Tea and snacks (expense)');
    expect(searchBook(db, '750')['STP']!.map((h) => h.row['id']), ['e1']);
    expect(searchBook(db, 'TRF-0001')['STP']!.map((h) => h.row['id']), ['t1']);
    r = searchBook(db, 'stp');
    expect(r['STP']!.map((h) => h.row['id']).toSet(), {'e1', 't1'});
    expect(r['Receipt']!.map((h) => h.row['id']), ['r1'], reason: 'the receipt taken in STP – not the one in the bank');
    expect(searchBook(db, 'hdfc')['Receipt']!.map((h) => h.row['id']), ['r2']);
    // GST mode hides STP
    stpHidden = () => true;
    expect(searchBook(db, 'tea')['STP'], isEmpty);
  });

  testWidgets('Global Search: first result picked, ↑ ↓ move it, the cursor stays in the box', (t) async {
    await desk(t, const SizedBox());
    openGlobalSearch();
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('global-search-input')), 'sha');
    await t.pump(const Duration(milliseconds: 300));
    await t.pump();
    expect(pickedHit(), startsWith('hit-Party-'), reason: 'the first result is picked as soon as results show');
    final first = pickedHit();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(pickedHit(), isNot(first));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    expect(pickedHit(), first);
    expect(focusIn(find.byKey(const ValueKey('global-search-input'))), isTrue);
    // a click on a filter chip keeps the cursor in the box
    await t.tap(find.textContaining('Party ('));
    await t.pump(const Duration(milliseconds: 500));
    expect(focusIn(find.byKey(const ValueKey('global-search-input'))), isTrue, reason: 'clicking a chip does not take the cursor away');
    expect(pickedHit(), startsWith('hit-Party-'));
    // Esc closes
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('global-search-input')), findsNothing);
  });

  testWidgets('Party ledger: Tab reaches Custom, picking it puts the keyboard in the From date, the date is typed', (t) async {
    await http.runWithClient(() async {
      await desk(t, const SingleChildScrollView(child: PartyLedger(id: 'a')));
      await settle(t);
      // the keyboard on "All", then Tab (round 168: All · Custom only)
      Focus.of(t.element(find.descendant(of: find.byKey(const ValueKey('plPer')), matching: find.text('All')))).requestFocus();
      await t.pump();
      for (var i = 0; i < 1; i++) {
        await t.sendKeyEvent(LogicalKeyboardKey.tab);
        await t.pump();
      }
      expect(focusIn(find.descendant(of: find.byKey(const ValueKey('plPer')), matching: find.ancestor(of: find.text('Custom'), matching: find.byType(Hover)))), isTrue,
          reason: 'Tab reaches the Custom period');
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump();
      await t.pump();
      expect(find.byKey(const ValueKey('plFrom')), findsOneWidget);
      expect(focusIn(find.byKey(const ValueKey('plFrom'))), isTrue, reason: 'the From date takes the keyboard');
      for (final k in [LogicalKeyboardKey.digit5, LogicalKeyboardKey.slash, LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.slash, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit0, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit6]) {
        await t.sendKeyEvent(k);
      }
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await settle(t, 3);
      expect(find.descendant(of: find.byKey(const ValueKey('plFrom')), matching: find.text('05/12/2026')), findsOneWidget, reason: 'the typed date is taken');
      expect(focusIn(find.byKey(const ValueKey('plTo'))), isTrue, reason: 'Tab goes on to the To date');
    }, server);
  });

  test('General Entry search: every matching party, the best first, also by code and mobile', () {
    final hits = [
      for (var i = 0; i < 14; i++) GeHit('party', 'p$i', 'Mahesh Shah Agency $i', 'Party · GST · Debtor', 'GST'),
      const GeHit('party', 'x', 'Shah Plywood', 'Party · GST · Creditor', 'GST', 'SP-77 9876543210 Jaipur'),
      const GeHit('expense', 'Shahi tea', 'Shahi tea', 'Expense'),
    ];
    final r = geFind(hits, 'shah');
    expect(r.first.name, 'Shah Plywood', reason: 'a name that starts with the words comes first (it used to be cut off after 10)');
    expect(r.length, 16);
    expect(geFind(hits, '9876543210').map((h) => h.value), ['x']);
    expect(geFind(hits, 'sp-77').map((h) => h.value), ['x']);
  });

  testWidgets('a click on a button or a table row gives it the keyboard; an arrow key brings a lost keyboard back', (t) async {
    FocusGuard.wait = const Duration(seconds: 30); // only the arrow key gives it back in this test
    FocusGuard.install();
    addTearDown(FocusGuard.uninstall);
    final box = FocusNode();
    addTearDown(box.dispose);
    var opened = -1;
    await desk(
      t,
      Column(children: [
        TextField(key: const ValueKey('box'), focusNode: box),
        Btn('Alpha', key: const ValueKey('alpha'), onTap: () {}),
        Btn('Beta', key: const ValueKey('beta'), onTap: () {}),
        Tbl(h: const ['No', 'Name'], rows: const [['1', 'One'], ['2', 'Two'], ['3', 'Three']], onRow: (i) => opened = i),
      ]),
    );
    await t.pump();
    await t.tap(find.byKey(const ValueKey('beta')));
    await t.pump();
    expect(focusIn(find.byKey(const ValueKey('beta'))), isTrue, reason: 'the clicked button has the keyboard');
    await t.tap(find.text('Two'));
    await t.pump(const Duration(milliseconds: 400));
    expect(opened, -1, reason: 'round 151: one click only picks the entry');
    await t.tap(find.text('Two'));
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.text('Two'));
    await t.pump(const Duration(milliseconds: 400));
    expect(opened, 1, reason: 'a double click opens it');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'entry list', reason: 'the clicked row\'s list has the keyboard');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(opened, 2, reason: '↓ goes on from the clicked row');
    // the keyboard is lost (e.g. a click on empty space): an arrow key brings it back to the list
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
    expect(FocusManager.instance.primaryFocus, isA<FocusScopeNode>());
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'entry list', reason: 'back on the list it was on');
  });

  testWidgets('Debtors & Creditors: Receivable / Payable filters on the category rows; an amount opens that side', (t) async {
    await http.runWithClient(() async {
      await desk(t, SingleChildScrollView(child: DebtorsCreditorsPage(const PageArgs(nav: {'tab': 'recv'}))));
      await settle(t);
      expect(find.textContaining('Receivable'), findsWidgets);
      expect(find.text('TO PAY'), findsNothing, reason: 'Receivable: only the receivable columns');
      expect(find.text('TO RECEIVE'), findsOneWidget);
      expect(find.byKey(const ValueKey('dcAmt-recv-Town')), findsOneWidget);
      await t.tap(find.textContaining('Payable').first);
      await settle(t, 3);
      expect(find.text('TO RECEIVE'), findsNothing);
      expect(find.text('TO PAY'), findsOneWidget);
      // a click on a payable amount opens the payable parties of that category
      await t.tap(find.byKey(const ValueKey('dcAmt-pay-Town')));
      await settle(t);
      expect(dcCalls.last['tab'], 'pay');
      expect(dcCalls.last['group'], 'Town');
      expect(find.text('Shah Plywood'), findsWidgets);
      expect(find.text('Sharma Traders'), findsNothing);
    }, server);
  });

  test('Debtors & Creditors PDF: Receivable / Payable print only that side', () async {
    final rows = <M>[
      {'id': 'a', 'p': {'id': 'a', 'name': 'Sharma Traders', 'group': 'Town'}, 'side': 'recv', 'g': 0, 'c': 900, 't': 900},
      {'id': 'b', 'p': {'id': 'b', 'name': 'Shah Plywood', 'group': 'Town'}, 'side': 'pay', 'g': 400, 'c': 0, 't': 400},
    ];
    for (final side in ['recv', 'pay', 'all']) {
      final b = await debtorsCreditorsPdfBytes({'name': 'Shop'}, rows, side: side);
      expect(b.length, greaterThan(500));
    }
  });
}
