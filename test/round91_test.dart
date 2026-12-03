// Round 91: Cash is called STP; GST only (default) and GST + STP views.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/app/shell.dart' show BookModeMenu;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/ui/widgets.dart' show billOpts;
import 'package:plywood_accounts/pages/expenses.dart' show payRecModes, payFromModes;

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

  test('the cash in hand account and the Cash bill are shown as STP', () {
    expect(acc(db, 'Cash'), 'STP');
    expect(BILLS['CASH'], 'STP Challan');
    expect(acc(db, 'Sales-Cash'), 'Sales (STP challans)');
  });

  test('the app starts in GST only; STP choices are offered in GST + STP only', () {
    expect(Api.bookView.value, 'gst');
    const o = [['ALL', 'All'], ['GST', 'GST'], ['CASH', 'STP']];
    expect(billOpts(o).map((x) => x.first), ['ALL', 'GST']);
    expect(billOpts(o, 'CASH').map((x) => x.first), ['ALL', 'GST', 'CASH']); // an existing STP value still shows
    expect(payRecModes(db).map((x) => x.first), isNot(contains('Cash')));
    expect(payFromModes(db, 0, null).map((x) => x.first), isNot(contains('Cash')));
    Api.bookView.value = 'all';
    expect(billOpts(o).map((x) => x.first), ['ALL', 'GST', 'CASH']);
    expect(payRecModes(db).map((x) => x.first), contains('Cash'));
    Api.bookView.value = 'gst';
  });

  test('STP View: the Admin always, a Manager only with the tick', () {
    expect(mayViewStp({'role': 'admin'}), isTrue);
    expect(mayViewStp({'role': 'manager', 'perms': ['r45', 'v.challan']}), isFalse);
    expect(mayViewStp({'role': 'manager', 'perms': ['r45', STP_PERM]}), isTrue);
    expect(mayViewStp(null), isFalse);
  });

  testWidgets('round 95: the mode menu shows no label of its own; a tap shows GST and GST + STP', (t) async {
    Api.bookView.value = 'gst';
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: BookModeMenu(child: Text('Filters'))))));
    expect(find.text('GST'), findsNothing);
    expect(find.text('GST + STP'), findsNothing);
    await t.tap(find.text('Filters'));
    await t.pumpAndSettle();
    expect(find.text('GST'), findsOneWidget);
    expect(find.text('GST + STP'), findsOneWidget);
  });

}
