// Round 38: no automatic advance adjustment, the "Advance adjustment" entry, receipt moved to another party, and the
// challan discount (totals, GST, profit, sale return).
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';

M ch(String id, String date, double rate, {String? okOn, String bill = 'CASH', M extra = const {}}) => {
  'id': id, 'no': 'C-$id', 'date': date, 'okOn': okOn ?? date, 'party': 'A', 'bill': bill, 'status': 'Approved', 'paid': 0,
  'items': [{'pid': 'P1', 'qty': 1, 'rate': rate, 'gst': 18}], ...extra,
};
M rc(String id, String date, double amt, {bool memo = false, String party = 'A'}) => {
  'id': id, 'ref': 'R$id', 'date': date, 'type': 'Receipt', 'dr': memo ? 'P:$party' : 'Cash', 'cr': 'P:$party', 'amt': amt, 'bill': 'CASH',
};
M book() => {
  'parties': [
    {'id': 'A', 'name': 'Asha', 'type': 'Customer'},
    {'id': 'B', 'name': 'Bina', 'type': 'Customer'},
  ],
  'products': [{'id': 'P1', 'name': 'Ply', 'unit': 'Pcs'}],
  'purchases': [], 'settings': [{}], 'challans': <M>[], 'vouchers': <M>[],
};

void main() {
  test('an advance is not adjusted on a later challan', () {
    final db = book();
    (db['vouchers'] as List).add(rc('1', '2026-11-01', 5000));
    (db['challans'] as List).add(ch('a', '2026-11-05', 8000));
    expect(outstanding(db, 'A', 'CASH'), 8000);
    expect(advance(db, 'A', 'CASH'), 5000);
    settle(db);
    expect(due(challansOf(db).first), 8000);
    expect(challanPayments(db, challansOf(db).first)['paid'], 0);
  });

  test('money received after the challan clears it; the advance stays', () {
    final db = book();
    (db['vouchers'] as List).addAll(<M>[rc('1', '2026-11-01', 5000), rc('2', '2026-11-06', 3000)]);
    (db['challans'] as List).add(ch('a', '2026-11-05', 8000));
    expect(outstanding(db, 'A', 'CASH'), 5000);
    expect(advance(db, 'A', 'CASH'), 5000);
  });

  test('money received while the challan waited for approval is an advance', () {
    final db = book();
    (db['vouchers'] as List).add(rc('1', '2026-11-03', 1000));
    (db['challans'] as List).add(ch('a', '2026-11-01', 1000, okOn: '2026-11-10'));
    expect(outstanding(db, 'A', 'CASH'), 1000);
    expect(advance(db, 'A', 'CASH'), 1000);
  });

  test('on the approval day: money entered before the approval is an advance, after it clears the challan', () {
    final db = book();
    (db['challans'] as List).add(ch('a', '2026-11-16', 1000, okOn: '2026-11-16', extra: {'okAt': '2026-11-16T10:00:00.000Z'}));
    (db['vouchers'] as List).add({...rc('1', '2026-11-16', 600), 'createdAt': '2026-11-16T09:30:00.000Z'});
    expect(outstanding(db, 'A', 'CASH'), 1000);
    expect(advance(db, 'A', 'CASH'), 600);
    db['vouchers'] = [...vouchersOf(db), {...rc('2', '2026-11-16', 400), 'createdAt': '2026-11-16T10:05:00.000Z'}];
    expect(outstanding(db, 'A', 'CASH'), 600);
    expect(advance(db, 'A', 'CASH'), 600);
    // approving in the app sets the time; a receipt made after it (here: no server time yet) clears it
    final d2 = book();
    (d2['challans'] as List).add({...ch('b', today(), 500), 'status': 'Pending'});
    approveChallan(d2, 'b', 'me');
    (d2['vouchers'] as List).add(<String, dynamic>{...V('Receipt', 'Cash', 'P:A', 500, 'paid', 'R9', 'CASH')});
    d2['vouchers'] = vouchersOf(d2).where((v) => v['type'] == 'Receipt').toList();
    expect(outstanding(d2, 'A', 'CASH'), 0);
  });

  test('an Advance adjustment entry uses the advance on the open challans', () {
    final db = book();
    (db['vouchers'] as List).addAll(<M>[rc('1', '2026-11-01', 5000), rc('3', '2026-11-07', 4000, memo: true)]);
    (db['challans'] as List).add(ch('a', '2026-11-05', 8000));
    expect(outstanding(db, 'A', 'CASH'), 4000);
    expect(advance(db, 'A', 'CASH'), 1000);
    settle(db);
    final pay = challanPayments(db, challansOf(db).first);
    expect(pay['advance'], 4000);
    expect(str(maps(pay['rows']).first['label']), contains('R1'));
    // the adjustment moves no money: the party's ledger has only the 5000 received (no sale entries in this book)
    expect(bal(db, 'P:A'), -5000);
    // an adjustment bigger than the advance uses only what there is
    (db['vouchers'] as List).add(rc('4', '2026-11-08', 9000, memo: true));
    expect(advance(db, 'A', 'CASH'), 0);
    expect(outstanding(db, 'A', 'CASH'), 3000);
  });

  test('moving a receipt to another party changes both accounts', () {
    final db = book();
    (db['challans'] as List).add(ch('a', '2026-11-01', 2000));
    (db['vouchers'] as List).add(rc('1', '2026-11-02', 2000));
    expect(outstanding(db, 'A', 'CASH'), 0);
    final v = vouchersOf(db).first;
    v['cr'] = 'P:B';
    db['vouchers'] = [...vouchersOf(db)];
    expect(outstanding(db, 'A', 'CASH'), 2000);
    expect(advance(db, 'B', 'CASH'), 2000);
    expect(bal(db, 'P:A'), 0 + 0); // no sale entries in this test book: only the receipt moves
    expect(bal(db, 'P:B'), -2000);
  });

  test('discount: % and ₹, GST on the amount after discount, profit and return', () {
    final c = ch('d', '2026-11-01', 1000, bill: 'GST', extra: {'discPct': 10});
    var k = calc(c);
    expect(k.taxable, 900);
    expect(k.tax, 162);
    expect(k.disc, 100);
    final c2 = ch('e', '2026-11-01', 1000, bill: 'GST', extra: {'disc': 118, 'inc': true});
    k = calc(c2);
    // rates incl. GST: 1000 × 1.18 = 1180 − 118 = 1062 total
    expect(k.total, closeTo(1062, 0.01));
    expect(k.disc, 118);
    final db = book();
    (db['challans'] as List).add({...c, 'items': [{'pid': 'P1', 'qty': 2, 'rate': 1000, 'gst': 18, 'cost': 700}]});
    expect(profitOf(db, challansOf(db).first), 400); // 2 × (900 − 700)
    final r = makeReturn(db, challansOf(db).first, [[0, 1]], '2026-11-02', 'me');
    expect(total(r).abs(), closeTo(1062, 0.01)); // one piece back at the discounted rate + GST
    // the freight is not discounted
    expect(calc({...c, 'dlv': 100}).taxable, 1000);
  });

  test('round 38: record ids are unique UUIDs and numbers continue the series', () {
    final ids = {for (var i = 0; i < 20000; i++) uid()};
    expect(ids.length, 20000);
    expect(ids.every((x) => RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(x)), true);
    final cs = [{'no': 'GST-2026-27-0007'}, {'no': 'GST-2026-27-0012'}, {'no': 'CASH-2026-27-0040'}];
    expect(nextNo(cs, 'GST-2026-27-'), 'GST-2026-27-0013');
    expect(nextNo([{'ref': 'RCP-0009'}, {'ref': 'RCP-0010'}], 'RCP-', 'ref'), 'RCP-0011');
    expect(GD_DEFAULTS['godown_manager']!['view'], contains('daybook'));
    expect(GD_PAGES['daybook'], ['Day Book']);
    expect(pagesOf({'role': 'godown_manager'}, {'settings': [{}]}), contains('Day Book'));
    expect(pagesOf({'role': 'godown_worker'}, {'settings': [{}]}), isNot(contains('Day Book')));
  });
}
