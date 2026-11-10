// Round 11: the Add product picker with 1,700 products – where the time went, and that the fast path gives the same result
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/pages/doc.dart';

M book() {
  final cats = [for (var i = 0; i < 10; i++) {'id': 'C$i', 'name': 'Cat $i'}, for (var i = 0; i < 40; i++) {'id': 'S$i', 'name': 'Sub $i', 'parent': 'C${i % 10}'}];
  final products = [for (var i = 0; i < 1700; i++) {'id': 'P$i', 'name': 'Item $i', 'cid': 'S${i % 40}', 'unit': i % 5 == 0 ? 'Sq.Ft' : 'Pcs', 'af': i % 5 == 0 ? 32 : '', 'alt': i % 5 == 0 ? 'Pcs' : '', 'hsn': '4412'}];
  final purchases = [for (var i = 0; i < 3400; i++) {'id': 'B$i', 'pid': 'P${i % 1700}', 'qty': 50, 'gd': i % 2 == 0 ? 'G1' : 'G2'}];
  final challans = [for (var i = 0; i < 600; i++) {'id': 'H$i', 'status': 'Approved', 'items': [for (var j = 0; j < 4; j++) {'pid': 'P${(i * 7 + j) % 1700}', 'qty': 2, 'gd': 'G1'}]}];
  return {'cats': cats, 'products': products, 'purchases': purchases, 'challans': challans, 'settings': [{'godowns': [{'id': 'G1', 'name': 'A'}, {'id': 'G2', 'name': 'B'}]}]};
}

void main() {
  test('stock index = stockQty, and the picker list is fast', () {
    final db = book();
    for (final pid in ['P0', 'P5', 'P1699', 'P77']) {
      expect(stockQtyFast(db, pid), stockQty(db, pid));
      expect(stockQtyFast(db, pid, 'G1'), stockQty(db, pid, 'G1'));
    }
    // the old way: one full scan of the book per product
    final sw = Stopwatch()..start();
    for (final p in productsOf(db).take(170)) {
      stockQty(db, p['id']);
    }
    final old10pct = sw.elapsedMilliseconds;
    sw.reset();
    final o1 = prodOpts(db, true);
    final first = sw.elapsedMilliseconds;
    sw.reset();
    for (var k = 0; k < 50; k++) {
      prodOpts(db, true);
      prodOptsIn(db, true, 'C3');
    }
    final again = sw.elapsedMilliseconds;
    // ignore: avoid_print
    print('old: 170 of 1700 products took ${old10pct} ms (x10 for all, on every key press) · new: first build $first ms, 50 more builds $again ms');
    expect(o1.length, 1700);
    expect(prodOptsIn(db, true, 'C3').length, 170);
    expect(again < 50, true);
  });
}
