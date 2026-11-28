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

  testWidgets('order thread: party list has All / Debtors / Creditors and filters by them', (t) async {
    String? picked;
    await t.pumpWidget(host(PickList(kind: 'party', open: false, grouped: true, hi: false, onPick: (n) => picked = n)));
    expect(find.text('All (3)'), findsOneWidget);
    expect(find.text('Debtors (2)'), findsOneWidget);
    expect(find.text('Creditors (1)'), findsOneWidget);
    await t.tap(find.text('Creditors (1)'));
    await t.pump();
    expect(find.text('Greenply Industries'), findsOneWidget);
    expect(find.text('Ravi Kumar Traders'), findsNothing);
    await t.tap(find.text('Debtors (2)'));
    await t.pump();
    expect(find.text('Ravi Kumar Traders'), findsOneWidget);
    expect(find.text('Greenply Industries'), findsNothing);
    await t.tap(find.text('Ravi Kumar Traders'));
    expect(picked, 'Ravi Kumar Traders');
  });

  testWidgets('AI Assistant party list is unchanged (no tabs)', (t) async {
    await t.pumpWidget(host(PickList(kind: 'party', open: true, hi: false, onPick: (_) {})));
    expect(find.text('Debtors (2)'), findsNothing);
    expect(find.text('Greenply Industries'), findsOneWidget);
  });
}
