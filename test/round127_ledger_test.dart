// Round 127: a party's ledger opens and edits only that party's own challan / purchase – never another party's
// challan or bill that carries the same number.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/pages/details.dart' show partyChallan, supplierBill;

void main() {
  final cs = [
    {'id': 'c1', 'no': 'GST-26-0007', 'party': 'P1', 'status': 'Approved'},
    {'id': 'c2', 'no': 'GST-26-0007', 'party': 'P2', 'status': 'Approved'},
    {'id': 'c3', 'no': 'CASH-26-0001', 'party': 'P2', 'status': 'Approved'},
  ];

  test('the ledger party\'s challan opens, not the other party\'s with the same number', () {
    expect(partyChallan(cs, no: 'GST-26-0007', party: 'P2')?['id'], 'c2');
    expect(partyChallan(cs, no: 'GST-26-0007', party: 'P:P1')?['id'], 'c1');
    expect(partyChallan(cs, no: 'GST-26-0007 (STP)', party: 'P2')?['id'], 'c2');
  });

  test('an entry left in P1\'s ledger for a challan that is now P2\'s does not open P2\'s challan', () {
    // the challan CASH-26-0001 was moved to P2; an old entry of it in P1's ledger finds nothing for P1
    expect(partyChallan(cs, no: 'CASH-26-0001', party: 'P1'), isNull);
    // even with the challan's id on the entry
    expect(partyChallan(cs, id: 'c3', no: 'CASH-26-0001', party: 'P1'), isNull);
    // with no ledger party (the Sales register) the number still opens it
    expect(partyChallan(cs, no: 'CASH-26-0001')?['id'], 'c3');
  });

  test('the id wins when it is the ledger party\'s challan', () {
    expect(partyChallan(cs, id: 'c2', no: 'GST-26-0007', party: 'P2')?['id'], 'c2');
    expect(partyChallan(cs, id: 'c1', no: 'GST-26-0007', party: 'P2')?['id'], 'c2', reason: 'c1 is P1\'s – the number for P2 is used');
  });

  test('a purchase bill number used by two suppliers opens the ledger supplier\'s bill', () {
    final ps = [
      {'id': 'b1', 'no': '101', 'sup': 'S1'},
      {'id': 'b2', 'no': '101', 'sup': 'S2'},
      {'id': 'b3', 'no': '202', 'sup': ''},
    ];
    expect(supplierBill(ps, '101', 'S2')?['id'], 'b2');
    expect(supplierBill(ps, '101', 'P:S1')?['id'], 'b1');
    expect(supplierBill(ps, '101', 'S3'), isNull, reason: 'another supplier\'s bill is never opened');
    expect(supplierBill(ps, '202', 'S3')?['id'], 'b3', reason: 'a cash purchase has no supplier');
    expect(supplierBill(ps, '101', '')?['id'], 'b1');
  });

  test('the Party Ledger passes its party with every tap and Edit', () {
    final src = File('lib/pages/parties.dart').readAsStringSync();
    expect(RegExp(r"openTxn\(row\)|editLedgerTxn\(row\)|openTxn\(rows\[rows\.length - 1 - i\]\)").hasMatch(src), isFalse);
    expect("'partyId': widget.id".allMatches(src).length, greaterThanOrEqualTo(4));
  });
}
