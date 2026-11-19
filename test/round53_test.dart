// Round 53: Freight amount on a purchase invoice – part of the taxable value, GST on it at the highest GST % of the
// products on a GST bill (as on a challan), in the total and the supplier's entries.
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';

M book({String bill = 'GST', double dlv = 100, double dlvGst = 18}) => {
      'parties': [
        {'id': 's', 'name': 'Supplier S', 'type': 'Supplier'},
      ],
      'products': [
        {'id': 'P1', 'name': 'Ply', 'unit': 'Pcs'},
        {'id': 'P2', 'name': 'Laminate', 'unit': 'Pcs'},
      ],
      'purchases': [
        {'id': 'B1', 'inv': 'I1', 'invNo': 'PUR-0001', 'date': '2026-11-19', 'pid': 'P1', 'qty': 1, 'amt': 1000, 'gst': bill == 'GST' ? 18 : 0, 'tax': bill == 'GST' ? 180 : 0, 'sup': 's', 'bill': bill, 'mode': 'Credit', 'dlv': dlv, 'dlvGst': dlvGst, 'pend': true},
        {'id': 'B2', 'inv': 'I1', 'invNo': 'PUR-0001', 'date': '2026-11-19', 'pid': 'P2', 'qty': 1, 'amt': 500, 'gst': bill == 'GST' ? 12 : 0, 'tax': bill == 'GST' ? 60 : 0, 'sup': 's', 'bill': bill, 'mode': 'Credit', 'dlv': dlv, 'dlvGst': dlvGst, 'pend': true},
      ],
      'vouchers': [],
      'challans': [],
      'settings': [{}],
    };

void main() {
  test('GST bill: freight ₹100 + 18% GST is in the taxable value, the GST and the total', () {
    final v = purchaseInvoices(book()).first;
    expect(v['dlv'], 100);
    expect(v['taxable'], 1600);
    expect(v['tax'], 258);
    expect(v['total'], 1858);
  });

  test('approving posts the freight to Purchase with Input GST, supplier credited the full total', () {
    final d = book();
    acceptPurchase(d, 'I1', 'admin');
    final vs = vouchersOf(d);
    expect(r2(sum(vs.where((x) => x['cr'] == 'P:s'), (x) => n0(x['amt']))), 1858);
    expect(r2(sum(vs.where((x) => str(x['dr']).startsWith('Input')), (x) => n0(x['amt']))), 258);
    expect(r2(sum(vs.where((x) => x['dr'] == 'Purchase'), (x) => n0(x['amt']))), 1600);
  });

  test('Cash bill: freight is added with no GST', () {
    final v = purchaseInvoices(book(bill: 'CASH')).first;
    expect(v['tax'], 0);
    expect(v['total'], 1600);
  });

  test('no freight: the totals are as before', () {
    final v = purchaseInvoices(book(dlv: 0)).first;
    expect(v['total'], 1740);
  });
}
