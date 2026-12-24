// Round 135: Product details – the whole sales / purchase history 10 rows a page, the purchase rate (amount / qty), and
// Edit on the Challan / Sale and Purchase details pages.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/pages/details.dart' show DetailPage;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

M book() => {
  'parties': [
    {'id': 'P1', 'name': 'Kamal Shyam Plywood', 'type': 'Customer'},
    {'id': 'S1', 'name': 'Virgo Laminates Jaipur', 'type': 'Supplier'},
  ],
  'products': [
    {'id': 'X1', 'name': 'PVC 504', 'unit': 'Sheet', 'code': 'PROD-015'},
  ],
  'challans': [
    for (var k = 1; k <= 23; k++)
      {'id': 'C$k', 'no': 'GST-2026-27-${k.toString().padLeft(4, '0')}', 'date': '2026-11-${k.toString().padLeft(2, '0')}', 'party': 'P1', 'bill': 'GST', 'status': 'Approved', 'items': [{'pid': 'X1', 'qty': k, 'rate': 100}]},
  ],
  'purchases': [
    for (var k = 1; k <= 12; k++)
      {'id': 'PI_$k', 'pid': 'X1', 'qty': 12, 'amt': 12 * 40, 'inv': 'INV$k', 'invNo': 'PUR-2026-27-${k.toString().padLeft(4, '0')}', 'date': '2026-10-${k.toString().padLeft(2, '0')}', 'sup': 'S1', 'bill': 'GST'},
  ],
  'vouchers': [],
  'quotes': [],
  'settings': [{'id': 'co', 'name': 'Shree Timbers'}],
};

Future<void> show(WidgetTester t, String kind, M row) async {
  t.view.physicalSize = const Size(1300, 5000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: DetailPage(kind: kind, row: row)))));
  await t.pump(const Duration(milliseconds: 300));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    ctl.me = {'role': 'admin', 'name': 'Admin'};
    store.db = book();
  });

  // round 163: Recent sales / Recent purchases left the product page – they are on the Product Summary now
  testWidgets('product: no Recent sales / Recent purchases, a Product Summary button instead', (t) async {
    await show(t, 'product', {'id': 'X1', 'name': 'PVC 504'});
    expect(find.text('Recent sales'), findsNothing);
    expect(find.text('Recent purchases'), findsNothing);
    expect(find.text('GST-2026-27-0023'), findsNothing);
    expect(find.text('Product Summary'), findsWidgets);
  });

  testWidgets('challan and purchase details have Edit (Admin); a rejected purchase / cancelled challan does not', (t) async {
    await show(t, 'challan', {'id': 'C3', 'no': 'GST-2026-27-0003'});
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Activity'), findsOneWidget);
    await show(t, 'purchase', {'no': 'PUR-2026-27-0005', 'sup': 'S1', 'key': 'INV5'});
    expect(find.text('Edit'), findsOneWidget);
    await show(t, 'purchase', {'no': 'PUR-X', 'sup': 'S1', 'rej': true});
    expect(find.text('Edit'), findsNothing);
    (store.db!['challans'] as List)[2]['status'] = 'Cancelled';
    await show(t, 'challan', {'id': 'C3', 'no': 'GST-2026-27-0003'});
    expect(find.text('Edit'), findsNothing);
  });

  testWidgets('a user without the Edit tick sees no Edit', (t) async {
    ctl.me = {'role': 'manager', 'name': 'M', 'rights': {}};
    await show(t, 'challan', {'id': 'C3', 'no': 'GST-2026-27-0003'});
    expect(find.text('Edit'), findsNothing);
  });
}
