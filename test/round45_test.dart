// Round 45: Admin / Manager only, independent Add / View / Edit / Delete ticks, the default Manager table,
// Total Qty, Party to Expense general entries and the ledger's "latest first" rows.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/pages/admin_pages.dart' show PermTable;
import 'package:plywood_accounts/pages/ledger_tail.dart' show TailRows;
import 'package:plywood_accounts/ui/widgets.dart' show Totals;

void main() {
  test('only two roles can be picked', () {
    expect(ROLES.keys.toList(), ['admin', 'manager']);
    // old Activity Log rows still show the old names
    expect(roleName('godown_worker'), 'Godown Worker');
  });

  // round 56: no Edit / Delete by default, except the ones asked for
  test('the default Manager table is the one asked for (round 56)', () {
    final d = r45Default();
    String ticks(String m) => ['a', 'v', 'e', 'd'].where((a) => d.contains('$a.$m')).join();
    for (final m in ['challan', 'payment', 'purchase', 'sales', 'receipt', 'expense', 'income', 'general', 'quote', 'daybook', 'product', 'customer', 'supplier', 'category', 'dc']) {
      expect(ticks(m), 'av', reason: m);
    }
    for (final m in ['transfer', 'ledger', 'receivables', 'vouchers']) {
      expect(ticks(m), 'ae', reason: m);
    }
    for (final m in ['opening', 'challanReport', 'gst']) {
      expect(ticks(m), 'e', reason: m);
    }
    expect(ticks('bank'), 've');
    expect(d.any((p) => p.startsWith('d.')), false);
    expect(R45_MODULES.length, 23);
  });

  test('round 56: every module waits for the Admin', () {
    for (final m in R45_MODULES) {
      expect(waitsForApproval({'role': 'manager'}, m[0] as String), true, reason: m[0] as String);
    }
    expect(waitsForApproval({'role': 'admin'}, 'customer'), false);
  });

  test('each tick is its own right', () {
    final m = {'role': 'manager', 'perms': ['r45', 'e.challan']};
    expect(can(m, 'challan', 'e'), true);
    expect(can(m, 'challan', 'd'), false); // Edit no longer brings Delete
    expect(can(m, 'challan', 'a'), false);
    expect(can(m, 'challan', 'v'), false);
    expect(can({'role': 'admin'}, 'transfer', 'd'), true);
    // View opens the page; Add alone makes the + menu entry
    expect(pagesOf({'role': 'manager', 'perms': ['r45', 'v.ledger']}), contains('Ledger'));
    expect(pagesOf({'role': 'manager', 'perms': ['r45', 'a.receipt']}).contains('Customer Payments'), false);
    expect(canCreate({'role': 'manager', 'perms': ['r45', 'a.receipt']}, null, 'receipt'), true);
    // every Manager has the Approvals page (their own requests); approving challans is the Admin's
    expect(pagesOf({'role': 'manager', 'perms': ['r45']}), contains('Approvals'));
    expect(canDo({'role': 'manager', 'perms': ['r45', 'e.challan', 'd.challan']}, 'approve'), false);
  });

  testWidgets('ticking Edit does not tick Delete', (t) async {
    final on = <String>{};
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (ctx, ss) => PermTable(rows: const [['challan', 'Challan'], ['customer', 'Customer']], on: on, onChange: (k, a, v) => ss(() => v ? on.add('$a.$k') : on.remove('$a.$k'))),
        ),
      ),
    ));
    await t.tap(find.byKey(const ValueKey('perm-e.challan')));
    await t.pump();
    expect(on, {'e.challan'});
    await t.tap(find.byKey(const ValueKey('perm-a.customer')));
    await t.pump();
    expect(on, {'e.challan', 'a.customer'});
    await t.tap(find.byKey(const ValueKey('perm-e.challan')));
    await t.pump();
    expect(on, {'a.customer'});
  });

  testWidgets('Total Qty is a bold row', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Totals([totalQtyRow('12 Pcs + 4 Sheet'), ['Total', '₹100', true]]))));
    final w = t.widget<Text>(find.text('12 Pcs + 4 Sheet'));
    expect(w.style!.fontWeight, FontWeight.w800);
    expect(t.widget<Text>(find.text(TOTAL_QTY)).style!.fontWeight, FontWeight.w700);
  });

  test('a Party to Expense entry counts like a general entry for the party', () {
    final v = {'type': 'Journal', 'dr': 'Expense', 'cr': 'P:abc', 'ref': 'GE-0016', 'cat': 'Shop Rent', 'amt': 500, 'bill': 'CASH'};
    expect(isGE(v), true);
    expect(isExpenseGE(v), true);
    expect(isGE({'type': 'Journal', 'dr': 'Expense', 'cr': 'Cash', 'ref': 'JV-1'}), false);
    expect(isGE({'type': 'Journal', 'dr': 'P:x', 'cr': 'P:y', 'cat': 'General entry'}), true);
  });

  test('ledger rows are kept once each', () {
    expect(TailRows.rowKey({'id': 'v1', 'side': 'Dr', 'debit': 10, 'credit': 0}) == TailRows.rowKey({'id': 'v1', 'side': 'Cr', 'debit': 0, 'credit': 10}), false);
    final t = TailRows()
      ..rows = [{'id': 'a'}, {'id': 'b'}]
      ..total = 25;
    expect(t.before, 23); // S No of the first row shown = 24
  });
}
