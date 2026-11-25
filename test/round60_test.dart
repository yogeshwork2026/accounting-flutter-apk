// Round 60: General Entry – From parties on top (each with its amount), To parties / Expenses below (each with its
// amount); the entry is saved only when both totals are the same.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/pages/entry_tabs.dart' show entryLines;
import 'package:plywood_accounts/pages/transfers.dart' show GeneralEntryForm, geFromsOf;

M jv(String id, String dr, String cr, double amt, String ref, {String cat = 'General entry', String nar = ''}) =>
    {'id': id, 'type': 'Journal', 'dr': dr, 'cr': cr, 'amt': amt, 'ref': ref, 'cat': cat, 'bill': 'CASH', 'date': '2026-11-21', 'nar': nar};

M book() => {
      'parties': [
        {'id': 'a', 'name': 'Party A', 'type': 'Customer'},
        {'id': 'd', 'name': 'Party D', 'type': 'Customer'},
        {'id': 'b', 'name': 'Party B', 'type': 'Supplier'},
        {'id': 'c', 'name': 'Party C', 'type': 'Supplier'},
      ],
      // A 1000 + D 500 → B 800, C 400, Rent 300 (B's 800 comes from A 800; C's 400 = A 200 + D 200; Rent from D)
      'vouchers': [
        jv('v1', 'P:b', 'P:a', 800, 'GE-0030', nar: 'x (line 1 of 3, total ₹1,500)'),
        jv('v2', 'P:c', 'P:a', 200, 'GE-0030', nar: 'x (line 2 of 3, total ₹1,500)'),
        jv('v3', 'P:c', 'P:d', 200, 'GE-0030', nar: 'x (line 2 of 3, total ₹1,500)'),
        jv('v4', 'Expense', 'P:d', 300, 'GE-0030', cat: 'Rent', nar: 'x (line 3 of 3, total ₹1,500)'),
      ],
      'challans': [],
    };

Future<void> open(WidgetTester t, {List<M>? froms, List<M>? lines}) async {
  store.db = book();
  t.view.physicalSize = const Size(1200, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: GeneralEntryForm(devFroms: froms, devLines: lines)))));
  await t.pump(const Duration(milliseconds: 100));
}

void main() {
  test('the From parties of a saved entry; an old entry has its one party', () {
    expect(geFromsOf({'from': 'a', 'amt': 1500, 'froms': [{'from': 'a', 'amt': 1000}, {'from': 'd', 'amt': 500}]}).map((x) => [x['from'], x['amt']]).toList(), [
      ['a', '1000'],
      ['d', '500'],
    ]);
    expect(geFromsOf({'from': 'a', 'amt': 700}).single['amt'], '700');
    // a round 49 request with no total: the lines are the amount
    expect(geFromsOf({'from': 'a', 'lines': [{'to': 'b', 'amt': 10}, {'to': 'c', 'amt': 5}]}).single['amt'], '15');
  });

  test('each party sees one ledger line with its own amount', () {
    final db = book();
    double one(String a) {
      final l = ledgerVs(db, a).where((v) => v['ref'] == 'GE-0030').toList();
      expect(l.length, 1, reason: a);
      return n0(l.single['amt']);
    }

    expect(one('P:a'), 1000);
    expect(one('P:d'), 500);
    expect(one('P:b'), 800);
    expect(one('P:c'), 400); // two journals (from A and from D) → one line
    expect((ledgerVs(db, 'P:c').firstWhere((v) => v['ref'] == 'GE-0030')['froms'] as List).length, 2);
  });

  test('Pending / Print list every From party and every To line', () {
    store.db = book();
    final l = entryLines('general', {
      'date': '2026-11-21',
      'from': 'a',
      'froms': [{'from': 'a', 'amt': 1000}, {'from': 'd', 'amt': 500}],
      'amt': 1500,
      'lines': [{'kind': 'party', 'to': 'b', 'amt': 800}, {'kind': 'party', 'to': 'c', 'amt': 400}, {'kind': 'expense', 'head': 'Rent', 'amt': 300}],
    });
    expect(l.any((x) => x[0] == '1. From party' && x[1] == 'Party A · ₹1,000.00'), true);
    expect(l.any((x) => x[0] == '2. From party' && x[1] == 'Party D · ₹500.00'), true);
    expect(l.any((x) => x[0] == '2. To party' && x[1] == 'Party C · ₹400.00'), true);
    expect(l.any((x) => x[0] == '3. Expense' && x[1] == 'Rent · ₹300.00'), true);
  });

  testWidgets('From parties on top, To parties / Expenses below, both totals and the difference', (t) async {
    await open(t, froms: const [
      {'from': 'a', 'amt': '1000'},
      {'from': 'd', 'amt': '500'},
    ], lines: const [
      {'kind': 'party', 'to': 'b', 'amt': '800'},
      {'kind': 'expense', 'head': 'Rent', 'amt': '300'},
    ]);
    final top = t.getTopLeft(find.textContaining('From parties', findRichText: true).first).dy, bottom = t.getTopLeft(find.textContaining('To parties / Expenses', findRichText: true).first).dy;
    expect(top < bottom, true);
    // round 64: the To side offers Add Party / Add Expense / Add Income; round 68: the From side Add Party / Add Expense
    expect(find.text('Add Expense'), findsNWidgets(2));
    expect(find.text('Add Income'), findsOneWidget);
    expect(find.text('Add Party'), findsNWidgets(2));
    expect(find.text('From total: ₹1,500.00'), findsOneWidget);
    expect(find.text('To total: ₹1,100.00'), findsOneWidget);
    expect(find.textContaining('To parties / Expenses / Income are ₹400.00 less'), findsOneWidget);
    // no single Amount field above the sections any more
    expect(find.text('Amount (₹) *').evaluate().length, 4);
    // the bar offers the difference; a new To party line gets it and the totals match
    await t.tap(find.text('To party for ₹400.00'));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('To total: ₹1,500.00'), findsOneWidget);
    expect(find.text('Both totals match – the entry can be saved.'), findsOneWidget);
  });

  testWidgets('a mismatch stops the save and says which side is short', (t) async {
    await open(t, froms: const [
      {'from': 'a', 'amt': '1000'},
    ], lines: const [
      {'kind': 'party', 'to': 'b', 'amt': '1200'},
    ]);
    expect(find.textContaining('The From side is ₹200.00 less'), findsOneWidget); // round 68 wording
    await t.tap(find.text('Save entry'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Totals do not match'), findsOneWidget);
    await t.tap(find.text('From party for ₹200.00').last);
    await t.pumpAndSettle();
    expect(find.text('From total: ₹1,200.00'), findsOneWidget);
  });

  testWidgets('a new line gets the difference by itself', (t) async {
    await open(t, froms: const [
      {'from': 'a', 'amt': '1000'},
    ], lines: const [
      {'kind': 'party', 'to': 'b', 'amt': '600'},
    ]);
    await t.tap(find.text('Add Expense').last); // round 68: the To side's (the From side has one too)
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byWidgetPredicate((w) => w is TextField && w.controller?.text == '400'), findsOneWidget);
    expect(find.text('Both totals match – the entry can be saved.'), findsOneWidget);
  });
}
