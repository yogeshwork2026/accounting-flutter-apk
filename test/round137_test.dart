// Round 137: General Entry STP → GST for the same party, Due Debtors search, Debtors & Creditors colours from the
// Dashboard's Due / Locked Debtors.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/pages/common.dart' show dueLevelOf, noteDueDebtors, dueName;
import 'package:plywood_accounts/pages/dashboard.dart' show openDueDebtors;
import 'package:plywood_accounts/pages/transfers.dart' show geJAccKey;
import 'package:plywood_accounts/app/ctl.dart' show navKey;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

M db() => {'parties': [], 'challans': [], 'vouchers': [], 'products': [], 'settings': []};

void main() {
  test("a party's STP and GST are two ledgers in a General Entry", () {
    expect(geJAccKey({'kind': 'party', 'to': 'a', 'bill': 'CASH'}) == geJAccKey({'kind': 'party', 'to': 'a', 'bill': 'GST'}), isFalse);
    expect(geJAccKey({'kind': 'party', 'to': 'a', 'bill': 'GST'}) == geJAccKey({'kind': 'party', 'to': 'a', 'bill': 'GST'}), isTrue);
  });

  testWidgets('Debtors & Creditors: no step in the row → the Dashboard list colours the name', (t) async {
    noteDueDebtors({
      'due': {'parties': [{'id': 'N1', 'name': 'Nanda Hardware', 'days': 37, 'since': '2026-11-10', 'level': 'orange'}]},
      'locked': {'parties': [{'id': 'L1', 'name': 'Old Co', 'days': 63, 'since': '2026-10-15', 'level': 'lock'}]},
    });
    expect(dueLevelOf(db(), 'N1', {'id': 'N1'}), 'orange');
    expect(dueLevelOf(db(), 'L1'), 'lock');
    expect(dueLevelOf(db(), 'X9'), '');
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: dueName(db(), 'L1', 'Old Co', row: {'id': 'L1'}))));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Locked'), findsOneWidget);
  });

  testWidgets('Due Debtors: the search box finds a party by name', (t) async {
    t.view.physicalSize = const Size(900, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: const Scaffold(body: SizedBox())));
    openDueDebtors('Due Debtors (30 & 40 Days)', [
      {'id': 'A', 'name': 'Nanda Hardware Sardarsahar', 'area': 'Outer Bikaner Dealer', 'days': 37, 'since': '2026-11-10', 'level': 'orange', 'amount': 449387},
      {'id': 'B', 'name': 'Jai Bhawani Fine Furniture', 'area': 'Local Bikaner Dealer', 'days': 37, 'since': '2026-11-10', 'level': 'orange', 'amount': 32311},
    ]);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('dueDebtorsSearch')), findsOneWidget);
    expect(find.text('Jai Bhawani Fine Furniture'), findsOneWidget);
    await t.enterText(find.descendant(of: find.byKey(const ValueKey('dueDebtorsSearch')), matching: find.byType(EditableText)), 'nanda');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(find.text('Nanda Hardware Sardarsahar'), findsOneWidget);
    expect(find.text('Jai Bhawani Fine Furniture'), findsNothing);
  });
}
