// Round 86: the AI thread of the order chats – party list split into Debtors / Creditors (the AI Assistant's list
// stays as it was), and the Dashboard cards with two counts.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/pages/assistant.dart' show PickList;

Widget host(Widget w) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 700, child: w))));

void main() {
  setUp(() {
    store.db = {
      'parties': [
        {'id': 'a', 'name': 'Balaji Plywood Udasar', 'type': 'Customer'},
        {'id': 'b', 'name': 'Ravi Kumar Traders', 'type': 'Customer'},
        {'id': 'c', 'name': 'Greenply Industries', 'type': 'Supplier'},
      ],
      'products': [],
    };
  });

  // round 98: the user asked for only the party names – no All / Debtors / Creditors labels and no Debtor / Creditor tag
  testWidgets('order thread: party list shows only the party names (round 98)', (t) async {
    String? picked;
    await t.pumpWidget(host(PickList(kind: 'party', open: true, grouped: true, hi: false, onPick: (n) => picked = n)));
    expect(find.text('All (3)'), findsNothing);
    expect(find.text('Debtors (2)'), findsNothing);
    expect(find.text('Creditors (1)'), findsNothing);
    // round 99: the Debtor / Creditor label is back on the right of each name
    expect(find.text('Debtor'), findsNWidgets(2));
    expect(find.text('Creditor'), findsOneWidget);
    expect(find.text('Greenply Industries'), findsOneWidget); // Debtors and Creditors are both in the one list
    expect(find.text('Ravi Kumar Traders'), findsOneWidget);
    await t.tap(find.text('Ravi Kumar Traders'));
    expect(picked, 'Ravi Kumar Traders');
  });

  testWidgets('AI Assistant party list is unchanged (no tabs)', (t) async {
    await t.pumpWidget(host(PickList(kind: 'party', open: true, hi: false, onPick: (_) {})));
    expect(find.text('Debtors (2)'), findsNothing);
    expect(find.text('Greenply Industries'), findsOneWidget);
  });
}
