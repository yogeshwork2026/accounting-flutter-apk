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

  test('godown user: own rights win over the role, role rights otherwise', () {
    final db = {'settings': [{}]};
    final roleOnly = {'role': 'godown_worker', 'extra': []};
    expect(userGodownRights(db, roleOnly)['create'], ['challan', 'quote']);
    final own = {'role': 'godown_worker', 'extra': [GD_OWN, 'c:receipt', 'v:stock']};
    expect(userGodownRights(db, own)['create'], ['receipt']);
    expect(userGodownRights(db, own)['view'], ['stock']);
    expect(canCreate(own, db, 'challan'), false);
    expect(canCreate(own, db, 'receipt'), true);
    expect(pagesOf(own, db), containsAll(['Products & Stocks', 'Customer Payments']));
    expect(pagesOf(own, db).contains('Challans'), false);
    // a manager is unaffected
    expect(canCreate({'role': 'manager', 'extra': ['Purchases']}, db, 'purchase'), true);
  });

  test('serial numbers run on across loaded pages', () {
    expect(sno(0), '01');
    expect(sno(24, 3, 10), '25');
  });
}
