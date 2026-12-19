// Round 142: lists keep their place.
//  • Ledger: a refresh (a change anywhere, the 30-second check, the live connection) keeps the list where it is
//  • Challans › Pending approval: approving a challan keeps the list where it is
//  • Approvals › Edit (Payment): a new supplier keeps the payment method / bank and the amount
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
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/extra_pages.dart' show LedgerPage;
import 'package:plywood_accounts/pages/challans.dart' show ChallanList;
import 'package:plywood_accounts/pages/payments.dart' show PaymentForm;
import 'package:plywood_accounts/pages/party_picker.dart' show PartyBox;
import 'package:plywood_accounts/ui/focus_guard.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

M book() => {
      'parties': [
        {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer'},
      ],
      'settings': [
        {'id': 'co', 'name': 'Shop', 'godowns': [{'id': 'G1', 'name': 'Main'}], 'banks': []},
      ],
      'vouchers': [], 'challans': [], 'purchases': [], 'cats': [], 'products': [],
    };

http.Response js(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

int ledgerCalls = 0, ledgerNew = 0;
MockClient server() => MockClient((req) async {
      final q = req.url.queryParameters;
      if (req.url.path.endsWith('/reports/ledger')) {
        ledgerCalls++;
        final size = int.tryParse(q['pageSize'] ?? '') ?? 50;
        return js({
          'status': true,
          'data': {
            'rows': [
              for (var i = ledgerNew; i < size + ledgerNew; i++)
                {'id': 'v$i', 'date': '2026-11-${(i % 28 + 1).toString().padLeft(2, '0')}', 'type': 'Receipt', 'details': 'Entry $i', 'debit': 100 + i, 'credit': 0, 'balance': 100.0 * i},
            ],
            'opening': 0, 'closing': 5000, 'debit': 5000, 'credit': 0, 'total': 200, 'page': 1, 'pages': 4, 'hasMore': true,
          },
        });
      }
      return js({'status': true, 'data': {}});
    });

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    ledgerCalls = 0;
    ledgerNew = 0;
    KeepPlace.restored = 0;
  });

  testWidgets('Ledger (desktop): a refresh keeps the list where it was scrolled to', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    Pager.globalSize = () => 50;
    FocusGuard.wait = const Duration(milliseconds: 50);
    FocusGuard.install();
    addTearDown(() {
      FocusGuard.uninstall();
      debugDefaultTargetPlatformOverride = null;
    });
    await http.runWithClient(() async {
      store.db = book();
      t.view.physicalSize = const Size(1300, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final sc = ScrollController();
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: SingleChildScrollView(controller: sc, child: LedgerPage(const PageArgs(nav: {'acct': 'P:a'})))),
      ));
      for (var i = 0; i < 10; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Entry 49'), findsOneWidget);
      expect(sc.position.maxScrollExtent, greaterThan(1500));
      // the user scrolls down with the mouse wheel
      sc.jumpTo(1400);
      await t.pump(const Duration(milliseconds: 300));
      final calls = ledgerCalls;
      // a change somewhere (another user's entry, the 30-second check …): the ledger loads again
      store.emitDataChanged(true);
      for (var i = 0; i < 10; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(ledgerCalls, greaterThan(calls), reason: 'the ledger was loaded again');
      expect(sc.offset, closeTo(1400, 2), reason: 'the list stays where it was');
    }, server);
  });

  testWidgets('Pending approval (phone): a challan approved far down the list – the list stays where it was', (t) async {
    pendingRows = [for (var i = 0; i < 30; i++) challanRow(i)];
    await http.runWithClient(() async {
      store.db = {...book(), 'challans': [for (final r in pendingRows) {...r}]};
      t.view.physicalSize = const Size(400, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final sc = ScrollController();
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: SingleChildScrollView(controller: sc, child: const ChallanList())),
      ));
      await settle(t);
      // scroll down: the next pages load
      for (var k = 0; k < 6; k++) {
        sc.jumpTo(sc.position.maxScrollExtent);
        await settle(t, 4);
      }
      expect(find.text('CH-971', findRichText: true), findsWidgets, reason: 'all 3 pages are in');
      sc.jumpTo(sc.position.maxScrollExtent * .6);
      await t.pump();
      final at = sc.offset;
      final top = firstOnScreen(t);
      // approve one challan above the screen (as the Approve button does): it leaves Pending, the list loads again
      final gone = pendingRows.removeAt(3);
      store.db = {...store.db!, 'challans': [for (final r in maps(store.db!['challans'])) r['id'] == gone['id'] ? {...r, 'status': 'Approved'} : r]};
      store.emitDataChanged(true);
      await settle(t);
      debugPrint('offset before $at after ${sc.offset}; top before $top after ${firstOnScreen(t)}');
      expect(sc.offset, greaterThan(at * .5), reason: 'not back at the top');
      expect(firstOnScreen(t), top, reason: 'the same challan is still at the top of the screen');
    }, challanServer);
  });

  Future<ScrollController> openLedger(WidgetTester t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    Pager.globalSize = () => 50;
    FocusGuard.wait = const Duration(milliseconds: 50);
    FocusGuard.install();
    addTearDown(() {
      FocusGuard.uninstall();
      debugDefaultTargetPlatformOverride = null;
    });
    store.db = book();
    t.view.physicalSize = const Size(1300, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final sc = ScrollController();
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: SingleChildScrollView(controller: sc, child: LedgerPage(const PageArgs(nav: {'acct': 'P:a'})))),
    ));
    await settle(t);
    return sc;
  }

  /// the top of the row with this text on the screen
  double rowTop(WidgetTester t, String text) => t.getTopLeft(find.text(text)).dy;

  testWidgets('Ledger (desktop): a new entry at the top – the entry on the screen stays where it is', (t) async {
    await http.runWithClient(() async {
      final sc = await openLedger(t);
      sc.jumpTo(1400);
      await t.pump(const Duration(milliseconds: 300));
      final seen = find.textContaining('Entry ').evaluate().map((e) => (e.widget as Text).data!).toList();
      // an entry on the screen
      final mid = seen.firstWhere((x) {
        final y = rowTop(t, x);
        return y > 300 && y < 600;
      });
      final y0 = rowTop(t, mid);
      ledgerNew = 1; // another user adds an entry: every row moves one place down
      store.emitDataChanged(true);
      await settle(t);
      expect(find.text(mid), findsOneWidget);
      expect(rowTop(t, mid), closeTo(y0, 1), reason: '$mid stays at the same place on the screen');
      expect(KeepPlace.restored, greaterThan(0));
    }, server);
  });

  testWidgets('Ledger (desktop): the keyboard comes back to the list (app back in front, pop-up closed) – the page does not move', (t) async {
    await http.runWithClient(() async {
      final sc = await openLedger(t);
      final list = FocusManager.instance.primaryFocus;
      expect(list?.debugLabel, 'entry list', reason: 'the list has the keyboard (round 138)');
      // the user scrolls down with the mouse wheel
      sc.jumpTo(1400);
      await t.pump(const Duration(milliseconds: 300));
      // the keyboard leaves (another window, a pop-up) and comes back
      list!.unfocus();
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      await t.pump(const Duration(milliseconds: 200));
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'entry list', reason: 'given back to the list');
      expect(sc.offset, closeTo(1400, 2), reason: 'the page stays where it was (it went back to the first entry)');
      // ↓ goes on from an entry on the screen, not from the top
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump(const Duration(milliseconds: 300));
      expect(sc.offset, closeTo(1400, 60), reason: 'the arrow moves from where the user is');
    }, server);
  });

  testWidgets('KeepPlace: the list shows its loader for a moment – the place comes back with the rows', (t) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var ids = [for (var i = 0; i < 60; i++) 'r$i'];
    late StateSetter set;
    final sc = ScrollController();
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          controller: sc,
          child: StatefulBuilder(builder: (c, s) {
            set = s;
            return KeepPlace(
              view: 'v',
              ids: ids,
              child: Column(children: [
                if (ids.isEmpty) const SizedBox(height: 120, child: Text('loading')),
                for (final id in ids) RowMark(id: id, child: SizedBox(height: 50, child: Text(id))),
              ]),
            );
          }),
        ),
      ),
    ));
    sc.jumpTo(1000); // r20 at the top
    await t.pump();
    final y0 = t.getTopLeft(find.text('r25')).dy;
    set(() => ids = []);
    await t.pump();
    expect(sc.offset, 0, reason: 'only the loader: nothing to scroll');
    set(() => ids = ['new1', 'new2', for (var i = 0; i < 60; i++) if (i != 20) 'r$i']);
    await t.pump();
    await t.pump();
    expect(t.getTopLeft(find.text('r21')).dy, closeTo(y0 - 200, 1), reason: 'r20 is gone: r21 stays where it was (r21 was 50 px under r20 … r25 at y0)');
  });

  testWidgets('Approvals › Edit payment: a new supplier keeps the payment method, the bank and the amount', (t) async {
    store.db = {
      ...book(),
      'parties': [
        {'id': 'b', 'name': 'Greenply', 'type': 'Supplier'},
        {'id': 'c', 'name': 'Century Ply', 'type': 'Supplier'},
      ],
      'settings': [
        {'id': 'co', 'name': 'Shop', 'godowns': [{'id': 'G1', 'name': 'Main'}], 'banks': [{'id': 'HDFC', 'name': 'HDFC Bank'}]},
      ],
    };
    store.full = true;
    addTearDown(() => store.full = false);
    t.view.physicalSize = const Size(1300, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: PaymentForm(init: {
            'party': 'b',
            'date': '2026-12-10',
            'against': 'ACC',
            'bill': 'CASH',
            'rows': [<String, dynamic>{'m': 'HDFC', 'amt': '5000'}],
            'chq': '',
            'note': 'Part payment',
          }, done: () {}),
        ),
      ),
    ));
    await t.pump();
    expect(find.text('HDFC Bank'), findsWidgets);
    t.widget<PartyBox>(find.byType(PartyBox)).c('c');
    await t.pump();
    expect(t.widget<PartyBox>(find.byType(PartyBox)).v, 'c', reason: 'the supplier changed');
    expect(find.text('HDFC Bank'), findsWidgets, reason: 'the bank is still picked');
    expect(find.widgetWithText(TextField, '5000'), findsWidgets, reason: 'the amount is kept');
    expect(find.widgetWithText(TextField, 'Part payment'), findsWidgets, reason: 'the note is kept');
  });
}

// ── Challans › Pending approval ──
List<M> pendingRows = [];
M challanRow(int i) => {
      'id': 'c$i', 'no': 'CH-${1000 - i}', 'date': '2026-11-20', 'party': 'a', 'partyName': 'Sharma Traders', 'bill': 'GST',
      'status': 'Pending', 'items': [], 'total': 1000 + i, 'paid': 0, 'due': 0, 'profit': 0, 'by': 'Manager',
    };
MockClient challanServer() => MockClient((req) async {
      final q = req.url.queryParameters;
      if (req.url.path.endsWith('/api/challans')) {
        final st = q['status'] ?? '';
        final all = st == 'Pending' || st.isEmpty ? pendingRows : <M>[];
        final p = int.tryParse(q['page'] ?? '1') ?? 1, ps = int.tryParse(q['pageSize'] ?? '10') ?? 10;
        final rows = all.skip((p - 1) * ps).take(ps).toList();
        return js({
          'status': true,
          'data': rows,
          'total': all.length, 'page': p, 'pageSize': ps, 'pages': (all.length / ps).ceil(),
          'summary': {'pending': pendingRows.length, 'approved': 0, 'all': pendingRows.length, 'deleted': 0},
        });
      }
      return js({'status': true, 'data': []});
    });

Future<void> settle(WidgetTester t, [int n = 10]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// the challan number shown highest on the screen
String firstOnScreen(WidgetTester t) {
  String? best;
  var y = double.infinity;
  for (final e in find.textContaining('CH-', findRichText: true).evaluate()) {
    final b = e.renderObject as RenderBox?;
    if (b == null || !b.attached) continue;
    final dy = b.localToGlobal(Offset.zero).dy;
    if (dy >= 0 && dy < y) {
      y = dy;
      best = (e.widget is RichText) ? (e.widget as RichText).text.toPlainText() : null;
    }
  }
  return best ?? '';
}
