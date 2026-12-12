// Round 112: Debtors & Creditors – a From / To date period (till today, till yesterday, custom) sent to the server, and
// Print / Download everywhere, Share (the phone's share sheet) on the phone app only.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart' show today, addDays, fmtD;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/print.dart' show mobileShare;
import 'package:plywood_accounts/pages/reports_more.dart' show DebtorsCreditorsPage;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart' show navKey, SearchIn;

M book() => {
  'parties': [
    {'id': 'C1', 'name': 'Kanti Trading Co', 'type': 'Customer', 'code': 'DEB-1', 'group': 'Local'},
    {'id': 'S1', 'name': 'Virgo Laminates', 'type': 'Supplier', 'code': 'CRE-1', 'group': 'Creditors'},
  ],
  'cats': [], 'products': [], 'challans': [], 'purchases': [], 'vouchers': [], 'quotes': [], 'banks': [], 'godowns': [],
  'settings': [
    {'id': 'co', 'name': 'Shop'},
  ],
};

final asked = <Map<String, String>>[];
MockClient server() => MockClient((req) async {
  if (req.url.path.endsWith('/reports/debtors-creditors')) {
    asked.add(req.url.queryParameters);
    final to = req.url.queryParameters['to'] ?? '';
    final amt = to.isEmpty ? 5000 : 3000; // a different balance for an earlier date
    final p = {'id': 'C1', 'name': 'Kanti Trading Co', 'code': 'DEB-1', 'group': 'Local', 'area': 'Local', 'loc': 'City', 'type': 'Customer'};
    return http.Response(
      jsonEncode({
        'status': true,
        'data': [
          {...p, 'p': p, 'side': 'recv', 'g': amt, 'c': 0, 't': amt, 'total': amt},
        ],
        // round 116: the paged answer, as the server sends it (one page + the summary of the whole list)
        'total': 1, 'page': 1, 'pageSize': 30, 'pages': 1,
        'summary': {
          'recvTotal': amt, 'recvCount': 1, 'payTotal': 0, 'payCount': 0,
          'groups': [
            {'group': 'Local', 'recv': 1, 'recvTotal': amt, 'pay': 0, 'payTotal': 0, 'parties': 1},
          ],
          'sides': {'recv': 1, 'pay': 0, 'all': 1, 'parties': 1},
          'sidesAll': {'recv': 1, 'pay': 0, 'all': 1, 'parties': 1},
          'shown': {'recv': amt, 'pay': 0, 'g': amt, 'c': 0, 't': amt},
        },
      }),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
  return http.Response(jsonEncode({'status': true, 'data': {}}), 200, headers: {'content-type': 'application/json'});
});

Future<void> open(WidgetTester t, {M nav = const {}}) async {
  t.view.physicalSize = const Size(1400, 2000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: DebtorsCreditorsPage(PageArgs(nav: nav))))));
  await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
  await t.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    asked.clear();
    ctl.me = {'role': 'admin', 'name': 'Admin'};
    store.db = book();
  });

  // round 127: the period is in the Filter sheet (Till today / Till yesterday / Custom), applied with Apply
  Future<void> settle(WidgetTester t) async {
    await t.pump();
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
    await t.pumpAndSettle();
  }

  Future<void> pickPeriod(WidgetTester t, String label) async {
    await t.tap(find.byKey(const ValueKey('dcFilter')));
    await t.pumpAndSettle();
    await t.tap(find.text(label));
    await t.pumpAndSettle();
    await t.tap(find.text('Apply'));
    await settle(t);
  }

  testWidgets('period: till today by default, till yesterday, and a custom From / To – each asks the server for that period', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await http.runWithClient(() async {
      await open(t);
      expect(asked.last['from'], isNull);
      expect(asked.last['to'], isNull);
      expect(find.textContaining('5,000'), findsWidgets);
      // till yesterday
      await pickPeriod(t, 'Till yesterday');
      expect(asked.last['to'], addDays(today(), -1));
      expect(asked.last['from'], isNull);
      expect(find.textContaining('up to'), findsWidgets);
      await settle(t);
      expect(find.textContaining('3,000'), findsWidgets, reason: 'the balances of the period are shown');
      // custom: from the 1st of this month up to today
      await pickPeriod(t, 'Custom');
      expect(asked.last['from'], '${today().substring(0, 8)}01');
      expect(asked.last['to'], addDays(today(), -1)); // Custom keeps the To date already chosen
      // back to till today
      await pickPeriod(t, 'Till today');
      // (the first answer is reused from the app's short report cache – no new call needed)
      expect(find.byKey(const ValueKey('dcPeriodText')), findsNothing, reason: 'no filter: no filter line');
      expect(find.textContaining('5,000'), findsWidgets);
    }, server);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a period sent from the Outstanding cards (nav from / to) is used', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await http.runWithClient(() async {
      await open(t, nav: {'tab': 'recv', 'from': '2026-04-01', 'to': '2026-06-30'});
      expect(asked.last['from'], '2026-04-01');
      expect(asked.last['to'], '2026-06-30');
    }, server);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop: Print and Download, no Share', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await http.runWithClient(() async {
      expect(mobileShare, isFalse);
      await open(t);
      await t.tap(find.byKey(const ValueKey('dcMore'))); // round 127: in the ⋮ menu
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('dcPrint-')), findsOneWidget);
      expect(find.byKey(const ValueKey('dcDownload-')), findsOneWidget);
      expect(find.byKey(const ValueKey('dcShare-')), findsNothing);
      expect(find.text('Share – all'), findsNothing);
    }, server);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('phone app: Print, Download and Share', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await http.runWithClient(() async {
      expect(mobileShare, isTrue);
      await open(t);
      await t.tap(find.byKey(const ValueKey('dcMore'))); // round 127: in the ⋮ menu
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('dcPrint-')), findsOneWidget);
      expect(find.byKey(const ValueKey('dcDownload-')), findsOneWidget);
      expect(find.byKey(const ValueKey('dcShare-')), findsOneWidget);
    }, server);
    debugDefaultTargetPlatformOverride = null;
  });

  // ── round 127: Search · Filter · ⋮ in one row; the dates in the Filter sheet; a dot while a filter is set ──
  for (final plat in [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets('round 127 ($plat): search, filter and ⋮ in one row; Print / Download / Share only in the ⋮ menu', (t) async {
      debugDefaultTargetPlatformOverride = plat;
      await http.runWithClient(() async {
        await open(t);
        final search = t.getRect(find.byType(SearchIn).first), filter = t.getRect(find.byKey(const ValueKey('dcFilter'))), more = t.getRect(find.byKey(const ValueKey('dcMore')));
        expect((search.center.dy - filter.center.dy).abs() < 2 && (filter.center.dy - more.center.dy).abs() < 2, isTrue, reason: 'one row');
        expect(search.right < filter.left && filter.right < more.left, isTrue, reason: 'search, then filter, then ⋮');
        expect(search.width, greaterThan(t.getSize(find.byKey(const ValueKey('dcToolbar'))).width - 120), reason: 'the search gets the rest of the row');
        expect(find.text('Till yesterday'), findsNothing, reason: 'the period is in the Filter sheet');
        expect(find.byKey(const ValueKey('dcFrom')), findsNothing);
        expect(find.byKey(const ValueKey('dcPrint-')), findsNothing, reason: 'Print is in the ⋮ menu');
        expect(find.text('Print – all'), findsNothing);
        expect(find.byKey(const ValueKey('filterDot')), findsNothing, reason: 'no filter yet: no dot');
        await t.tap(find.byKey(const ValueKey('dcFilter')));
        await t.pumpAndSettle();
        await t.tap(find.text('Till yesterday'));
        await t.pumpAndSettle();
        await t.tap(find.text('Apply'));
        await t.pump();
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await t.pumpAndSettle();
        expect(find.text('From the beginning up to ${fmtD(addDays(today(), -1))}'), findsOneWidget, reason: 'the period applied is named under the row');
        expect(find.descendant(of: find.byKey(const ValueKey('dcFilter')), matching: find.byKey(const ValueKey('filterDot'))), findsOneWidget, reason: 'a dot on the Filter icon');
        // Reset takes the dot away
        await t.tap(find.byKey(const ValueKey('dcFilter')));
        await t.pumpAndSettle();
        await t.tap(find.text('Reset'));
        await t.pump();
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('filterDot')), findsNothing);
        expect(find.byKey(const ValueKey('dcPeriodText')), findsNothing);
      }, server);
      debugDefaultTargetPlatformOverride = null;
    });
  }
}
