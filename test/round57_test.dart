// Round 57: the challan form the AI Assistant shows at the end of its questions (Cancel Changes / Confirm)
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/pages/assistant.dart' show ChallanFormCard;

Map<String, dynamic> form({String qty = '5'}) => {
      'bill': 'GST',
      'party': 'Ram Dayal Rathi',
      'partyNew': true,
      'date': '2026-11-21',
      'project': '',
      'rateLater': true,
      'hi': true,
      'items': [
        {'product': '.72 White Matt', 'qty': qty, 'rate': ''},
        {'product': '720 Fluted', 'isNew': true, 'cat': 'Liner', 'qty': '2', 'rate': '', 'written': '720 फ्लूटेड'},
      ],
      'customers': ['Dayal New A/C', 'Jai Iron Store Napasar'],
      'products': ['.72 White Matt', '3175 SMR'],
      'projects': ['Napasar School'],
      'categories': ['Liner', 'Virgo Lam SF'],
      'canNew': true,
    };

Widget host(Widget w) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 700, child: w))));

void main() {
  testWidgets('Confirm sends the form as filled, with a changed qty', (t) async {
    Map<String, dynamic>? sent;
    final f = form();
    await t.pumpWidget(host(ChallanFormCard(form: f, active: true, onCancel: () {}, onConfirm: (d) => sent = d)));
    expect(find.text('Cancel Changes'), findsOneWidget);
    expect(find.text('Confirm'), findsOneWidget);
    expect(find.text('Naya'), findsNWidgets(2)); // the new party and the new product are marked
    await t.enterText(find.widgetWithText(TextField, '5').first, '6'); // qty of line 1
    await t.pump();
    await t.ensureVisible(find.text('Confirm'));
    await t.tap(find.text('Confirm'));
    await t.pump();
    expect(sent, isNotNull);
    expect(sent!['bill'], 'GST');
    expect(sent!['party'], 'Ram Dayal Rathi');
    expect(sent!['partyNew'], true);
    final items = sent!['items'] as List;
    expect(items.length, 2);
    expect(items[0]['qty'], '6');
    expect(items[0]['rate'], ''); // rate left for the approval
    expect(items[1]['isNew'], true);
    expect(items[1]['cat'], 'Liner');
    expect(find.text('Confirm kiya ✓'), findsOneWidget);
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('Confirm waits until every product has a qty', (t) async {
    var sent = false;
    await t.pumpWidget(host(ChallanFormCard(form: form(qty: ''), active: true, onCancel: () {}, onConfirm: (_) => sent = true)));
    expect(find.text('Line 1: qty daaliye'), findsOneWidget);
    await t.ensureVisible(find.text('Confirm'));
    await t.tap(find.text('Confirm'));
    await t.pump();
    expect(sent, false);
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('Cancel Changes drops the form and nothing is confirmed', (t) async {
    var cancelled = false, sent = false;
    final f = form();
    await t.pumpWidget(host(ChallanFormCard(form: f, active: true, onCancel: () => cancelled = true, onConfirm: (_) => sent = true)));
    await t.ensureVisible(find.text('Cancel Changes'));
    await t.tap(find.text('Cancel Changes'));
    await t.pump();
    expect(cancelled, true);
    expect(sent, false);
    expect(f['_done'], true);
    expect(find.text('Confirm'), findsNothing);
    await t.pump(const Duration(seconds: 2));
  });
}
