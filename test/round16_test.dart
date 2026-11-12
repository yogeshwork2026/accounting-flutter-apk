// Round 16: the optional delivery charge is one more line of the challan, with GST added on it on a Tax challan.
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/logic.dart';

void main() {
  final it = {'pid': 'P1', 'qty': 2, 'rate': 1000, 'gst': 18};
  test('Tax challan (exclusive): GST is added on the delivery amount', () {
    final k = calc({'bill': 'GST', 'items': [it], 'dlv': 500, 'dlvGst': 18});
    expect(k.taxable, 2500);
    expect(k.tax, 450);
    expect(k.total, 2950);
    expect(k.dlv, 500);
  });
  test('Tax challan (inclusive rates): delivery still gets GST on top', () {
    final k = calc({'bill': 'GST', 'inc': true, 'items': [it], 'dlv': 500, 'dlvGst': 18});
    expect(k.total, 2950);
  });
  test('Cash challan: delivery is simply added', () {
    expect(calc({'bill': 'CASH', 'items': [it], 'dlv': 300}).total, 2300);
  });
  test('no delivery / a sale return: totals as before', () {
    expect(calc({'bill': 'GST', 'items': [it]}).total, 2360);
    expect(calc({'bill': 'GST', 'items': [it], 'ret': 'H1', 'dlv': 500, 'dlvGst': 18}).total, 2360);
  });
  test('sale entries include the delivery charge and its GST', () {
    final v = saleEntries({'no': 'GST-1', 'party': 'X', 'bill': 'GST', 'items': [it], 'dlv': 500, 'dlvGst': 18});
    expect(v.fold<double>(0, (a, e) => a + (e['amt'] as num)), 2950);
  });
  test('GST % for delivery is the highest of the products', () {
    expect(dlvRateFor([{'gst': 12}, {'gst': 18}, {'gst': 5}]), 18);
  });
}
