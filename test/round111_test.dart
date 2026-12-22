// Round 111: Settings tab renamed and trimmed, the taller AI Assistant box, GST details → Party Name (legal name) /
// Company (trade name) / city / state / pincode, the approval WhatsApp sent without any toast, Super Admin › Files &
// API access, and the Incomplete Product sq.ft column only for Sq.Ft products.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart' show gstApiOn;
import 'package:plywood_accounts/pages/assistant.dart' show AssistantPage;
import 'package:plywood_accounts/pages/challans.dart' show sendApprovalWhatsapp;
import 'package:plywood_accounts/pages/extra_pages.dart' show SettingsPage;
import 'package:plywood_accounts/pages/parties.dart' show PartyForm;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/superadmin_files.dart' show ShopFilesForm;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

M book({bool waAllowed = true, bool gstAllowed = true}) => {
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
      'id': 'co', 'name': 'Shop', 'waAuto': true, 'waReady': true, 'gstApi': true, 'waAllowed': waAllowed, 'gstAllowed': gstAllowed,
      'waDefaults': {'template': 'pdf_attachment_gst_stp_update', 'number': '919358500150', 'lang': 'en'},
      'waEvents': [
        {'key': 'waAuto', 'event': 'challanApproved', 'label': 'Challan approved', 'detail': 'MSG91 template with the challan PDF', 'on': true},
      ],
    },
  ],
};

final calls = <String, List<dynamic>>{};
M features = {};
MockClient server({bool waBroken = false}) => MockClient((req) async {
  final p = req.url.path;
  (calls[p] ??= []).add(req.body.isEmpty ? null : jsonDecode(req.body));
  http.Response j(dynamic d, [int code = 200]) => http.Response(jsonEncode({'status': true, 'data': d}), code, headers: {'content-type': 'application/json'});
  if (p.contains('/parties/gst-lookup/')) {
    return j({
      'legalName': 'KAMAL KUMAR', 'tradeName': 'SHREE BALAJI PLY', 'partyName': 'KAMAL KUMAR', 'company': 'SHREE BALAJI PLY', 'status': 'Active',
      'address': '12 Station Road', 'city': 'KOTA', 'state': 'Rajasthan', 'pincode': '324001', 'email': 'balaji@ply.in', 'mobile': '9414012345',
    });
  }
  if (p.endsWith('/settings') && req.method == 'PUT') return j(jsonDecode(req.body));
  if (p.endsWith('/settings')) return j((book()['settings'] as List).first);
  if (p.endsWith('/whatsapp') && req.method == 'POST') {
    if (waBroken) return http.Response('not json at all', 500);
    return http.Response(jsonEncode({'status': true, 'queued': true}), 202, headers: {'content-type': 'application/json'});
  }
  if (p.endsWith('/superadmin/shops/S1/files') && req.method == 'GET') {
    return j({
      'shop': {'id': 'S1', 'name': 'Shop One'}, 'wasabi': true, 'folder': 'plywood', 'aiSave': features['aiSave'] ?? true,
      'kinds': [
        {'kind': 'bilty', 'label': 'Bilty photos', 'where': 'Wasabi', 'keep': 'Kept', 'count': 4, 'note': 'Challan bilty photos (folder bilty/)'},
        {'kind': 'logos', 'label': 'Company logos', 'where': 'Database', 'keep': 'Kept', 'count': 2, 'inDb': 2, 'inWasabi': 0, 'note': 'Folder logos/'},
        {'kind': 'ai', 'label': 'AI scan photos / PDFs', 'where': 'Wasabi', 'keep': 'Kept', 'note': 'Saved after the AI has read them'},
        {'kind': 'chat', 'label': 'Pending / SPH chat attachments', 'where': 'Database', 'keep': 'Until the message is deleted', 'count': 3, 'bytes': 2048},
        {'kind': 'wa', 'label': 'WhatsApp challan PDFs', 'where': 'Database', 'keep': 'Temporary', 'count': 1},
        {'kind': 'pdf', 'label': 'Generated PDFs (challan, invoice, ledger, reports)', 'where': 'Not stored', 'keep': 'Downloaded directly'},
      ],
    });
  }
  if (p.endsWith('/superadmin/shops/S1/files/move-logos')) return j({'moved': 2, 'inDb': 0, 'inWasabi': 2, 'message': '2 logo(s) moved to Wasabi'});
  if (p.endsWith('/superadmin/shops/S1/features')) {
    if (req.method == 'PUT') features = {...features, ...Map<String, dynamic>.from(jsonDecode(req.body))};
    return j({
      'shop': {'id': 'S1', 'name': 'Shop One'},
      'wa': features['wa'] ?? {'on': true, 'users': null},
      'gst': features['gst'] ?? {'on': true, 'users': null},
      'aiSave': features['aiSave'] ?? true,
      'users': [
        {'id': 'U1', 'name': 'Admin', 'username': 'admin', 'role': 'admin'},
        {'id': 'U2', 'name': 'Ravi', 'username': 'ravi', 'role': 'manager'},
      ],
    });
  }
  return j({});
});

List<(String, String)> toasts() => [for (final x in Toasts.list.value) ((x as dynamic).m as String, (x as dynamic).t as String)];

Future<void> big(WidgetTester t, [Size s = const Size(1300, 2400)]) async {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    Api.gstCache.clear();
    calls.clear();
    features = {};
    Toasts.list.value = [];
    ctl.me = {'role': 'admin', 'name': 'Admin'};
  });

  testWidgets('Settings: the 4th tab is "Settings"; only the useful lines under WhatsApp and GST', (t) async {
    await http.runWithClient(() async {
      store.db = book();
      await big(t);
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: SingleChildScrollView(child: SettingsPage(PageArgs(nav: {'tab': 'printing'}))))));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Printing Setup'), findsNothing, reason: 'the tab is renamed');
      expect(find.text('Settings'), findsWidgets);
      expect(find.text('B. WhatsApp Message Settings'), findsOneWidget);
      expect(find.text('Challan Approved'), findsOneWidget);
      expect(find.text('MSG91 template with the challan PDF'), findsNothing, reason: 'no help line under the tick');
      expect(find.textContaining('Each event below'), findsNothing);
      expect(find.textContaining('{{1}}'), findsNothing);
      expect(find.text('Fetch the company details when a GST number is typed'), findsOneWidget);
      expect(find.textContaining('Ticked: when a complete'), findsNothing);
      expect(find.textContaining('If the GST data API fails'), findsNothing);
      expect(find.text('Template name'), findsNothing);
      expect(find.text('Language code'), findsNothing);
    }, server);
  });

  testWidgets('AI Assistant: the box grows to many lines for long dictated text', (t) async {
    await http.runWithClient(() async {
      store.db = book();
      await big(t, const Size(1300, 900));
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: AssistantPage(PageArgs()))));
      await t.pump(const Duration(milliseconds: 300));
      final box = t.widget<TextField>(find.byType(TextField).last);
      expect(box.maxLines, greaterThanOrEqualTo(6));
      expect(box.maxLines, lessThanOrEqualTo(12));
      final h1 = t.getSize(find.byType(TextField).last).height;
      await t.enterText(find.byType(TextField).last, List.filled(12, 'challan for Sharma Furniture eighteen mm plywood five pieces').join(' '));
      await t.pump();
      final h2 = t.getSize(find.byType(TextField).last).height;
      expect(h2, greaterThan(h1 * 4), reason: 'long text shows on several lines at once');
    }, server);
  });

  testWidgets('GST details: Party Name = trade name (round 154), Company = trade name, and address / city / state / pincode / e-mail / mobile', (t) async {
    await http.runWithClient(() async {
      store.db = book();
      await big(t);
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: PartyForm(kind: 'Debtor', save: (_) {})))));
      await t.pump();
      await t.enterText(find.widgetWithText(TextField, 'e.g. 22ABCDE1234F1Z5'), '08BBQPK1402G1ZU');
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      await t.pump();
      final f = (t.state(find.byType(PartyForm)) as dynamic).f as M;
      expect(f['name'], 'Shree Balaji Ply'); // round 154: the trade name (was the legal name)
      expect(f['company'], 'Shree Balaji Ply');
      expect(f['address'], '12 Station Road');
      expect(f['city'], 'Kota');
      expect(f['state'], 'Rajasthan');
      expect(f['pincode'], '324001');
      expect(f['email'], 'balaji@ply.in');
      expect(f['mobile'], '9414012345');
      expect(t.takeException(), isNull);
    }, server);
  });

  test('GST data API turned off by the Super Admin → the form does not call it', () {
    expect(gstApiOn(book()), isTrue);
    expect(gstApiOn(book(gstAllowed: false)), isFalse);
  });

  testWidgets('approval WhatsApp: handed over in the background – no toast, even when the server is broken', (t) async {
    await http.runWithClient(() async {
      store.db = book();
      await t.runAsync(() => sendApprovalWhatsapp('H1'));
      expect(calls['/api/challans/H1/whatsapp']!.length, 1);
      expect(String.fromCharCodes(base64Decode((calls['/api/challans/H1/whatsapp']!.first as Map)['pdf'] as String).take(5)), '%PDF-');
      expect(toasts(), isEmpty);
    }, server);
    calls.clear();
    await http.runWithClient(() async {
      store.db = book();
      await t.runAsync(() => sendApprovalWhatsapp('H1'));
      expect(t.takeException(), isNull);
      expect(toasts(), isEmpty);
    }, () => server(waBroken: true));
  });

  testWidgets('approval WhatsApp: turned off for this user by the Super Admin → nothing sent', (t) async {
    await http.runWithClient(() async {
      store.db = book(waAllowed: false);
      await t.runAsync(() => sendApprovalWhatsapp('H1'));
      expect(calls['/api/challans/H1/whatsapp'], isNull);
    }, server);
  });

  testWidgets('Super Admin › Files & API access: where each file is kept, move logos, AI saving, WhatsApp / GST per user', (t) async {
    await http.runWithClient(() async {
      await big(t);
      Api.setToken('super-token');
      await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: SingleChildScrollView(child: ShopFilesForm(shopId: 'S1', shopName: 'Shop One')))));
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
      for (final k in ['Bilty photos', 'Company logos', 'AI scan photos / PDFs', 'Pending / SPH chat attachments', 'WhatsApp challan PDFs', 'Generated PDFs (challan, invoice, ledger, reports)']) {
        expect(find.text(k), findsOneWidget, reason: k);
      }
      expect(find.text('Not stored'), findsOneWidget);
      expect(find.text('Temporary'), findsOneWidget);
      // move the logos still in the database
      await t.tap(find.byKey(const ValueKey('moveLogos')));
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
      expect(calls['/api/superadmin/shops/S1/files/move-logos'], isNotNull);
      // AI file saving off
      await t.tap(find.byKey(const ValueKey('aiSave')));
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
      expect((calls['/api/superadmin/shops/S1/features']!.lastWhere((b) => b != null) as Map)['aiSave'], false);
      // WhatsApp only for Ravi; GST off for the shop
      await t.tap(find.byKey(const ValueKey('wa-some')));
      await t.pump();
      await t.tap(find.descendant(of: find.byKey(const ValueKey('wa-user-U1')), matching: find.byType(Checkbox)));
      await t.pump();
      await t.ensureVisible(find.byKey(const ValueKey('gst-on')));
      await t.tap(find.byKey(const ValueKey('gst-on')));
      await t.pump();
      await t.ensureVisible(find.byKey(const ValueKey('saveAccess')));
      await t.tap(find.byKey(const ValueKey('saveAccess')));
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
      final body = calls['/api/superadmin/shops/S1/features']!.lastWhere((b) => b != null) as Map;
      expect(body['wa'], {'on': true, 'users': ['U2']});
      expect((body['gst'] as Map)['on'], false);
      expect(t.takeException(), isNull);
      await t.pump(const Duration(seconds: 10)); // the toasts go away
    }, server);
  });
}
