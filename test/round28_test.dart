// Round 28: a tax challan approved as 90 GST + 10 cash (STP) shows 90 in the GST column and 10 in the Cash column of
// the party ledger (screen, print and share), not 100 in GST.
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/pages/print.dart' show ledgerPdfCols;
import 'package:plywood_accounts/core/api.dart' show Api;

void main() {
  test('split GST + cash challan stays two ledger lines', () {
    Api.bookView.value = 'all'; // round 92: the STP columns are in GST + STP mode
    addTearDown(() => Api.bookView.value = 'gst');
    final c = {
      'id': 'H1', 'no': 'GST-2026-27-0001', 'date': '2026-11-14', 'party': 'C1', 'bill': 'GST', 'status': 'Approved', 'ro': true,
      'stp': 10, 'items': [{'pid': 'P1', 'qty': 1, 'rate': 84.75, 'gst': 18}],
    };
    final db = <String, dynamic>{
      'parties': [{'id': 'C1', 'name': 'Cust', 'type': 'Customer'}],
      'products': [{'id': 'P1', 'name': 'Ply', 'unit': 'Pcs', 'gst': 18}],
      'challans': [c], 'purchases': [], 'settings': [{}],
      'vouchers': saleEntries(c),
    };
    final vs = ledgerVs(db, 'P:C1');
    expect(vs.length, 2);
    final rows = [for (final v in vs) {'date': v['date'], 'type': v['type'], 'bill': v['bill'], 'ref': v['ref'], 'debit': v['amt'], 'credit': 0}];
    final cols = ledgerPdfCols(rows, balance: false);
    expect(cols.totals, [money(90), money(0), money(10), money(0)]);
    // round 30: one row for the challan – 90 under GST Debit and 10 under Cash Debit
    expect(cols.rows.length, 1);
    expect(cols.rows[0].sublist(2, 6), [money(90), '', money(10), '']);
  });
}
