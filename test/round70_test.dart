// Round 70: General Entry – a + in Credit (Cr.) – To and Debit (Dr.) – By (Add Party / Expense / Income / Bank), GST or
// Cash on every party line with both balances, expense / income Cash only, no Mode / Reference / Account; the lines that
// cannot share a journal (GST against Cash) are refused before saving.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/pages/entry_tabs.dart' show entryLines;
import 'package:plywood_accounts/pages/challans.dart' show ApproveForm;
import 'package:plywood_accounts/pages/transfers.dart' show JournalEntryForm, geJUnpaired, geJOk, geJLinesOf;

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
        {'id': 'o2', 'type': 'Sale', 'dr': 'P:a', 'cr': 'Sales', 'amt': 1180, 'bill': 'GST', 'date': '2026-04-02'},
        {'id': 'o3', 'type': 'Sale', 'dr': 'P:a', 'cr': 'Sales', 'amt': 400, 'bill': 'CASH', 'date': '2026-04-02'},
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

Future<void> plus(WidgetTester t, String side, String what) async {
  await t.tap(find.byKey(ValueKey('gejAdd$side')));
  await t.pumpAndSettle();
  await t.tap(find.text(what));
  await t.pumpAndSettle();
}

void main() {
  Api.bookView.value = 'all'; // round 91: these checks are of the GST + STP view (every entry, as before)
  testWidgets('no Mode, Reference or Account; a + on each section with the four options', (t) async {
    await open(t, const JournalEntryForm());
    expect(find.text('Mode'), findsNothing);
    expect(find.textContaining('Reference'), findsNothing);
    expect(find.text('Account'), findsNothing);
    expect(find.byIcon(Icons.add), findsNWidgets(2));
    await t.tap(find.byKey(const ValueKey('gejAdddr')));
    await t.pumpAndSettle();
    for (final w in ['Add Party', 'Add Expense', 'Add Income', 'Add Bank']) {
      expect(find.text(w), findsOneWidget, reason: w);
    }
    await t.tap(find.text('Add Expense'));
    await t.pumpAndSettle();
    expect(find.text('Dr 1'), findsOneWidget);
    // more than one line on a side
    await plus(t, 'dr', 'Add Party');
    expect(find.text('Dr 2'), findsOneWidget);
    await plus(t, 'cr', 'Add Bank');
    expect(find.text('Cr 1'), findsOneWidget);
  });

  testWidgets('a party line: GST / Cash tabs (one must be picked) and both balances', (t) async {
    await open(t, const JournalEntryForm(devLines: [
      {'side': 'dr', 'kind': 'party', 'to': 'a', 'amt': '100'},
      {'side': 'cr', 'kind': 'bank', 'acct': 'Cash', 'amt': '100'},
    ]));
    expect(find.text('GST'), findsOneWidget);
    expect(find.text('STP'), findsWidgets);
    expect(find.text('GST Balance: ₹1,180.00 Dr'), findsOneWidget);
    expect(find.text('STP Balance: ₹400.00 Dr'), findsOneWidget);
    expect(find.text('Select GST or STP'), findsOneWidget);
    await t.tap(find.text('Save entry'));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('Select GST or STP for the party'), findsOneWidget);
    await t.tap(find.text('GST'));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('Select GST or STP'), findsNothing);
  });

  testWidgets('expense / income lines: Cash only, GST cannot be picked; a bank line has no GST / Cash', (t) async {
    await open(t, const JournalEntryForm(devLines: [
      {'side': 'dr', 'kind': 'expense', 'head': 'Rent', 'amt': '100'},
      {'side': 'cr', 'kind': 'bank', 'acct': 'Cash', 'amt': '100'},
    ]));
    expect(find.text('STP only (GST not available)'), findsOneWidget);
    expect(find.text('GST'), findsOneWidget); // the one greyed tab of the expense line; none on the bank line
    await t.tap(find.text('GST'));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('STP only (GST not available)'), findsOneWidget);
  });

  testWidgets('round 73: GST party against a Cash party is no longer refused', (t) async {
    await open(t, const JournalEntryForm(devLines: [
      {'side': 'dr', 'kind': 'party', 'to': 'b', 'bill': 'GST', 'amt': '100'},
      {'side': 'cr', 'kind': 'party', 'to': 'a', 'bill': 'CASH', 'amt': '100'},
    ]));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('cannot be posted'), findsNothing);
  });

  test('the pairing rule (same as the server)', () {
    M l(String side, String kind, String bill, num amt) => {'side': side, 'kind': kind, 'bill': bill, 'amt': amt};
    expect(geJOk(l('dr', 'party', 'GST', 1), l('cr', 'bank', '', 1)), isTrue);
    expect(geJOk(l('dr', 'party', 'GST', 1), l('cr', 'party', 'CASH', 1)), isTrue); // round 73
    expect(geJOk(l('dr', 'expense', 'CASH', 1), l('cr', 'party', 'CASH', 1)), isTrue);
    expect(geJOk(l('dr', 'expense', 'CASH', 1), l('cr', 'income', 'CASH', 1)), isFalse);
    // Dr Sharma (GST) 600 + Freight 400 / Cr HDFC 600 + Verma (Cash) 400 → all of it pairs
    expect(geJUnpaired([l('dr', 'party', 'GST', 600), l('dr', 'expense', 'CASH', 400)], [l('cr', 'bank', '', 600), l('cr', 'party', 'CASH', 400)]), 0);
    expect(geJUnpaired([l('dr', 'party', 'GST', 600)], [l('cr', 'party', 'CASH', 600)]), 0); // round 73: GST ↔ Cash allowed
  });

  test('saved lines keep their GST / Cash; older lines take the entry bill; Pending shows the ledger', () {
    store.db = book();
    final e = {
      'date': '2026-11-25',
      'journal': true,
      'bill': 'GST',
      'dr': [{'kind': 'party', 'to': 'b', 'bill': 'CASH', 'amt': 700}, {'kind': 'expense', 'head': 'Rent', 'amt': 300}],
      'cr': [{'kind': 'party', 'to': 'a', 'amt': 1000}],
    };
    final ls = geJLinesOf(e);
    expect(ls.firstWhere((x) => x['to'] == 'a')['bill'], 'GST');
    expect(ls.firstWhere((x) => x['to'] == 'b')['bill'], 'CASH');
    expect(ls.firstWhere((x) => x['kind'] == 'expense')['bill'], 'CASH');
    final l = entryLines('general', e);
    expect(l.any((x) => x[1] == 'Sharma Traders (GST) · ₹1,000.00'), isTrue);
    expect(l.any((x) => x[1] == 'Greenply (STP) · ₹700.00'), isTrue);
  });

  testWidgets('Approve challan: "Edit details" to change a rate, GST Inclusive / Exclusive or any other detail', (t) async {
    final db = book();
    final c = {
      'id': 'c1', 'no': 'CH-1', 'party': 'a', 'bill': 'GST', 'inc': true, 'status': 'Pending', 'date': '2026-11-20',
      'items': [{'pid': 'p1', 'qty': 2, 'rate': 0, 'gst': 18}],
    };
    db['products'] = [{'id': 'p1', 'name': 'Hinges SS', 'unit': 'Pcs', 'gst': 18}];
    db['challans'] = [c];
    store.db = db;
    t.view.physicalSize = const Size(1200, 2600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var edited = 0;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: ApproveForm(c: c, onEdit: () => edited++)))));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('GST Inclusive or any other detail'), findsOneWidget);
    await t.tap(find.text('Edit details'));
    expect(edited, 1);
    expect(find.textContaining('Rate missing for 1 product'), findsOneWidget);
  });
}
