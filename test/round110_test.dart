// Round 110: the chat mic only types (a pause never sends; speaking again after a pause adds to the same box; only Send
// sends), Settings › Printing Setup (A. printing, B. WhatsApp per event, C. GST data API), and API failures that never
// break the app.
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
import 'package:plywood_accounts/pages/assistant.dart' show AssistantPage;
import 'package:plywood_accounts/pages/challans.dart' show sendApprovalWhatsapp;
import 'package:plywood_accounts/pages/extra_pages.dart' show PrintingSetupTab, SettingsPage;
import 'package:plywood_accounts/pages/order_chat.dart' show openDispatchThread, OrderChatPage;
import 'package:plywood_accounts/pages/parties.dart' show PartyForm;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/ui/dictation.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

M book({bool gstApi = true}) => {
  'parties': [
    {'id': 'C1', 'name': 'Kanti Trading Co', 'type': 'Customer', 'code': 'DEB-1', 'mobile': '9827012345', 'gst': '', 'loc': 'City', 'address': 'Ujjain', 'group': 'Personal'},
  ],
  'cats': [],
  'products': [
    {'id': 'P1', 'name': 'Century Ply 18 mm 8x4', 'unit': 'Pcs', 'gst': 18, 'hsn': '4412'},
  ],
  'challans': [
    {'id': 'H1', 'no': 'CH-0001', 'date': '2026-11-14', 'party': 'C1', 'bill': 'GST', 'status': 'Approved', 'items': [
      {'pid': 'P1', 'qty': 2, 'rate': 100, 'gst': 18},
    ]},
  ],
  'purchases': [],
  'vouchers': [],
  'quotes': [],
  'banks': [],
  'godowns': [],
  'settings': [
    {
      'id': 'co', 'name': 'Shop', 'bank': 'SBI 123', 'terms': 'No returns', 'waAuto': true, 'waReady': true, 'gstApi': gstApi,
      'waEvents': [
        {'key': 'waAuto', 'event': 'challanApproved', 'label': 'Challan approved', 'detail': 'MSG91 template with the challan PDF', 'on': true},
      ],
    },
  ],
};

final calls = <String, List<dynamic>>{};
MockClient server({bool settingsFail = false, bool waBroken = false, bool gstBroken = false}) => MockClient((req) async {
  final p = req.url.path;
  (calls[p] ??= []).add(req.body.isEmpty ? null : jsonDecode(req.body));
  if (p.contains('/parties/gst-lookup/')) {
    // the GST data API gave a broken / HTML answer through the server
    if (gstBroken) return http.Response('<html>502 Bad Gateway</html>', 502);
    return http.Response(jsonEncode({'status': true, 'data': {'company': 'Shree Traders'}}), 200, headers: {'content-type': 'application/json'});
  }
  if (p.endsWith('/settings') && req.method == 'PUT') {
    if (settingsFail) return http.Response(jsonEncode({'status': false, 'message': 'Admin access required'}), 403, headers: {'content-type': 'application/json'});
    return http.Response(jsonEncode({'status': true, 'data': jsonDecode(req.body)}), 200, headers: {'content-type': 'application/json'});
  }
  if (p.endsWith('/settings')) {
    return http.Response(jsonEncode({'status': true, 'data': (book()['settings'] as List).first}), 200, headers: {'content-type': 'application/json'});
  }
  if (p.endsWith('/dispatch') && req.method == 'GET') {
    return http.Response(jsonEncode({'status': true, 'data': {'status': 'pending', 'note': 'Which party?'}}), 200, headers: {'content-type': 'application/json'});
  }
  if (p.endsWith('/whatsapp') && req.method == 'POST') {
    if (waBroken) return http.Response('not json at all', 500);
    return http.Response(jsonEncode({'status': true, 'data': {'sent': false, 'off': true}}), 200, headers: {'content-type': 'application/json'});
  }
  return http.Response(jsonEncode({'status': true, 'data': {}}), 200, headers: {'content-type': 'application/json'});
});

List<(String, String)> toasts() => [for (final x in Toasts.list.value) ((x as dynamic).m as String, (x as dynamic).t as String)];

// ── the phone's speech recognition, played by the test ──
const voiceCh = MethodChannel('plywood/voice');
final voiceCalls = <String>[];
Future<void> phoneSays(WidgetTester t, String kind, String text) async {
  final m = const StandardMethodCodec().encodeMethodCall(MethodCall('dict${kind[0].toUpperCase()}${kind.substring(1)}', text));
  await t.binding.defaultBinaryMessenger.handlePlatformMessage('plywood/voice', m, (_) {});
  await t.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    Api.gstCache.clear();
    calls.clear();
    voiceCalls.clear();
    Toasts.list.value = [];
    ctl.me = {'role': 'admin', 'name': 'Admin'};
    Dictation.debugDesktop = false; // the phone way, with the channel below
    Dictation.debugAvailable = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(voiceCh, (c) async {
      voiceCalls.add(c.method);
      return c.method == 'dictateStart' ? 'ok' : null;
    });
  });
  tearDown(() {
    Dictation.debugDesktop = null;
    Dictation.debugAvailable = null;
  });

  test('dictation: words go into the box as heard; a pause adds, never replaces; stop keeps the text', () async {
    final input = TextEditingController(text: 'Party Sharma');
    final d = Dictation(input);
    await d.start();
    expect(d.active, isTrue);
    expect(voiceCalls, ['dictateStart']);
    final h = VoiceHook(d);
    h.say('partial', 'two sheets');
    expect(input.text, 'Party Sharma two sheets');
    h.say('partial', 'two sheets of ply');
    expect(input.text, 'Party Sharma two sheets of ply');
    h.say('final', 'two sheets of ply');
    // the user pauses … and goes on speaking: added to the same box
    h.say('final', '');
    h.say('partial', 'eighteen mm');
    h.say('final', 'eighteen mm');
    expect(input.text, 'Party Sharma two sheets of ply eighteen mm');
    expect(d.active, isTrue, reason: 'a pause does not stop the listening');
    await d.stop();
    expect(d.active, isFalse);
    expect(voiceCalls.last, 'dictateStop');
    h.say('final', 'late words');
    expect(input.text, 'Party Sharma two sheets of ply eighteen mm', reason: 'nothing is added after Stop');
  });

  testWidgets('AI Assistant: the mic writes into the box through pauses and sends nothing; Send sends it all', (t) async {
    await http.runWithClient(() async {
      store.db = book();
      t.view.physicalSize = const Size(1300, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: AssistantPage(PageArgs()))));
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byKey(const ValueKey('micTabStop')));
      await t.pump();
      await phoneSays(t, 'partial', 'challan for Sharma');
      await phoneSays(t, 'final', 'challan for Sharma');
      await t.pump(const Duration(seconds: 3)); // a pause
      await phoneSays(t, 'partial', 'five pieces');
      await phoneSays(t, 'final', 'five pieces');
      final box = t.widget<TextField>(find.byType(TextField).last);
      expect(box.controller!.text, 'challan for Sharma 5 pieces');
      expect(calls.entries.where((e) => e.key.contains('/ai') && e.value.any((b) => b != null)), isEmpty, reason: 'nothing sent by the mic');
      // Send: stops listening and sends the whole box
      await t.tap(find.byKey(const ValueKey('aiSend')));
      await t.pump();
      expect(voiceCalls, contains('dictateStop'));
      expect(box.controller!.text, '');
      await t.pump(const Duration(seconds: 2));
    }, server);
  });

  testWidgets('AI Thread (Pending / SPH order): the mic writes into the box, pauses add to it, Send sends', (t) async {
    await http.runWithClient(() async {
      await t.binding.setSurfaceSize(const Size(1200, 900));
      late BuildContext ctx;
      await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      }))));
      final m = {'id': 'M1', 'userName': 'Ravi', 'kind': 'text', 'text': 'Sharma Plywood', 'dispatch': {'status': 'pending', 'note': 'Which party?'}};
      openDispatchThread(ctx, m, 'pending');
      await t.pump(const Duration(milliseconds: 300));
      await t.tap(find.byKey(const ValueKey('threadMic')));
      await t.pump();
      await phoneSays(t, 'final', 'Sharma Plywood');
      await phoneSays(t, 'final', ''); // a silent pause
      await phoneSays(t, 'final', 'cash');
      final box = t.widget<TextField>(find.byType(TextField).last);
      expect(box.controller!.text, 'Sharma Plywood cash');
      expect(calls.keys.where((k) => k.endsWith('/dispatch/reply')), isEmpty, reason: 'nothing sent by the mic');
      await t.binding.setSurfaceSize(null);
    }, server);
  });

  for (final grp in ['pending', 'sph']) {
    testWidgets('${grp == 'pending' ? 'Pending Challan' : 'SPH Orders'}: the mic types the order, a pause sends nothing, Send sends', (t) async {
      await http.runWithClient(() async {
        store.db = book();
        t.view.physicalSize = const Size(1300, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: OrderChatPage(const PageArgs(), grp: grp))));
        await t.pump(const Duration(milliseconds: 300));
        await t.tap(find.byKey(const ValueKey('orderMic')));
        await t.pump();
        await phoneSays(t, 'partial', 'Sharma two');
        await phoneSays(t, 'final', 'Sharma two sheets');
        await t.pump(const Duration(seconds: 3)); // a pause: before round 110 this sent the message
        await phoneSays(t, 'final', 'eighteen mm cash');
        final box = t.widget<TextField>(find.byType(TextField).last);
        expect(box.controller!.text, 'Sharma 2 sheets 18 mm cash');
        expect(calls['/api/order-chat/$grp/messages']?.where((b) => b != null), anyOf(isNull, isEmpty), reason: 'nothing sent by the mic');
        // while it listens the mic (Stop) is inside the box and Send is next to it
        expect(find.byKey(const ValueKey('orderMic')), findsOneWidget);
        expect(find.byIcon(Icons.send), findsNothing); // (the app draws its own icons; the Send button is found by its tooltip)
        expect(find.byTooltip('Send'), findsOneWidget);
        await t.tap(find.byTooltip('Send'));
        await t.pump();
        expect(voiceCalls, contains('dictateStop'));
        expect(str((calls['/api/order-chat/$grp/messages']!.lastWhere((b) => b != null) as Map)['text']), 'Sharma 2 sheets 18 mm cash');
        await t.pump(const Duration(seconds: 2));
      }, server);
    });
  }

  testWidgets('Settings: the tab is called Settings (round 111) and has A. Printing, B. WhatsApp per event, C. GST data API', (t) async {
    await http.runWithClient(() async {
      store.db = book();
      t.view.physicalSize = const Size(1300, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: SingleChildScrollView(child: SettingsPage(PageArgs(nav: {'tab': 'printing'}))))));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Settings'), findsWidgets);
      expect(find.text('A. Printing Setup'), findsOneWidget);
      expect(find.text('B. WhatsApp Message Settings'), findsOneWidget);
      expect(find.text('C. GST Data API Settings'), findsOneWidget);
      expect(find.text('Challan Approved'), findsOneWidget);
      // untick WhatsApp on "Challan approved" (round 125: the challan template's own tick)
      await t.ensureVisible(find.byKey(const ValueKey('waOn-challan')));
      await t.tap(find.descendant(of: find.byKey(const ValueKey('waOn-challan')), matching: find.byType(Checkbox)));
      await t.pump(const Duration(milliseconds: 100));
      expect(((calls['/api/settings']!.lastWhere((b) => b != null) as Map)['waTemplates'] as Map)['challan']['on'], false);
      // untick the GST data API
      await t.ensureVisible(find.byKey(const ValueKey('gstApiTick')));
      await t.tap(find.descendant(of: find.byKey(const ValueKey('gstApiTick')), matching: find.byType(Checkbox)));
      await t.pump(const Duration(milliseconds: 100));
      expect((calls['/api/settings']!.lastWhere((b) => b != null) as Map)['gstApi'], false);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });

  testWidgets('Settings: a save the server refuses puts the tick back and shows why', (t) async {
    await http.runWithClient(() async {
      store.db = book();
      t.view.physicalSize = const Size(1300, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: SingleChildScrollView(child: PrintingSetupTab()))));
      await t.pump(const Duration(milliseconds: 300));
      final tick = find.descendant(of: find.byKey(const ValueKey('gstApiTick')), matching: find.byType(Checkbox));
      expect(t.widget<Checkbox>(tick).value, isTrue);
      await t.ensureVisible(tick);
      await t.tap(tick);
      await t.pump(const Duration(milliseconds: 100));
      expect(t.widget<Checkbox>(tick).value, isTrue, reason: 'not saved → back to ticked');
      expect(toasts().any((x) => x.$1.contains('Admin access required')), isTrue);
      await t.pump(const Duration(seconds: 5));
    }, () => server(settingsFail: true));
  });

  testWidgets('GST data API unticked: typing a full GSTIN calls nothing', (t) async {
    await http.runWithClient(() async {
      store.db = book(gstApi: false);
      t.view.physicalSize = const Size(1300, 2600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: PartyForm(kind: 'Debtor', save: (_) {})))));
      await t.pump(const Duration(milliseconds: 300));
      await t.enterText(find.widgetWithText(TextField, 'e.g. 22ABCDE1234F1Z5'), '08BBQPK1402G1ZU');
      await t.pump(const Duration(milliseconds: 100));
      expect(calls.keys.where((k) => k.contains('gst-lookup')), isEmpty);
    }, server);
  });

  testWidgets('GST data API ticked but broken (502 page, not JSON): one line under the box, the form keeps working', (t) async {
    await http.runWithClient(() async {
      store.db = book();
      t.view.physicalSize = const Size(1300, 2600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: PartyForm(kind: 'Debtor', save: (_) {})))));
      await t.pump(const Duration(milliseconds: 300));
      await t.enterText(find.widgetWithText(TextField, 'e.g. 22ABCDE1234F1Z5'), '08BBQPK1402G1ZU');
      await t.pump(const Duration(milliseconds: 100));
      await t.pump();
      expect(calls.keys.where((k) => k.contains('gst-lookup')).length, 1);
      expect(t.takeException(), isNull);
      final st = t.state(find.byType(PartyForm)) as dynamic;
      st.s('name', 'Typed By Hand');
      await t.pump();
      expect((st.f as M)['name'], 'Typed By Hand');
    }, () => server(gstBroken: true));
  });

  testWidgets('WhatsApp API broken (500, not JSON): no crash, and (round 111) no toast – only the log', (t) async {
    await http.runWithClient(() async {
      store.db = book();
      await t.runAsync(() => sendApprovalWhatsapp('H1'));
      expect(t.takeException(), isNull);
      expect(toasts().where((x) => x.$1.contains('WhatsApp')), isEmpty);
    }, () => server(waBroken: true));
  });
}

/// plays the phone's speech events straight into a [Dictation] (no widget needed)
class VoiceHook {
  final Dictation d;
  VoiceHook(this.d);
  void say(String kind, String text) => (d as dynamic).debugEvent(kind, text);
}
