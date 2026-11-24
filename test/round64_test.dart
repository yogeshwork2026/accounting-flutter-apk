// Round 64: the same product may be on a challan / purchase more than once, General Entry income lines (Dr From party /
// Cr Income), the Mode hints, the AI General Entry form showing only the box of its Entry type, quotation / sale photos
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/logic.dart' show isGE, isIncomeGE, geFromAcc;
import 'package:plywood_accounts/pages/assistant.dart' show ChatForm, AiChat;
import 'package:plywood_accounts/pages/doc.dart' show docSingles;
import 'package:plywood_accounts/pages/transfers.dart' show geModeHint, geHeadKind;

Widget host(Widget w) => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 760, child: w))));

Map<String, dynamic> geForm(String kind) => {
      'module': 'GeneralEntry', 'title': '🔁 New General Entry', 'final': true, 'hi': false, 'submit': 'Confirm',
      'wf': {'module': 'GeneralEntry', 'fields': {}, 'ready': true},
      'fields': [
        {'key': 'from', 'label': 'From party', 'alias': 'from party', 'req': true, 'value': 'Greenply', 'type': 'select', 'options': [['Greenply', 'Greenply · Creditor'], ['Bhagwati', 'Bhagwati · Debtor']]},
        {'key': 'amount', 'label': 'Amount (₹)', 'alias': 'amount', 'req': true, 'value': '500', 'type': 'amount'},
        {'key': 'kind', 'label': 'Entry type', 'alias': 'entry type', 'req': true, 'value': kind, 'type': 'select', 'options': [['Party', 'Party (To party)'], ['Expense', 'Expense'], ['Income', 'Income']]},
        {'key': 'to', 'label': 'To party', 'alias': 'to party', 'req': true, 'when': {'key': 'kind', 'values': ['Party']}, 'value': '', 'type': 'select', 'options': [['Bhagwati', 'Bhagwati · Debtor']]},
        {'key': 'expHead', 'label': 'Expense category', 'alias': 'expense category', 'req': true, 'when': {'key': 'kind', 'values': ['Expense']}, 'value': '', 'type': 'select', 'options': [['Rent', 'Rent']]},
        {'key': 'incHead', 'label': 'Income category', 'alias': 'income category', 'req': true, 'when': {'key': 'kind', 'values': ['Income']}, 'value': 'Commission', 'type': 'select', 'options': [['Commission', 'Commission']]},
      ],
    };

void main() {
  test('docSingles: a product on one line keeps the picker sync, a product on two lines is left out', () {
    final s = docSingles([
      {'pid': 'A', 'uq': '2'},
      {'pid': 'B', 'uq': '3'},
      {'pid': 'B', 'uq': '5'},
      {'pid': '', 'uq': '9'},
    ]);
    expect(s, {'A': 2.0});
  });

  test('General Entry income journal: Dr From party / Cr Income is a general entry line', () {
    final inc = {'type': 'Journal', 'dr': 'P:p1', 'cr': 'Income', 'ref': 'GE-12', 'cat': 'Commission'};
    final exp = {'type': 'Journal', 'dr': 'Expense', 'cr': 'P:p1', 'ref': 'GE-12', 'cat': 'Rent'};
    final party = {'type': 'Journal', 'dr': 'P:p2', 'cr': 'P:p1', 'ref': 'GE-12', 'cat': 'General entry'};
    expect(isGE(inc), isTrue);
    expect(isIncomeGE(inc), isTrue);
    expect(isIncomeGE(exp), isFalse);
    expect(geFromAcc(inc), 'P:p1'); // the From party is the debit side of an income line
    expect(geFromAcc(exp), 'P:p1');
    expect(geFromAcc(party), 'P:p1');
    expect(isGE({'type': 'Journal', 'dr': 'Cash', 'cr': 'Income', 'ref': 'INC-1'}), isFalse); // a normal income entry
  });

  test('Mode hints: Adjustment and Cash never move the shop Cash / Bank', () {
    expect(geModeHint('Adjustment'), contains('no money moved'));
    expect(geModeHint('Cash'), contains('Cash balance does not change'));
    expect(geModeHint('UPI'), contains('Cash and Bank do not change'));
    expect(geHeadKind('income'), isTrue);
    expect(geHeadKind('expense'), isTrue);
    expect(geHeadKind('party'), isFalse);
  });

  testWidgets('AI General Entry form shows only the box of its Entry type', (t) async {
    await t.pumpWidget(host(ChatForm(form: geForm('Income'), active: true, onSend: (_) {})));
    expect(find.textContaining('Income category'), findsWidgets);
    expect(find.textContaining('To party'), findsNothing);
    expect(find.textContaining('Expense category'), findsNothing);
  });

  testWidgets('Entry type Party → the To party box', (t) async {
    await t.pumpWidget(host(ChatForm(form: geForm('Party'), active: true, onSend: (_) {})));
    expect(find.textContaining('To party'), findsWidgets);
    expect(find.textContaining('Income category'), findsNothing);
  });

  test('a photo / PDF can make a quotation or a sale too', () {
    expect(AiChat.docIntent('is photo se quotation banao', justAttached: true), 'quotation');
    expect(AiChat.docIntent('make a sale from this', justAttached: true), 'sale');
    expect(AiChat.docIntent('create a challan from this', justAttached: true), 'challan');
    expect(AiChat.docAsk('create a quotation from this photo'), 'quotation');
    expect(AiChat.docAsk('is bill se sale banao'), 'sale');
    expect(AiChat.docAsk('create a challan from this document'), 'challan');
  });
}
