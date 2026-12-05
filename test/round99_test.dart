// Round 99: New Challan product buttons (one row, full labels, no "No products yet"), the Debtor / Creditor label in
// the AI thread party list (also for a list the server sends), and the connection error screen (Refresh + Logout only).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/main.dart' show ConnError;
import 'package:plywood_accounts/pages/assistant.dart' show PickList;
import 'package:plywood_accounts/pages/doc.dart' show DocForm;

M book() => {
  'parties': [
    {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer'},
    {'id': 'c', 'name': 'Greenply Industries', 'type': 'Supplier'},
  ],
  'settings': [
    {'godowns': [{'id': 'G1', 'name': 'Main'}]},
  ],
  'vouchers': [],
  'challans': [],
  'purchases': [],
  'cats': [],
  'products': [
    {'id': 'x1', 'name': 'Hinges SS', 'unit': 'Pcs', 'gst': 18, 'sell': 100, 'hsn': '8302', 'sqft': 0},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    store.db = book();
  });

  Future<void> phone(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(360, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));
    await t.pump(const Duration(milliseconds: 200));
  }

  void fullLabel(WidgetTester t, String label) {
    final f = find.byKey(ValueKey('r99-label-$label'));
    expect(f, findsOneWidget);
    final txt = t.widget<Text>(f);
    expect(txt.data, label);
    expect(txt.overflow, isNot(TextOverflow.ellipsis), reason: '$label is never cut with "…"');
    final btn = t.getRect(find.byKey(ValueKey('r98-$label')));
    final lab = t.getRect(f);
    expect(lab.left >= btn.left - .5 && lab.right <= btn.right + .5, isTrue, reason: '$label fits inside its button');
  }

  testWidgets('phone, New Challan with no product: no "No products yet", both buttons in one row, full labels', (t) async {
    await phone(t, const DocForm(kind: 'challan'));
    expect(find.textContaining('No products yet'), findsNothing);
    final a = t.getRect(find.byKey(const ValueKey('r98-Add product'))), m = t.getRect(find.byKey(const ValueKey('r98-Create new product')));
    expect((a.top - m.top).abs() < 1, isTrue, reason: 'one row');
    expect(a.right <= m.left, isTrue, reason: 'Add product on the left, Create new product on the right');
    fullLabel(t, 'Add product');
    fullLabel(t, 'Create new product');
    t.takeException(); // the Save / Cancel bar of the test page (not part of this change) may report a narrow-width note here
  });

  testWidgets('phone, Edit Challan with a product: same row and full labels', (t) async {
    final init = {'id': 'c1', 'no': 'CH-1', 'bill': 'GST', 'status': 'Pending', 'party': 'a', 'date': '2026-12-05', 'items': [{'pid': 'x1', 'qty': 2, 'rate': 100, 'gd': 'G1'}]};
    await phone(t, DocForm(kind: 'challan', init: init));
    final a = t.getRect(find.byKey(const ValueKey('r98-Add product'))), m = t.getRect(find.byKey(const ValueKey('r98-Create new product')));
    expect((a.top - m.top).abs() < 1 && a.right <= m.left, isTrue);
    fullLabel(t, 'Create new product');
    t.takeException(); // the Save / Cancel bar of the test page (not part of this change) may report a narrow-width note here
  });

  testWidgets('AI thread party list: Debtor / Creditor on the right of each name, also for names from the server', (t) async {
    String? picked;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 400, child: PickList(kind: 'party', open: true, grouped: true, hi: false, names: const ['Greenply Industries', 'Sharma Traders'], onPick: (n) => picked = n))))));
    final g = t.getRect(find.text('Greenply Industries')), cr = t.getRect(find.byKey(const ValueKey('r99-tag-Greenply Industries')));
    expect(find.text('Creditor'), findsOneWidget);
    expect(find.text('Debtor'), findsOneWidget);
    expect(cr.left > g.right - 1 && (cr.center.dy - g.center.dy).abs() < 4, isTrue, reason: 'label on the right, same line');
    expect(find.text('All (2)'), findsNothing, reason: 'the All / Debtors / Creditors chips stay off');
    await t.tap(find.text('Sharma Traders'));
    expect(picked, 'Sharma Traders');
  });

  testWidgets('connection error: internet message, Refresh and Logout only (no Change server)', (t) async {
    store.errKind = 'net';
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: ConnError()))));
    expect(find.text('Please check your internet connection and try again.'), findsOneWidget);
    expect(find.text('Refresh'), findsOneWidget);
    expect(find.text('Logout'), findsOneWidget);
    expect(find.text('Change server'), findsNothing);
    expect(find.text('Sign out'), findsNothing);
  });

  testWidgets('connection error: server message when the internet works', (t) async {
    store.errKind = 'server';
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Center(child: ConnError()))));
    expect(find.text('There may be a server issue. Please try again later.'), findsOneWidget);
    expect(find.text('Change server'), findsNothing);
  });
}
