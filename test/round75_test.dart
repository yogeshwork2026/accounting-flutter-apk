// Round 75: a Claim goes to the server with the challan (it was saved as a Discount); the Claim and the round off give
// the same total in the preview and after saving.
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/core/store.dart' show DataLayer;

void main() {
  final c = {
    'id': 'H1', 'no': 'GST-2026-27-0001', 'date': '2026-11-26', 'party': 'P1', 'bill': 'GST', 'inter': false, 'status': 'Pending', 'ro': true,
    'disc': 500, 'claim': true,
    'items': [
      {'pid': 'X1', 'qty': 10, 'rate': 47.3, 'gst': 18},
      {'pid': 'X2', 'qty': 3, 'rate': 1450, 'gst': 18},
    ],
  };

  test('the challan sent to the server carries the Claim and the round off', () {
    final b = DataLayer.challanBody(c);
    expect(b['claim'], true);
    expect(b['ro'], true);
    expect(b['disc'], 500);
  });

  test('Claim ₹500 is ADDED: (473 + 4,350 + 500) + 18% GST = 6,281.14 → rounded ₹6,281', () {
    final k = calc(c);
    expect(k.total, 6281.0);
    expect(k.ro, closeTo(-0.14, 0.001));
    // the same challan read back without the Claim flag (the old bug) would be a Discount – a different total
    expect(calc({...c, 'claim': false}).total, 5101.0);
  });
}
