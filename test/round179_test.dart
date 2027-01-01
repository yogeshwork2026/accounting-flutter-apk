// Round 179 / 180: WhatsApp messages sent to the shop's MSG91 number come into Pending Orders – the small WhatsApp
// badge on those messages, and the numbers of Settings › WhatsApp (round 180; the same number rules as the server).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/pages/extra_pages.dart' show waNorm, waShow, waNumberError;
import 'package:plywood_accounts/pages/order_chat.dart' show WaBadge;

void main() {
  test('WhatsApp numbers in every form become 91XXXXXXXXXX (as the server keeps them)', () {
    for (final n in ['9876543210', '+91 98765 43210', '919876543210', '09876543210', '0091 9876543210']) {
      expect(waNorm(n), '919876543210', reason: n);
    }
    expect(waNorm('12345'), '');
    expect(waShow('919876543210'), '+91 98765 43210');
    expect(waShow(''), '');
  });

  test('round 180: a number already in the list, or not a number, is refused before saving', () {
    final list = [
      {'name': 'Yogesh Pandya', 'number': '919876543210'},
      {'name': 'Ramesh', 'number': '919811111111'},
    ];
    expect(waNumberError('', list), 'Enter the WhatsApp number');
    expect(waNumberError('93000 11111', list), '');
    expect(waNumberError('+91 98765 43210', list), 'This number is already in the list (Yogesh Pandya)');
    expect(waNumberError('123', list), 'Enter a valid WhatsApp number (10 digits)');
  });

  testWidgets('the WhatsApp badge says WhatsApp, and Forwarded when it was forwarded', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Column(children: [WaBadge(), WaBadge(fwd: true)]))));
    expect(find.byKey(const ValueKey('waBadge')), findsNWidgets(2));
    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text('WhatsApp · Forwarded'), findsOneWidget);
  });
}
