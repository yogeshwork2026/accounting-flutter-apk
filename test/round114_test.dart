// Round 114: the API log – every API call of the apps (address, request time, request data, response time, time
// taken, Success / Failed / Timeout, error), the last 12 hours, from the server (all devices) and from this device.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api, ApiError;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/pages/activity.dart' show ActivityPage;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/ui/theme.dart';

final asked = <Map<String, String>>[];
final headers = <Map<String, String>>[];
final now = DateTime.now().toUtc();
String iso(int secAgo) => now.subtract(Duration(seconds: secAgo)).toIso8601String();
MockClient server() => MockClient((req) async {
  headers.add(req.headers);
  final p = req.url.path;
  Map<String, dynamic> out;
  if (p.endsWith('/api-logs/summary')) {
    out = {
      'calls': 3, 'failed': 1, 'timeout': 1, 'avgMs': 2100,
      'routes': [
        {'route': 'GET /api/data', 'calls': 1, 'avgMs': 5200, 'maxMs': 5200, 'failed': 0, 'timeout': 1},
        {'route': 'POST /api/challans', 'calls': 2, 'avgMs': 450, 'maxMs': 600, 'failed': 1, 'timeout': 0},
      ],
    };
  } else if (p.endsWith('/api-logs')) {
    asked.add(req.url.queryParameters);
    final only = req.url.queryParameters['only'] ?? '';
    final all = [
      {'id': 'a1', 'at': iso(30), 'endAt': iso(25), 'method': 'GET', 'endpoint': '/api/data', 'ms': 5200, 'http': null, 'status': 'Timeout', 'error': 'The app closed the request before the answer', 'user': 'Admin', 'app': 'windows'},
      {'id': 'a2', 'at': iso(60), 'endAt': iso(60), 'method': 'POST', 'endpoint': '/api/challans', 'ms': 600, 'http': 400, 'status': 'Failed', 'error': 'Party is required', 'request': {'body': {'party': '', 'mobile': '******3210'}}, 'user': 'Admin', 'app': 'android'},
      {'id': 'a3', 'at': iso(90), 'endAt': iso(90), 'method': 'POST', 'endpoint': '/api/challans', 'ms': 300, 'http': 201, 'status': 'Success', 'user': 'Admin', 'app': 'android'},
    ];
    final rows = only == 'failed' ? all.where((r) => r['status'] == 'Failed').toList() : all;
    out = {'api': 'app', 'rows': rows, 'total': rows.length, 'hours': 12, 'slowMs': 3000};
  } else if (p.endsWith('/broken')) {
    return http.Response(jsonEncode({'status': false, 'message': 'Something went wrong'}), 500, headers: {'content-type': 'application/json'});
  } else {
    out = {};
  }
  return http.Response(jsonEncode({'status': true, 'data': out}), 200, headers: {'content-type': 'application/json'});
});

Future<void> settle(WidgetTester t) async {
  await t.pump();
  await t.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
  await t.pump();
  await t.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    Api.clearCache();
    Api.callLog.clear();
    asked.clear();
    headers.clear();
    ctl.me = {'role': 'admin', 'name': 'Admin'};
  });

  test('this device: every call is kept with its time, status and error – never the token or the body', () async {
    await http.runWithClient(() async {
      await Api.rawApi('/ping', params: {'q': 'x', 'apiKey': 'secret'});
      try {
        await Api.rawApi('/broken', method: 'POST', body: {'password': 'p'});
      } on ApiError catch (_) {}
    }, server);
    expect(Api.callLog.length, 2);
    final ok = Api.callLog[0], bad = Api.callLog[1];
    expect(ok['status'], 'Success');
    expect(ok['endpoint'], '/ping');
    expect(ok['query'], 'q'); // the apiKey parameter name is left out
    expect(ok['ms'], isA<int>());
    expect(ok['at'], isNotEmpty);
    expect(ok['endAt'], isNotEmpty);
    expect(bad['status'], 'Failed');
    expect(bad['http'], 500);
    expect(bad['error'], 'Something went wrong');
    final text = jsonEncode(Api.callLog);
    expect(text.contains('secret'), isFalse);
    expect(text.contains('Bearer'), isFalse);
    expect(text.contains('password'), isFalse);
    expect(headers.first['x-app'], isNotEmpty); // the server's log knows which app called
  });

  testWidgets('Admin › Activity › App API log: summary per API (slowest first), every call with its times and status, filters', (t) async {
    t.view.physicalSize = const Size(1400, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: ActivityPage(PageArgs())))));
      await settle(t);
      await t.tap(find.text('App API log'));
      await settle(t);
      expect(find.text('API calls – last 12 hours'), findsOneWidget);
      expect(find.text('3 calls'), findsOneWidget);
      expect(find.text('1 failed'), findsOneWidget);
      expect(find.text('1 timeout'), findsOneWidget);
      expect(find.text('GET /api/data'), findsWidgets); // the slowest API first
      expect(find.text('5.2 s'), findsWidgets);
      expect(find.text('Timeout'), findsWidgets);
      expect(find.text('Failed'), findsWidgets);
      expect(find.textContaining('Error: Party is required'), findsOneWidget);
      expect(find.textContaining('Request '), findsWidgets);
      expect(find.textContaining('Response '), findsWidgets);
      // request data on demand
      await t.tap(find.text('Request data'));
      await t.pump();
      expect(find.textContaining('******3210'), findsOneWidget);
      // only the failed calls
      await t.tap(find.descendant(of: find.byKey(const ValueKey('alOnly')), matching: find.text('Failed')));
      await settle(t);
      expect(asked.last['only'], 'failed');
      expect(find.textContaining('Error: The app closed'), findsNothing);
    }, server);
  });

  testWidgets('This device: the app\'s own calls (network time included) without asking the server', (t) async {
    t.view.physicalSize = const Size(1400, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Api.callLog.add({'at': iso(10), 'endAt': iso(9), 'method': 'GET', 'endpoint': '/reports/pending-actions', 'ms': 900, 'status': 'Success', 'http': 200});
    Api.callLog.add({'at': iso(5), 'endAt': iso(1), 'method': 'GET', 'endpoint': '/data', 'ms': 45000, 'status': 'Timeout', 'error': 'No answer from the server in time'});
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: ActivityPage(PageArgs())))));
      await settle(t);
      await t.tap(find.text('App API log'));
      await settle(t);
      await t.tap(find.text('This device'));
      await settle(t);
      expect(find.text('GET /reports/pending-actions'), findsWidgets);
      expect(find.text('45 s'), findsWidgets);
      expect(find.textContaining('No answer from the server in time'), findsOneWidget);
    }, server);
  });
}
