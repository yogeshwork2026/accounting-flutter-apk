// Round 183: the Receipt chat (Dashboard card, Manager permission, the receipt check card in the Dispatch thread),
// Settings › C. Incoming WhatsApp Messages with Number 1 (MSG91) and Number 2 (Meta) – each on its own, the webhook URL
// only copied (never shown) – and Convert to Text on a photo in the chat.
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
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/pages/extra_pages.dart' show SettingsPage;
import 'package:plywood_accounts/pages/order_chat.dart';
import 'package:plywood_accounts/pages/receipt_review.dart';
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/ui/theme.dart';

const hook1 = 'https://api.example.in/api/msg91/wa-inbound/SECRET111';
const hook2 = 'https://api.example.in/api/meta/wa-webhook/SECRET111';

M settings() => {
      'id': 'co', 'name': 'Shop', 'waReady': true, 'waNumber': '919358500150',
      'waInbound': {
        'on': true, 'grp': 'pending', 'saved': true, 'ready': true, 'url': hook1, 'number': '919358500150',
        'list': [{'name': 'Yogesh', 'number': '919827012345'}],
        'two': {'on': false, 'grp': 'pending', 'list': [], 'number': '', 'ready': true, 'media': false, 'url': hook2, 'token': 'sv-token123'},
      },
    };

final calls = <String, List<dynamic>>{};
MockClient server() => MockClient((req) async {
      final p = req.url.path;
      (calls[p] ??= []).add(req.body.isEmpty ? null : jsonDecode(req.body));
      if (p.endsWith('/settings') && req.method == 'PUT') {
        final b = jsonDecode(req.body) as Map;
        final s = settings();
        if (b['waInbound2'] is Map) (s['waInbound'] as Map)['two'] = {...((s['waInbound'] as Map)['two'] as Map), ...(b['waInbound2'] as Map)};
        return http.Response(jsonEncode({'status': true, 'data': s}), 200, headers: {'content-type': 'application/json'});
      }
      if (p.endsWith('/settings')) return http.Response(jsonEncode({'status': true, 'data': settings()}), 200, headers: {'content-type': 'application/json'});
      return http.Response(jsonEncode({'status': true, 'data': {}}), 200, headers: {'content-type': 'application/json'});
    });

M form() => {
      'module': 'Receipt',
      'fields': [
        {'key': 'customer', 'label': 'Party', 'value': 'Sharma Plywood', 'type': 'select', 'options': [['Sharma Plywood', 'Sharma Plywood'], ['Balaji Furniture', 'Balaji Furniture']]},
        {'key': 'bill', 'label': 'Account', 'value': 'GST', 'type': 'select', 'options': [['GST', 'GST (Tax) account · due ₹20,000'], ['CASH', 'Cash account']]},
        {'key': 'amount', 'label': 'Amount (₹)', 'value': '15000', 'type': 'amount'},
        {'key': 'date', 'label': 'Date', 'value': '2026-12-30', 'type': 'date'},
        {'key': 'mode', 'label': 'Received in', 'value': 'HDFC Bank', 'type': 'select', 'options': [['Cash', 'STP · balance ₹0'], ['HDFC Bank', 'HDFC Bank · balance ₹1,00,000'], ['Cheque', 'Cheque (kept in cheques in hand)']]},
        {'key': 'chequeNo', 'label': 'Cheque no', 'value': '', 'type': 'text'},
        {'key': 'note', 'label': 'Note', 'value': 'UTR 1234', 'type': 'note'},
      ],
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    calls.clear();
    ctl.me = {'role': 'admin', 'name': 'Admin'};
  });

  test('Receipt chat: its own group, never ticked by default for a Manager', () {
    expect(ORDER_GROUPS['Receipt Chat'], 'receipt');
    expect(orderTitle('receipt'), 'Receipt');
    expect(dispatchPrompt({'kind': 'text', 'text': 'Sharma ji 15000 mila'}, 'receipt'), 'Receipt banao: Sharma ji 15000 mila');
    expect(ORDER_CARDS.map((c) => c[0]), contains('orderReceipt'));
    expect(ORDER_CARDS_DEFAULT, isNot(contains('orderReceipt')));
    final old = {'role': 'manager', 'perms': ['r45', 'v.challan']};
    expect(canOrder(old, 'pending'), true);
    expect(canOrder(old, 'receipt'), false, reason: 'the Receipt card only with its own tick');
    final withR = {'role': 'manager', 'perms': ['r45', 'r84', 'v.orderReceipt']};
    expect(canOrder(withR, 'receipt'), true);
    expect(pagesOf(withR, {'settings': [{}]}), contains('Receipt Chat'));
    expect(pagesOf(old, {'settings': [{}]}), isNot(contains('Receipt Chat')));
    expect(canOrder({'role': 'admin', 'perms': ['r84']}, 'receipt'), true);
  });

  testWidgets('receipt check card: Create as shown, or Make Any Changes then Create with the new fields', (t) async {
    M? got;
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: ReceiptReview(form: form(), onDone: (r) => got = r)))));
    expect(find.text('Sharma Plywood'), findsOneWidget);
    expect(find.text('HDFC Bank'), findsOneWidget);
    expect(find.text('30-12-2026'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('rcpCreate')));
    expect(got, {'action': 'save'});
    await t.tap(find.byKey(const ValueKey('rcpChange')));
    await t.pump();
    await t.enterText(find.descendant(of: find.byKey(const ValueKey('rcp-amount')), matching: find.byType(TextField)), '12500');
    await t.pump();
    await t.tap(find.byKey(const ValueKey('rcpSaveEdits')));
    expect(got!['action'], 'edits');
    final f = asMap(asMap(got!['edits'])['fields']);
    expect(f['amount'], '12500');
    expect(f['customer'], 'Sharma Plywood');
    expect(f['mode'], 'HDFC Bank');
  });

  testWidgets('Settings: A–D, two numbers on their own, the webhook URL copied but never shown', (t) async {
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
      for (final s in ['A. Printing', 'B. WhatsApp Templates', 'C. Incoming WhatsApp Messages', 'D. GST Data']) {
        expect(find.text(s), findsOneWidget, reason: s);
      }
      expect(find.text('Number 1'), findsOneWidget);
      expect(find.text('Number 2'), findsOneWidget);
      // round 186: both numbers on Meta's WhatsApp Cloud API (no 'via' from the server = Meta)
      expect(find.text('MSG91'), findsNothing);
      expect(find.text('Meta WhatsApp Cloud API'), findsNWidgets(2));
      expect(find.textContaining('SECRET111'), findsNothing, reason: 'the webhook URL is never shown');
      await t.ensureVisible(find.byKey(const ValueKey('waInbound2Copy')));
      await t.tap(find.byKey(const ValueKey('waInbound2Copy')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('waInboundCopy')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('waInbound2Token')));
      await t.pump();
      expect(clip, [hook2, hook1, 'sv-token123']);
      // Number 2's tick saves only Number 2
      await t.tap(find.descendant(of: find.byKey(const ValueKey('waInbound2Tick')), matching: find.byType(Checkbox)));
      await t.pump(const Duration(milliseconds: 200));
      final b = calls['/api/settings']!.lastWhere((b) => b != null) as Map;
      expect(b.containsKey('waInbound'), false);
      expect((b['waInbound2'] as Map)['on'], true);
      await t.pump(const Duration(seconds: 5));
    }, server);
    await t.pump(const Duration(seconds: 5));
  });
}
