// Round 92: GST mode hides every STP figure; STP is a View-only row of the permissions table; the mode pill says
// "GST"; the dropdown stays on a phone's screen; the AI button shows the mode; back to GST by itself.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/app/shell.dart' show BookModeMenu, AiModeButton, StpGuard;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/pages/admin_pages.dart' show PermTable;
import 'package:plywood_accounts/pages/print.dart' show ledgerPdfHead, ledgerPdfCols;
import 'package:plywood_accounts/ui/icons.dart' show Ic;

void main() {
  final db = <String, dynamic>{
    'settings': [
      {'id': 'co', 'banks': [{'id': 'b1', 'name': 'HDFC', 'kind': 'Bank'}], 'godowns': []}
    ],
    'vouchers': <Map<String, dynamic>>[],
    'parties': <Map<String, dynamic>>[],
    'challans': <Map<String, dynamic>>[],
    'purchases': <Map<String, dynamic>>[],
  };
  stpHidden = () => Api.gstOnly; // as main() sets it

  test('GST mode: no STP account in any account list (Ledger dropdown, payment modes)', () {
    Api.bookView.value = 'gst';
    expect(moneyAccts(db), ['b1']);
    expect(accounts(db), isNot(contains('Cash')));
    expect(accounts(db), isNot(contains('Sales-Cash')));
    Api.bookView.value = 'all';
    expect(moneyAccts(db), ['Cash', 'b1']);
    expect(accounts(db), containsAll(['Cash', 'Sales-Cash']));
    Api.bookView.value = 'gst';
  });

  test('GST mode: the ledger PDF has no STP columns', () {
    final all = [
      {'date': '2026-11-01', 'type': 'Sale', 'ref': 'C1', 'bill': 'GST', 'debit': 100, 'credit': 0, 'balance': 100},
    ];
    Api.bookView.value = 'gst';
    expect(ledgerPdfHead, ['Date', 'Type / No', 'GST Debit', 'GST Credit', 'Balance']);
    final c = ledgerPdfCols(all);
    expect(c.rows.first.length, 5);
    expect(c.totals.length, 2);
    Api.bookView.value = 'all';
    expect(ledgerPdfHead.length, 7);
    expect(ledgerPdfCols(all).rows.first.length, 7);
    Api.bookView.value = 'gst';
  });

  testWidgets('STP is a row of the permissions table, View only', (t) async {
    final on = <String>{};
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: PermTable(rows: const [['bank', 'Bank Details'], ['stp', 'STP']], on: on, only: const {'stp': {'v'}}, onChange: (k, a, v) => v ? on.add('$a.$k') : on.remove('$a.$k')),
        ),
      ),
    ));
    expect(find.text('STP'), findsOneWidget);
    expect(find.byKey(const ValueKey('perm-v.stp')), findsOneWidget);
    for (final a in ['a', 'e', 'd']) {
      expect(find.byKey(ValueKey('perm-$a.stp')), findsNothing);
    }
    await t.tap(find.byKey(const ValueKey('perm-v.stp')));
    expect(on, contains(STP_PERM));
  });

  testWidgets('the mode menu (Dashboard Filters title) stays on a phone screen', (t) async {
    t.view.physicalSize = const Size(360 * 3, 740 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    Api.bookView.value = 'gst';
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Align(alignment: Alignment.topLeft, child: Padding(padding: EdgeInsets.only(top: 20, left: 18), child: BookModeMenu(child: Text('Filters')))),
      ),
    ));
    expect(find.text('GST'), findsNothing); // round 95: no label
    await t.tap(find.text('Filters'));
    await t.pumpAndSettle();
    final panel = find.text('GST + STP'); // round 93: the panel has only the two choices
    expect(panel, findsOneWidget);
    final r = t.getRect(find.ancestor(of: panel, matching: find.byType(Material)).first);
    expect(r.left, greaterThanOrEqualTo(7.9));
    expect(r.right, lessThanOrEqualTo(360 - 7.9));
    // round 93: only GST and GST + STP – no heading, no descriptions
    expect(find.textContaining('Activity Log'), findsNothing);
    expect(find.textContaining('password'), findsNothing);
  });

  testWidgets('the AI button is green in GST and orange in GST + STP', (t) async {
    Api.bookView.value = 'gst';
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: AiModeButton(phone: true, onTap: () {})))));
    final g = t.widget<Ic>(find.byType(Ic)).color;
    Api.bookView.value = 'all';
    await t.pump();
    final o = t.widget<Ic>(find.byType(Ic)).color;
    expect(g, isNot(o));
    Api.bookView.value = 'gst';
    await t.pump();
  });

  test('back to GST by itself (round 100: 10 minutes with no activity or away from the app)', () async {
    expect(StpGuard.idle, const Duration(minutes: 10));
    Api.bookView.value = 'all';
    Api.viewKey = 'k';
    Api.dropToGst('test');
    expect(Api.gstOnly, isTrue);
    expect(Api.viewKey, isNull);
  });
}
