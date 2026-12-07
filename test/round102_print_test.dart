// Round 102: the Purchase print in the Challan print's layout – payments listed one by one under the Total (as on a
// challan), then Balance due; no fixed "STP Paid / Bank Paid / Total Paid" rows.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/paper.dart';
import 'package:plywood_accounts/pages/print.dart' show buildPurchasePdf;
import 'package:plywood_accounts/pages/purchases.dart' show purchasePrintSpec, purchasePayRows;

M book() => {
  'parties': [
    {'id': 's1', 'name': 'Jindal Agency', 'type': 'Supplier', 'gst': '08ABCDE1234F1Z5', 'address': 'Jaipur'},
  ],
  'settings': [
    {'name': 'Demo Plywood', 'gst': '08AAAAA0000A1Z5', 'godowns': [{'id': 'G1', 'name': 'Main'}]},
  ],
  'banks': [{'id': 'b1', 'name': 'HDFC', 'kind': 'Bank'}],
  'products': [
    {'id': 'p1', 'name': 'Ezeespray', 'unit': 'Pcs', 'gst': 18, 'hsn': '3208'},
    {'id': 'p2', 'name': 'Laminate 1mm 8x4', 'unit': 'Sq.Ft', 'alt': 'Pcs', 'af': 32, 'gst': 18, 'hsn': '4823'},
  ],
  'purchases': [
    {'id': 'l1', 'inv': 'I1', 'invNo': 'PUR-2026-27-0007', 'date': '2026-11-27', 'sup': 's1', 'billNo': '1080', 'bill': 'GST', 'gd': 'G1', 'pid': 'p1', 'qty': 12, 'amt': 5975.4, 'gst': 18, 'tax': 1075.57, 'round': 0.03, 'mode': 'Credit'},
    {'id': 'l2', 'inv': 'I1', 'invNo': 'PUR-2026-27-0007', 'date': '2026-11-27', 'sup': 's1', 'billNo': '1080', 'bill': 'GST', 'gd': 'G1', 'pid': 'p2', 'qty': 384, 'amt': 9600, 'gst': 18, 'tax': 1728, 'mode': 'Credit'},
  ],
  'vouchers': [
    {'id': 'v1', 'type': 'Purchase', 'dr': 'Purchase', 'cr': 'P:s1', 'amt': 18379, 'ref': 'PUR-2026-27-0007', 'date': '2026-11-27', 'bill': 'GST'},
    {'id': 'v2', 'type': 'Payment', 'dr': 'P:s1', 'cr': 'Cash', 'amt': 5000, 'ref': 'PUR-2026-27-0007', 'date': '2026-11-28', 'vno': 'PAY-12'},
    {'id': 'v3', 'type': 'Payment', 'dr': 'P:s1', 'cr': 'b1', 'amt': 8000, 'ref': 'PUR-2026-27-0007', 'date': '2026-11-30', 'vno': 'PAY-13'},
  ],
  'challans': [],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
  });

  test('purchase print: each payment, then Total paid and Balance due (no fixed STP / Bank / Total Paid rows)', () async {
    final db = book();
    final sp = purchasePrintSpec(db, {'no': 'PUR-2026-27-0007', 'date': '2026-11-27', 'sup': 's1', 'bill': 'GST', 'billNo': '1080', 'by': 'Admin'});
    final labels = sp.payRows.map((r) => r[0]).toList();
    expect(labels.where((l) => l.startsWith('STP paid')).length, 1);
    expect(labels.where((l) => l.startsWith('Bank paid')).length, 1);
    expect(labels, contains('Balance due'));
    expect(labels.any((l) => l == 'STP Paid' || l == 'Bank Paid' || l == 'Total Paid'), isFalse);
    expect(sp.head, containsAll(['Description', 'HSN', 'Qty', 'Taxable', 'GST %', 'Amount']));
    expect(sp.totRows.map((r) => r[0]), containsAll(['Taxable value', 'CGST', 'SGST']));
    // nothing paid: Paid ₹0 and the balance
    final none = purchasePayRows({...db, 'vouchers': []}, {'no': 'PUR-2026-27-0007', 'sup': 's1', 'paid': 0, 'bal': 100}, 100);
    expect(none.map((r) => r[0]).toList(), ['Paid', 'Balance due']);
    final bytes = await buildPurchasePdf(sp, asMap((db['settings'] as List).first), Paper.a4);
    final out = Directory('build/r102');
    out.createSync(recursive: true);
    File('build/r102/purchase.pdf').writeAsBytesSync(bytes);
    expect(bytes.length, greaterThan(1000));
  });
}
