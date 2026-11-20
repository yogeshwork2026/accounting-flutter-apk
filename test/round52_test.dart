// Round 52 → 55: "Cash for party" on a purchase – an amount added to the supplier's Cash balance (its own ledger line)
// on approval. The purchase bill, its total and its GST do not change. Payments go to the GST bill first.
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
  test('approving with ₹500 cash for party: the bill stays ₹5,000 (GST unchanged) and ₹500 goes to the Cash account', () {
    final d = book();
    acceptPurchase(d, 'I1', 'admin', stp: 500);
    final v = purchaseInvoices(d).first;
    expect(v['stp'], 500);
    expect(v['total'], 5000);
    expect(purchaseCashPart(v), 500);
    expect(sumOf(d, 'GST'), 5000);
    expect(sumOf(d, 'CASH'), 500);
    final gst = r2(sum(vouchersOf(d).where((x) => str(x['dr']).startsWith('Input')), (x) => n0(x['amt'])));
    expect(gst, 762.71);
    expect(vouchersOf(d).every((x) => x['cr'] == 'P:s'), true);
    expect(vouchersOf(d).where((x) => x['cat'] == CASH_FOR_PARTY).length, 1);
  });

  test('the cash for party amount is its own line in the supplier ledger', () {
    final d = book(mode: 'Credit');
    for (final p in purchasesOf(d)) {
      p['bill'] = 'CASH';
      p['tax'] = 0;
    }
    acceptPurchase(d, 'I1', 'admin', stp: 500);
    final rows = ledgerVs(d, 'P:s').where((x) => x['ref'] == 'PUR-0001').toList();
    expect(rows.length, 2);
    expect(rows.map((x) => n0(x['amt'])).toSet(), {4237.29, 500.0});
  });

  test('without a cash amount the purchase books as before', () {
    final d = book();
    acceptPurchase(d, 'I1', 'admin', stp: 0);
    expect(sumOf(d, 'GST'), 5000);
    expect(sumOf(d, 'CASH'), 0);
  });

  test('the cash amount can be more than the bill total, and works on a Cash bill too', () {
    expect(purchaseCashPart({'bill': 'GST', 'sup': 's', 'stp': 9000, 'total': 5000}), 9000);
    expect(purchaseCashPart({'bill': 'CASH', 'sup': 's', 'stp': 500, 'total': 5000}), 500);
    expect(purchaseCashPart({'bill': 'GST', 'sup': '', 'stp': 500, 'total': 5000}), 0);
  });

  test('paid now: the bill is paid on GST, the cash amount stays owed on Cash', () {
    final d = book(mode: 'Cash');
    acceptPurchase(d, 'I1', 'admin', stp: 500);
    expect(sumOf(d, 'GST', type: 'Payment'), 5000);
    expect(sumOf(d, 'CASH', type: 'Payment'), 0);
    expect(purchaseInvoices(d).first['bal'], 0);
  });

  test('a later payment fills the GST bill first, then the cash amount', () {
    final d = book();
    acceptPurchase(d, 'I1', 'admin', stp: 500);
    final pi = purchaseInvoices(d).first;
    expect(invPayParts(d, pi, 5300), [('GST', 5000.0), ('CASH', 300.0)]);
    expect(invPayParts(d, pi, 1000), [('GST', 1000.0)]);
  });
}
