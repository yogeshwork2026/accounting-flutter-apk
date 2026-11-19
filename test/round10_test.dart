// Round 10 checks: sq.ft stock display, per-person godown rights, scroll-paging serial numbers
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/logic.dart';

void main() {
  test('sq.ft products show stock in sq.ft, others in their unit', () {
    expect(stockShow({'unit': 'Sq.Ft', 'af': 32, 'alt': 'Pcs'}, 640), (640.0, 'sq.ft'));
    expect(stockShow({'unit': 'Pcs'}, 12), (12.0, 'Pcs'));
    expect(stockShow({'unit': 'Sheet', 'sqft': 32}, 5), (5.0, 'Sheet'));
    // the challan side still counts pieces (unchanged)
    expect(pieceQty({'unit': 'Sq.Ft', 'af': 32, 'alt': 'Pcs'}, 640), (20.0, 'Pcs'));
  });

  // round 45: Godown roles are gone – a Manager follows the Add / View / Edit / Delete ticks (see round45_test.dart)
  test('round 45: what a Manager may add follows the Add ticks', () {
    final db = {'settings': [{}]};
    final m = {'role': 'manager', 'perms': ['r45', 'a.receipt', 'v.product']};
    expect(canCreate(m, db, 'challan'), false);
    expect(canCreate(m, db, 'receipt'), true);
    expect(pagesOf(m, db), contains('Products & Stocks'));
    expect(pagesOf(m, db).contains('Challans'), false);
  });

  test('serial numbers run on across loaded pages', () {
    expect(sno(0), '01');
    expect(sno(24, 3, 10), '25');
  });
}
