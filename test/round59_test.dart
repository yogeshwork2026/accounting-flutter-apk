// Round 59: the final form of the common AI conversation (Qty, Rate, Amount, Total Qty, Total, Add More Product), the
// search list 30 at a time with Debtor / Creditor tags, and "text challan" heard as "tax challan"
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/voice.dart' show voiceSentence;
import 'package:plywood_accounts/pages/assistant.dart' show ChatForm, PickList;

Widget host(Widget w) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 760, child: w))));

Map<String, dynamic> form(String module, {String rate = '1450'}) => {
      'module': module, 'title': '🧾 New $module', 'final': true, 'hi': false, 'submit': 'Confirm', 'rateOptional': module == 'Challan', 'gstBill': true,
      'wf': {'module': module, 'fields': {}, 'ready': true},
      'products': ['3175 SMR', '.72 White Matt'],
      'fields': [
        {'key': 'bill', 'label': 'Bill type', 'alias': 'bill type', 'req': true, 'value': 'GST', 'type': 'select', 'options': [['GST', 'Tax Challan'], ['CASH', 'Cash Challan']]},
        {'key': 'items', 'label': 'Products (name, qty, rate)', 'alias': 'items', 'req': true, 'value': '', 'type': 'items', 'lines': [
          {'product': '3175 SMR', 'qty': '2', 'rate': rate, 'gst': '18', 'unit': 'Pcs', 'saved': '1450'},
          {'product': '.72 White Matt', 'qty': '3', 'rate': '200', 'gst': '18', 'unit': 'Pcs', 'saved': '218.3'},
        ]},
      ],
    };

void main() {
  testWidgets('the final form shows Amount per line, Total Qty and Total, and Add More Product adds a line', (t) async {
    await t.pumpWidget(host(ChatForm(form: form('Challan'), active: true, onSend: (_) {})));
    expect(find.text('Amount'), findsWidgets);
    expect(find.text('₹2,900.00'), findsOneWidget); // 2 × 1450
    expect(find.text('5 Pcs'), findsOneWidget); // Total Qty
    expect(find.textContaining('Saved rate: ₹218.3'), findsOneWidget); // 200 typed, 218.3 saved
    expect(find.text('Confirm'), findsOneWidget);
    expect(find.text('Cancel Changes'), findsOneWidget);
    final before = find.byType(TextField).evaluate().length;
    await t.ensureVisible(find.text('Add More Product'));
    await t.tap(find.text('Add More Product'));
    await t.pump();
    expect(find.byType(TextField).evaluate().length, greaterThan(before));
  });

  testWidgets('a purchase line at rate 0 stops the Confirm (same rule as the Purchase page)', (t) async {
    await t.pumpWidget(host(ChatForm(form: form('Purchase', rate: '0'), active: true, onSend: (_) {})));
    expect(find.text('Line 1: the rate must be more than 0'), findsOneWidget);
  });

  testWidgets('the search list shows 30 names at a time, then Load more', (t) async {
    final names = [for (var i = 0; i < 75; i++) 'Party ${i.toString().padLeft(2, '0')}'];
    await t.pumpWidget(host(PickList(kind: 'list', open: true, hi: false, onPick: (_) {}, names: names)));
    expect(find.text('Showing 30 of 75'), findsOneWidget);
    await t.tap(find.text('Load more'));
    await t.pump();
    expect(find.text('Showing 60 of 75'), findsOneWidget);
  });

  test('"text challan" / "text chalane" said for a Tax challan', () {
    expect(voiceSentence('text challan banao'), 'tax challan banao');
    expect(voiceSentence('text chalane'), 'tax challan');
  });
}
