// Round 117: after sign-in / a GST ⇄ STP switch only the masters come first (the Dashboard opens at once); the whole
// book comes in the background, pages that need it wait for it on their own, and a save waits for it.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/pages/common.dart' show NeedsBook;
import 'package:plywood_accounts/pages/challans.dart' show ChallanList;
import 'package:plywood_accounts/pages/kanakku.dart' show PartyKpis;
import 'package:plywood_accounts/pages/registry.dart' show bookFree;
import 'package:plywood_accounts/ui/theme.dart';

M masters() => {
  'part': 'masters',
  'parties': [
    {'id': 'P1', 'name': 'Party 1', 'type': 'Customer'},
  ],
  'cats': [], 'products': [], 'users': [], 'purchases': [], 'quotes': [], 'challans': [], 'vouchers': [], 'logs': [],
  'settings': [
    {'id': 'co', 'name': 'Shop'},
  ],
};
M whole() => {
  ...masters()..remove('part'),
  'challans': [
    for (var i = 0; i < 20; i++) {'id': 'c$i', 'no': 'CH-$i', 'date': '2026-11-01', 'partyId': 'P1', 'items': [], 'total': 100},
  ],
};

http.Response js(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

final asked = <Uri>[];
Completer<void>? holdWhole;
MockClient server() => MockClient((req) async {
  asked.add(req.url);
  if (req.url.path.endsWith('/api/challans')) {
    return js({
      'status': true,
      'data': [
        {'id': 'c1', 'no': 'GST-26-0001', 'date': '2026-10-01', 'party': 'P1', 'partyName': 'Party 1', 'bill': 'GST', 'status': 'Approved', 'stp': 500, 'items': [{'pid': 'x', 'qty': 1, 'rate': 1000, 'gst': 18}], 'total': 1180, 'paid': 1180, 'due': 0, 'profit': 0, 'stpPaid': 200, 'dueDays': 41, 'dueSince': '2026-10-01'},
      ],
      'total': 1, 'page': 1, 'pageSize': 10, 'pages': 1,
      'summary': {'pending': 0, 'approved': 1, 'all': 1, 'deleted': 0},
    });
  }
  if (req.url.path.endsWith('/api/data')) {
    if (req.url.queryParameters['part'] == 'masters') return js({'status': true, 'data': masters()});
    while (holdWhole != null && !holdWhole!.isCompleted) {
      await Future.delayed(const Duration(milliseconds: 5));
    }
    return js({'status': true, 'data': whole()});
  }
  return js({'status': true, 'data': {}});
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    asked.clear();
    holdWhole = null;
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.clear();
  });

  test('sign-in: the masters come first (screen opens), the whole book follows in the background', () async {
    holdWhole = Completer();
    await http.runWithClient(() async {
      await store.load().timeout(const Duration(seconds: 5));
      expect(store.db, isNotNull, reason: 'the Dashboard can open with the masters');
      expect(store.full, isFalse);
      expect(maps(store.db!['parties']), hasLength(1));
      expect(maps(store.db!['challans']), isEmpty);
      holdWhole!.complete();
      await store.ensureFull().timeout(const Duration(seconds: 5));
      expect(store.full, isTrue);
      expect(maps(store.db!['challans']), hasLength(20));
    }, server);
    final data = asked.where((u) => u.path.endsWith('/api/data')).toList();
    expect(data.first.queryParameters['part'], 'masters');
    expect(data.where((u) => u.queryParameters['part'] == null), hasLength(1), reason: 'the whole book is asked for once');
  });

  test('a load already running is not started a second time', () async {
    await http.runWithClient(() async {
      final a = store.load(), b = store.load();
      expect(identical(a, b), isTrue);
      await a.timeout(const Duration(seconds: 5));
      await store.ensureFull().timeout(const Duration(seconds: 5));
    }, server);
    expect(asked.where((u) => u.path.endsWith('/api/data') && u.queryParameters['part'] == 'masters'), hasLength(1));
  });

  test('a save made before the whole book is in waits for it, then saves on the whole book', () async {
    holdWhole = Completer();
    await http.runWithClient(() async {
      await store.load().timeout(const Duration(seconds: 5));
      expect(store.full, isFalse);
      var sawChallans = -1;
      final s = store.up((d) => sawChallans = maps(d['challans']).length);
      await Future.delayed(const Duration(milliseconds: 30));
      expect(sawChallans, -1, reason: 'the change waits for the whole book');
      holdWhole!.complete();
      await s.timeout(const Duration(seconds: 5));
      expect(sawChallans, 20, reason: 'the change ran on the whole book, so nothing is lost');
    }, server);
  });

  testWidgets('a page that needs the whole book shows its own small loader, then the page', (t) async {
    holdWhole = Completer();
    await t.runAsync(() => http.runWithClient(() async {
          await store.load();
          store.ensureFull(); // round 119: the whole book only comes when asked for (here: the page below asks)
        }, server));
    expect(store.full, isFalse);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: http.runWithClient(() => NeedsBook(builder: (_) => const Text('CHALLANS PAGE')), server)),
    ));
    expect(find.text('Loading entries…'), findsOneWidget);
    expect(find.text('CHALLANS PAGE'), findsNothing);
    await t.runAsync(() async {
      holdWhole!.complete();
      await store.ensureFull();
    });
    await t.pump();
    expect(find.text('CHALLANS PAGE'), findsOneWidget);
  });

  test('round 117: the list pages open without the whole book (only the few pages that still need it wait)', () {
    for (final p in ['Challans', 'Sales', 'Purchases', 'Customer Payments', 'Supplier Payments', 'Expenses', 'Customers', 'Suppliers', 'Products & Stocks', 'Quotations', 'Ledger', 'Receivables']) {
      expect(bookFree, contains(p));
    }
  });

  testWidgets('Challans open with the masters only: the received STP part and the red name come with the row', (t) async {
    t.view.physicalSize = const Size(1600, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    store.db = masters();
    expect(store.full, isFalse);
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: ChallanList(defaultTab: 'approved')))));
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 80)));
      await t.pump();
    }, server);
    expect(find.text('GST-26-0001'), findsWidgets);
    expect(asked.where((u) => u.path.endsWith('/api/data')), isEmpty, reason: 'the list did not wait for the whole book');
    expect(find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').contains('Payment due for 41 days')), findsWidgets, reason: 'red name from the row');
  });

  testWidgets('Debtors cards show the server figures before the whole book is in', (t) async {
    store.db = masters();
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: PartyKpis(db: store.db!, kind: 'Debtor', kpi: const {'parties': 12, 'outer': 2, 'due': 5000, 'dueN': 3, 'adv': 700, 'advN': 1, 'over': 1, 'settled': 8}))));
    expect(find.text('12'), findsOneWidget);
    expect(find.textContaining('5,000'), findsWidgets);
    expect(find.textContaining('700'), findsWidgets);
  });
}
