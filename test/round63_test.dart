// Round 63: the AI final form is GST Inclusive by default (the shop's rates include GST) with the Inclusive / Exclusive
// switch of the manual form, and its Total has the same automatic round off as a manual challan (only when there are paise)
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/logic.dart' show calc;
import 'package:plywood_accounts/pages/assistant.dart' show ChatForm;

Widget host(Widget w) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 760, child: w))));

Map<String, dynamic> form({String rate2 = '200', bool inc = true}) => {
      'module': 'Challan', 'title': '🧾 New Challan', 'final': true, 'hi': false, 'submit': 'Confirm', 'rateOptional': true, 'gstBill': true,
      'inc': inc, 'incSwitch': true, 'ro': true,
      'wf': {'module': 'Challan', 'fields': {}, 'ready': true},
      'products': ['3175 SMR', '.72 White Matt'],
      'fields': [
        {'key': 'bill', 'label': 'Bill type', 'alias': 'bill type', 'req': true, 'value': 'GST', 'type': 'select', 'options': [['GST', 'Tax Challan'], ['CASH', 'Cash Challan']]},
        {'key': 'items', 'label': 'Products (name, qty, rate)', 'alias': 'items', 'req': true, 'value': '', 'type': 'items', 'lines': [
          {'product': '3175 SMR', 'qty': '2', 'rate': '1450', 'gst': '18', 'unit': 'Pcs', 'saved': '1450'},
          {'product': '.72 White Matt', 'qty': '3', 'rate': rate2, 'gst': '18', 'unit': 'Pcs', 'saved': '200'},
        ]},
      ],
    };

void main() {
  testWidgets('GST Inclusive by default: Total = qty × rate, no round off on a whole amount', (t) async {
    await t.pumpWidget(host(ChatForm(form: form(), active: true, onSend: (_) {})));
    expect(find.text('Inclusive GST'), findsOneWidget);
    expect(find.text('Rate (incl. GST)'), findsOneWidget);
    expect(find.text('₹3,500.00'), findsOneWidget); // 2 × 1450 + 3 × 200, GST already inside
    expect(find.text('Round off'), findsNothing);
  });

  testWidgets('paise in the total → round off to the rupee, like the manual challan', (t) async {
    await t.pumpWidget(host(ChatForm(form: form(rate2: '200.33'), active: true, onSend: (_) {})));
    expect(find.text('Round off'), findsOneWidget); // 3,500.99 → 3,501
    expect(find.text('₹3,501.00'), findsOneWidget);
  });

  testWidgets('switching to Exclusive adds GST on top', (t) async {
    await t.pumpWidget(host(ChatForm(form: form(), active: true, onSend: (_) {})));
    await t.tap(find.text('Exclusive GST'));
    await t.pump();
    expect(find.text('Rate (excl. GST)'), findsOneWidget);
    expect(find.text('₹4,130.00'), findsOneWidget); // 3,500 + 18 %
  });

  test('the form total is the manual challan maths (calc with inc + ro)', () {
    final k = calc({'bill': 'GST', 'inc': true, 'ro': true, 'items': [{'qty': 3, 'rate': 1450 / 1.18, 'gst': 18}]});
    expect(k.total, 4350);
    expect(k.ro, 0);
    final p = calc({'bill': 'CASH', 'ro': true, 'items': [{'qty': 1, 'rate': 99.6, 'gst': 0}]});
    expect(p.total, 100);
    expect(p.ro, closeTo(0.4, 1e-9));
  });
}
