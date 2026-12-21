// Round 152 (desktop app): a list opens with no entry picked – ↓ starts on the first entry, ↑ on the last (the page
// scrolls to it); Esc that closes a page / pop-up is remembered (Global Search comes back after the ledger it opened).
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/ui/desk_keys.dart';
import 'package:plywood_accounts/ui/focus_guard.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

Future<void> desk(WidgetTester t, Widget w) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  FocusGuard.install();
  addTearDown(FocusGuard.uninstall);
  t.view.physicalSize = const Size(1300, 700);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: w)));
  await t.pump();
  await t.pump();
}

void main() {
  Widget list(List<int> opened, ScrollController sc) => SingleChildScrollView(
        controller: sc,
        child: Tbl(h: const ['No', 'Party'], rows: [for (var i = 0; i < 30; i++) ['${i + 1}', 'Party $i']], onRow: opened.add),
      );

  testWidgets('nothing is picked on open; ↓ starts on the first entry', (t) async {
    final opened = <int>[], sc = ScrollController();
    await desk(t, list(opened, sc));
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'entry list');
    expect(find.byKey(const ValueKey('tblColOn')), findsNothing);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(opened, [0]);
  });

  testWidgets('↑ on a fresh list starts on the last entry and the page scrolls to it', (t) async {
    final opened = <int>[], sc = ScrollController();
    await desk(t, list(opened, sc));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pumpAndSettle();
    expect(sc.offset, greaterThan(0), reason: 'scrolled down to the last entry');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(opened, [29]);
  });

  testWidgets('Esc that closes a pop-up is remembered for a moment', (t) async {
    await desk(t, const SizedBox());
    showDialog<void>(context: navKey.currentContext!, builder: (_) => const Text('ledger'));
    await t.pumpAndSettle();
    lastBackKey = DateTime(2000);
    expect(justWentBack, isFalse);
    deskKey(const KeyDownEvent(physicalKey: PhysicalKeyboardKey.escape, logicalKey: LogicalKeyboardKey.escape, timeStamp: Duration.zero), root: navKey, shell: GlobalKey<NavigatorState>(), home: () => false);
    await t.pumpAndSettle();
    expect(find.text('ledger'), findsNothing);
    expect(justWentBack, isTrue);
  });
}
