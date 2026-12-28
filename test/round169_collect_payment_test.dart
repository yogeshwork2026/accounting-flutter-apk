// Round 169: Challans › Approved › ⋮ › Collect Payment. The receipt it makes carries the challan (forCh): it clears
// that challan first, the rest goes oldest first; a challan not yet due (or another party) falls back to oldest first.
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/core/store.dart' show DataLayer;
import 'package:plywood_accounts/pages/payments.dart' show clearedText, billTotalOf;

M ch(String id, String no, String date, double rate) => {
      'id': id,
      'no': no,
      'date': date,
      'party': 'p1',
      'bill': 'GST',
      'status': 'Approved',
      'okOn': date,
      'items': [
        {'pid': 'x', 'qty': 1, 'rate': rate, 'gst': 0},
      ],
    };

M rc(String id, String date, double amt, [String? forCh]) => {
      'id': id,
      'type': 'Receipt',
      'date': date,
      'dr': 'Cash',
      'cr': 'P:p1',
      'amt': amt,
      'ref': id,
      'bill': 'GST',
      if (forCh != null) 'forCh': forCh,
    };

Map<String, double> paidBy(PartyAlloc a) {
  final out = <String, double>{};
  a.out.forEach((_, l) {
    for (final x in l) {
      if (x['c'] is Map) {
        final no = str((x['c'] as Map)['no']);
        out[no] = r2((out[no] ?? 0) + n0(x['amt']));
      }
    }
  });
  return out;
}

void main() {
  final o = <String, dynamic>{'side': 'Dr', 'amt': 0};
  final c1 = ch('c1', 'CH-1', '2026-12-01', 1000), c2 = ch('c2', 'CH-2', '2026-12-10', 500);
  final c1Amt = billAmt(c1, 'GST'), c2Amt = billAmt(c2, 'GST');

  test('a plain receipt still clears the oldest challan first', () {
    final a = allocCore('p1', 'GST', o, [rc('r1', '2026-12-20', c2Amt)], [], [], [c1, c2]);
    expect(paidBy(a)['CH-1'], c2Amt);
    expect(paidBy(a)['CH-2'], isNull);
  });

  test('a Collect Payment receipt clears its own challan', () {
    final a = allocCore('p1', 'GST', o, [rc('r1', '2026-12-20', c2Amt, 'c2')], [], [], [c1, c2]);
    expect(paidBy(a)['CH-2'], c2Amt);
    expect(paidBy(a)['CH-1'], isNull);
    expect(a.due, r2(c1Amt));
  });

  test('money over the challan goes to the oldest dues', () {
    final a = allocCore('p1', 'GST', o, [rc('r1', '2026-12-20', c2Amt + 100, 'c2')], [], [], [c1, c2]);
    expect(paidBy(a)['CH-2'], c2Amt);
    expect(paidBy(a)['CH-1'], 100);
  });

  test('a part payment keeps the challan in its oldest-first place', () {
    final a = allocCore('p1', 'GST', o, [rc('r1', '2026-12-20', 100, 'c2'), rc('r2', '2026-12-21', 50)], [], [], [c1, c2]);
    expect(paidBy(a)['CH-2'], 100);
    expect(paidBy(a)['CH-1'], 50); // the plain receipt after it still pays the oldest
  });

  test('a challan not due yet on the receipt date: oldest first (as before)', () {
    final a = allocCore('p1', 'GST', o, [rc('r1', '2026-12-05', 200, 'c2')], [], [], [c1, c2]);
    expect(paidBy(a)['CH-1'], 200);
    expect(paidBy(a)['CH-2'], isNull);
  });

  test('the link is sent to the server', () {
    expect(DataLayer.voucherBody(rc('r1', '2026-12-20', 10, 'c2'))['forCh'], 'c2');
    expect(DataLayer.voucherBody(rc('r1', '2026-12-20', 10)).containsKey('forCh'), isFalse);
  });

  test('money received on approval of a newer challan clears that challan, not the oldest (RCP-0597 / CASH-0555)', () {
    // before round 169 the receipt "Received on approval of CH-2" went to CH-1 (oldest first)
    final a = allocCore('p1', 'GST', o, [rc('r1', '2026-12-20', c2Amt, 'c2')], [], [], [c1, c2]);
    expect(paidBy(a).keys, ['CH-2']);
  });

  test('"Advance adjusted on <challan>" uses the advance on that challan', () {
    final adv = rc('r0', '2026-11-20', 300); // money before both challans: an advance
    final memo = {...rc('m1', '2026-12-20', 200, 'c2'), 'dr': 'P:p1'};
    final a = allocCore('p1', 'GST', o, [adv, memo], [], [], [c1, c2]);
    expect(paidBy(a)['CH-2'], 200);
    expect(paidBy(a)['CH-1'], isNull);
  });

  test('a receipt that clears part of a bill shows the bill\'s whole amount too', () {
    final r = {'amt': 100, 'v': rc('r1', '2026-12-20', 100), 'al': [{'c': c1, 'amt': 100}]};
    expect(clearedText(r), contains('of ${money(billTotalOf(c1))}'));
    final r2 = {'amt': c1Amt, 'v': rc('r1', '2026-12-20', c1Amt), 'al': [{'c': c1, 'amt': c1Amt}]};
    expect(clearedText(r2), isNot(contains(' of ')));
  });
}
