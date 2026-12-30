// Round 169: Dashboard › First Entry (fixed 07 Nov 2026) and Last Entry (latest approved entry) on one line right under
// the filters, on the computer and the phone. Old server (no entryDates): First Entry still shows, Last Entry "—".
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/dashboard.dart' show DashboardPage;
import 'package:plywood_accounts/ui/theme.dart';

Map<String, dynamic>? entryDates;
MockClient server() => MockClient((req) async {
      dynamic data = {};
      if (req.url.path.endsWith('/reports/dashboard')) {
        data = {
          'receivable': {'gst': 0, 'cash': 0, 'total': 0}, 'payable': {'gst': 0, 'cash': 0, 'total': 0}, 'banks': [],
          'sale': 0, 'saleCount': 0, 'purchase': 0, 'purchaseCount': 0, 'receipts': 0, 'payments': 0, 'cash': 0,
          'gstNet': 0, 'gstOutput': 0, 'gstInput': 0, 'stockValue': 0, 'stockQtyPcs': 0, 'stockQtySqft': 0, 'products': 0,
          'dueDebtors': {'due': {'count': 0, 'amount': 0, 'parties': []}, 'locked': {'count': 0, 'amount': 0, 'parties': []}},
          'counts': {}, 'pendingActions': {},
          if (entryDates != null) 'entryDates': entryDates,
        };
      }
      return http.Response(jsonEncode({'status': true, 'data': data}), 200, headers: {'content-type': 'application/json'});
    });

Future<void> open(WidgetTester t, {required bool phone}) async {
  debugDefaultTargetPlatformOverride = phone ? TargetPlatform.android : TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  t.view.physicalSize = phone ? const Size(360, 1600) : const Size(1400, 1800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: SingleChildScrollView(child: DashboardPage(PageArgs())))));
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 200));
  }
}

String rowText(WidgetTester t) {
  final row = find.byKey(const ValueKey('dashEntryDates'));
  return find.descendant(of: row, matching: find.byType(RichText)).evaluate().map((e) => (e.widget as RichText).text.toPlainText()).join(' | ');
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    Api.clearCache();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.db = {'parties': [], 'challans': [], 'products': [], 'vouchers': [], 'purchases': [], 'settings': [{'id': 'co', 'name': 'Shop'}]};
  });

  for (final phone in [false, true]) {
    testWidgets('First Entry 07 Nov 2026 · Last Entry from the server, under the filters (${phone ? 'phone' : 'computer'})', (t) async {
      entryDates = {'first': '2026-11-07', 'last': '2026-12-28', 'lastType': 'Challan'};
      await http.runWithClient(() async {
        await open(t, phone: phone);
        final row = find.byKey(const ValueKey('dashEntryDates'));
        expect(row, findsOneWidget);
        expect(rowText(t), 'First Entry 07 Nov 2026 | Last Entry 28 Dec 2026');
        // right under the filter bar, above the order cards / Overview
        final ov = find.text('Challans');
        expect(t.getTopLeft(row).dy, lessThan(t.getTopLeft(ov.first).dy));
        expect(t.getTopLeft(row).dy, lessThan(phone ? 140 : 160));
        // both dates on one line
        final parts = find.descendant(of: row, matching: find.byType(RichText));
        expect((t.getCenter(parts.first).dy - t.getCenter(parts.last).dy).abs(), lessThan(4));
        expect(find.byTooltip('Latest approved entry: Challan'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pump(const Duration(seconds: 5));
      }, server);
    });
  }

  testWidgets('older server or no approved entry: First Entry still shows, no Last Entry (round 177)', (t) async {
    entryDates = null;
    await http.runWithClient(() async {
      await open(t, phone: false);
      expect(rowText(t), 'First Entry 07 Nov 2026'); // round 177: no made-up / placeholder Last Entry
      await t.pump(const Duration(seconds: 5));
    }, server);
  });
}
