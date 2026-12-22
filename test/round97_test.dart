// Round 97: Create new product on the challan form, the GST / GST + STP dropdown position, the Super Admin app
// (bottom bar: Dashboard, Shops, Users, My Profile) and the "not secure" note for a plain http:// server.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/pages/doc.dart' show DocForm;
import 'package:plywood_accounts/pages/superadmin.dart';
import 'package:plywood_accounts/ui/widgets.dart' show navKey;

M book() => {
  'parties': [
    {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer'},
  ],
  'settings': [
    {'godowns': [{'id': 'G1', 'name': 'Main'}]},
  ],
  'vouchers': [],
  'challans': [],
  'purchases': [],
  'products': [
    {'id': 'x1', 'name': 'Hinges SS', 'unit': 'Pcs', 'gst': 18, 'sell': 100},
  ],
};

// a small Super Admin server: 4 shops, 6 users, pages of 20
final shops = [
  for (var i = 1; i <= 4; i++)
    {'id': 'S$i', 'name': 'Shop $i', 'ownerName': 'Owner $i', 'mobile': '987654321$i', 'email': 's$i@x.in', 'status': i == 3 ? 'Suspended' : 'Active', 'createdAt': '2026-11-0${i}T10:00:00Z', 'users': i, 'admins': ['admin$i'], 'address': i == 1 ? '12 MG Road, Jaipur' : ''},
];
final users = [
  for (var i = 1; i <= 6; i++) {'id': 'U$i', 'name': 'User $i', 'username': 'user$i', 'role': i.isOdd ? 'admin' : 'manager', 'shopId': 'S${(i % 4) + 1}', 'shopName': 'Shop ${(i % 4) + 1}'},
];
final calls = <String>[];
MockClient server() => MockClient((req) async {
  calls.add('${req.method} ${req.url.path}${req.url.hasQuery ? '?${req.url.query}' : ''}');
  final p = req.url.path.replaceFirst(RegExp(r'^.*/api/superadmin'), ''), q = req.url.queryParameters;
  dynamic data;
  if (p == '/stats') {
    data = {'totalShops': 4, 'activeShops': 3, 'suspendedShops': 1, 'totalUsers': 6, 'recent': shops.take(2).toList()};
  } else if (p == '/shops') {
    final l = shops.where((s) => (q['status'] ?? '').isEmpty || s['status'] == q['status']).toList();
    data = {'rows': l, 'total': l.length, 'page': 1, 'pages': 1, 'limit': 20};
  } else if (p.startsWith('/shops/')) {
    final s = shops.firstWhere((x) => x['id'] == p.split('/')[2]);
    data = {...s, 'adminLogins': [{'username': 'admin1', 'name': 'Owner 1', 'email': 's1@x.in'}]};
  } else if (p == '/users') {
    final l = users.where((u) => (q['shopId'] ?? '').isEmpty || u['shopId'] == q['shopId']).toList();
    data = {'rows': l, 'total': l.length, 'page': 1, 'pages': 1, 'limit': 20};
  } else {
    data = {};
  }
  return http.Response(jsonEncode({'status': true, 'data': data}), 200, headers: {'content-type': 'application/json'});
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
  });

  testWidgets('Create / Edit Challan: "Create new product" next to "Add product" (challan only)', (t) async {
    store.db = book();
    t.view.physicalSize = const Size(1400, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: DocForm(kind: 'challan')))));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('Add product'), findsWidgets);
    expect(find.text('Create new product'), findsOneWidget);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: DocForm(kind: 'quote')))));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('Create new product'), findsOneWidget); // round 154: a quotation has it too
  });

  test('a plain http:// server on the internet is "not secure"; https and local addresses are fine', () {
    expect(Api.insecure('http://103.21.4.9:4000'), isTrue);
    expect(Api.insecure('http://accounts.myshop.in'), isTrue);
    expect(Api.insecure('https://accounts.myshop.in'), isFalse);
    expect(Api.insecure('http://localhost:4000'), isFalse);
    expect(Api.insecure('http://192.168.1.20:4000'), isFalse);
    expect(Api.insecure('http://10.0.0.5:4000'), isFalse);
  });

  testWidgets('Super Admin: bottom bar, clickable cards, Shops list, Shop details, Users, My Profile', (t) async {
    ctl.me = {'id': 'SA', 'username': 'superadmin', 'name': 'Platform owner', 'role': 'superadmin'};
    t.view.physicalSize = const Size(1200, 1400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(navigatorKey: navKey, home: const Scaffold(body: SuperAdminHome())));
      await t.pumpAndSettle();
      // the four buttons at the bottom
      for (final l in ['Dashboard', 'Shops', 'Users', 'My Profile']) {
        expect(find.descendant(of: find.byType(NavigationBar), matching: find.text(l)), findsOneWidget);
      }
      // Dashboard: Search, Filter, Add shop on top, the four cards
      expect(find.text('Search shops'), findsWidgets);
      expect(find.text('Filter'), findsOneWidget);
      expect(find.text('Add shop'), findsOneWidget);
      expect(find.byKey(const ValueKey('sa-card-Suspended')), findsOneWidget);
      // the Suspended card opens Shops with the Suspended filter
      await t.tap(find.byKey(const ValueKey('sa-card-Suspended')));
      await t.pumpAndSettle();
      expect(calls.any((c) => c.contains('/shops?') && c.contains('status=Suspended')), isTrue);
      expect(find.text('Suspended shops (1)'), findsOneWidget);
      expect(find.text('Shop 3'), findsOneWidget);
      expect(find.text('Owner 3'), findsOneWidget);
      // the Shops button shows every shop again
      await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Dashboard')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('sa-card-Shops')));
      await t.pumpAndSettle();
      expect(find.text('All shops (4)'), findsOneWidget);
      // a card opens Shop details
      await t.tap(find.byKey(const ValueKey('shop-card-S1')));
      await t.pumpAndSettle();
      for (final l in ['Shop name', 'Owner name', 'Status', 'Created date', 'Admin login', 'Email', 'User count', 'Address']) {
        expect(find.text(l), findsOneWidget, reason: l);
      }
      expect(find.text('12 MG Road, Jaipur'), findsOneWidget);
      expect(find.text('admin1'), findsOneWidget);
      // the ⋮ menu of the details page
      await t.tap(find.byTooltip('More').first);
      await t.pumpAndSettle();
      for (final l in ['Edit', 'Change admin password', 'Cloud storage', 'Suspend']) {
        expect(find.text(l), findsOneWidget, reason: l);
      }
      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();
      navKey.currentState!.pop();
      await t.pumpAndSettle();
      // the ⋮ menu of a card has View too
      await t.tap(find.descendant(of: find.byKey(const ValueKey('shop-card-S2')), matching: find.byTooltip('More')));
      await t.pumpAndSettle();
      expect(find.text('View details'), findsOneWidget);
      await t.tapAt(const Offset(5, 5));
      await t.pumpAndSettle();
      // Users: every user with role and shop
      await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Users')));
      await t.pumpAndSettle();
      expect(find.text('Users of all shops (6)'), findsOneWidget);
      expect(find.text('@user1 · Shop 2'), findsOneWidget);
      expect(find.text('Admin'), findsWidgets);
      expect(find.text('Manager'), findsWidgets);
      // My Profile: the name and Change password
      await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('My Profile')));
      await t.pumpAndSettle();
      expect(find.text('Platform owner'), findsWidgets);
      expect(find.text('Current password'), findsOneWidget);
      expect(find.text('Confirm new password'), findsOneWidget);
    }, server);
    ctl.me = null;
  });
}
