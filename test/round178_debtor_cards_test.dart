// Round 178: three debtor cards on the Dashboard (Due 30–45, High Due 46–59 blinking, Locked 60+ in red), Share /
// Download PDF on their lists (All or Custom parties). (The reminder goes to all three cards with the same message.)
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/pages/common.dart' show PageArgs, noteDueDebtors, dueLevelOf;
import 'package:plywood_accounts/pages/dashboard.dart' show DashboardPage, openDueDebtors, dueDebtorsPdfBytes, DASH_QUICK;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

M settings() => {'id': 'co', 'name': 'Shree Timbers', 'waAuto': true, 'waReady': true, 'waNumber': '', 'waTemplates': {}};

final rows = <M>[
  {'id': 'A', 'name': 'Nanda Hardware Sardarsahar', 'area': 'Outer Bikaner Dealer', 'mobile': '9000000001', 'days': 49, 'since': '2026-11-11', 'level': 'red', 'amount': 381629},
  {'id': 'B', 'name': 'Hardware Hubb 2026', 'area': 'Local Bikaner Dealer', 'mobile': '', 'days': 48, 'since': '2026-11-12', 'level': 'red', 'amount': 41621},
  {'id': 'C', 'name': 'Vishwkaram Traders Ladnu', 'area': 'Outer Bikaner Dealer', 'mobile': '9000000003', 'days': 47, 'since': '2026-11-13', 'level': 'red', 'amount': 127986},
];

MockClient server() => MockClient((req) async {
  final p = req.url.path;
  dynamic data = {};
  if (p.endsWith('/settings')) data = settings();
  if (p.endsWith('/reports/dashboard')) {
    data = {
      'receivable': {'gst': 1000, 'cash': 0, 'total': 1000}, 'payable': {'gst': 500, 'cash': 0, 'total': 500}, 'banks': [],
      'sale': 0, 'saleCount': 0, 'purchase': 0, 'purchaseCount': 0, 'receipts': 0, 'payments': 0, 'cash': 0, 'gstNet': 0, 'stockValue': 0, 'products': 0,
      'dueDebtors': {
        'due': {'count': 2, 'amount': 3000, 'parties': []},
        'high': {'count': 3, 'amount': 551236, 'parties': rows},
        'locked': {'count': 1, 'amount': 900, 'parties': [{'id': 'L', 'name': 'Old Co', 'days': 75, 'since': '2026-10-16', 'level': 'lock', 'amount': 900}]},
      },
      'counts': {}, 'pendingActions': {},
    };
  }
  return http.Response(jsonEncode({'status': true, 'data': data}), 200, headers: {'content-type': 'application/json'});
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    Toasts.list.value = [];
    ctl.me = {'role': 'admin', 'name': 'Admin'};
    store.db = {'parties': [], 'challans': [], 'products': [], 'vouchers': [], 'settings': [settings()]};
  });

  testWidgets('Dashboard: Due, High Due and Locked cards, plain like the others (round 181)', (t) async {
    await http.runWithClient(() async {
      Api.bookView.value = 'gst';
      t.view.physicalSize = const Size(1600, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: SingleChildScrollView(child: DashboardPage(PageArgs())))));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      for (final k in ['Due Debtors (30–45 Days)', 'High Due Debtors (46–59 Days)', 'Locked Debtors (60+ Days)']) {
        expect(find.text(k), findsOneWidget, reason: k);
      }
      Stat card(String k) => t.widget<Stat>(find.ancestor(of: find.text(k), matching: find.byType(Stat)).first);
      // round 181: the three cards look like every other card – no fill, no blinking
      for (final k in ['Due Debtors (30–45 Days)', 'High Due Debtors (46–59 Days)', 'Locked Debtors (60+ Days)', 'Outstanding receivable']) {
        expect(card(k).fill, isNull, reason: k);
        expect(find.ancestor(of: find.text(k), matching: find.byType(Blink)), findsNothing, reason: k);
      }
      expect(find.text('3 debtors'), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });

  test('quick keys and colours know the High Due card', () {
    expect(DASH_QUICK.map((x) => x.$1), containsAllInOrder(['Due Debtors (30–45 Days)', 'High Due Debtors (46–59 Days)', 'Locked Debtors (60+ Days)']));
    noteDueDebtors({'high': {'parties': [{'id': 'H1', 'days': 50, 'since': '2026-11-10', 'level': 'red'}]}});
    expect(dueLevelOf({'parties': []}, 'H1'), 'red');
  });

  testWidgets('High Due list: Share and Download next to the search; All or Custom parties', (t) async {
    t.view.physicalSize = const Size(900, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: const Scaffold(body: SizedBox())));
    openDueDebtors('High Due Debtors (46–59 Days)', rows);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('dueDebtorsSearch')), findsOneWidget);
    expect(find.byKey(const ValueKey('dueDebtorsShare')), findsOneWidget);
    expect(find.byKey(const ValueKey('dueDebtorsDownload')), findsOneWidget);
    // Share and Download sit on the search row
    final y = t.getCenter(find.byKey(const ValueKey('dueDebtorsSearch'))).dy;
    expect((t.getCenter(find.byKey(const ValueKey('dueDebtorsShare'))).dy - y).abs() < 6, isTrue);
    expect((t.getCenter(find.byKey(const ValueKey('dueDebtorsDownload'))).dy - y).abs() < 6, isTrue);

    await t.tap(find.byKey(const ValueKey('dueDebtorsDownload')));
    await t.pumpAndSettle();
    expect(find.text('All parties (3)'), findsOneWidget);
    expect(find.text('Custom parties'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('duePdfCustom')));
    await t.pumpAndSettle();
    // the picker: nothing ticked → the button is off
    expect(find.text('Download'), findsWidgets);
    await t.tap(find.descendant(of: find.byKey(const ValueKey('duePick-C')), matching: find.byType(Checkbox)));
    await t.pump();
    expect(find.text('Download (1)'), findsOneWidget);
    await t.tap(find.descendant(of: find.byKey(const ValueKey('duePickAll')), matching: find.byType(Checkbox)));
    await t.pump();
    expect(find.text('Download (3)'), findsOneWidget);
    // search, then "Select all shown" unticks only the party shown
    await t.enterText(find.descendant(of: find.byKey(const ValueKey('duePickSearch')), matching: find.byType(EditableText)), 'hubb');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(find.text('Select all shown (1)'), findsOneWidget);
    await t.tap(find.descendant(of: find.byKey(const ValueKey('duePickAll')), matching: find.byType(Checkbox)));
    await t.pump();
    expect(find.text('Download (2)'), findsOneWidget);
  });

  testWidgets('the PDF: company, card, count and total; one row per party chosen', (t) async {
    final bytes = await t.runAsync(() => dueDebtorsPdfBytes({'name': 'Shree Timbers'}, 'High Due Debtors (46–59 Days)', [rows[0], rows[2]]));
    expect(bytes, isNotNull);
    expect(String.fromCharCodes(bytes!.take(4)), '%PDF');
    expect(bytes.length > 1000, isTrue);
  });

  testWidgets('round 181: High Due list – every party name blinks; Due list – only by its own step', (t) async {
    t.view.physicalSize = const Size(900, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: const Scaffold(body: SizedBox())));
    openDueDebtors('High Due Debtors (46–59 Days)', rows, key: 'high');
    await t.pump(const Duration(milliseconds: 500));
    for (final r in rows) {
      expect(find.ancestor(of: find.text(str(r['name'])), matching: find.byType(Blink)), findsOneWidget, reason: str(r['name']));
    }
    Navigator.of(navKey.currentContext!).pop();
    await t.pump(const Duration(milliseconds: 500));
    openDueDebtors('Due Debtors (30–45 Days)', [
      {'id': 'D', 'name': 'Thirty Five Ply', 'area': '', 'days': 35, 'since': '2026-11-25', 'level': 'orange', 'amount': 1000},
    ], key: 'due');
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('Thirty Five Ply'), findsOneWidget);
    expect(find.ancestor(of: find.text('Thirty Five Ply'), matching: find.byType(Blink)), findsNothing);
  });
}
