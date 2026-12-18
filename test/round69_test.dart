// Round 69: General Entry as a Debit / Credit journal (Credit (Cr.) – To, then Debit (Dr.) – By; Party / Expense /
// Income / Bank on each side, none open at first, Dr = Cr) and the Challan Claim / Discount box.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/pages/entry_tabs.dart' show entryLines, entryWho;
import 'package:plywood_accounts/pages/doc.dart' show DocForm;
import 'package:plywood_accounts/pages/transfers.dart' show GeneralEntryForm, JournalEntryForm, geJProfit, geJNature;

M book() => {
      'parties': [
        {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer'},
        {'id': 'b', 'name': 'Greenply', 'type': 'Supplier'},
      ],
      'settings': [
        {'expCats': ['Freight', 'Rent'], 'incCats': ['Commission'], 'banks': [{'id': 'B1', 'name': 'HDFC', 'kind': 'Bank'}]}
      ],
      'vouchers': [
        {'id': 'o1', 'type': 'Opening', 'dr': 'Cash', 'cr': 'Capital', 'amt': 5000, 'date': '2026-04-01'},
      ],
      'challans': [],
      'purchases': [],
      'products': [],
    };

Future<void> open(WidgetTester t, Widget w) async {
  store.db = book();
  t.view.physicalSize = const Size(1200, 2600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));
  await t.pump(const Duration(milliseconds: 100));
}

void main() {
  Api.bookView.value = 'all'; // round 91: these checks are of the GST + STP view (every entry, as before)
  test('every GE- journal is a general entry line; a Dr / Cr journal is known by its narration', () {
    final v = {'type': 'Journal', 'dr': 'Expense', 'cr': 'B1', 'ref': 'GE-0009', 'cat': 'Rent', 'nar': 'General entry GE-0009 (Dr/Cr): Dr Rent (expense) / Cr HDFC'};
    expect(isGE(v), isTrue);
    expect(isJournalGE(v), isTrue);
    expect(isGE({'type': 'Journal', 'dr': 'Expense', 'cr': 'Cash', 'ref': 'JV-1'}), isFalse);
    expect(geAccName(book(), 'Expense', 'Rent'), 'Rent (expense)');
    expect(geAccName(book(), 'B1', ''), contains('HDFC'));
  });

  test('profit of the lines and the nature of each account', () {
    expect(geJProfit([
      {'side': 'dr', 'kind': 'expense', 'amt': '300'},
      {'side': 'cr', 'kind': 'income', 'amt': '400'},
      {'side': 'cr', 'kind': 'expense', 'amt': '100'},
      {'side': 'dr', 'kind': 'income', 'amt': '50'},
      {'side': 'dr', 'kind': 'party', 'amt': '999'},
    ]), 150);
    expect(geJNature('dr', 'bank'), contains('money comes in'));
    expect(geJNature('cr', 'bank'), contains('money goes out'));
    expect(geJNature('dr', 'expense'), contains('profit goes down'));
    expect(geJNature('cr', 'income'), contains('profit goes up'));
  });

  test('Pending / Print and the list show the Credit and Debit lines', () {
    store.db = book();
    final e = {
      'date': '2026-11-25',
      'journal': true,
      'dr': [{'kind': 'party', 'to': 'b', 'amt': 700}, {'kind': 'expense', 'head': 'Rent', 'amt': 300}],
      'cr': [{'kind': 'party', 'to': 'a', 'amt': 600}, {'kind': 'bank', 'acct': 'Cash', 'amt': 400}],
    };
    final l = entryLines('general', e);
    expect(l.any((x) => x[0] == '1. Credit (Cr) – To' && x[1] == 'Sharma Traders (STP) · ₹600.00'), isTrue);
    expect(l.any((x) => x[0] == '2. Debit (Dr) – By' && x[1] == 'Rent (expense) · ₹300.00'), isTrue);
    expect(l.any((x) => x[0] == 'Total' && x[1] == 'Dr ₹1,000.00 = Cr ₹1,000.00'), isTrue);
    expect(entryWho('general', e), startsWith('Dr Greenply (STP), Rent (expense) / Cr Sharma Traders (STP), STP'));
  });

  testWidgets('a new General Entry opens the Dr / Cr form: Cr – To first, four options each, nothing open', (t) async {
    await open(t, const GeneralEntryForm());
    expect(find.byType(JournalEntryForm), findsOneWidget);
    final cr = t.getTopLeft(find.text('Credit (Cr.) – To')).dy, dr = t.getTopLeft(find.text('Debit (Dr.) – By')).dy;
    expect(cr < dr, isTrue);
    // round 70: the four options sit behind the + of each section
    expect(find.byKey(const ValueKey('gejAddcr')), findsOneWidget);
    expect(find.byKey(const ValueKey('gejAdddr')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('gejAddcr')));
    await t.pumpAndSettle();
    for (final b in ['Add Party', 'Add Expense', 'Add Income', 'Add Bank']) {
      expect(find.text(b), findsOneWidget, reason: b);
    }
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(find.textContaining('Nothing added yet'), findsNWidgets(2));
    expect(find.text('Amount (₹) *'), findsNothing);
  });

  testWidgets('an older entry still opens the From / To form', (t) async {
    await open(t, const GeneralEntryForm(init: {'id': 'g1', 'no': 'GE-0001', 'from': 'a', 'to': 'b', 'amt': 100, 'posted': true, 'date': '2026-11-01'}));
    expect(find.byType(JournalEntryForm), findsNothing);
    expect(find.textContaining('From parties / Expenses', findRichText: true), findsWidgets);
  });

  testWidgets('lines on both sides, Dr = Cr, the difference and the profit', (t) async {
    await open(t, const JournalEntryForm(devLines: [
      {'side': 'cr', 'kind': 'bank', 'acct': 'Cash', 'amt': '500'},
      {'side': 'dr', 'kind': 'expense', 'head': 'Rent', 'amt': '300'},
    ]));
    expect(find.text('Total Credit: ₹500.00'), findsOneWidget);
    expect(find.text('Total Debit: ₹300.00'), findsOneWidget);
    expect(find.textContaining('Debit is ₹200.00 less'), findsOneWidget);
    expect(find.textContaining('Profit goes down by ₹300.00'), findsOneWidget);
    // add the difference as a Debit party line
    await t.tap(find.text('Debit party for ₹200.00'));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Total Debit: ₹500.00'), findsOneWidget);
    expect(find.text('Debit = Credit – the entry can be saved.'), findsOneWidget);
    // two options on one side: Add Bank on Cr opens one more line there
    await t.tap(find.byKey(const ValueKey('gejAddcr')));
    await t.pumpAndSettle();
    await t.tap(find.text('Add Bank'));
    await t.pumpAndSettle();
    expect(find.text('Cr 2'), findsOneWidget);
  });

  testWidgets('the same account on both sides is refused on the form', (t) async {
    await open(t, const JournalEntryForm(devLines: [
      {'side': 'cr', 'kind': 'party', 'to': 'a', 'bill': 'GST', 'amt': '100'},
      {'side': 'dr', 'kind': 'party', 'to': 'a', 'bill': 'GST', 'amt': '100'}, // round 137: the same ledger (STP ↔ GST is allowed)
    ]));
    await t.tap(find.text('Save entry'));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('On both Debit and Credit'), findsWidgets);
  });

  test('Challan: Discount takes off, Claim adds, the same box', () {
    final items = [
      {'qty': 10, 'rate': 100, 'gst': 18}
    ];
    expect(total({'bill': 'CASH', 'items': items}), 1000);
    expect(total({'bill': 'CASH', 'items': items, 'disc': 500}), 500);
    expect(total({'bill': 'CASH', 'items': items, 'disc': 500, 'claim': true}), 1500);
    expect(total({'bill': 'CASH', 'items': items, 'discPct': 10, 'claim': true}), 1100);
    expect(discAmt({'bill': 'CASH', 'items': items, 'disc': 500, 'claim': true}), -500);
    expect(discWord({'claim': true}), 'Claim');
    expect(discWord({}), 'Discount');
    // GST bill, rates incl. GST: ₹1,180 + ₹500 claim = ₹1,680 (GST worked out on it)
    expect(total({'bill': 'GST', 'inc': true, 'items': items, 'disc': 500, 'claim': true}), 1680);
  });

  testWidgets('Challan form: Claim and Discount tabs above one box, Discount by default', (t) async {
    final db = book();
    db['products'] = [
      {'id': 'x1', 'name': 'Hinges SS', 'unit': 'Pcs', 'gst': 18, 'sell': 100}
    ];
    db['settings'] = [
      {...asMap(maps(db['settings']).first), 'godowns': [{'id': 'G1', 'name': 'Main'}]}
    ];
    store.db = db;
    t.view.physicalSize = const Size(1400, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: DocForm(kind: 'challan')))));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('Claim'), findsWidgets);
    expect(find.text('Discount'), findsWidgets);
    expect(find.textContaining('Discount (₹)'), findsOneWidget);
    await t.tap(find.text('Claim').first);
    await t.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Claim (₹)'), findsOneWidget);
    expect(find.textContaining('Discount (₹)'), findsNothing);
  });
}
