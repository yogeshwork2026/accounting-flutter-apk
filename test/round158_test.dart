// Round 158: Due Debtors → a party's ledger opens on top of the list; Back goes Ledger → Due Debtors → Dashboard.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl;
import 'package:plywood_accounts/ui/widgets.dart' show navKey;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/logic.dart' show stpHidden;
import 'package:plywood_accounts/pages/dashboard.dart' show openDueDebtors;
import 'package:plywood_accounts/pages/parties.dart' show PartyLedger;
import 'package:plywood_accounts/pages/party_summary.dart' show PartySummary;

import 'package:plywood_accounts/ui/theme.dart';
import 'round156_test.dart' as r156;

// round 160: a Due Debtor opens its Party Summary (the Party Ledger is one tap away there) – the same Back steps
bool ledgerOpen() => find.byType(PartySummary).evaluate().isNotEmpty || find.byType(PartyLedger).evaluate().isNotEmpty;

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.db = r156.book();
    store.full = true;
    stpHidden = () => false;
  });

  for (final phone in [false, true]) {
    testWidgets('Due Debtors → Ledger → Back → Due Debtors → Back → Dashboard (${phone ? 'phone' : 'desktop'})', (t) async {
      Api.bookView.value = 'all';
      await http.runWithClient(() async {
        debugDefaultTargetPlatformOverride = phone ? TargetPlatform.android : TargetPlatform.linux;
        t.view.physicalSize = phone ? const Size(400, 900) : const Size(1300, 1000);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: const Scaffold(body: Text('DASHBOARD'))));
        openDueDebtors('Due Debtors (30 & 40 Days)', [
          {'id': 'a', 'name': 'Sharma Traders', 'area': 'Bikaner', 'days': 37, 'since': '2026-11-10', 'level': 'orange', 'amount': 1500},
        ]);
        await r156.settle(t);
        expect(find.byKey(const ValueKey('dueDebtorsSearch')), findsOneWidget);
        await t.tap(find.text('₹1,500.00').last);
        await t.pump(const Duration(milliseconds: 50));
        if (!ledgerOpen()) await t.tap(find.text('₹1,500.00').last); // desktop: the first click picks the row
        await t.pump(const Duration(milliseconds: 50));
        if (!ledgerOpen()) await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await r156.settle(t);
        expect(ledgerOpen(), isTrue, reason: 'the Party Summary is open');
        expect(find.byType(PartySummary), findsOneWidget);
        // Back 1: the ledger closes, the Due Debtors list is still there
        await navKey.currentState!.maybePop();
        await r156.settle(t);
        expect(ledgerOpen(), isFalse);
        expect(find.byKey(const ValueKey('dueDebtorsSearch')), findsOneWidget, reason: 'back to Due Debtors');
        // Back 2: the list closes → the Dashboard
        await navKey.currentState!.maybePop();
        await r156.settle(t);
        expect(find.byKey(const ValueKey('dueDebtorsSearch')), findsNothing);
        expect(find.text('DASHBOARD'), findsOneWidget);
        await t.pump(const Duration(seconds: 5));
        debugDefaultTargetPlatformOverride = null;
      }, r156.server);
    });
  }
}
