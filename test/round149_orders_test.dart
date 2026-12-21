// Round 149 (desktop app): Pending Orders opens with the keyboard on its order list; Enter opens the order with the
// keyboard inside it (never on the menu / top bar); closing it brings the keyboard back to the list.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/order_chat.dart' show OrderChatPage;
import 'package:plywood_accounts/ui/focus_guard.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

final _msgs = [
  for (var i = 1; i <= 3; i++) {'id': 'M$i', 'grp': 'pending', 'userId': 'U9', 'userName': 'Ravi', 'kind': 'text', 'text': 'Order $i', 'createdAt': '2026-12-21T0$i:00:00Z'},
];

MockClient server() => MockClient((req) async {
      final p = req.url.path;
      if (p.endsWith('/messages') && req.method == 'GET') {
        return http.Response(jsonEncode({'status': true, 'data': {'rows': _msgs, 'more': false}}), 200, headers: {'content-type': 'application/json'});
      }
      if (p.endsWith('/dispatch') && req.method == 'GET') {
        return http.Response(jsonEncode({'status': true, 'data': {'status': '', 'view': []}}), 200, headers: {'content-type': 'application/json'});
      }
      return http.Response(jsonEncode({'status': true, 'data': {}}), 200, headers: {'content-type': 'application/json'});
    });

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
  });

  testWidgets('Pending Orders: the list has the keyboard; Enter opens the order inside it; closing comes back', (t) async {
    await http.runWithClient(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      FocusGuard.install();
      addTearDown(FocusGuard.uninstall);
      store.db = {'parties': [], 'products': [], 'challans': [], 'vouchers': [], 'settings': [{'id': 'co', 'name': 'Shop'}]};
      ctl.me = {'id': 'U1', 'name': 'Admin', 'role': 'admin'};
      t.view.physicalSize = const Size(1300, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: OrderChatPage(const PageArgs(), grp: 'pending'))));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      final page = ModalRoute.of(t.element(find.byType(OrderChatPage)));
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'entry list', reason: 'the page opens on its order list');
      await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      final f = FocusManager.instance.primaryFocus;
      expect(f, isNotNull);
      final r = f!.context == null ? null : ModalRoute.of(f.context!);
      expect(r, isNot(page), reason: 'the keyboard is inside the opened order, not on the page under it');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      if (find.byType(Dialog).evaluate().isNotEmpty) {
        Navigator.of(t.element(find.byType(Dialog))).pop();
        await t.pump(const Duration(milliseconds: 400));
      }
      expect(FocusManager.instance.primaryFocus?.debugLabel, 'entry list', reason: 'back on the order list');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    }, server);
  });
}
