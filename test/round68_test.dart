// Round 68: General Entry From → Add Expense. The From side has Add Party and Add Expense; a From expense line is taken
// out of that expense (Dr To party / Cr Expense on the server), so profit goes up. The form shows the profit effect,
// refuses a From expense that has no To party to go to, and the ledgers / detail page name the From expense.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/pages/entry_tabs.dart' show entryLines, entryWho;
import 'package:plywood_accounts/pages/transfers.dart' show GeneralEntryForm, geFromsOf, gePairs, geProfit, geFromIsExp;

M jv(String id, String dr, String cr, double amt, String ref, {String cat = 'General entry', String nar = ''}) =>
    {'id': id, 'type': 'Journal', 'dr': dr, 'cr': cr, 'amt': amt, 'ref': ref, 'cat': cat, 'bill': 'CASH', 'date': '2026-11-25', 'nar': nar};

M book() => {
      'parties': [
        {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer'},
        {'id': 'b', 'name': 'Greenply', 'type': 'Supplier'},
      ],
      'settings': [
        {'expCats': ['Freight', 'Rent'], 'incCats': ['Commission']}
      ],
      // GE-0040: From Sharma ₹1,000 + Freight (expense) ₹300 → To Greenply ₹1,300
      'vouchers': [
        jv('v1', 'P:b', 'Expense', 300, 'GE-0040', cat: 'Freight', nar: 'x (line 1 of 1, total ₹1,300)'),
        jv('v2', 'P:b', 'P:a', 1000, 'GE-0040', nar: 'x (line 1 of 1, total ₹1,300)'),
      ],
      'challans': [],
      'purchases': [],
      'products': [],
    };

Future<void> open(WidgetTester t, {List<M>? froms, List<M>? lines}) async {
  store.db = book();
  t.view.physicalSize = const Size(1200, 2600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: GeneralEntryForm(devFroms: froms, devLines: lines)))));
  await t.pump(const Duration(milliseconds: 100));
}

void main() {
  test('a From expense journal is a general entry line, named by its category', () {
    final db = book();
    final fx = maps(db['vouchers']).first;
    expect(isGE(fx), isTrue);
    expect(isFromExpenseGE(fx), isTrue);
    expect(isExpenseGE(fx), isFalse); // it is not a To → Expense line
    expect(geFromName(db, fx), 'Freight (expense)');
    expect(isFromExpenseGE(jv('x', 'Expense', 'P:a', 10, 'GE-1', cat: 'Rent')), isFalse);
    expect(isGE({'type': 'Journal', 'dr': 'P:a', 'cr': 'Expense', 'ref': 'JV-1'}), isFalse); // a normal journal
  });

  test("the To party's ledger: one line, From Sharma ₹1,000 and Freight (expense) ₹300", () {
    final db = book();
    final l = ledgerVs(db, 'P:b').where((v) => v['ref'] == 'GE-0040').toList();
    expect(l.length, 1);
    expect(n0(l.single['amt']), 1300);
    final fs = l.single['froms'] as List;
    expect(fs.length, 2);
    expect(fs.any((f) => f['cr'] == 'Expense' && f['cat'] == 'Freight' && n0(f['amt']) == 300), isTrue);
    // and the expense goes down by ₹300 (profit up)
    expect(r2(bal(db, 'Expense')), -300);
  });

  test('saved entry: From lines come back with the expense line', () {
    final fs = geFromsOf({'from': 'a', 'amt': 1300, 'froms': [{'from': 'a', 'amt': 1000}, {'kind': 'expense', 'head': 'Freight', 'amt': 300}]});
    expect(fs.length, 2);
    expect(fs[0]['kind'], 'party');
    expect(fs[1]['kind'], 'expense');
    expect(fs[1]['head'], 'Freight');
    expect(fs[1]['amt'], '300');
    // a From side with only an expense (no From party)
    final only = geFromsOf({'from': '', 'amt': 500, 'froms': [{'kind': 'expense', 'head': 'Freight', 'amt': 500}]});
    expect(only.single['kind'], 'expense');
    expect(geFromIsExp(only.single), isTrue);
  });

  test('pairing = the server: From expenses go to the To parties first', () {
    final froms = [
      {'kind': 'party', 'from': 'a', 'amt': '700'},
      {'kind': 'expense', 'head': 'Labour', 'amt': '300'},
    ];
    final lines = [
      {'kind': 'party', 'to': 'b', 'amt': '500'},
      {'kind': 'expense', 'head': 'Rent', 'amt': '200'},
      {'kind': 'income', 'head': 'Commission', 'amt': '300'},
    ];
    final p = gePairs(froms, lines);
    expect(p.contains((1, 0, 300.0)), isTrue); // Labour → Greenply
    expect(p.contains((0, 0, 200.0)), isTrue); // Sharma → Greenply
    expect(p.contains((0, 1, 200.0)), isTrue); // Sharma → Rent
    expect(p.contains((0, 2, 300.0)), isTrue); // Sharma → Commission
    final pr = geProfit(froms, lines);
    expect(pr.net, 400); // +300 From expense +300 income −200 expense
    // without a From expense the order pairing of round 60 is kept
    expect(gePairs([{'from': 'a', 'amt': '5'}, {'from': 'd', 'amt': '5'}], [{'kind': 'party', 'to': 'x', 'amt': '7'}, {'kind': 'party', 'to': 'y', 'amt': '3'}]), [(0, 0, 5.0), (1, 0, 2.0), (1, 1, 3.0)]);
  });

  test('Pending / Print and the list name the From expense', () {
    store.db = book();
    final e = {
      'date': '2026-11-25',
      'from': 'a',
      'froms': [{'from': 'a', 'amt': 1000}, {'kind': 'expense', 'head': 'Freight', 'amt': 300}],
      'amt': 1300,
      'lines': [{'kind': 'party', 'to': 'b', 'amt': 1300}],
    };
    final l = entryLines('general', e);
    expect(l.any((x) => x[0] == '1. From party' && x[1] == 'Sharma Traders · ₹1,000.00'), isTrue);
    expect(l.any((x) => x[0] == '2. From expense' && x[1] == 'Freight (expense) · ₹300.00'), isTrue);
    expect(entryWho('general', e), 'Sharma Traders, Freight (expense) → Greenply');
  });

  testWidgets('From side: Add Party and Add Expense; a From expense shows the profit going up', (t) async {
    await open(t, froms: const [
      {'kind': 'expense', 'head': 'Freight', 'amt': '500'},
    ], lines: const [
      {'kind': 'party', 'to': 'a', 'amt': '500'},
    ]);
    expect(find.text('Add Party'), findsNWidgets(2));
    expect(find.text('Add Expense'), findsNWidgets(2));
    expect(find.text('Add Income'), findsOneWidget);
    expect(find.text('From expense *').evaluate().isNotEmpty || find.textContaining('From expense').evaluate().isNotEmpty, isTrue);
    expect(find.textContaining('Profit goes up by ₹500.00'), findsOneWidget);
    expect(find.text('Both totals match – the entry can be saved.'), findsOneWidget);
  });

  testWidgets('a From expense with no To party is refused on the form', (t) async {
    await open(t, froms: const [
      {'kind': 'expense', 'head': 'Freight', 'amt': '500'},
    ], lines: const [
      {'kind': 'expense', 'head': 'Rent', 'amt': '500'},
    ]);
    await t.tap(find.text('Save entry'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('An expense on the From side can only go to a To party'), findsOneWidget);
  });

  testWidgets('From side short: the bar offers a From party or a From expense', (t) async {
    await open(t, froms: const [
      {'kind': 'party', 'from': 'b', 'amt': '1000'},
    ], lines: const [
      {'kind': 'party', 'to': 'a', 'amt': '1200'},
    ]);
    expect(find.text('From expense for ₹200.00'), findsOneWidget);
    await t.tap(find.text('From expense for ₹200.00'));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('From total: ₹1,200.00'), findsOneWidget);
    expect(find.textContaining('Profit goes up by ₹200.00'), findsOneWidget);
  });
}
