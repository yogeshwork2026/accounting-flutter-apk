// Round 153: party Account Name, Area / Category with Admin approval, Payment / Receipt default account + ₹0.00
// warning, Debtors & Creditors tabs + ⋮ (Share Statement / Print / Share) with the sending status, back one step at a time
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart' show stpHidden;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/parties.dart' show PartyForm, partyErr;
import 'package:plywood_accounts/pages/party_areas.dart';
import 'package:plywood_accounts/pages/payments.dart' show ReceiptForm, PaymentForm, partyDefaultAcct, zeroAcctWarn;
import 'package:plywood_accounts/pages/reports_more.dart' show DebtorsCreditorsPage;
import 'package:plywood_accounts/ui/desk_keys.dart' show popInnerBack;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

M book() => {
      'parties': [
        {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer', 'group': 'Town', 'account': 'STP', 'mobile': '9000000001'},
        {'id': 'b', 'name': 'Shah Plywood', 'type': 'Supplier', 'group': 'Town', 'account': 'GST', 'mobile': '9000000002'},
        {'id': 'c', 'name': 'Plain Party', 'type': 'Customer', 'group': 'Village', 'mobile': ''},
      ],
      'settings': [
        {'id': 'co', 'name': 'Shop', 'godowns': [{'id': 'G1', 'name': 'Main'}], 'banks': [{'id': 'B1', 'name': 'HDFC'}]},
      ],
      'vouchers': [], 'challans': [], 'purchases': [], 'cats': [], 'products': [],
    };

http.Response js(Object body, [int code = 200]) => http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json'});

final calls = <String>[];
M areas = {'approved': ['Town', 'Village', 'Bikaner City'], 'pending': [{'id': 'pa1', 'name': 'Churu', 'by': 'Manager', 'byId': 'm1'}], 'rejected': []};
int statusAsked = 0;
MockClient server() => MockClient((req) async {
      final p = req.url.path, q = req.url.queryParameters;
      calls.add('${req.method} $p');
      if (p.endsWith('/party-areas') && req.method == 'GET') return js({'status': true, 'data': areas});
      if (p.endsWith('/party-areas') && req.method == 'POST') {
        final name = str(asMap(jsonDecode(req.body))['name']);
        areas = {...areas, 'pending': [...maps(areas['pending']), {'id': 'pa2', 'name': name, 'by': 'Manager', 'byId': 'm1'}]};
        return js({'status': true, 'message': 'Category "$name" sent to the Admin for approval. It can be picked once the Admin approves it.', 'data': {'id': 'pa2', 'name': name, 'status': 'Pending', 'message': 'Category "$name" sent to the Admin for approval. It can be picked once the Admin approves it.', 'list': areas}}, 202);
      }
      if (p.contains('/party-areas/') && p.endsWith('/approve')) {
        areas = {'approved': [...asList(areas['approved']), 'Churu'], 'pending': [], 'rejected': []};
        return js({'status': true, 'message': 'Category "Churu" approved', 'data': {'list': areas}});
      }
      if (p.endsWith('/statements/share') && req.method == 'POST') {
        return js({'status': true, 'batch': 'share:b1b1b1b1', 'queued': 2, 'parties': 2, 'noMobile': []}, 202);
      }
      if (p.contains('/statements/share/')) {
        statusAsked++;
        return js({
          'status': true,
          'data': {
            'batch': 'share:b1b1b1b1', 'total': 2, 'sent': 0, 'delivered': 1, 'read': 0, 'failed': 1, 'pending': 0, 'done': true,
            'rows': [
              {'partyId': 'a', 'name': 'Sharma Traders', 'mobile': '919000000001', 'status': 'Delivered', 'error': ''},
              {'partyId': 'b', 'name': 'Shah Plywood', 'mobile': '919000000002', 'status': 'Failed', 'error': 'Failed by Meta'},
            ],
          },
        });
      }
      if (p.endsWith('/reports/debtors-creditors')) {
        final tab = q['tab'] ?? 'all';
        final rows = [
          if (tab != 'pay') {'id': 'a', 'p': {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer', 'group': 'Town', 'mobile': '9000000001'}, 'side': 'recv', 'g': 0, 'c': 900, 't': 900},
          if (tab != 'recv') {'id': 'b', 'p': {'id': 'b', 'name': 'Shah Plywood', 'type': 'Supplier', 'group': 'Town', 'mobile': '9000000002'}, 'side': 'pay', 'g': 400, 'c': 0, 't': 400},
        ];
        return js({
          'status': true,
          'data': {
            'rows': rows, 'total': rows.length, 'page': 1, 'pages': 1, 'pageSize': 30,
            'summary': {
              'recvTotal': 900, 'payTotal': 400, 'recvCount': 254, 'payCount': 32,
              'groups': [{'group': 'Town', 'recv': 1, 'recvTotal': 900, 'pay': 1, 'payTotal': 400, 'parties': 2}],
              'sides': {'recv': 254, 'pay': 32, 'all': 286}, 'sidesAll': {'parties': 286}, 'shown': {'recv': 900, 'pay': 400, 't': 1300},
            },
          },
        });
      }
      return js({'status': true, 'data': {}});
    });

Future<void> settle(WidgetTester t, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> show(WidgetTester t, Widget w, {bool phone = false}) async {
  debugDefaultTargetPlatformOverride = phone ? TargetPlatform.android : TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  t.view.physicalSize = phone ? const Size(640, 900) : const Size(1300, 900); // phone layout (< 700); the test font is wide
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: w)));
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.db = book();
    store.full = true;
    stpHidden = () => false;
    Api.bookView.value = 'all';
    calls.clear();
    statusAsked = 0;
    AreaList.last = null;
    areas = {'approved': ['Town', 'Village', 'Bikaner City'], 'pending': [{'id': 'pa1', 'name': 'Churu', 'by': 'Manager', 'byId': 'm1'}], 'rejected': []};
  });

  test('Account Name: the default account of Payments / Receipts (STP → STP account, else GST)', () {
    final db = book();
    expect(partyDefaultAcct(db, 'a'), 'CASH');
    expect(partyDefaultAcct(db, 'b'), 'GST');
    // round 169: no Account Name → no account picked by itself
    expect(partyDefaultAcct(db, 'c'), '', reason: 'no Account Name → none');
    expect(partyDefaultAcct(db, ''), '');
  });

  testWidgets('₹0.00 warning: only when the account picked is 0 and the other has a balance; it names both', (t) async {
    final bals = {'GST': 0.0, 'CASH': 10000.0};
    expect(zeroAcctWarn('a', 'CASH', (b) => bals[b]!), isNull, reason: 'STP has money – no warning');
    expect(zeroAcctWarn('a', 'GST', (b) => 0), isNull, reason: 'both 0 – nothing to point at');
    final w = zeroAcctWarn('a', 'GST', (b) => bals[b]!);
    expect(w, isNotNull);
    await show(t, w!);
    expect(find.text('The selected GST account has a balance of ₹0.00, while the other account (STP) has a balance of ₹10,000.00.'), findsOneWidget);
  });

  testWidgets('Receipt / Payment for a party open on its default account, which can still be changed', (t) async {
    await http.runWithClient(() async {
      await show(t, const SingleChildScrollView(child: ReceiptForm(init: {'party': 'a'})));
      await settle(t, 3);
      expect(find.descendant(of: find.byKey(const ValueKey('rcptAccount')), matching: find.textContaining('STP account')), findsWidgets);
      await show(t, const SingleChildScrollView(child: PaymentForm(init: {'party': 'b'})));
      await settle(t, 3);
      expect(find.descendant(of: find.byKey(const ValueKey('payAccount')), matching: find.textContaining('GST account')), findsWidgets);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });

  test('a waiting category cannot be used on the party form (Manager)', () {
    AreaList.last = areas;
    ctl.me = {'role': 'manager', 'name': 'Manager', 'id': 'm1'};
    final f = {'type': 'Customer', 'name': 'X', 'mobile': '9876543210', 'address': 'Road', 'loc': 'City', 'group': 'Churu'};
    expect(partyErr(f, book(), true)['group'], 'This category has not yet been approved by the Admin.');
    expect(partyErr({...f, 'group': 'Bikaner City'}, book(), true)['group'], isNull, reason: 'approved by the Admin');
    expect(partyErr({...f, 'group': 'Town'}, book(), true)['group'], isNull, reason: 'in use');
    expect(str(partyErr({...f, 'group': 'Jaipur'}, book(), true)['group']), contains('Create New'));
    expect(partyErr({...f, 'account': 'XYZ'}, book(), true)['account'], 'Pick GST or STP');
  });

  testWidgets('Party form: Area / Category dropdown (waiting ones marked), Create New sends it to the Admin; Account Name', (t) async {
    ctl.me = {'role': 'manager', 'name': 'Manager', 'id': 'm1'};
    M? saved;
    await http.runWithClient(() async {
      await show(t, SingleChildScrollView(child: PartyForm(kind: 'Debtor', init: const {'account': 'STP'}, save: (f) => saved = f)));
      await settle(t);
      expect(find.byKey(const ValueKey('areaPick')), findsOneWidget);
      expect(find.byKey(const ValueKey('partyAccount')), findsOneWidget);
      expect(find.text('Account Name'), findsWidgets);
      expect(AreaList.approved(), containsAll(['Town', 'Village', 'Bikaner City']));
      expect(areaOptions().map((o) => o[1]), contains('Churu · waiting for Admin approval'));
      // Create New → name → Create: goes to the Admin, nothing is picked
      await t.ensureVisible(find.byKey(const ValueKey('areaNew')));
      await t.tap(find.byKey(const ValueKey('areaNew')));
      await t.pump();
      await t.enterText(find.descendant(of: find.byKey(const ValueKey('areaNewName')), matching: find.byType(EditableText)), 'Sardarshahar');
      await t.tap(find.byKey(const ValueKey('areaCreate')));
      await settle(t);
      expect(calls, contains('POST /api/party-areas'));
      expect(find.textContaining('sent to the Admin for approval'), findsWidgets);
      expect(AreaList.isPending('Sardarshahar'), isTrue);
      expect(AreaList.problem('Sardarshahar'), pendingAreaMsg);
      await t.pump(const Duration(seconds: 5));
    }, server);
    expect(saved, isNull);
  });

  testWidgets('Debtors & Creditors: tabs fit the phone row, ⋮ has Share Statement / Print / Share; Back steps back, then leaves the page', (t) async {
    await http.runWithClient(() async {
      await show(t, SingleChildScrollView(child: DebtorsCreditorsPage(const PageArgs(nav: {'group': ''}))), phone: true);
      await settle(t);
      // all three tabs are on screen (none cut off) with their counts
      for (final k in ['recv', 'pay', 'all']) {
        final r = t.getRect(find.byKey(ValueKey('dcSide-$k')));
        expect(r.right <= 640 - 44 && r.left >= 0, isTrue, reason: '$k tab inside the screen: $r');
      }
      expect(find.descendant(of: find.byKey(const ValueKey('dcSide-recv')), matching: find.text('254 parties')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('dcSide-pay')), matching: find.text('32 parties')), findsOneWidget);
      // ⋮ menu
      await t.tap(find.byKey(const ValueKey('dcSideMore')));
      await settle(t, 5);
      expect(find.text('Share Statement (WhatsApp)'), findsOneWidget);
      expect(find.textContaining('Print – '), findsOneWidget);
      expect(find.textContaining(RegExp(r'^(Share|Download) PDF – ')), findsOneWidget);
      await t.tapAt(const Offset(5, 5));
      await settle(t, 5);
      // Both → Receivable → Payable; Back: Receivable, Back: Both, Back: leaves the page (false)
      await t.tap(find.byKey(const ValueKey('dcSide-recv')));
      await settle(t, 3);
      await t.tap(find.byKey(const ValueKey('dcSide-pay')));
      await settle(t, 3);
      expect(find.text('TO PAY'), findsWidgets);
      // round 164: step by step again – Back undoes Payable, then Receivable, then leaves the page
      expect(popInnerBack(), isTrue);
      await settle(t, 3);
      expect(find.text('TO RECEIVE'), findsWidgets);
      expect(find.text('TO PAY'), findsNothing);
      expect(popInnerBack(), isTrue);
      await settle(t, 3);
      expect(find.text('TO PAY'), findsWidgets);
      expect(find.text('TO RECEIVE'), findsWidgets, reason: 'back on Both');
      expect(popInnerBack(), isFalse, reason: 'the page is as it opened – the next Back leaves it');
      await t.pump(const Duration(seconds: 5));
    }, server);
  });

  testWidgets('Share Statement from the Payable tab: sends to the parties shown and shows the sending status', (t) async {
    await http.runWithClient(() async {
      await show(t, SingleChildScrollView(child: DebtorsCreditorsPage(const PageArgs(nav: {'tab': 'pay', 'group': 'Town'}))));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('dcSideMore')));
      await settle(t, 5);
      await t.tap(find.text('Share Statement (WhatsApp)'));
      await settle(t);
      expect(find.textContaining('Payable – Town'), findsWidgets);
      await t.tap(find.byKey(const ValueKey('stNext')));
      await settle(t, 2);
      await t.tap(find.byKey(const ValueKey('stSend')));
      await settle(t, 10);
      expect(calls, contains('POST /api/statements/share'));
      expect(statusAsked, greaterThan(0));
      expect(find.textContaining('Finished'), findsOneWidget);
      expect(find.textContaining('Failed by Meta'), findsOneWidget);
      expect(find.byKey(const ValueKey('stRetry')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('stClose')));
      await settle(t, 2);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });
}
