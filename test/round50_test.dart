// Round 50: one General Entry split over several From parties and expense categories – the lines of a saved entry
// and of a request, the main party's single ledger line, the Pending / Print lines, and the "amount left" bar.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/pages/entry_tabs.dart' show entryLines;
import 'package:plywood_accounts/pages/transfers.dart' show GeneralEntryForm, geLinesOf;

M jv(String id, String dr, String cr, double amt, String ref, {String cat = 'General entry', String nar = ''}) =>
    {'id': id, 'type': 'Journal', 'dr': dr, 'cr': cr, 'amt': amt, 'ref': ref, 'cat': cat, 'bill': 'CASH', 'date': '2026-11-19', 'nar': nar};

M book() => {
      'parties': [
        {'id': 'a', 'name': 'Party A', 'type': 'Customer'},
        {'id': 'b', 'name': 'Party B', 'type': 'Supplier'},
        {'id': 'c', 'name': 'Party C', 'type': 'Supplier'},
      ],
      'vouchers': [
        jv('v2', 'P:c', 'P:a', 300, 'GE-0016', nar: 'General entry GE-0016: Party A paid Party C (line 2 of 3, total ₹1,000)'),
        jv('v1', 'P:b', 'P:a', 400, 'GE-0016', nar: 'General entry GE-0016: Party A paid Party B (line 1 of 3, total ₹1,000)'),
        jv('v3', 'Expense', 'P:a', 300, 'GE-0016', cat: 'Rent', nar: 'General entry GE-0016: Party A paid expense Rent (line 3 of 3, total ₹1,000)'),
        jv('v9', 'P:b', 'P:a', 50, 'GE-0010'),
      ],
      'challans': [],
    };

void main() {
  test('the lines of a split entry, an old one-party entry and an old expense entry', () {
    final s = geLinesOf({
      'id': 'x',
      'lines': [
        {'kind': 'party', 'to': 'b', 'amt': 400},
        {'kind': 'expense', 'head': 'Rent', 'amt': 300},
      ]
    });
    expect(s.map((l) => [l['kind'], l['to'], l['head'], l['amt']]).toList(), [
      ['party', 'b', '', '400'],
      ['expense', '', 'Rent', '300'],
    ]);
    expect(geLinesOf({'id': 'y', 'kind': 'party', 'to': 'b', 'amt': 50}).single['to'], 'b');
    expect(geLinesOf({'id': 'z', 'kind': 'expense', 'head': 'Rent', 'amt': 50}).single['kind'], 'expense');
    // a round 49 request: lines without a kind are parties
    expect(geLinesOf({'lines': [{'to': 'b', 'amt': 10}, {'to': 'c', 'amt': 5}]}).every((l) => l['kind'] == 'party'), true);
  });

  test('the main party sees one ledger line with the distribution; a From party sees only its own amount', () {
    final db = book();
    final a = ledgerVs(db, 'P:a');
    final ge = a.where((v) => v['ref'] == 'GE-0016').toList();
    expect(ge.length, 1);
    expect(n0(ge.single['amt']), 1000);
    expect((ge.single['split'] as List).length, 3);
    expect(a.where((v) => v['ref'] == 'GE-0010').length, 1); // another entry stays its own line
    final b = ledgerVs(db, 'P:b').where((v) => v['ref'] == 'GE-0016').toList();
    expect(b.length, 1);
    expect(n0(b.single['amt']), 400);
    // the detail page's Distribution table is in line order
    expect(geSplitOf(db, 'GE-0016').map((v) => v['id']).toList(), ['v1', 'v2', 'v3']);
    expect(bal(db, 'P:a'), -1050);
  });

  test('Pending / Deleted / Print show To party and every line', () {
    store.db = book();
    final l = entryLines('general', {
      'date': '2026-11-19',
      'no': 'GE-0016',
      'from': 'a',
      'amt': 1000,
      'lines': [
        {'kind': 'party', 'to': 'b', 'amt': 400},
        {'kind': 'party', 'to': 'c', 'amt': 300},
        {'kind': 'expense', 'head': 'Rent', 'amt': 300},
      ],
    });
    expect(l.any((x) => x[0] == 'To party' && x[1] == 'Party A'), true);
    expect(l.any((x) => x[0] == '1. From party' && x[1] == 'Party B · ₹400.00'), true);
    expect(l.any((x) => x[0] == '3. Expense category' && x[1] == 'Rent · ₹300.00'), true);
    expect(l.any((x) => x[0] == 'Amount' && x[1] == '₹1,000.00'), true);
  });

  testWidgets('₹1,000 from the To party, ₹400 to a From party: ₹600 is left and the prompt asks where it goes', (t) async {
    store.db = book();
    t.view.physicalSize = const Size(1200, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: GeneralEntryForm(devFrom: 'a', devAmt: '1000', devLines: const [
            {'kind': 'party', 'to': 'b', 'amt': '400'},
          ]),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('To party *').evaluate().isNotEmpty || find.textContaining('To party').evaluate().isNotEmpty, true);
    expect(find.textContaining('From party').evaluate().isNotEmpty, true);
    expect(find.textContaining('Which party should receive the remaining ₹600.00?'), findsOneWidget);
    // the old labels are gone
    expect(find.textContaining('From party (paid by)'), findsNothing);
    expect(find.textContaining('To party (paid to)'), findsNothing);
    await t.tap(find.textContaining('Another party for ₹600.00').first);
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('The whole amount is distributed.'), findsOneWidget);
    expect(find.textContaining('Which party should receive'), findsNothing);
  });

  test('purchase: Inclusive GST keeps the typed total, Exclusive adds GST on it', () {
    final inc = purchaseLineMath(1180, 18, true);
    expect(inc.amt, 1000);
    expect(inc.tax, 180);
    expect(inc.total, 1180); // saved without any GST added
    final exc = purchaseLineMath(1000, 18, false);
    expect(exc.amt, 1000);
    expect(exc.tax, 180);
    expect(exc.total, 1180); // the rate, its GST under it, and the total with GST saved
    // odd figures still add up to the typed total
    final o = purchaseLineMath(999.99, 12, true);
    expect(r2(o.amt + o.tax), 999.99);
    // 0% GST: nothing to take out or add
    expect(purchaseLineMath(500, 0, true).tax, 0);
  });

  testWidgets('round 51: the To party amount fills the From party line, and each new party gets what is left', (t) async {
    store.db = book();
    t.view.physicalSize = const Size(1200, 2200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: GeneralEntryForm(devFrom: 'a', devAmt: '', devLines: const [
            {'kind': 'party', 'to': 'b', 'amt': ''},
          ]),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 100));
    // no Group dropdown any more
    expect(find.text('Group'), findsNothing);
    final amtBox = find.byType(TextField).first; // the To party's Amount (the date is a picker)
    await t.enterText(amtBox, '1000');
    await t.pump(const Duration(milliseconds: 100));
    expect(find.text('The whole amount is distributed.'), findsOneWidget);
    // the first party is lowered to 400 by hand → ₹600 left → Add party gets the 600
    final line1 = find.byWidgetPredicate((w) => w is TextField && w.controller?.text == '1000').last;
    await t.enterText(line1, '400');
    await t.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('remaining ₹600.00'), findsOneWidget);
    await t.tap(find.text('Add party'));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byWidgetPredicate((w) => w is TextField && w.controller?.text == '600'), findsOneWidget);
    expect(find.text('The whole amount is distributed.'), findsOneWidget);
  });
}
