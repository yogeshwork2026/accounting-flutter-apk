// Round 44: total quantity, payments read from the books, the "load more" reset.
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/pages/purchases.dart' show payBreakdown, payLabel;

void main() {
  final db = <String, dynamic>{
    'products': [
      {'id': 'P1', 'name': 'Lam', 'unit': 'Pcs'},
      {'id': 'P2', 'name': 'Ply', 'unit': 'Sheet'},
    ],
    'banks': [
      {'id': 'B1', 'name': 'HDFC Current'},
    ],
    'vouchers': <Map<String, dynamic>>[],
    'parties': [
      {'id': 'S1', 'name': 'Sup', 'type': 'Supplier'},
    ],
  };

  test('total quantity, unit by unit', () {
    expect(totalQtyText(db, [
      {'pid': 'P1', 'qty': 4},
      {'pid': 'P1', 'qty': 2},
      {'pid': 'P2', 'qty': 5},
    ]), '6 Pcs + 5 Sheet');
    expect(totalQtyText(db, []), '');
  });

  test('an old "Multi" plan with no payment entry shows as Credit, not as paid', () {
    final v = {'no': 'PUR-1', 'sup': 'S1', 'mode': 'Multi', 'total': 2746, 'paid': 0, 'bal': 2746, 'pays': [{'m': 'B1', 'amt': 2746}]};
    final b = payBreakdown(db, v);
    expect(b['lines'], isEmpty);
    expect(b['due'], 2746);
    expect(payLabel(db, v), 'Credit');
  });

  test('a real payment entry is shown with its account', () {
    final d = {...db, 'vouchers': [{'type': 'Payment', 'ref': 'PUR-2', 'dr': 'P:S1', 'cr': 'B1', 'amt': 1000}]};
    final v = {'no': 'PUR-2', 'sup': 'S1', 'mode': 'Credit', 'total': 2746, 'paid': 1000, 'bal': 1746};
    final b = payBreakdown(d, v);
    expect((b['lines'] as List).single[1], 1000);
    expect(payLabel(d, v), 'HDFC Current + Credit');
  });
}
