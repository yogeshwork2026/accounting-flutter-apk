// Round 144:
//  • Approve challan: "Do you want to send the WhatsApp message and PDF to the party?" – No approves without WhatsApp,
//    Yes sends it; between 9 PM and 9 AM it says the message goes at 9:00 AM
//  • the photo viewer (Pending Challan, SPH Orders, AI Assistant): whole photo, zoom in / out / fit, double tap,
//    swipe between photos (not while zoomed), the photo's own text, closes only with ✕
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as im;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/pages/challans.dart' show ApproveForm, askApprovalWhatsapp, waNightNow, approvalWhatsappOn;
import 'package:plywood_accounts/ui/photo_viewer.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart' show navKey;

M book() => {
      'parties': [
        {'id': 'a', 'name': 'Balaji Plywood Sujangarh', 'type': 'Customer', 'mobile': '9876543210'},
      ],
      'settings': [
        {'id': 'co', 'name': 'Shop', 'waAuto': true, 'waReady': true, 'waAllowed': true, 'godowns': [{'id': 'G1', 'name': 'Main'}], 'banks': []},
      ],
      'vouchers': [], 'purchases': [], 'cats': [],
      'products': [{'id': 'p1', 'name': '1394 SYT', 'unit': 'Sheet', 'gst': 18}],
      'challans': [
        {'id': 'c1', 'no': 'CH-1', 'party': 'a', 'bill': 'GST', 'inc': true, 'status': 'Pending', 'date': '2026-12-19', 'items': [{'pid': 'p1', 'qty': 3, 'rate': 809, 'gst': 18}]},
      ],
    };

http.Response js(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
final calls = <String>[];
MockClient server() => MockClient((req) async {
      calls.add('${req.method} ${req.url.path}');
      return js({'status': true, 'data': {}});
    });

Uint8List photo(int w, int h) => Uint8List.fromList(im.encodePng(im.Image(width: w, height: h)..clear(im.ColorRgb8(30, 90, 140))));

Future<void> settle(WidgetTester t, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 80));
  }
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    Api.bookView.value = 'all';
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    calls.clear();
  });

  test('9:00 PM to 9:00 AM India time is night', () {
    DateTime ist(int h, int m) => DateTime.utc(2026, 12, 19, h, m).subtract(const Duration(hours: 5, minutes: 30));
    expect(waNightNow(ist(20, 59)), isFalse);
    expect(waNightNow(ist(21, 0)), isTrue);
    expect(waNightNow(ist(3, 0)), isTrue);
    expect(waNightNow(ist(8, 59)), isTrue);
    expect(waNightNow(ist(9, 0)), isFalse);
  });

  Future<void> openApprove(WidgetTester t) async {
    store.db = book();
    t.view.physicalSize = const Size(1200, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      navigatorKey: navKey,
      theme: buildTheme(),
      home: Builder(builder: (ctx) => Scaffold(body: Center(child: ElevatedButton(onPressed: () => showDialog(context: ctx, builder: (_) => Dialog(child: SingleChildScrollView(child: ApproveForm(c: maps(store.db!['challans']).first)))), child: const Text('open'))))),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
  }

  testWidgets('Approve asks first – No approves the challan and sends no WhatsApp', (t) async {
    await http.runWithClient(() async {
      await openApprove(t);
      expect(approvalWhatsappOn(), isTrue);
      await t.tap(find.textContaining('Approve').last);
      await t.pumpAndSettle();
      expect(find.text('Do you want to send the WhatsApp message and PDF to the party?'), findsOneWidget);
      expect(find.text('Balaji Plywood Sujangarh'), findsWidgets);
      await t.tap(find.byKey(const ValueKey('waAskNo')));
      await settle(t);
      expect(maps(store.db!['challans']).first['status'], 'Approved', reason: 'No still approves the challan');
      expect(calls.where((c) => c.endsWith('/whatsapp')), isEmpty, reason: 'No: no WhatsApp message or PDF');
      await t.pump(const Duration(seconds: 12)); // the "approved" message goes away
    }, server);
  });

  testWidgets('Approve: closing the question (✕) approves nothing', (t) async {
    await http.runWithClient(() async {
      await openApprove(t);
      await t.tap(find.textContaining('Approve').last);
      await t.pumpAndSettle();
      Navigator.of(navKey.currentContext!).pop();
      await settle(t);
      expect(maps(store.db!['challans']).first['status'], 'Pending');
      expect(find.byType(ApproveForm), findsOneWidget, reason: 'the approval stays open');
    }, server);
  });

  testWidgets('the question: Yes → true, No → false; at night it says 9:00 AM', (t) async {
    await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: const Scaffold()));
    bool? got;
    final night = DateTime.utc(2026, 12, 19, 17, 0); // 10:30 PM IST
    askApprovalWhatsapp('Balaji Plywood Sujangarh', now: night).then((v) => got = v);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('waAskNight')), findsOneWidget);
    expect(find.textContaining('will be sent at 9:00 AM'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('waAskYes')));
    await t.pumpAndSettle();
    expect(got, isTrue);
    final day = DateTime.utc(2026, 12, 19, 6, 0); // 11:30 AM IST
    askApprovalWhatsapp('X', now: day).then((v) => got = v);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('waAskNight')), findsNothing);
    await t.tap(find.byKey(const ValueKey('waAskNo')));
    await t.pumpAndSettle();
    expect(got, isFalse);
  });

  testWidgets('photo viewer: whole photo, zoom in / out / fit, double tap, swipe, own text, closes only with ✕', (t) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: const Scaffold(body: Text('page'))));
    final p1 = photo(1200, 900), p2 = photo(900, 1200);
    showPhotoGallery(navKey.currentContext!, [
      ViewerPhoto(bytes: p1, title: 'IMG-1.jpg', caption: '3'),
      ViewerPhoto(load: () async => p2, title: 'IMG-2.jpg', caption: '1'),
    ]);
    await t.pumpAndSettle();
    expect(find.text('1 / 2  ·  IMG-1.jpg'), findsOneWidget);
    expect(find.text('📝 3'), findsOneWidget);
    final img = t.widget<Image>(find.byKey(const ValueKey('photoFull')).first);
    expect(img.fit, BoxFit.contain, reason: 'the whole photo is shown');
    expect(img.filterQuality, FilterQuality.high);
    final st = t.state<ZoomPhotoState>(find.byType(ZoomPhoto).first);
    // a tap on the photo does not close it
    await t.tap(find.byKey(const ValueKey('photoZoom')).first);
    await t.pumpAndSettle();
    expect(find.byType(PhotoGalleryPage), findsOneWidget);
    // zoom in, in again, out, fit
    await t.tap(find.byKey(const ValueKey('photoZoomIn')));
    await t.pumpAndSettle();
    expect(st.scale, closeTo(1.6, .01));
    await t.tap(find.byKey(const ValueKey('photoZoomIn')));
    await t.pumpAndSettle();
    expect(st.scale, closeTo(2.56, .01));
    await t.tap(find.byKey(const ValueKey('photoZoomOut')));
    await t.pumpAndSettle();
    expect(st.scale, closeTo(1.6, .01));
    // zoomed: a drag moves the photo, the page does not turn
    await t.drag(find.byKey(const ValueKey('photoPages')), const Offset(-300, 0));
    await t.pumpAndSettle();
    expect(find.text('1 / 2  ·  IMG-1.jpg'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('photoFit')));
    await t.pumpAndSettle();
    expect(st.scale, closeTo(1, .01));
    // double tap zooms in, again goes back to the whole photo
    await t.tap(find.byKey(const ValueKey('photoZoom')).first);
    await t.pump(const Duration(milliseconds: 60));
    await t.tap(find.byKey(const ValueKey('photoZoom')).first);
    await t.pumpAndSettle();
    expect(st.scale, greaterThan(2));
    await t.tap(find.byKey(const ValueKey('photoZoom')).first);
    await t.pump(const Duration(milliseconds: 60));
    await t.tap(find.byKey(const ValueKey('photoZoom')).first);
    await t.pumpAndSettle();
    expect(st.scale, closeTo(1, .01));
    // whole size: swipe to the next photo (loaded from the server)
    await t.drag(find.byKey(const ValueKey('photoPages')), const Offset(-300, 0));
    await t.pumpAndSettle();
    expect(find.text('2 / 2  ·  IMG-2.jpg'), findsOneWidget);
    expect(find.text('📝 1'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('photoPrev')));
    await t.pumpAndSettle();
    expect(find.text('1 / 2  ·  IMG-1.jpg'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('photoClose')));
    await t.pumpAndSettle();
    expect(find.byType(PhotoGalleryPage), findsNothing);
    expect(find.text('page'), findsOneWidget);
  });

  test('Edit message: each photo\'s own text and the common text are saved separately', () {
    final src = File('lib/pages/order_chat.dart').readAsStringSync();
    expect(src, contains("'captions': {for (var i = 0; i < ids.length; i++) ids[i]: caps[i]}"));
    expect(src, contains("Text('Text for each photo'"));
    expect(src, contains("Text('Common text for all photos'"));
  });
}
