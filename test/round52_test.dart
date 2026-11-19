// Round 52: a GST purchase approved with a cash part – the GST bill is (total − cash) with its GST on that part, the cash
// part is booked on the Cash account, and payments go to the GST part first.
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';

M book({String mode = 'Credit'}) => {
      'parties': [
        {'id': 's', 'name': 'Supplier S', 'type': 'Supplier'},
      ],
      'products': [
        {'id': 'P1', 'name': 'Ply', 'unit': 'Pcs'},
      ],
      // ₹4,237.29 + 18% GST ₹762.71 = ₹5,000
      'purchases': [
        {'id': 'B1', 'inv': 'I1', 'invNo': 'PUR-0001', 'date': '2026-11-19', 'pid': 'P1', 'qty': 10, 'amt': 4237.29, 'gst': 18, 'tax': 762.71, 'sup': 's', 'bill': 'GST', 'mode': mode, 'pend': true},
      ],
      'vouchers': [],
      'challans': [],
      'settings': [{}],
    };

double sumOf(M d, String bill, {String type = 'Purchase'}) =>
    r2(sum(vouchersOf(d).where((v) => v['type'] == type && v['bill'] == bill), (v) => n0(v['amt'])));

void main() {
  test('approving with ₹500 cash: GST bill ₹4,500 with scaled GST, cash part ₹500, both saved', () {
    final d = book();
    acceptPurchase(d, 'I1', 'admin', stp: 500);
    final v = purchaseInvoices(d).first;
    expect(v['stp'], 500);
    expect(purchaseCashPart(v), 500);
    expect(sumOf(d, 'GST'), 4500);
    expect(sumOf(d, 'CASH'), 500);
    expect(r2(sumOf(d, 'GST') + sumOf(d, 'CASH')), 5000);
    final gst = r2(sum(vouchersOf(d).where((x) => str(x['dr']).startsWith('Input')), (x) => n0(x['amt'])));
    expect(gst, r2(762.71 * 4500 / 5000));
    expect(vouchersOf(d).every((x) => x['cr'] == 'P:s'), true);
  });

  test('without a cash part the purchase books as before', () {
    final d = book();
    acceptPurchase(d, 'I1', 'admin', stp: 0);
    expect(sumOf(d, 'GST'), 5000);
    expect(sumOf(d, 'CASH'), 0);
  });

  test('a cash part never exceeds the total and is 0 on a Cash bill', () {
    expect(purchaseCashPart({'bill': 'GST', 'sup': 's', 'stp': 9000, 'total': 5000}), 5000);
    expect(purchaseCashPart({'bill': 'CASH', 'sup': 's', 'stp': 500, 'total': 5000}), 0);
  });

  test('paid now: the payment is split GST part first, then cash part', () {
    final d = book(mode: 'Cash');
    acceptPurchase(d, 'I1', 'admin', stp: 500);
    expect(sumOf(d, 'GST', type: 'Payment'), 4500);
    expect(sumOf(d, 'CASH', type: 'Payment'), 500);
  });

  test('a later payment fills the GST due first', () {
    final d = book();
    acceptPurchase(d, 'I1', 'admin', stp: 500);
    final pi = purchaseInvoices(d).first;
    expect(invPayParts(d, pi, 4800), [('GST', 4500.0), ('CASH', 300.0)]);
    expect(invPayParts(d, pi, 1000), [('GST', 1000.0)]);
  });
}
