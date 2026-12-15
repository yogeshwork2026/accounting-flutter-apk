// Round 131: Debtor / Creditor due steps (30 orange, >40 red, >50 blinking, 60 locked; Personal left out), the party
// credit limit (Cash + GST with the challans waiting for approval), and similar party names in the AI pick list.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/core/search.dart';
import 'package:plywood_accounts/pages/assistant.dart' show PickList;
import 'package:plywood_accounts/ui/widgets.dart' show Who, Blink;

String ago(int d) => ymd(DateTime.parse(today()).subtract(Duration(days: d)));

M book() => {
      'parties': [
        {'id': 'C1', 'name': 'Ram Traders', 'type': 'Customer', 'creditLimit': 1000},
        {'id': 'C2', 'name': 'Old Due Co', 'type': 'Customer'},
        {'id': 'C3', 'name': 'Home', 'type': 'Customer', 'group': 'Personal'},
        {'id': 'S1', 'name': 'Shree Ply Mills', 'type': 'Supplier'},
        {'id': 'S2', 'name': 'Paid Supplier', 'type': 'Supplier'},
      ],
      'cats': [],
      'products': [
        {'id': 'P1', 'name': 'Ply 18mm', 'unit': 'Pcs', 'gst': 18},
      ],
      'challans': [
        {'id': 'H1', 'no': 'GST-1', 'date': today(), 'party': 'C1', 'bill': 'GST', 'status': 'Pending', 'items': [{'pid': 'P1', 'qty': 1, 'rate': 700, 'gst': 0}]},
        {'id': 'H2', 'no': 'GST-2', 'date': ago(45), 'party': 'C2', 'bill': 'GST', 'status': 'Approved', 'items': [{'pid': 'P1', 'qty': 1, 'rate': 100, 'gst': 0}]},
        {'id': 'H3', 'no': 'GST-3', 'date': ago(70), 'party': 'C3', 'bill': 'GST', 'status': 'Approved', 'items': [{'pid': 'P1', 'qty': 1, 'rate': 100, 'gst': 0}]},
      ],
      'purchases': [],
      'vouchers': [
        {'id': 'V1', 'type': 'Purchase', 'date': ago(65), 'dr': 'Purchase', 'cr': 'P:S1', 'amt': 1000},
        {'id': 'V2', 'type': 'Payment', 'date': ago(10), 'dr': 'P:S1', 'cr': 'Cash', 'amt': 400},
        {'id': 'V3', 'type': 'Purchase', 'date': ago(80), 'dr': 'Purchase', 'cr': 'P:S2', 'amt': 500},
        {'id': 'V4', 'type': 'Payment', 'date': ago(5), 'dr': 'P:S2', 'cr': 'Cash', 'amt': 500},
      ],
      'settings': [],
    };

void main() {
  test('due steps: 30 orange, more than 40 red, more than 50 blinking, 60 locked', () {
    expect(dueTier(29), '');
    expect(dueTier(30), 'orange');
    expect(dueTier(40), 'orange');
    expect(dueTier(41), 'red');
    expect(dueTier(51), 'blink');
    expect(dueTier(60), 'lock');
  });

  test('Debtors and Creditors alike; Personal is never coloured or locked', () {
    final db = book();
    expect(dueLevel(db, 'C2'), 'red'); // 45 days
    expect(dueStop(db, 'C2'), isEmpty);
    expect(dueLevel(db, 'C3'), ''); // Personal
    expect(dueStop(db, 'C3'), isEmpty);
    // the supplier's oldest bill (65 days) is only partly paid → locked for new purchases
    expect(dueAge(db, 'S1'), 65);
    expect(dueLevel(db, 'S1'), 'lock');
    expect(dueStop(db, 'S1'), contains('purchases'));
    // fully paid → nothing
    expect(dueLevel(db, 'S2'), '');
  });

  test('credit limit counts the challans waiting for approval and stops a challan that goes past it', () {
    final db = book();
    expect(pendingTotal(db, 'C1'), 700);
    expect(creditBlock(db, 'C1', 200), isEmpty); // 700 + 200 ≤ 1000
    expect(creditBlock(db, 'C1', 400), contains('Credit limit reached for Ram Traders'));
    expect(creditBlock(db, 'C2', 1e9), isEmpty); // no limit set
  });

  test('similar party names: spelling and sound-alike differences', () {
    expect(similarScore('shri ganesh', 'Shree Ganesh Traders'), greaterThan(0));
    expect(similarScore('agrawal', 'Aggarwal Plywood'), greaterThan(0));
    expect(similarScore('bhagvati', 'Bhagwati Hardware'), greaterThan(0));
    expect(similarScore('lakshmi', 'Laxmi Ply House'), greaterThan(0));
    expect(similarScore('mahavir', 'Ram Traders'), 0);
  });

  testWidgets('the AI pick list shows the exact names first, then similar ones', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: PickList(kind: 'party', open: true, onPick: (_) {}, names: const ['Shree Balaji Traders', 'Aggarwal Plywood', 'Ram Kalpit'])))));
    await t.enterText(find.byKey(const ValueKey('pick-search')), 'agrawal');
    await t.pump();
    expect(find.text('Aggarwal Plywood'), findsOneWidget);
    expect(find.text('Ram Kalpit'), findsNothing);
    await t.enterText(find.byKey(const ValueKey('pick-search')), 'shri balaji');
    await t.pump();
    expect(find.text('Shree Balaji Traders'), findsOneWidget);
  });

  testWidgets('a name more than 50 days due blinks; at 60 a lock is shown', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Column(children: [Who('Late Co', level: 'blink'), Who('Locked Co', level: 'lock'), Who('Fine Co')]))));
    expect(find.byType(Blink), findsNWidgets(2));
    await t.pump(const Duration(milliseconds: 400));
  });
}
