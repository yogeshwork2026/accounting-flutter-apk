// Round 109: the black screen after saving a Debtor / Creditor (the form closed the app's root page on the desktop),
// the 5-minute GST lookup cache, and the challan WhatsApp that is "accepted" by MSG91 but not yet delivered.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/core/api.dart' show Api, ApiError;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/pages/challans.dart' show sendApprovalWhatsapp;
import 'package:plywood_accounts/pages/parties.dart' show PartyForm, openPartyEdit;
import 'package:plywood_accounts/ui/widgets.dart';

M book() => {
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
  'banks': [],
  'godowns': [],
  'settings': [
    {'id': 'co', 'name': 'Shop', 'waAuto': true, 'waReady': true},
  ],
};

final calls = <String, int>{};
MockClient server({M? waBody, List<String> states = const []}) {
  var n = 0;
  return MockClient((req) async {
    final p = req.url.path;
    calls[p] = (calls[p] ?? 0) + 1;
    if (p.contains('/parties/gst-lookup/')) {
      if (p.endsWith('27AAPFU0939F1ZV')) return http.Response(jsonEncode({'status': false, 'message': 'No GST registration found for 27AAPFU0939F1ZV'}), 404, headers: {'content-type': 'application/json'});
      return http.Response(jsonEncode({'status': true, 'data': {'company': 'Shree Traders', 'legalName': 'KAMAL KUMAR'}}), 200, headers: {'content-type': 'application/json'});
    }
    if (p.endsWith('/whatsapp') && req.method == 'POST') {
      return http.Response(jsonEncode({'status': true, 'data': waBody}), 200, headers: {'content-type': 'application/json'});
    }
    if (p.endsWith('/whatsapp')) {
      final st = states.isEmpty ? 'accepted' : states[n < states.length ? n : states.length - 1];
      n++;
      return http.Response(jsonEncode({'status': true, 'data': {'status': st, 'error': st == 'failed' ? '132001: template not approved' : ''}}), 200, headers: {'content-type': 'application/json'});
    }
    return http.Response(jsonEncode({'status': true, 'data': {}}), 200, headers: {'content-type': 'application/json'});
  });
}

List<(String, String)> toasts() => [for (final x in Toasts.list.value) ((x as dynamic).m as String, (x as dynamic).t as String)];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    Api.bookView.value = 'all';
    Api.gstCache.clear();
    calls.clear();
    Toasts.list.value = [];
  });

  // the desktop app: the root navigator holds the app; the shell's own navigator holds the pages and the forms
  Future<void> desktopShell(WidgetTester t) async {
    store.db = book();
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      navigatorKey: navKey,
      home: Scaffold(
        body: Column(children: [
          const Text('APP HEADER'),
          Expanded(
            child: Navigator(
              key: shellNavKey,
              pages: const [MaterialPage(key: ValueKey('shell-page'), child: Scaffold(body: Text('DEBTORS LIST')))],
              onDidRemovePage: (_) {},
            ),
          ),
        ]),
      ),
    ));
    await t.pump();
  }

  testWidgets('desktop: saving a Debtor closes only its form – the app stays (no black screen), even on a double click', (t) async {
    await http.runWithClient(() async {
      await desktopShell(t);
      openPartyEdit(maps(store.db!['parties']).first);
      await t.pumpAndSettle();
      expect(find.byType(PartyForm), findsOneWidget);
      expect(shellNavKey.currentState!.canPop(), isTrue, reason: 'the form opened inside the shell, under the header');
      final st = t.state(find.byType(PartyForm)) as dynamic;
      st.onSave();
      st.onSave(); // double click / Enter + click
      await t.pumpAndSettle();
      expect(toasts().where((x) => x.$2 != 'ok'), isEmpty);
      expect(find.byType(PartyForm), findsNothing);
      expect(find.text('APP HEADER'), findsOneWidget, reason: 'the root page (the whole app) is still there');
      expect(find.text('DEBTORS LIST'), findsOneWidget);
      expect(navKey.currentState!.canPop(), isFalse);
      await t.pump(const Duration(seconds: 5)); // the "Saved" toast goes
    }, server);
  });

  testWidgets('phone: saving a Debtor closes its page and nothing below it', (t) async {
    await http.runWithClient(() async {
      store.db = book();
      t.view.physicalSize = const Size(400, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(navigatorKey: navKey, home: const Scaffold(body: Text('PHONE HOME'))));
      await t.pump();
      openPartyEdit(maps(store.db!['parties']).first);
      await t.pumpAndSettle();
      final st = t.state(find.byType(PartyForm)) as dynamic;
      st.onSave();
      st.onSave();
      await t.pumpAndSettle();
      expect(find.byType(PartyForm), findsNothing);
      expect(find.text('PHONE HOME'), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });

  test('GST lookup: the same GSTIN within 5 minutes → no second request; "not found" kept too; later → asked again', () async {
    await http.runWithClient(() async {
      final a = asMap(await Api.gstLookup('08BBQPK1402G1ZU'));
      final b = asMap(await Api.gstLookup('08bbqpk1402g1zu'));
      expect(str(asMap(a['data'] ?? a)['company']).isNotEmpty || str(a['company']).isNotEmpty, isTrue);
      expect(jsonEncode(a), jsonEncode(b));
      expect(calls['/api/parties/gst-lookup/08BBQPK1402G1ZU'], 1);
      for (var i = 0; i < 2; i++) {
        try {
          await Api.gstLookup('27AAPFU0939F1ZV');
          fail('should have thrown');
        } on ApiError catch (e) {
          expect(e.status, 404);
        }
      }
      expect(calls['/api/parties/gst-lookup/27AAPFU0939F1ZV'], 1);
      // 5 minutes later
      final old = Api.gstCache['08BBQPK1402G1ZU']!;
      Api.gstCache['08BBQPK1402G1ZU'] = (at: old.at.subtract(const Duration(minutes: 5, seconds: 1)), data: old.data, err: null);
      await Api.gstLookup('08BBQPK1402G1ZU');
      expect(calls['/api/parties/gst-lookup/08BBQPK1402G1ZU'], 2);
    }, server);
  });

  testWidgets('approval WhatsApp: MSG91 "accepted" is not shown as sent; the delivery report decides', (t) async {
    // accepted + tracking → no success toast at once; delivered later → one "delivered" line
    await http.runWithClient(() async {
      store.db = book();
      await t.runAsync(() async {
        await sendApprovalWhatsapp('H1');
        expect(toasts().where((x) => x.$2 == 'ok'), isEmpty, reason: 'no success toast just because MSG91 took the request');
        await Future.delayed(const Duration(seconds: 6));
      });
      expect(toasts().any((x) => x.$2 == 'ok' && x.$1.contains('delivered')), isTrue);
    }, () => server(waBody: {'sent': true, 'accepted': true, 'tracking': true, 'status': 'accepted', 'message': 'queued'}, states: ['delivered']));
  });

  testWidgets('approval WhatsApp: a failed delivery report shows MSG91\'s reason', (t) async {
    await http.runWithClient(() async {
      store.db = book();
      await t.runAsync(() async {
        await sendApprovalWhatsapp('H1');
        await Future.delayed(const Duration(seconds: 6));
      });
      expect(toasts().any((x) => x.$2 == 'bad' && x.$1.contains('132001')), isTrue);
      expect(toasts().where((x) => x.$2 == 'ok'), isEmpty);
    }, () => server(waBody: {'sent': true, 'accepted': true, 'tracking': true, 'status': 'accepted'}, states: ['failed']));
  });

  testWidgets('approval WhatsApp: no delivery webhook → an info line, never a success toast', (t) async {
    await http.runWithClient(() async {
      store.db = book();
      await t.runAsync(() => sendApprovalWhatsapp('H1'));
      expect(toasts().where((x) => x.$2 == 'ok'), isEmpty);
      expect(toasts().any((x) => x.$2 == 'info'), isTrue);
    }, () => server(waBody: {'sent': true, 'accepted': true, 'tracking': false, 'status': 'accepted', 'message': 'MSG91 accepted the WhatsApp to Kanti Trading Co; delivery cannot be confirmed'}));
  });
}
