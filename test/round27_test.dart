// Round 27: the Receipt page worked out every customer's outstanding and advance on each build, and each of those
// scanned the whole book – with a big book the page froze. Now the book is grouped by party once.
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';

M book() {
  final parties = [for (var i = 0; i < 400; i++) {'id': 'C$i', 'name': 'Cust $i', 'type': 'Customer'}];
  final challans = [
    for (var i = 0; i < 3000; i++)
      {'id': 'H$i', 'no': 'H-$i', 'date': '2026-10-${(i % 28 + 1).toString().padLeft(2, '0')}', 'party': 'C${i % 400}', 'bill': i % 2 == 0 ? 'GST' : 'CASH', 'status': 'Approved', 'items': [{'pid': 'P1', 'qty': 2, 'rate': 100, 'gst': 18}]},
  ];
  final vouchers = [
    for (var i = 0; i < 10000; i++)
      {'id': 'V$i', 'date': '2026-11-01', 'type': 'Receipt', 'dr': 'Cash', 'cr': 'P:C${i % 400}', 'amt': 50, 'bill': i % 2 == 0 ? 'GST' : 'CASH'},
  ];
  return {'parties': parties, 'challans': challans, 'vouchers': vouchers, 'products': [{'id': 'P1', 'name': 'Ply', 'unit': 'Pcs'}], 'purchases': [], 'settings': [{}]};
}

void main() {
  test('Receipt page figures for a big book stay fast', () {
    final db = book();
    final sw = Stopwatch()..start();
    for (var k = 0; k < 3; k++) {
      allocations(db);
      for (final p in partiesOf(db)) {
        advance(db, p['id']);
        for (final b in BILL_KEYS) {
          outstanding(db, p['id'], b);
        }
      }
    }
    // ignore: avoid_print
    print('3 builds of the Receipt page figures (400 customers, 3000 challans, 10000 vouchers): ${sw.elapsedMilliseconds} ms');
    expect(sw.elapsedMilliseconds < 3000, true);
  });

  test('a new voucher list is seen at once (the index follows the book)', () {
    final db = book();
    final before = outstanding(db, 'C1', 'CASH');
    db['vouchers'] = [...vouchersOf(db), {'id': 'X', 'date': '2026-11-02', 'type': 'Receipt', 'dr': 'Cash', 'cr': 'P:C1', 'amt': 100, 'bill': 'CASH'}];
    expect(outstanding(db, 'C1', 'CASH'), closeTo(before - 100, 0.01));
  });
}
