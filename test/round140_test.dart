// Round 140: Pending Challan / SPH Orders – the challan date is the chat message's date, with Change date on the card;
// Super Admin › Module access – a module, card or template that is off is hidden in the app.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/pages/challan_review.dart';
import 'package:plywood_accounts/pages/superadmin_modules.dart';
import 'package:plywood_accounts/ui/widgets.dart' show navKey;

M form({String date = '2026-12-17', String orderDate = '2026-12-17'}) => {
  'module': 'Challan',
  'final': true,
  'inc': true,
  'ro': true,
  'gstBill': true,
  'orderDate': orderDate,
  'products': ['VED 263'],
  'fields': [
    {'key': 'bill', 'label': 'Bill type', 'type': 'select', 'value': 'CASH'},
    {'key': 'customer', 'label': 'Party', 'type': 'select', 'value': 'SPH 31/10/2016'},
    {'key': 'date', 'label': 'Date', 'type': 'date', 'value': date},
    {'key': 'items', 'label': 'Products', 'type': 'items', 'lines': [{'product': 'VED 263', 'qty': '2', 'rate': '100', 'gst': '18', 'unit': 'Pcs'}]},
  ],
};

final shopMods = {
  'mode': 'custom',
  'off': ['stp', 'daybook', 'orderSph', 'receipt'],
  'pagesOff': ['Day Book', 'SPH Orders', 'Customer Payments'],
  'permsOff': ['stp', 'daybook', 'orderSph', 'receipt'],
  'cardsOff': ['bank', 'daybook', 'stp', 'orderSph', 'receipt'],
  'waTplOff': ['birthday'],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    store.db = {'settings': [{}], 'parties': [], 'products': [{'id': 'a', 'name': 'VED 263', 'unit': 'Pcs', 'gst': 18}]};
  });

  testWidgets('the challan card shows the chat message date; Create sends it as it is', (t) async {
    await t.binding.setSurfaceSize(const Size(1200, 1400));
    addTearDown(() => t.binding.setSurfaceSize(null));
    M? out;
    await t.pumpWidget(MaterialApp(navigatorKey: navKey, home: Scaffold(body: SingleChildScrollView(child: ChallanReview(form: form(), onDone: (r) => out = r)))));
    await t.pump();
    expect(find.text('17 Dec 2026'), findsOneWidget);
    expect(find.text('(date of the chat message)'), findsOneWidget);
    expect(find.byKey(const ValueKey('reviewChangeDate')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('reviewSave')));
    await t.pump();
    expect(out?['action'], 'save');
  });

  testWidgets('Change date: another date picked before Create is sent with the save', (t) async {
    await t.binding.setSurfaceSize(const Size(1200, 1400));
    addTearDown(() => t.binding.setSurfaceSize(null));
    M? out;
    await t.pumpWidget(MaterialApp(navigatorKey: navKey, home: Scaffold(body: SingleChildScrollView(child: ChallanReview(form: form(), onDone: (r) => out = r)))));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('reviewChangeDate')));
    await t.pumpAndSettle();
    await t.tap(find.text('15'));
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(find.text('15 Dec 2026'), findsOneWidget);
    expect(find.text('(changed)'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('reviewSave')));
    await t.pump();
    expect(out?['action'], 'edits');
    expect(asMap(asMap(out?['edits'])['fields'])['date'], '2026-12-15');
  });

  test('a module turned off for the shop: no page, no Add right, no GST + STP, no order chat – also for the Admin', () {
    final admin = {'id': 'u1', 'role': 'admin', 'modules': shopMods};
    final pages = pagesOf(admin);
    expect(pages.contains('Day Book'), isFalse);
    expect(pages.contains('SPH Orders'), isFalse);
    expect(pages.contains('Customer Payments'), isFalse);
    expect(pages.contains('Challans'), isTrue);
    expect(pages.contains('Pending Orders'), isTrue);
    expect(can(admin, 'receipt', 'a'), isFalse);
    expect(can(admin, 'payment', 'a'), isTrue);
    expect(mayViewStp(admin), isFalse);
    expect(canOrder(admin, 'sph'), isFalse);
    expect(canOrder(admin, 'pending'), isTrue);
    expect(shopCardOn(admin, 'bank'), isFalse);
    expect(shopCardOn(admin, 'challans'), isTrue);
    expect(shopTplOn(admin, 'birthday'), isFalse);
    expect(shopTplOn(admin, 'challan'), isTrue);
    final manager = {'id': 'u2', 'role': 'manager', 'perms': ['r45', 'r84', 'v.daybook', 'v.challan', 'v.receipt', 'v.orderSph'], 'modules': shopMods};
    expect(pagesOf(manager).contains('Day Book'), isFalse);
    expect(pagesOf(manager).contains('Challans'), isTrue);
    expect(pagesOf(manager).contains('Customer Payments'), isFalse);
  });

  test('Full access (or an older server that sends nothing): everything as before', () {
    final admin = {'id': 'u1', 'role': 'admin'};
    expect(pagesOf(admin), TABS['admin']);
    expect(mayViewStp(admin), isTrue);
    expect(shopCardOn(admin, 'bank'), isTrue);
    expect(can({'id': 'u1', 'role': 'admin', 'modules': {'mode': 'full', 'off': []}}, 'receipt', 'a'), isTrue);
  });

  testWidgets('Super Admin: Full or Custom, then the module, card and template ticks', (t) async {
    await t.binding.setSurfaceSize(const Size(1200, 2400));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final catalog = {
      'modules': [
        {'key': 'ai', 'label': 'AI Assistant', 'group': 'Main'},
        {'key': 'gstMode', 'label': 'GST Mode', 'group': 'Main', 'always': true},
        {'key': 'stp', 'label': 'GST + STP Mode', 'group': 'Main'},
      ],
      'cards': [{'key': 'bank', 'label': 'Bank balance', 'mod': 'bank'}],
      'templates': [{'key': 'birthday', 'label': 'Birthday wishes', 'name': 'birthday_wishes'}],
    };
    M v = fullAccess();
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: StatefulBuilder(builder: (ctx, ss) => ModuleAccessEditor(catalog: catalog, value: v, onChanged: (x) => ss(() => v = x)))))));
    expect(find.text('AI Assistant'), findsNothing, reason: 'Full access shows no list');
    await t.tap(find.byKey(const ValueKey('modMode-custom')));
    await t.pump();
    expect(v['mode'], 'custom');
    expect(find.text('GST + STP Mode'), findsOneWidget);
    expect(find.text('Bank balance'), findsOneWidget);
    expect(find.text('Birthday wishes'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('mod-off-stp')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('mod-cards-bank')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('mod-waTpl-birthday')));
    await t.pump();
    expect(asList(v['off']), ['stp']);
    expect(asList(v['cards']), ['bank']);
    expect(asList(v['waTpl']), ['birthday']);
    await t.tap(find.byKey(const ValueKey('mod-off-gstMode')));
    await t.pump();
    expect(asList(v['off']), ['stp'], reason: 'GST Mode is always on');
  });
}
