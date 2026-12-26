// Round 167: Settings – every tab reachable and each section's content scrolls to its end (phone, desktop, narrow desktop)
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/logic.dart' show stpHidden;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/extra_pages.dart' show SettingsPage;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';
import 'round156_test.dart' as r156;

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'a1'};
    store.db = r156.book();
    store.full = true;
    stpHidden = () => false;
  });

  for (final (name, size, phone) in [('phone', const Size(360, 760), true), ('desktop', const Size(1300, 700), false), ('narrow desktop', const Size(800, 700), false)]) {
    testWidgets('Settings ($name): all four sections open and scroll to the end', (t) async {
      await http.runWithClient(() async {
        debugDefaultTargetPlatformOverride = phone ? TargetPlatform.android : TargetPlatform.linux;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        // the test font is far wider than the real one: a card title running past the edge is not what this checks
        final old = FlutterError.onError;
        final other = <String>[];
        FlutterError.onError = (d) {
          final m = d.exceptionAsString();
          other.add(m.split('\n').first);
        };
        addTearDown(() => FlutterError.onError = old);
        final sc = ScrollController();
        await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(controller: sc, child: const SettingsPage(PageArgs())))));
        await r156.settle(t);
        for (final tab in ['Bank, OD & UPI accounts', 'Godowns', 'Settings', 'Company profile']) {
          final f = find.text(tab).first;
          expect(f.hitTestable(), findsOneWidget, reason: '$tab can be tapped');
          await t.tap(f);
          await r156.settle(t);
          sc.jumpTo(sc.position.maxScrollExtent);
          await t.pump();
          expect(sc.position.pixels, sc.position.maxScrollExtent);
          sc.jumpTo(0);
          await t.pump();
        }
        await t.pump(const Duration(seconds: 5));
        expect(other, isEmpty);
      }, () => MockClient((_) async => http.Response('{"status":true,"data":{}}', 200, headers: {'content-type': 'application/json'})));
    });
  }
}
