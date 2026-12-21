// Round 147 (desktop app): a page opens with the keyboard on its main button ("+ New …"); Enter presses it, ↓ goes
// down into the page's list of entries. A page with no main button starts on its list, as before.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/ui/focus_guard.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

Future<void> desk(WidgetTester t, Widget w) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  FocusGuard.install();
  addTearDown(FocusGuard.uninstall);
  t.view.physicalSize = const Size(1300, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: w)));
  await t.pump();
  await t.pump();
}

void main() {
  testWidgets('the page opens on its main button; Enter presses it; ↓ goes to the list', (t) async {
    var newPressed = 0, opened = -1;
    await desk(
      t,
      Column(children: [
        Row(children: [
          const Expanded(child: TextField()),
          Btn('PDF', icon: 'Download', onTap: () {}),
          Btn.primary('New Challan', key: const ValueKey('new'), icon: 'Plus', onTap: () => newPressed++),
        ]),
        Tbl(h: const ['No', 'Name'], rows: const [['1', 'One'], ['2', 'Two']], onRow: (i) => opened = i),
      ]),
    );
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'main button', reason: 'the keyboard starts on "+ New Challan"');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(newPressed, 1, reason: 'Enter presses the main button');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'entry list', reason: '↓ goes down into the list');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(opened, 0);
  });

  testWidgets('a page with no main button starts on its list (as before); row buttons are never the main button', (t) async {
    await desk(
      t,
      Column(children: [
        Btn('PDF', icon: 'Download', onTap: () {}),
        Tbl(h: const ['No', ''], rows: [['1', Btn.primary('Approve', icon: 'Check', onTap: () {})]], onRow: (_) {}),
      ]),
    );
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'entry list');
  });
}
