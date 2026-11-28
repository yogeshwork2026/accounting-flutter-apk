// Round 84: Dashboard card permissions, Dispatch states of a message
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/pages/order_chat.dart';

void main() {
  test('card permissions: both until the admin saves them, then each tick on its own', () {
    final old = {'role': 'manager', 'perms': ['r45', 'v.challan']};
    expect(canOrder(old, 'pending') && canOrder(old, 'sph'), true);
    final onlyP = {'role': 'manager', 'perms': ['r45', 'r84', 'v.orderPending']};
    expect(canOrder(onlyP, 'pending'), true);
    expect(canOrder(onlyP, 'sph'), false);
    expect(pagesOf(onlyP, {'settings': [{}]}), contains('Pending Orders'));
    expect(pagesOf(onlyP, {'settings': [{}]}), isNot(contains('SPH Orders')));
    final none = {'role': 'manager', 'perms': ['r45', 'r84']};
    expect(pagesOf(none, {'settings': [{}]}).where((p) => p.contains('Orders')), isEmpty);
    expect(canOrder({'role': 'admin', 'perms': ['r84']}, 'sph'), true);
  });

  test('dispatch state of a message', () {
    expect(dState({'id': 'a'}), '');
    expect(dState({'dispatch': {'status': 'working'}}), 'working');
    expect(dState({'dispatch': {'status': 'done', 'challanNo': 'GST-1'}}), 'done');
  });
}
