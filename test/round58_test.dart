// Round 58: the AI challan form without Project, the in-chat search list, and the Manager's bilty rule
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/pages/assistant.dart' show ChallanFormCard, PickList;
import 'package:plywood_accounts/pages/bilty.dart' show canBilty, canEditBilty;

Widget host(Widget w) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 700, child: w))));

void main() {
  testWidgets('the AI challan form has no Project field, and shows the saved rate when another is typed', (t) async {
    Map<String, dynamic>? sent;
    final f = {
      'bill': 'CASH', 'party': 'Shree Balaji Enterprises Nokha', 'date': '2026-11-21', 'hi': true, 'rateLater': false,
      'items': [{'product': '.72 White Matt', 'qty': '5', 'rate': '250', 'saved': '218.3'}],
      'customers': ['Shree Balaji Enterprises Nokha'], 'products': ['.72 White Matt'], 'categories': ['Liner'], 'canNew': true,
    };
    await t.pumpWidget(host(ChallanFormCard(form: f, active: true, onCancel: () {}, onConfirm: (d) => sent = d)));
    expect(find.text('Project'), findsNothing);
    expect(find.text('Saved rate: ₹218.3'), findsOneWidget);
    await t.ensureVisible(find.text('Confirm'));
    await t.tap(find.text('Confirm'));
    await t.pump();
    expect(sent!.containsKey('project'), isFalse);
    expect((sent!['items'] as List).first['rate'], '250');
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('the search list narrows by every word typed and sends the picked name', (t) async {
    String? picked;
    await t.pumpWidget(host(PickList(kind: 'party', open: false, onPick: (n) => picked = n, names: const ['Balaji Enterprises Bkn', 'Shree Balaji Enterprises Nokha', 'Ram Kalpit', 'Vishwkarama Furniture Napasar'])));
    expect(find.text('Ram Kalpit'), findsNothing); // closed until typed or "Sab dekhein"
    await t.tap(find.text('Sab dekhein'));
    await t.pump();
    expect(find.text('Ram Kalpit'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('pick-search')), 'balaji nokha');
    await t.pump();
    expect(find.text('Shree Balaji Enterprises Nokha'), findsOneWidget);
    expect(find.text('Balaji Enterprises Bkn'), findsNothing);
    await t.tap(find.text('Shree Balaji Enterprises Nokha'));
    expect(picked, 'Shree Balaji Enterprises Nokha');
  });

  test('a Manager may only add a bilty, and only while the challan has none; the Admin may change it', () {
    ctl.me = {'role': 'manager', 'perms': {'challan': ['v', 'a', 'e']}};
    final manager = ctl.me!;
    expect(canBilty({'id': '1', 'no': 'CASH-1'}) || manager['role'] != 'manager', isTrue);
    expect(canBilty({'id': '1', 'no': 'CASH-1', 'bilty': true}), isFalse);
    expect(canEditBilty(), isFalse);
    ctl.me = {'role': 'admin'};
    expect(canBilty({'id': '1', 'no': 'CASH-1', 'bilty': true}), isTrue);
    expect(canEditBilty(), isTrue);
  });
}
