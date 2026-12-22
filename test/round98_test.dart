// Round 98: Debtor / Creditor form (no Company name, one or two optional alternative mobile numbers), and the Add product /
// Create new product buttons on Create / Edit Challan (one above the other with no product, side by side after that).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart' show partiesOf;
import 'package:plywood_accounts/pages/doc.dart' show DocForm;
import 'package:plywood_accounts/pages/parties.dart' show PartyForm, partyErr;

M book() => {
  'parties': [
    {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer', 'mobile': '9876543210', 'company': 'Old Firm Name'},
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

  testWidgets('Debtor form: two optional alternative mobile numbers', (t) async {
    t.view.physicalSize = const Size(1400, 2600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    M? saved;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: PartyForm(kind: 'Debtor', init: partiesOf(store.db!).first, save: (f) => saved = f)))));
    await t.pump();
    expect(find.textContaining('Company name'), findsOneWidget); // round 106: back, under the GST number (optional)
    expect(find.textContaining('Alternative mobile no 1'), findsOneWidget);
    expect(find.textContaining('Alternative mobile no 2'), findsOneWidget);
    expect(saved, isNull);
  });

  test('alternative mobile numbers are optional and checked only when typed', () {
    final base = {'name': 'Ravi', 'type': 'Customer', 'mobile': '9876543210', 'address': 'Main road', 'loc': 'City', 'group': 'Pandri'};
    expect(partyErr({...base}, store.db, true).keys, isEmpty);
    expect(partyErr({...base, 'altMobile': '', 'altMobile2': ''}, store.db, true).keys, isEmpty);
    expect(partyErr({...base, 'altMobile': '9123456780'}, store.db, true).keys, isEmpty);
    expect(partyErr({...base, 'altMobile': '9123456780', 'altMobile2': '9988776655'}, store.db, true).keys, isEmpty);
    expect(partyErr({...base, 'altMobile': '12345'}, store.db, true).containsKey('altMobile'), isTrue);
    expect(partyErr({...base, 'altMobile2': '9876543210'}, store.db, true)['altMobile2'], 'This number is already entered above');
  });

  testWidgets('Create Challan: no product → Add product and Create new product in one row (round 99)', (t) async {
    t.view.physicalSize = const Size(1400, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: DocForm(kind: 'challan')))));
    await t.pump(const Duration(milliseconds: 200));
    final add = find.byKey(const ValueKey('r98-Add product')), mk = find.byKey(const ValueKey('r98-Create new product'));
    expect(add, findsOneWidget);
    expect(mk, findsOneWidget);
    final a = t.getRect(add), m = t.getRect(mk);
    // round 99: one row now (Add product left, Create new product right), also with no product
    expect((a.top - m.top).abs() < 1 && a.right <= m.left, isTrue, reason: 'one row, Add product on the left');
  });

  testWidgets('Edit Challan with a product → Add product and Create new product side by side', (t) async {
    t.view.physicalSize = const Size(1400, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final init = {'id': 'c1', 'no': 'CH-1', 'bill': 'GST', 'status': 'Pending', 'party': 'a', 'date': '2026-12-05', 'items': [{'pid': 'x1', 'qty': 2, 'rate': 100, 'gd': 'G1'}]};
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: DocForm(kind: 'challan', init: init)))));
    await t.pump(const Duration(milliseconds: 200));
    final add = find.byKey(const ValueKey('r98-Add product')), mk = find.byKey(const ValueKey('r98-Create new product'));
    expect(add, findsOneWidget);
    expect(mk, findsOneWidget);
    final a = t.getRect(add), m = t.getRect(mk);
    expect((a.top - m.top).abs() < 1, isTrue, reason: 'one row');
    expect(a.right <= m.left, isTrue, reason: 'Add product on the left');
    expect((a.height - m.height).abs() < 1, isTrue, reason: 'same height'); // round 99: Create new product is wider (full label)
  });

  testWidgets('Quotation has the same two product buttons as a challan (round 154)', (t) async {
    t.view.physicalSize = const Size(1400, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: DocForm(kind: 'quote')))));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('r98-Add product')), findsOneWidget); // round 154: same as a challan
    expect(find.text('Add product'), findsWidgets);
  });
}
