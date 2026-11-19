// Round 46 (point 7): the approval date and the "Received on" date picked on the Approve challan screen.
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';

M book() => {
  'parties': [{'id': 'A', 'name': 'Asha', 'type': 'Customer'}],
  'products': [{'id': 'P1', 'name': 'Ply', 'unit': 'Pcs'}],
  'purchases': [], 'settings': [{}], 'vouchers': <M>[],
  'challans': <M>[{
    'id': 'a', 'no': 'C-a', 'date': '2026-11-10', 'party': 'A', 'bill': 'CASH', 'status': 'Pending', 'paid': 0,
    'items': [{'pid': 'P1', 'qty': 1, 'rate': 1970, 'gst': 0}],
  }],
};
M rc(String date, double amt, {String? at}) => {
  ...V('Receipt', 'Cash', 'P:A', amt, 'Received on approval of C-a', 'RCP-1', 'CASH'), 'date': date, if (at != null) 'createdAt': at,
};

void main() {
  test('a back-dated approval with money received that day clears the challan', () {
    final db = book();
    approveChallan(db, 'a', 'me', on: '2026-11-12');
    final c = challansOf(db).first;
    expect(c['okOn'], '2026-11-12');
    expect(c['okAt'], isNull);
    // the sale stays on the challan date
    expect(vouchersOf(db).where((v) => v['type'] != 'Receipt').every((v) => v['date'] == '2026-11-10'), isTrue);
    (db['vouchers'] as List).add(rc('2026-11-12', 1970, at: '2026-11-18T09:00:00.000Z'));
    expect(outstanding(db, 'A', 'CASH'), 0);
    expect(advance(db, 'A', 'CASH'), 0);
    // the receipt is in the party's ledger on the picked date
    expect(vouchersOf(db).firstWhere((v) => v['type'] == 'Receipt')['date'], '2026-11-12');
  });

  test('money received on a later date than the approval clears it too; part payment leaves the rest due', () {
    final db = book();
    approveChallan(db, 'a', 'me', on: '2026-11-12');
    (db['vouchers'] as List).add(rc('2026-11-15', 970));
    expect(outstanding(db, 'A', 'CASH'), 1000);
    expect(advance(db, 'A', 'CASH'), 0);
  });

  test('approving today keeps the approval time as before', () {
    final db = book();
    approveChallan(db, 'a', 'me');
    final c = challansOf(db).first;
    expect(c['okOn'], today());
    expect(c['okAt'], isNotNull);
  });
}
