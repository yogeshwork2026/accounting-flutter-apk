// Round 125: Settings › WhatsApp Message Settings – every template (challan approved, birthday, marriage anniversary)
// with its own tick, name, namespace and language; the wishes of the last days and "Run today's check now".
// Activity Log has only the activity (no API log tabs).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/pages/activity.dart' show ActivityPage;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/extra_pages.dart' show PrintingSetupTab;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

M settings() => {
  'id': 'co', 'name': 'Shree Timbers', 'waAuto': true, 'waReady': true, 'gstApi': true, 'waNumber': '',
  'waTemplates': {
    'challan': {'kind': 'challan', 'on': true, 'name': 'pdf_attachment_gst_stp_update', 'namespace': 'f9f5334b_1ff3_4698_b402_c4c52fe1bba2', 'lang': 'en', 'pdf': true},
    'birthday': {'kind': 'birthday', 'on': false, 'name': 'birthday_wishes', 'namespace': '', 'lang': 'en'},
    'anniversary': {'kind': 'anniversary', 'on': false, 'name': 'marriage_anniversary_wishes_template', 'namespace': 'f9f5334b_1ff3_4698_b402_c4c52fe1bba2', 'lang': 'en'},
  },
};

final calls = <String, List<dynamic>>{};
var runs = 0;
MockClient server() => MockClient((req) async {
  final p = req.url.path;
  (calls[p] ??= []).add(req.body.isEmpty ? null : jsonDecode(req.body));
  M data = {};
  if (p.endsWith('/settings') && req.method == 'PUT') data = {...settings(), ...Map<String, dynamic>.from(jsonDecode(req.body))};
  if (p.endsWith('/settings') && req.method == 'GET') data = settings();
  if (p.endsWith('/whatsapp/wishes')) {
    data = {
      'today': '2026-12-12',
      'rows': [
        {'id': 'w1', 'day': '2026-12-12', 'kind': 'birthday', 'party': 'Ramesh Hardware', 'mobile': '******3210', 'status': 'delivered', 'error': ''},
        {'id': 'w2', 'day': '2026-12-12', 'kind': 'anniversary', 'party': 'Suresh Ply', 'mobile': '', 'status': 'failed', 'error': 'No valid mobile number on the party'},
      ],
    };
  }
  if (p.endsWith('/whatsapp/wishes/run')) {
    runs++;
    data = {'ok': true, 'day': '2026-12-12', 'sent': 2, 'failed': 1, 'already': 3, 'off': []};
  }
  return http.Response(jsonEncode({'status': true, 'data': data}), 200, headers: {'content-type': 'application/json'});
});

List<String> toasts() => [for (final x in Toasts.list.value) (x as dynamic).m as String];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    calls.clear();
    runs = 0;
    Toasts.list.value = [];
    ctl.me = {'role': 'admin', 'name': 'Admin'};
    store.db = {'parties': [], 'challans': [], 'settings': [settings()]};
  });

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(1300, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: SingleChildScrollView(child: PrintingSetupTab()))));
    await t.pump(const Duration(milliseconds: 300));
  }

  Checkbox box(WidgetTester t, String key) => t.widget<Checkbox>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Checkbox)));
  Future<void> tick(WidgetTester t, String key) async {
    await t.ensureVisible(find.byKey(ValueKey(key)));
    await t.tap(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Checkbox)));
    await t.pump(const Duration(milliseconds: 100));
  }

  M lastPut() => Map<String, dynamic>.from(calls['/api/settings']!.lastWhere((b) => b != null) as Map);

  testWidgets('round 126: the number and three independent ticks (setting name + template name), nothing else', (t) async {
    await http.runWithClient(() async {
      await open(t);
      // round 126: only the number and three ticks – the setting name and its template name
      expect(find.text('Challan Approved'), findsOneWidget);
      expect(find.text('Birthday Wishes'), findsOneWidget);
      expect(find.text('Marriage Anniversary Wishes'), findsOneWidget);
      expect(find.text('pdf_attachment_gst_stp_update'), findsOneWidget);
      expect(find.text('MSG91 WhatsApp Number'), findsOneWidget);
      expect(find.byKey(const ValueKey('waName-birthday')), findsNothing, reason: 'no template editing');
      expect(find.byKey(const ValueKey('waLang-birthday')), findsNothing, reason: 'no language option');
      expect(find.byKey(const ValueKey('waRunWishes')), findsNothing, reason: 'no last-7-days list');
      expect(find.textContaining('last 7 days'), findsNothing);
      expect(box(t, 'waOn-challan').value, isTrue);
      expect(box(t, 'waOn-birthday').value, isFalse);
      expect(box(t, 'waOn-anniversary').value, isFalse);
      expect(find.text('birthday_wishes'), findsOneWidget);
      expect(find.text('marriage_anniversary_wishes_template'), findsOneWidget);
      // tick Birthday: saved at once, only that template changes
      await tick(t, 'waOn-birthday');
      var b = lastPut()['waTemplates'] as Map;
      expect(b['birthday']['on'], isTrue);
      expect(b['anniversary']['on'], isFalse);
      expect(b['challan']['on'], isTrue);
      expect(box(t, 'waOn-birthday').value, isTrue);
      // tick Anniversary on its own
      await tick(t, 'waOn-anniversary');
      b = lastPut()['waTemplates'] as Map;
      expect(b['anniversary']['on'], isTrue);
      // untick Challan approved
      await tick(t, 'waOn-challan');
      b = lastPut()['waTemplates'] as Map;
      expect(b['challan']['on'], isFalse);
      expect(b['birthday']['on'], isTrue);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });

  testWidgets('round 128: the Admin edits body_2 of the birthday and anniversary templates (empty = company name)', (t) async {
    await http.runWithClient(() async {
      await open(t);
      expect(find.byKey(const ValueKey('waBody2-challan')), findsNothing, reason: 'the challan template has no free text');
      expect(find.byKey(const ValueKey('waBody2-birthday')), findsOneWidget);
      expect(find.byKey(const ValueKey('waBody2-anniversary')), findsOneWidget);
      expect(find.text('Warm Regards'), findsNWidgets(4), reason: 'the box is named Warm Regards (birthday, anniversary, round 133: both statements; round 153: not the payment reminder – its updated template has no body_5)');
      expect(find.textContaining('body_2'), findsNothing);
      final field = find.descendant(of: find.byKey(const ValueKey('waBody2-birthday')), matching: find.byType(TextField));
      await t.ensureVisible(field);
      await t.enterText(field, 'Team Shree Timbers, Jaipur');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('waBody2Save-birthday')));
      await t.pump(const Duration(milliseconds: 100));
      final b = lastPut()['waTemplates'] as Map;
      expect(b['birthday']['body2'], 'Team Shree Timbers, Jaipur');
      expect(b['anniversary']['body2'], isNull, reason: 'only the birthday text changes');
      expect(b['birthday']['on'], isFalse, reason: 'the ticks stay as they are');
      expect(b['challan']['on'], isTrue);
      expect(b['birthday']['name'], 'birthday_wishes', reason: 'the template name is kept');
      await t.pump(const Duration(seconds: 5));
    }, server);
  });

  testWidgets('Activity Log: no App / GST / WhatsApp API log tabs', (t) async {
    await http.runWithClient(() async {
      t.view.physicalSize = const Size(1300, 2000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: ActivityPage(PageArgs())))));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('App API log'), findsNothing);
      expect(find.text('GST API log'), findsNothing);
      expect(find.text('WhatsApp API log'), findsNothing);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });
}
