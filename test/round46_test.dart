// Round 46: latest ledger entry on top, the Pending / Completed line on the Dashboard cards, the Pending / Deleted
// tabs' entry lines.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/pages/entry_tabs.dart' show entryLines, ENTRY_TAB_WORD;
import 'package:plywood_accounts/pages/ledger_tail.dart' show latestFirst, TailRows;
import 'package:plywood_accounts/ui/widgets.dart' show Stat;

void main() {
  test('ledger: the latest entry is shown first, with its S No counted from the oldest', () {
    final rows = [for (var i = 1; i <= 5; i++) <String, dynamic>{'id': 'v$i'}];
    final t = TailRows()
      ..rows = rows
      ..total = 18;
    final shown = latestFirst(rows);
    expect(shown.map((x) => x.$1['id']).toList(), ['v5', 'v4', 'v3', 'v2', 'v1']);
    // S No = before + place + 1: 18, 17, 16, 15, 14
    expect(shown.map((x) => t.before + x.$2 + 1).toList(), [18, 17, 16, 15, 14]);
  });

  test('ledger (All accounts): a voucher keeps its Cr lines under its Dr line', () {
    final rows = <Map<String, dynamic>>[
      {'id': 'a'},
      {'id': 'a', 'cont': true},
      {'id': 'b'},
      {'id': 'b', 'cont': true},
      {'id': 'b', 'cont': true},
    ];
    final shown = latestFirst(rows, groups: true);
    expect(shown.map((x) => '${x.$1['id']}${x.$1['cont'] == true ? '+' : ''}').toList(), ['b', 'b+', 'b+', 'a', 'a+']);
    expect(shown.map((x) => x.$2).toList(), [1, 1, 1, 0, 0]);
  });

  testWidgets('a Dashboard card shows Pending and Completed as their own line', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox(width: 320, child: Stat(k: 'Receipt (received)', v: '₹1,000', sub: 'Cash ₹500 · Bank ₹500', pc: (2, 21))))));
    expect(find.textContaining('Pending', findRichText: true), findsOneWidget);
    expect(find.textContaining('Completed', findRichText: true), findsOneWidget);
  });

  test('the tabs cover the seven modules asked for', () {
    expect(ENTRY_TAB_WORD.keys.toSet(), {'receipt', 'payment', 'expense', 'income', 'transfer', 'general', 'quote'});
  });

  test('a pending general entry (Party to Expense) is shown with its expense category', () {
    final l = entryLines('general', {'date': '2026-11-18', 'from': 'x', 'kind': 'expense', 'head': 'Shop Rent', 'amt': 500, 'nar': 'rent'});
    // round 50: the Category (Party to Party / Party to Expense) is gone – the entry lists its lines
    // round 60: the main party is the From party again; the line is the expense
    expect(l.any((x) => x[0] == 'From party'), true);
    expect(l.any((x) => x[0] == 'Expense' && x[1] == 'Shop Rent'), true);
  });
}
