// Round 89 checks: the desktop global search (Challan, Receipt, Payment, Purchase, Bank by name / number / amount)
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/pages/global_search.dart';

void main() {
  final db = <String, dynamic>{
    'parties': [
      {'id': 'p1', 'name': 'Maa Aashapura Hardware', 'type': 'Customer'},
      {'id': 'p2', 'name': 'Nanda Hardware', 'type': 'Customer'},
      {'id': 's1', 'name': 'Greenply Industries', 'type': 'Supplier'},
    ],
    'products': [],
    'challans': [
      {'id': 'c1', 'no': 'CASH-0012', 'date': '2026-11-30', 'party': 'p1', 'bill': 'CASH', 'status': 'Pending', 'items': [{'qty': 5, 'rate': 900, 'gst': 0}]},
      {'id': 'c2', 'no': 'GST-0003', 'date': '2026-11-29', 'party': 'p2', 'bill': 'CASH', 'status': 'Approved', 'items': [{'qty': 2, 'rate': 1250, 'gst': 0}]},
    ],
    'vouchers': [
      {'id': 'v1', 'type': 'Receipt', 'date': '2026-11-30', 'dr': 'Cash', 'cr': 'P:p1', 'amt': 4500, 'ref': 'RCP-0005'},
      {'id': 'v2', 'type': 'Payment', 'date': '2026-11-28', 'dr': 'P:s1', 'cr': 'b1', 'amt': 12000, 'vno': 'PAY-0003'},
      {'id': 'v3', 'type': 'Transfer', 'date': '2026-11-27', 'dr': 'b1', 'cr': 'Cash', 'amt': 7000, 'vno': 'TRF-0001'},
    ],
    'purchases': [],
    'settings': [
      {'id': 'co', 'banks': [{'id': 'b1', 'name': 'SBI Bikaner', 'kind': 'Bank', 'accountNo': '30112233'}]},
    ],
  };
  test('name finds the challan and the receipt, each with its module', () {
    final r = searchBook(db, 'aashapura');
    expect(r['Challan']!.map((h) => h.no), ['CASH-0012']);
    expect(r['Receipt']!.map((h) => h.module), ['Receipt']);
    expect(r['Payment'], isEmpty);
  });
  test('number', () {
    expect(searchBook(db, 'GST-0003')['Challan']!.single.name, 'Nanda Hardware');
    expect(searchBook(db, 'pay-0003')['Payment']!.single.name, 'Greenply Industries');
    expect(searchBook(db, 'RCP-0005')['Receipt']!.single.amount, 4500);
  });
  test('amount', () {
    expect(searchBook(db, '4500')['Challan']!.single.no, 'CASH-0012'); // 5 x 900
    expect(searchBook(db, '4500')['Receipt']!.single.no, 'RCP-0005');
    expect(searchBook(db, '12,000')['Payment']!.single.no, 'PAY-0003');
    expect(searchBook(db, '7000')['Bank']!.single.sub, contains('Transfer'));
  });
  test('bank by name and account number', () {
    expect(searchBook(db, 'sbi')['Bank']!.first.row['bankId'], 'b1');
    expect(searchBook(db, '30112233')['Bank']!.first.module, 'Bank');
  });
}
