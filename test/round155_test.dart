// Round 155: Debtors & Creditors – GST Party / STP Party / Both Party tabs (GST mode: GST Party only), Print / Share /
// Share Statement follow the tab, no heading in the middle of the page, tabs never cut off (phone and computer)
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
import 'package:plywood_accounts/pages/reports_more.dart' show DebtorsCreditorsPage;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

http.Response js(Object body, [int code = 200]) => http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json'});

final asked = <Map<String, String>>[];
final posted = <M>[];
MockClient server() => MockClient((req) async {
      final p = req.url.path, q = req.url.queryParameters;
      if (p.endsWith('/statements/share') && req.method == 'POST') {
        posted.add(asMap(jsonDecode(req.body)));
        return js({'status': true, 'batch': 'share:x', 'queued': 1, 'parties': 1, 'noMobile': []}, 202);
      }
      if (p.endsWith('/reports/debtors-creditors')) {
        asked.add(q);
        final a = q['acct'] ?? 'both';
        final rows = [
          if (a != 'stp') {'id': 'b', 'p': {'id': 'b', 'name': 'Shah Plywood', 'type': 'Customer', 'group': 'Town', 'mobile': '9000000002'}, 'side': 'recv', 'g': 400, 'c': 0, 't': 400},
          if (a != 'gst') {'id': 'a', 'p': {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer', 'group': 'Town', 'mobile': '9000000001'}, 'side': 'recv', 'g': 0, 'c': 900, 't': 900},
        ];
        return js({
          'status': true,
          'data': {
            'rows': rows, 'total': rows.length, 'page': 1, 'pages': 1, 'pageSize': 30,
            'summary': {
              'recvTotal': 1300, 'payTotal': 0, 'recvCount': rows.length, 'payCount': 0,
              'groups': [{'group': 'Town', 'recv': rows.length, 'recvTotal': 1300, 'pay': 0, 'payTotal': 0, 'parties': rows.length}],
              'sides': {'recv': rows.length, 'pay': 0, 'all': rows.length}, 'sidesAll': {'parties': rows.length}, 'shown': {'recv': 1300, 'pay': 0, 't': 1300},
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
  t.view.physicalSize = phone ? const Size(360, 800) : const Size(1300, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: w)));
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.db = {'parties': [], 'settings': [{'id': 'co', 'name': 'Shop'}], 'vouchers': [], 'challans': [], 'purchases': [], 'cats': [], 'products': []};
    store.full = true;
    stpHidden = () => false;
    asked.clear();
    posted.clear();
  });

  for (final phone in [true, false]) {
    testWidgets('GST + STP: three tabs, Both Party first; STP Party asks acct=stp; no centre heading (${phone ? 'phone' : 'computer'})', (t) async {
      Api.bookView.value = 'all';
      await http.runWithClient(() async {
        await show(t, SingleChildScrollView(child: DebtorsCreditorsPage(PageArgs(nav: {'group': '', 'tab': 'recv', 'to': phone ? '2026-12-01' : '2026-12-02'}))), phone: phone);
        await settle(t);
        for (final k in ['gst', 'stp', 'both']) {
          expect(find.byKey(ValueKey('dcAcct-$k')), findsOneWidget);
          final r = t.getRect(find.byKey(ValueKey('dcAcct-$k')));
          expect(r.left >= 0 && r.right <= (phone ? 360 : 1300), isTrue, reason: '$k inside the screen: $r');
        }
        expect(asked.last['acct'], 'both');
        expect(find.text('All debtors & creditors'), findsNothing);
        await t.tap(find.byKey(const ValueKey('dcAcct-stp')));
        await settle(t);
        expect(asked.last['acct'], 'stp');
        bool shows(String n) => find.byWidgetPredicate((w) => (w is RichText && w.text.toPlainText().contains(n)) || (w is Text && (w.data ?? '').contains(n))).evaluate().isNotEmpty;
        // the party list of STP Party: only the party with an STP balance
        await t.ensureVisible(find.textContaining('All parties').first);
        await t.pump();
        await t.tap(find.textContaining('All parties').first);
        await settle(t);
        expect(asked.last['acct'], 'stp');
        expect(shows('Sharma Traders'), isTrue, reason: 'the STP party');
        expect(shows('Shah Plywood'), isFalse, reason: 'a GST-only party is not on STP Party');
        expect(t.takeException(), isNull);
        await t.pump(const Duration(seconds: 5));
        debugDefaultTargetPlatformOverride = null;
      }, server);
    });
  }

  testWidgets('GST mode: only the GST Party tab, and the list asks for GST amounts only', (t) async {
    Api.bookView.value = 'gst';
    await http.runWithClient(() async {
      await show(t, SingleChildScrollView(child: DebtorsCreditorsPage(const PageArgs(nav: {'group': '', 'tab': 'recv', 'to': '2026-12-03'}))), phone: true);
      await settle(t);
      expect(find.byKey(const ValueKey('dcAcct-gst')), findsOneWidget);
      expect(find.byKey(const ValueKey('dcAcct-stp')), findsNothing);
      expect(find.byKey(const ValueKey('dcAcct-both')), findsNothing);
      expect(asked.last['acct'], 'gst');
      expect(t.takeException(), isNull);
      await t.pump(const Duration(seconds: 5));
      debugDefaultTargetPlatformOverride = null;
    }, server);
  });
}
