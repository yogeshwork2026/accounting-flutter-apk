// Round 132: GST / Estimated (Cash) / Mixed challan papers – smaller, one page for 7–8 products, CGST + SGST with
// their %, "Incl. GST" under the rate, Before / After Balance; a Mixed challan is SHARED in the Cash challan style at
// the rates typed before the approval.
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/core/paper.dart';
import 'package:plywood_accounts/pages/print.dart' show buildDocPdf, partyBalanceBefore;

int pages(List<int> pdf) => RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(pdf)).length;

M book({int n = 8, String bill = 'GST', double stp = 0, String no = 'GST-2026-27-1130'}) {
  final c = {
    'id': 'H1', 'no': no, 'date': '2026-12-14', 'party': 'C1', 'bill': bill, 'status': 'Approved', 'ro': true, 'inc': bill == 'GST', 'by': 'Babulal Shah',
    if (stp > 0) 'stp': stp,
    'items': [for (var i = 0; i < n; i++) {'pid': 'P${i % 3 + 1}', 'qty': 95, 'rate': 410.0 / 1.18, 'gst': 18}],
    if (bill == 'GST') 'dlv': 556.83, if (bill == 'GST') 'dlvGst': 18,
  };
  final old = {'id': 'H0', 'no': 'GST-2026-27-1000', 'date': '2026-12-01', 'party': 'C1', 'bill': 'GST', 'status': 'Approved', 'items': [{'pid': 'P1', 'qty': 1, 'rate': 1000, 'gst': 0}]};
  return {
    'parties': [{'id': 'C1', 'name': 'Deepak Plywood Hanumangarh Jn.', 'type': 'Customer', 'mobile': '9169980001', 'gst': '08ALMPG2548L1ZQ', 'address': 'Shop No 16, Sgnr Road, Hanumangarh Jn'}],
    'products': [
      {'id': 'P1', 'name': '7208 MT .72 LINER', 'unit': 'Sheet', 'gst': 18, 'hsn': '482390'},
      {'id': 'P2', 'name': 'Century Club Prime 18 mm BWP Marine Grade Plywood 8x4 Calibrated', 'unit': 'Pcs', 'gst': 18, 'hsn': '44129990'},
      {'id': 'P3', 'name': '1843 SHG', 'unit': 'Pcs', 'gst': 18, 'hsn': '48239019'},
    ],
    'challans': [old, c], 'purchases': [],
    'settings': [{'name': 'SHREE TIMBERS AND PLYWOOD', 'gst': '08BBQPK1402G1ZU', 'address': '3C 42, Gamnapeer Road', 'city': 'Bikaner', 'state': 'Rajasthan', 'phone': '9928365213', 'bank': 'Kotak Mahindra Bank', 'terms': 'Goods once sold will not be taken back.'}],
    'vouchers': [for (final v in saleEntries(old)) {...v, 'date': old['date']}, for (final v in saleEntries(c)) {...v, 'date': c['date']}], 'godowns': [{'id': 'G1', 'name': 'Main'}],
  };
}

String text(List<int> pdf) => String.fromCharCodes(pdf);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Api.prefs = await SharedPreferences.getInstance();
    Api.bookView.value = 'all'; // GST + STP view
  });
  final out = Platform.environment['PDF_OUT'];
  Future<List<int>> make(M db, {bool share = false, String name = ''}) async {
    final c = maps(db['challans']).last;
    final b = await buildDocPdf(db, c, 'challan', firstSettings(db)!, paper: Paper.a4, share: share);
    if (out != null && name.isNotEmpty) File('$out/$name.pdf').writeAsBytesSync(b);
    return b;
  }

  test('GST challan: 1 product and 8 products fit on one A4 page', () async {
    expect(pages(await make(book(n: 1), name: 'gst_1')), 1);
    expect(pages(await make(book(n: 8), name: 'gst_8')), 1);
  });
  test('Estimated (Cash) challan: 1 and 8 products on one page', () async {
    expect(pages(await make(book(n: 1, bill: 'CASH', no: 'CASH-2026-27-0485'), name: 'cash_1')), 1);
    expect(pages(await make(book(n: 8, bill: 'CASH', no: 'CASH-2026-27-0485'), name: 'cash_8')), 1);
  });
  test('Mixed challan: print (GST style) and share (Cash style) on one page each', () async {
    final db = book(n: 8, stp: 19485);
    final pr = await make(db, name: 'mixed_print'), sh = await make(db, share: true, name: 'mixed_share');
    expect(pages(pr), 1);
    expect(pages(sh), 1);
    expect(pr.length == sh.length, isFalse); // two different papers
  });
  test('Before / After balance: up to the challan date, without the challan itself', () {
    final db = book(n: 1);
    final c = maps(db['challans']).last;
    expect(partyBalanceBefore(db, 'C1', '2026-12-14', str(c['no']), {'GST'}), 1000);
    expect(partyBalanceBefore(db, 'C1', '2026-11-30', str(c['no']), {'GST'}), 0);
  });
}
