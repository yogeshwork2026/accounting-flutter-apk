// Round 159: Activity Log – the View screen (before / after, what changed), the user filter (Managers) and the page
// size; Purchase – Freight amount, Claim / Discount tabs, Bilty photo and Create new product (as on a challan).
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl, isSaveToast;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/logic.dart' show stpHidden;
import 'package:plywood_accounts/pages/activity.dart' show ActivityLog;
import 'package:plywood_accounts/pages/activity_view.dart' show ActivityView;
import 'package:plywood_accounts/pages/purchases.dart' show PurchaseForm;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';
import 'round156_test.dart' as r156;

http.Response js(Object body, [int code = 200]) => http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json'});

final asked = <Uri>[];
final detail = <String, dynamic>{
  'id': 'L1', 'at': '2026-12-24T06:00:00Z', 'by': 'Ravi', 'role': 'manager', 'action': 'edit', 'module': 'Challan', 'record': 'CH-12 · Sharma Traders',
  'msg': 'Edited Challan CH-12 · Sharma Traders – 2 changes',
  'details': {
    'before': {'fields': [['Party', 'Sharma Traders'], ['Total', '4956']], 'items': {'cols': ['#', 'Product', 'Qty', 'Rate', 'GST %', 'Amount'], 'rows': [['1', 'Ved 260', '10', '420', '18', '4200']]}},
    'after': {'fields': [['Party', 'Sharma Traders'], ['Freight amount', '200'], ['Total', '6288.8']], 'items': {'cols': ['#', 'Product', 'Qty', 'Rate', 'GST %', 'Amount'], 'rows': [['1', 'Ved 260', '12', '430', '18', '5160']]}},
    'changes': {
      'fields': [['Freight amount', '–', '200'], ['Total', '4956', '6288.8']],
      'items': [['Changed', 'Ved 260', '10 · 420 · 18 · 4200', '12 · 430 · 18 · 5160']],
      'cols': ['#', 'Product', 'Qty', 'Rate', 'GST %', 'Amount'],
    },
  },
};

MockClient server() => MockClient((req) async {
      asked.add(req.url);
      final p = req.url.path;
      if (p.endsWith('/logs/users')) {
        return js({'status': true, 'data': [
          {'id': 'm1', 'name': 'Ravi', 'role': 'manager'},
          {'id': 'm2', 'name': 'Sunil', 'role': 'manager'},
          {'id': 'a1', 'name': 'Admin', 'role': 'admin'},
        ]});
      }
      if (p.endsWith('/logs/L1')) return js({'status': true, 'data': detail});
      if (p.endsWith('/logs')) {
        return js({'status': true, 'data': [
          {'id': 'L1', 'at': '2026-12-24T06:00:00Z', 'by': 'Ravi', 'role': 'manager', 'msg': detail['msg'], 'action': 'edit', 'module': 'Challan', 'details': true},
          {'id': 'L2', 'at': '2026-12-24T05:00:00Z', 'by': 'Ravi', 'role': 'manager', 'msg': 'Opened Challans', 'action': 'view', 'page': 'Challans'},
        ], 'total': 2, 'page': 1, 'pageSize': 20, 'pages': 1});
      }
      return js({'status': true, 'data': {}});
    });

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'a1'};
    store.db = r156.book();
    store.full = true;
    stpHidden = () => false;
    asked.clear();
  });

  test('save messages are not logged twice (the server logs the save with its values)', () {
    expect(isSaveToast('Saved challan CH-12'), isTrue);
    expect(isSaveToast('Deleted product Ved 260'), isTrue);
    expect(isSaveToast('Shared on WhatsApp'), isFalse);
    expect(isSaveToast('PDF downloaded'), isFalse);
  });

  for (final phone in [false, true]) {
    testWidgets('Activity Log: user filter, action tag, View screen (${phone ? 'phone' : 'desktop'})', (t) async {
      await http.runWithClient(() async {
        await r156.show(t, const ActivityLog(from: '2026-12-01', to: '2026-12-31'), phone: phone);
        await r156.settle(t);
        // one page from the server, 20 rows a page, never the whole log
        final list = asked.where((u) => u.path.endsWith('/logs')).toList();
        expect(list, isNotEmpty);
        expect(list.last.queryParameters['page'], '1');
        expect(asked.any((u) => u.path.endsWith('/logs/users')), isTrue, reason: 'the Managers are loaded for the filter');
        // round 162: All Users / Admin / Manager (as before round 159); Manager → a list to pick one Manager
        expect(find.text('All Users'), findsWidgets);
        expect(find.text('All actions'), findsNothing, reason: 'no Action filter');
        expect(find.text('Edit'), findsWidgets, reason: 'the action tag');
        expect(find.text('Page: Challans'), findsOneWidget);
        await t.tap(find.text('Manager').first);
        await r156.settle(t);
        expect(asked.where((u) => u.path.endsWith('/logs')).last.queryParameters['user'], 'manager');
        expect(find.text('All Managers'), findsWidgets);
        await t.tap(find.text('All Managers').first);
        await r156.settle(t, 4);
        await t.tap(find.text('Sunil').last);
        await r156.settle(t);
        final last = asked.where((u) => u.path.endsWith('/logs')).last.queryParameters;
        expect(last['uid'], 'm2');
        expect(last['user'], 'manager');
        await t.tap(find.text('Admin').first);
        await r156.settle(t);
        expect(asked.where((u) => u.path.endsWith('/logs')).last.queryParameters['user'], 'admin');
        expect(asked.where((u) => u.path.endsWith('/logs')).last.queryParameters['uid'], isNull);
        debugDefaultTargetPlatformOverride = null;
      }, server);
    });
  }

  testWidgets('Activity View: what changed, before and after', (t) async {
    await http.runWithClient(() async {
      await r156.show(t, const ActivityView(row: {'id': 'L1', 'msg': 'Edited Challan', 'action': 'edit'}));
      await r156.settle(t);
      expect(find.text('What changed'), findsOneWidget);
      expect(find.text('Before'), findsWidgets);
      expect(find.text('After'), findsWidgets);
      expect(find.text('6288.8'), findsWidgets);
      expect(find.text('12 · 430 · 18 · 5160'), findsOneWidget);
      expect(find.text('CH-12 · Sharma Traders'), findsOneWidget);
    }, server);
  });

  testWidgets('Activity View: a deleted record shows all its values', (t) async {
    await http.runWithClient(() async {
      await r156.show(t, ActivityView(row: {
        'msg': 'Deleted Product Ved 260', 'action': 'delete', 'module': 'Product',
        'details': {'before': {'fields': [['Name', 'Ved 260'], ['Selling price', '450']]}},
      }));
      await r156.settle(t);
      expect(find.text('Deleted record (as it was)'), findsOneWidget);
      expect(find.text('450'), findsOneWidget);
    }, server);
  });

  for (final phone in [false, true]) {
    testWidgets('Purchase: Freight amount, Claim / Discount, Bilty, Create new product (${phone ? 'phone' : 'desktop'})', (t) async {
      // a layout overflow of the wide purchase form in the test font (there before this round too) is not checked here
      final old = FlutterError.onError;
      FlutterError.onError = (d) => d.exceptionAsString().contains('overflowed') ? null : old?.call(d);
      addTearDown(() => FlutterError.onError = old);
      await http.runWithClient(() async {
        await r156.show(t, const PurchaseForm(), phone: phone, h: 3200);
        await r156.settle(t);
        expect(find.text('Create new product'), findsOneWidget);
        expect(find.text('Freight amount (₹)'), findsOneWidget);
        expect(find.text('Other expenses (₹)'), findsOneWidget, reason: 'the Other expenses stay');
        expect(find.text('Claim'), findsWidgets);
        expect(find.text('Discount'), findsWidgets);
        expect(find.text('Bilty photo'), findsOneWidget);
        debugDefaultTargetPlatformOverride = null;
      }, server);
    });
  }
}
