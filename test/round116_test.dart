// Round 116: the phone app stuck on "Loading your data…" / the Dashboard loader, the Total sale card freezing the app,
// and Debtors & Creditors asking for pageSize=100000.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api, ApiError;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart' show partyById;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/extra_pages.dart' show SalesRegisterPage;
import 'package:plywood_accounts/pages/reports_more.dart' show DebtorsCreditorsPage;
import 'package:plywood_accounts/ui/theme.dart';

M book() => {
  'parties': [
    for (var i = 0; i < 50; i++) {'id': 'P$i', 'name': 'Party $i', 'type': 'Customer', 'group': i.isEven ? 'Local' : 'Outer'},
  ],
  'cats': [], 'products': [], 'challans': [], 'purchases': [], 'vouchers': [], 'quotes': [], 'banks': [], 'godowns': [],
  'settings': [
    {'id': 'co', 'name': 'Shop'},
  ],
};

http.Response js(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

final asked = <Uri>[];
MockClient server() => MockClient((req) async {
  asked.add(req.url);
  final q = req.url.queryParameters;
  if (req.url.path.endsWith('/reports/sales-register')) {
    final ps = int.parse(q['pageSize'] ?? '0'), page = int.parse(q['page'] ?? '1');
    final all = [
      for (var i = 0; i < 6000; i++) {'id': 'c$i', 'no': 'CH-$i', 'date': '2026-11-01', 'party': 'Party ${i % 50}', 'partyId': 'P${i % 50}', 'bill': 'GST', 'taxable': 100, 'cgst': 9, 'sgst': 9, 'igst': 0, 'total': 118, 'paid': 0, 'due': 118, 'profit': 10},
    ];
    return js({
      'status': true,
      'data': all.skip((page - 1) * ps).take(ps).toList(),
      'total': all.length, 'page': page, 'pageSize': ps, 'pages': (all.length / ps).ceil(),
      'summary': {'bills': 6000, 'taxable': 600000, 'cgst': 54000, 'sgst': 54000, 'igst': 0, 'total': 708000, 'paid': 0, 'due': 708000, 'profit': 60000},
    });
  }
  if (req.url.path.endsWith('/reports/debtors-creditors')) {
    final ps = int.parse(q['pageSize'] ?? '0');
    final p = {'id': 'P1', 'name': 'Party 1', 'code': 'D1', 'group': 'Local', 'area': 'Local', 'loc': 'City', 'type': 'Customer'};
    return js({
      'status': true,
      'data': [
        for (var i = 0; i < (ps < 3 ? ps : 3); i++) {...p, 'p': p, 'side': 'recv', 'g': 100, 'c': 0, 't': 100, 'total': 100},
      ],
      'total': 3, 'page': 1, 'pageSize': ps, 'pages': 1,
      'summary': {
        'recvTotal': 300, 'recvCount': 3, 'payTotal': 0, 'payCount': 0,
        'groups': [
          {'group': 'Local', 'recv': 3, 'recvTotal': 300, 'pay': 0, 'payTotal': 0, 'parties': 3},
        ],
        'sides': {'recv': 3, 'pay': 0, 'all': 3, 'parties': 3},
        'sidesAll': {'recv': 3, 'pay': 0, 'all': 3, 'parties': 3},
        'shown': {'recv': 300, 'pay': 0, 'g': 300, 'c': 0, 't': 300},
      },
    });
  }
  return js({'status': true, 'data': {}});
});

Future<void> open(WidgetTester t, Widget page, {Size size = const Size(1400, 2000)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: page))));
  await t.runAsync(() => Future.delayed(const Duration(milliseconds: 80)));
  await t.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    asked.clear();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.db = book();
  });

  test('a call whose answer stops half-way ends with an error after its time limit (no endless loader)', () async {
    final stalled = MockClient.streaming((req, body) async {
      final c = StreamController<List<int>>();
      c.add(utf8.encode('{"status":true,"data":'));
      // never closed: the body stops in the middle, as on a phone whose network stalls
      return http.StreamedResponse(c.stream, 200, headers: {'content-type': 'application/json'});
    });
    Api.idleRead = const Duration(milliseconds: 300);
    addTearDown(() => Api.idleRead = const Duration(seconds: 30));
    await http.runWithClient(() async {
      final sw = Stopwatch()..start();
      Object? err;
      try {
        await Api.api('/data');
      } catch (e) {
        err = e;
      }
      expect(err, isA<ApiError>());
      expect((err as ApiError).offline, isTrue);
      expect(sw.elapsedMilliseconds, lessThan(5000));
    }, () => stalled);
  });

  test('a slow answer that keeps coming is NOT cut off (slow phone network), and its bytes are counted', () async {
    Api.idleRead = const Duration(milliseconds: 300);
    addTearDown(() => Api.idleRead = const Duration(seconds: 30));
    final slow = MockClient.streaming((req, body) async {
      final c = StreamController<List<int>>();
      () async {
        final txt = jsonEncode({'status': true, 'data': {'x': 'y' * 2000}});
        for (var i = 0; i < txt.length; i += 200) {
          await Future.delayed(const Duration(milliseconds: 100)); // every 0.1 s a little more, 1.1 s in all
          c.add(utf8.encode(txt.substring(i, i + 200 > txt.length ? txt.length : i + 200)));
        }
        await c.close();
      }();
      return http.StreamedResponse(c.stream, 200, headers: {'content-type': 'application/json'});
    });
    await http.runWithClient(() async {
      final d = await Api.api('/data', timeout: const Duration(milliseconds: 500));
      expect(asMap(d)['x'], 'y' * 2000);
      expect(Api.dataBytes.value, greaterThan(2000));
    }, () => slow);
  });

  test('a late 401 of a call made with an OLD login does not sign out the new login', () async {
    await Api.setToken('new');
    final late401 = MockClient((req) async => http.Response(jsonEncode({'error': 'Session expired'}), 401, request: http.Request('GET', req.url)..headers['Authorization'] = 'Bearer old'));
    await http.runWithClient(() async {
      try {
        await Api.api('/reports/alerts');
      } catch (_) {}
    }, () => late401);
    expect(Api.getToken(), 'new');
  });

  test('a session that ended (401 on the book) goes to the sign-in page, not an endless "Loading your data…"', () async {
    store.db = null;
    await Api.setToken('old');
    final expired = MockClient((req) async => js({'error': 'Session expired — please log in again'}, 401));
    await http.runWithClient(() async {
      await store.load(onAuthFail: ctl.logout).timeout(const Duration(seconds: 5));
      await Future.delayed(const Duration(milliseconds: 50));
    }, () => expired);
    expect(ctl.me, isNull, reason: 'the sign-in page shows');
    expect(store.db, isNull);
    expect(Api.getToken(), isNull);
  });

  test('two logouts at the same moment (several 401s) run once and both end', () async {
    await Api.setToken('old');
    final a = ctl.logout(), b = ctl.logout();
    expect(identical(a, b), isTrue);
    await Future.wait([a, b]).timeout(const Duration(seconds: 5));
    expect(ctl.me, isNull);
  });

  test('parties by id: exact and any letter case, and a new party list is seen', () {
    final db = book();
    expect(partyById(db, 'P7')?['name'], 'Party 7');
    expect(partyById(db, 'p7')?['name'], 'Party 7');
    expect(partyById(db, 'X'), isNull);
    final db2 = {...db, 'parties': [...maps(db['parties']), {'id': 'NEW', 'name': 'New one'}]};
    expect(partyById(db2, 'NEW')?['name'], 'New one');
  });

  testWidgets('Total sale → Sales Register asks for one page (not every bill) and shows the totals of all bills', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await http.runWithClient(() async {
      await open(t, SalesRegisterPage(PageArgs()), size: const Size(400, 900));
      final sr = asked.where((u) => u.path.endsWith('/reports/sales-register')).toList();
      expect(sr, isNotEmpty);
      expect(sr.last.queryParameters['page'], '1');
      expect(int.parse(sr.last.queryParameters['pageSize']!), lessThanOrEqualTo(30));
      expect(find.text('6000'), findsWidgets, reason: 'the number of bills comes from the server summary');
      expect(find.textContaining('6,00,000'), findsWidgets, reason: 'the taxable value of ALL bills, not only the page');
    }, server);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Debtors & Creditors never asks for pageSize=100000', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await http.runWithClient(() async {
      await open(t, DebtorsCreditorsPage(PageArgs(nav: {'tab': 'recv', 'group': 'Local'})));
      final dc = asked.where((u) => u.path.endsWith('/reports/debtors-creditors')).toList();
      expect(dc, isNotEmpty);
      for (final u in dc) {
        expect(int.parse(u.queryParameters['pageSize']!), lessThanOrEqualTo(500));
      }
      expect(dc.last.queryParameters['group'], 'Local');
      expect(dc.last.queryParameters['tab'], 'recv');
      expect(find.descendant(of: find.byKey(const ValueKey('dcSide-recv')), matching: find.text('3 parties')), findsOneWidget, reason: 'the tab counts come from the server summary (round 146: Debtors → Receivable; round 153: the count under the name)');
    }, server);
    debugDefaultTargetPlatformOverride = null;
  });
}
