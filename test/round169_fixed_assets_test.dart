// Round 169: Fixed assets – Create fixed asset on the Capital page and from the Create menu (admin only); each asset is
// Dr Fixed asset, Cr Capital, so the server adds it to the assets and Capital goes up by its cost.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl;
import 'package:plywood_accounts/app/shell.dart' show createList;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart' show stpHidden;
import 'package:plywood_accounts/pages/capital.dart';
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

http.Response js(Object body, [int code = 200]) => http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json'});
final puts = <M>[];
var fixed = <M>[];

// the server's figures: 1,000 STP, the fixed assets on top
M capital() {
  final fa = fixed.fold<double>(0, (s, a) => s + n0(a['amt']));
  return {
    'asOn': '2026-12-28', 'name': '', 'other': [], 'fixed': fixed, 'fixedGroups': FA_GROUPS, 'fixedTotal': fa,
    'assets': [
      if (fixed.isNotEmpty) {'key': 'fixed', 'label': 'Fixed assets', 'amt': fa, 'rows': [for (final a in fixed) {'id': a['id'], 'name': '${a['name']} (${a['group']})', 'amt': a['amt']}]},
      {'key': 'cash', 'label': 'STP', 'amt': 1000},
    ],
    'liabilities': [{'key': 'other', 'label': 'Other liabilities', 'amt': 0, 'rows': []}],
    'totalAssets': 1000 + fa, 'totalLiabilities': 0, 'capital': 1000 + fa,
    'year': {'fy': '2026-27', 'from': '2026-04-01', 'profit': 0, 'opening': 1000 + fa, 'hasPrev': false},
  };
}

MockClient server() => MockClient((req) async {
      if (req.url.path.endsWith('/reports/capital')) {
        if (req.method == 'PUT') {
          final b = Map<String, dynamic>.from(jsonDecode(req.body));
          puts.add(b);
          if (b['fixed'] is List) {
            var n = 0;
            fixed = [for (final a in maps(b['fixed'])) {...a, 'id': str(a['id']).isEmpty ? 'fa${++n}' : a['id']}];
          }
        }
        return js({'status': true, 'data': capital()});
      }
      return js({'status': true, 'data': {}});
    });

Future<void> settle(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> show(WidgetTester t, Widget w, {bool phone = false}) async {
  debugDefaultTargetPlatformOverride = phone ? TargetPlatform.android : TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  t.view.physicalSize = phone ? const Size(400, 2400) : const Size(1300, 2000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: w))));
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.db = {'parties': [], 'settings': [{'id': 'co', 'name': 'Shop'}], 'vouchers': [], 'challans': [], 'quotes': [], 'purchases': [], 'cats': [], 'products': []};
    store.full = true;
    stpHidden = () => false;
    puts.clear();
    fixed = [];
    Api.clearCache();
  });

  test('Create menu: Fixed asset for the admin only', () {
    expect(createList({'role': 'admin'}).any((c) => c[0] == 'fixed' && c[1] == 'Fixed asset'), isTrue);
    expect(createList({'role': 'manager', 'perms': []}).any((c) => c[0] == 'fixed'), isFalse);
  });

  for (final phone in [false, true]) {
    testWidgets('Capital page: Create fixed asset → saved, listed, in the assets and Capital goes up (${phone ? 'phone' : 'computer'})', (t) async {
      await http.runWithClient(() async {
        await show(t, const CapitalPage(PageArgs()), phone: phone);
        await settle(t);
        expect(find.text('Fixed assets'), findsWidgets);
        expect(find.textContaining('No fixed assets yet'), findsOneWidget);
        await t.tap(find.byWidgetPredicate((w) => w is Btn && w.tip == 'Create fixed asset'));
        await settle(t);
        expect(find.text('Create fixed asset'), findsWidgets, reason: 'the form title');
        expect(find.text('Capital'), findsWidgets, reason: 'the Dr / Cr preview names Capital');
        await t.enterText(find.descendant(of: find.byKey(const ValueKey('faName')), matching: find.byType(EditableText)), 'Office Furniture');
        await t.pump();
        final amt = find.descendant(of: find.byKey(const ValueKey('faAmt')), matching: find.byType(EditableText));
        await t.enterText(amt, '25000');
        await t.pump();
        expect(find.textContaining('Capital goes up by ₹25,000.00'), findsOneWidget);
        await t.tap(find.widgetWithText(Btn, 'Create').last);
        await settle(t);
        expect(puts.length, 1);
        final l = maps(puts.single['fixed']);
        expect(l.length, 1);
        expect(l.single['name'], 'Office Furniture');
        expect(l.single['group'], 'Furniture & Fixtures');
        expect(n0(l.single['amt']), 25000);
        expect(str(l.single['date']).length, 10, reason: 'today by default');
        expect(find.text('Office Furniture'), findsOneWidget, reason: 'listed on the Fixed assets card');
        expect(find.text('₹26,000.00'), findsWidgets, reason: 'Capital = 1,000 + 25,000');
        expect(t.takeException(), isNull);
        await t.pump(const Duration(seconds: 5));
      }, server);
    });
  }

  testWidgets('Edit keeps the id; Delete sends the list without the asset', (t) async {
    fixed = [
      {'id': 'fa1', 'name': 'Tempo', 'group': 'Vehicles', 'date': '2026-06-01', 'amt': 300000, 'note': ''},
      {'id': 'fa2', 'name': 'Laptop', 'group': 'Computers & Electronics', 'date': '', 'amt': 50000, 'note': ''},
    ];
    await http.runWithClient(() async {
      await show(t, const CapitalPage(PageArgs()));
      await settle(t);
      expect(find.text('Tempo'), findsOneWidget);
      await t.tap(find.byWidgetPredicate((w) => w is Btn && w.tip == 'Edit').first);
      await settle(t);
      expect(find.text('Edit fixed asset'), findsWidgets);
      final amt = find.descendant(of: find.byKey(const ValueKey('faAmt')), matching: find.byType(EditableText));
      await t.enterText(amt, '310000');
      await t.pump();
      await t.tap(find.widgetWithText(Btn, 'Save').last);
      await settle(t);
      final l = maps(puts.last['fixed']);
      expect(l.map((a) => a['id']).toList(), ['fa1', 'fa2']);
      expect(n0(l.first['amt']), 310000);
      await t.tap(find.byWidgetPredicate((w) => w is Btn && w.tip == 'Delete').last);
      await settle(t);
      await t.tap(find.widgetWithText(Btn, 'Delete').last);
      await settle(t);
      expect(maps(puts.last['fixed']).map((a) => a['id']).toList(), ['fa1']);
      expect(find.text('Laptop'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });
}
