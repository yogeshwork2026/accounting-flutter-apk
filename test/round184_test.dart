// Round 184: Convert to Text in the same chat message (Back to Photo until Save Text; Save Text replaces the photo),
// the Receipt chat's check card for Payment / Bank Transfer / General Entry, and Settings: Number 1 through Meta and
// the values set in the server's .env shown (not saved again).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/extra_pages.dart' show SettingsPage;
import 'package:plywood_accounts/pages/order_chat.dart';
import 'package:plywood_accounts/pages/receipt_review.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');
final calls = <String, List<dynamic>>{};
M photoMsg() => {'id': 'M1', 'grp': 'receipt', 'userId': 'wa:919111274464', 'userName': 'Yogesh', 'kind': 'image', 'text': '', 'source': 'whatsapp', 'createdAt': '2027-01-02T05:20:00Z', 'file': {'name': 'slip.jpg', 'mime': 'image/jpeg', 'size': 70}, 'photos': []};
M settings() => {
      'id': 'co', 'name': 'Shop', 'waReady': true,
      'waInbound': {
        'on': true, 'grp': 'receipt', 'saved': true, 'ready': true, 'via': 'meta', 'number': '919358500150', 'url': 'https://x/api/meta/wa-webhook/S', 'token': 'sv-1',
        'env': {'on': true, 'grp': true, 'number': true, 'via': true, 'list': true},
        'list': [{'name': 'Yogesh', 'number': '919111274464'}],
        'two': {'on': true, 'grp': 'sph', 'list': [], 'number': '919770194565', 'via': 'meta', 'env': {}, 'ready': true, 'media': true, 'url': 'https://x/api/meta/wa-webhook/S', 'token': 'sv-1'},
      },
    };

MockClient server() => MockClient((req) async {
      final p = req.url.path;
      (calls[p] ??= []).add(req.body.isEmpty ? null : jsonDecode(req.body));
      final j = {'content-type': 'application/json'};
      if (p.endsWith('/ai/photo-text')) return http.Response(jsonEncode({'status': true, 'data': {'texts': [{'ok': true, 'text': 'Receipt 480 Axis 1221'}]}}), 200, headers: j);
      if (p.contains('/order-chat/files/')) return http.Response.bytes(png, 200, headers: {'content-type': 'image/png'});
      if (p.endsWith('/to-text')) return http.Response(jsonEncode({'status': true, 'data': {...photoMsg(), 'kind': 'text', 'text': (jsonDecode(req.body) as Map)['text'], 'file': null, 'edited': true}}), 200, headers: j);
      if (p.endsWith('/messages') && req.method == 'GET') return http.Response(jsonEncode({'status': true, 'data': {'rows': [photoMsg()], 'more': false}}), 200, headers: j);
      if (p.endsWith('/settings')) return http.Response(jsonEncode({'status': true, 'data': settings()}), 200, headers: j);
      return http.Response(jsonEncode({'status': true, 'data': {}}), 200, headers: j);
    });

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 150));
  }
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    calls.clear();
    ctl.me = {'id': 'U1', 'name': 'Admin', 'role': 'admin'};
  });

  testWidgets('Convert to Text: the text takes the photo\'s place; Back to Photo; Save Text replaces the photo', (t) async {
    await http.runWithClient(() async {
      store.db = {'parties': [], 'products': [], 'challans': [], 'vouchers': [], 'settings': [{'id': 'co', 'name': 'Shop'}]};
      t.view.physicalSize = const Size(480, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: const Scaffold(body: OrderChatPage(PageArgs(), grp: 'receipt'))));
      await settle(t);
      expect(find.byKey(const ValueKey('ocConvert-M1')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('ocConvert-M1')));
      await settle(t);
      expect(find.byKey(const ValueKey('ocConvText-M1')), findsOneWidget, reason: 'the text is shown in the same message');
      expect(find.text('Receipt 480 Axis 1221'), findsOneWidget);
      final st = t.state(find.byType(OrderChatPage)) as dynamic;
      expect((st.input as TextEditingController).text, '', reason: 'nothing goes into the message box any more');
      expect(calls.keys.where((k) => k.endsWith('/to-text')), isEmpty, reason: 'nothing saved before Save Text');
      // Back to Photo: the photo again, nothing changed
      await t.tap(find.byKey(const ValueKey('ocConvBack-M1')));
      await settle(t);
      expect(find.byKey(const ValueKey('ocConvText-M1')), findsNothing);
      expect(find.byKey(const ValueKey('ocConvert-M1')), findsOneWidget);
      // again, corrected, then Save Text
      await t.tap(find.byKey(const ValueKey('ocConvert-M1')));
      await settle(t);
      await t.enterText(find.byKey(const ValueKey('ocConvField-M1')), 'Receipt 480 Axis 1221 Sharma');
      await t.tap(find.byKey(const ValueKey('ocConvSave-M1')));
      await settle(t);
      await t.tap(find.text('Save Text').last); // the confirmation
      await settle(t);
      final sent = calls['/api/order-chat/messages/M1/to-text']!.single as Map;
      expect(sent['text'], 'Receipt 480 Axis 1221 Sharma');
      expect(find.byKey(const ValueKey('ocConvert-M1')), findsNothing, reason: 'the message is a text message now');
      expect(find.text('Receipt 480 Axis 1221 Sharma'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
    }, server);
  });

  testWidgets('the check card shows a Payment and a General Entry with their own fields', (t) async {
    M? got;
    final pay = {
      'module': 'Payment',
      'fields': [
        {'key': 'supplier', 'label': 'Party', 'value': 'Shri Balaji Hardware Sardarshahar', 'type': 'select', 'req': true, 'options': [['Shri Balaji Hardware Sardarshahar', 'Shri Balaji Hardware Sardarshahar']]},
        {'key': 'amount', 'label': 'Amount (₹)', 'value': '1004', 'type': 'amount', 'req': true},
        {'key': 'mode', 'label': 'Paid from (payment method)', 'value': 'Cash', 'type': 'select', 'options': [['Cash', 'STP · balance ₹5,000']]},
      ],
    };
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: ReceiptReview(form: pay, onDone: (r) => got = r)))));
    expect(find.text('Shri Balaji Hardware Sardarshahar'), findsOneWidget);
    expect(find.text('Paid from (payment method)'), findsOneWidget);
    expect(find.text('STP'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('rcpCreate')));
    expect(got, {'action': 'save'});
    final ge = {
      'module': 'GeneralEntry',
      'fields': [
        {'key': 'from', 'label': 'From party', 'value': 'Kamal Shyam Plywoods', 'type': 'select', 'req': true},
        {'key': 'amount', 'label': 'Amount (₹)', 'value': '25000', 'type': 'amount', 'req': true},
        {'key': 'kind', 'label': 'Entry type', 'value': 'Party', 'type': 'select', 'options': [['Party', 'Party (To party)'], ['Expense', 'Expense']]},
        {'key': 'to', 'label': 'To party', 'value': 'SPH 31/10/2026', 'type': 'select', 'when': {'key': 'kind', 'values': ['Party']}},
        {'key': 'expHead', 'label': 'Expense category', 'value': '', 'type': 'select', 'when': {'key': 'kind', 'values': ['Expense']}},
      ],
    };
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: ReceiptReview(key: const ValueKey('ge'), form: ge, onDone: (r) => got = r)))));
    expect(find.text('SPH 31/10/2026'), findsOneWidget);
    expect(find.text('Expense category'), findsNothing, reason: 'only the fields of the entry type');
    expect(entryName('GeneralEntry'), 'General Entry');
    expect(entryName('TransferMoney'), 'Bank Transfer');
  });

  testWidgets('Settings: Number 1 through Meta, the .env values shown and locked', (t) async {
    final clip = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') clip.add(str(asMap(c.arguments)['text']));
      return null;
    });
    await http.runWithClient(() async {
      store.db = {'settings': [settings()], 'parties': [], 'products': [], 'challans': [], 'vouchers': [], 'purchases': [], 'quotes': [], 'banks': [], 'godowns': [], 'cats': []};
      t.view.physicalSize = const Size(1300, 3200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: SingleChildScrollView(child: SettingsPage(PageArgs(nav: {'tab': 'printing'}))))));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Meta WhatsApp Cloud API'), findsNWidgets(2), reason: 'Number 1 shows Meta too');
      expect(find.byKey(const ValueKey('waLineEnv1')), findsOneWidget);
      // round 186: Number 2 – no input box, no wrong ".env" line, its number shown
      expect(find.byKey(const ValueKey('waLineEnv2')), findsNothing);
      expect(find.byKey(const ValueKey('waInbound2Number')), findsNothing);
      expect(find.text('+91 97701 94565'), findsOneWidget);
      expect(find.byKey(const ValueKey('waSendVia')), findsOneWidget);
      expect(find.textContaining('Set in the server\'s .env'), findsOneWidget);
      expect(find.byKey(const ValueKey('waInAdd')), findsOneWidget, reason: 'only Number 2 (its list is not in .env) can add numbers here');
      await t.ensureVisible(find.byKey(const ValueKey('waInbound1Token')));
      await t.tap(find.byKey(const ValueKey('waInbound1Token')));
      await t.pump();
      expect(clip, ['sv-1']);
      // the .env tick cannot be changed here
      await t.tap(find.descendant(of: find.byKey(const ValueKey('waInboundTick')), matching: find.byType(Checkbox)), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 200));
      expect(calls['/api/settings']?.where((b) => b != null) ?? const [], isEmpty);
      await t.pump(const Duration(seconds: 5));
    }, server);
    await t.pump(const Duration(seconds: 5));
  });
}
