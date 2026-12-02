// Round 73: the AI General Entry shows the manual Credit / Debit form itself; the AI Purchase form shows the Claim
// discount and Cash for party of the manual form; GST against Cash is no longer refused on the General Entry form.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/pages/assistant.dart' show ChatForm;
import 'package:plywood_accounts/pages/transfers.dart' show JournalEntryForm, geJUnpaired;

M book() => {
      'parties': [
        {'id': 'n', 'name': 'Navkar Ply And Hardware', 'type': 'Customer'},
        {'id': 'g', 'name': 'Greenply', 'type': 'Supplier'},
      ],
      'settings': [
        {'expCats': ['Purchase Exp', 'Rent'], 'incCats': ['Commission'], 'banks': []}
      ],
      'vouchers': [
        {'id': 'o1', 'type': 'Opening', 'dr': 'Cash', 'cr': 'Capital', 'amt': 373, 'date': '2026-04-01'},
        {'id': 'o2', 'type': 'Sale', 'dr': 'P:n', 'cr': 'Sales', 'amt': 13915, 'bill': 'GST', 'date': '2026-04-02'},
      ],
      'challans': [],
      'purchases': [],
      'products': [],
    };

Future<void> open(WidgetTester t, Widget w) async {
  store.db = book();
  t.view.physicalSize = const Size(1200, 2800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 900, child: w)))));
  await t.pump(const Duration(milliseconds: 100));
}

void main() {
  Api.bookView.value = 'all'; // round 91: these checks are of the GST + STP view (every entry, as before)
  testWidgets('the screenshot entry: Cr Navkar (GST) / Dr Purchase Exp (Cash) – no "cannot be posted"', (t) async {
    await open(t, const JournalEntryForm(devLines: [
      {'side': 'cr', 'kind': 'party', 'to': 'n', 'bill': 'GST', 'amt': '1099'},
      {'side': 'dr', 'kind': 'expense', 'head': 'Purchase Exp', 'bill': 'CASH', 'amt': '1099'},
    ]));
    expect(find.textContaining('cannot be posted'), findsNothing);
    expect(
        geJUnpaired([
          {'side': 'dr', 'kind': 'expense', 'head': 'Purchase Exp', 'amt': 1099}
        ], [
          {'side': 'cr', 'kind': 'party', 'to': 'n', 'bill': 'GST', 'amt': 1099}
        ]),
        0);
  });

  testWidgets('AI General Entry: the final form is the manual Credit / Debit form, filled in', (t) async {
    await open(
        t,
        ChatForm(form: {
          'module': 'GeneralEntry', 'title': '🔁 New General Entry', 'final': true, 'hi': false,
          'wf': {'module': 'GeneralEntry', 'fields': {}, 'ready': true},
          'fields': [],
          'journal': {
            'date': '2026-11-26', 'nar': 'Freight',
            'cr': [{'kind': 'party', 'to': 'n', 'bill': 'GST', 'amt': 1099}],
            'dr': [{'kind': 'expense', 'head': 'Purchase Exp', 'bill': 'CASH', 'amt': 1099}],
          },
        }, active: true, onSend: (_) {}));
    expect(find.text('Credit (Cr.) – To'), findsOneWidget);
    expect(find.text('Debit (Dr.) – By'), findsOneWidget);
    expect(find.text('Save entry'), findsOneWidget);
    expect(find.textContaining('Navkar Ply And Hardware'), findsWidgets);
    expect(find.text('Confirm'), findsNothing);
  });

  testWidgets('AI Purchase: Claim discount and Cash for party in the totals, like the manual form', (t) async {
    await open(
        t,
        ChatForm(form: {
          'module': 'Purchase', 'title': '🛒 New Purchase Invoice', 'final': true, 'hi': false, 'submit': 'Confirm', 'gstBill': true, 'incSwitch': true, 'inc': false, 'ro': true,
          'wf': {'module': 'Purchase', 'fields': {}, 'ready': true},
          'products': ['Hinges SS'],
          'fields': [
            {'key': 'items', 'label': 'Products', 'alias': 'items', 'req': true, 'value': '', 'type': 'items', 'lines': [
              {'product': 'Hinges SS', 'qty': '10', 'rate': '100', 'gst': '18', 'unit': 'Pcs', 'saved': ''},
            ]},
            {'key': 'disc', 'label': 'Claim discount', 'alias': 'claim discount', 'req': false, 'value': '5%', 'type': 'text'},
            {'key': 'stp', 'label': 'Cash for party (₹)', 'alias': 'cash for party', 'req': false, 'value': '500', 'type': 'amount'},
          ],
        }, active: true, onSend: (_) {}));
    expect(find.text('Claim discount'), findsWidgets);
    expect(find.text('− ₹50.00'), findsOneWidget); // 5% of 1,000
    expect(find.text('₹1,121.00'), findsOneWidget); // 950 + 171 GST
    expect(find.text('STP for party (not part of the bill)'), findsOneWidget);
    expect(find.text('Exclusive GST'), findsWidgets);
  });
}
