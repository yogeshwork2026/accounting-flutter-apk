// Round 162: Back goes to the page seen before and finds it as it was left (its filters / tab kept); the phone has no
// "Select all" selection area; Global Search opens a party's Party Summary.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl;
import 'package:plywood_accounts/app/shell.dart' show Shell;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/logic.dart' show stpHidden;
import 'package:plywood_accounts/main.dart' show SelectAll;
import 'package:plywood_accounts/ui/desk_keys.dart' show deskBackHook;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart' show navKey;
import 'round156_test.dart' as r156;

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.db = r156.book();
    store.full = true;
    stpHidden = () => false;
  });

  testWidgets('Back: the page before comes back with its filter as it was left (desktop)', (t) async {
    final old = FlutterError.onError;
    FlutterError.onError = (d) => d.toString().contains('overflowed') ? null : old?.call(d); // the test font is wider
    addTearDown(() => FlutterError.onError = old);
    await http.runWithClient(() async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      t.view.physicalSize = const Size(2400, 1200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: const Scaffold(body: Shell())));
      ctl.go('Activity Log');
      await r156.settle(t);
      expect(find.text('All Users'), findsWidgets);
      await t.tap(find.text('Manager').first);
      await r156.settle(t);
      expect(find.text('All Managers'), findsWidgets, reason: 'Manager picked on the Activity Log');
      ctl.go('Categories');
      await r156.settle(t);
      expect(find.text('All Managers'), findsNothing);
      expect(deskBackHook?.call(), isTrue);
      await r156.settle(t);
      expect(ctl.cur(), 'Activity Log');
      expect(find.text('All Managers'), findsWidgets, reason: 'the Manager filter is still picked after Back');
      debugDefaultTargetPlatformOverride = null;
      await t.pump(const Duration(seconds: 5));
    }, r156.server);
  });

  testWidgets('phone: no app-wide selection area (no "Select all" on a long press); desktop keeps it', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await t.pumpWidget(const MaterialApp(home: SelectAll(child: Text('Total ₹500'))));
    expect(find.byType(SelectionArea), findsNothing);
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await t.pumpWidget(const MaterialApp(home: SelectAll(child: Text('Total ₹500'))));
    await t.pump();
    expect(find.byType(SelectionArea), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });
}
