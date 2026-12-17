// Round 136: Debtor Aging and Debtors & Creditors – the party name by its due step from the server's row (orange 30,
// red > 40, blinking > 50, "Locked" at 60), every Personal category left out.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/pages/common.dart' show dueName, dueLevelOf;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

M db() => {'parties': [], 'challans': [], 'vouchers': [], 'products': [], 'settings': []};

Future<void> show(WidgetTester t, Widget w) async {
  await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: Center(child: w))));
  await t.pump(const Duration(milliseconds: 100));
}

void main() {
  test('every Personal category is left out', () {
    expect(isPersonal({'group': 'Personal'}), isTrue);
    expect(isPersonal({'group': 'Personal A/c'}), isTrue);
    expect(isPersonal({'group': 'Staff personal'}), isTrue);
    expect(isPersonal({'group': 'Plywood Dealers'}), isFalse);
    expect(isPersonal({'group': 'Personalised Doors'}), isFalse);
  });

  test("the server's row decides the step", () {
    expect(dueLevelOf(db(), 'X', {'dueDays': 30}), 'orange');
    expect(dueLevelOf(db(), 'X', {'dueDays': 45}), 'red');
    expect(dueLevelOf(db(), 'X', {'dueDays': 55}), 'blink');
    expect(dueLevelOf(db(), 'X', {'dueDays': 61, 'dueLevel': 'lock'}), 'lock');
    expect(dueLevelOf(db(), 'X', {'dueDays': 61, 'dueLevel': ''}), ''); // Personal: the server sends no step
  });

  testWidgets('a locked party shows "Locked"; blinking after 50 days', (t) async {
    await show(t, dueName(db(), 'X', 'Shree Ram Ply', row: {'dueDays': 64, 'dueSince': '2026-10-14', 'dueLevel': 'lock'}));
    expect(find.text('Locked'), findsOneWidget);
    expect(find.byType(Blink), findsOneWidget);
    await show(t, dueName(db(), 'X', 'Om Traders', row: {'dueDays': 52, 'dueSince': '2026-10-26', 'dueLevel': 'blink'}));
    expect(find.text('Locked'), findsNothing);
    expect(find.byType(Blink), findsOneWidget);
    await show(t, dueName(db(), 'X', 'Om Traders', row: {'dueDays': 33, 'dueLevel': 'orange'}));
    expect(find.byType(Blink), findsNothing);
    final txt = t.widget<Text>(find.text('Om Traders'));
    expect(txt.style?.color, dueTone('orange'));
    await show(t, const Who('Locked Co', level: 'lock'));
    expect(find.text('Locked'), findsOneWidget);
  });
}
