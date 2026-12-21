// Round 151 (desktop app): the General Entry search shows the whole party name with its type under it (a narrow box
// showed blank / cut names); Alt + A presses the page's main button; Ctrl + R with no entry picked is New Receipt.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/pages/transfers.dart';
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
}

void main() {
  testWidgets('General Entry search: the full party name and its type show in a narrow box', (t) async {
    final f = FocusNode();
    addTearDown(f.dispose);
    const name = 'Yogesh Plywood And Hardware Bikaner';
    await desk(
      t,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 200,
          child: GeSearch(
            side: 'dr',
            focus: f,
            hits: () => const [GeHit('party', 'p1', name, 'Party · GST · Debtor', 'GST'), GeHit('party', 'p1', name, 'Party · STP · Debtor', 'CASH')],
            onPick: (_) {},
            onSkip: () {},
          ),
        ),
      ),
    );
    await t.enterText(find.byType(TextField), 'yog');
    await t.pump(const Duration(milliseconds: 400));
    final n = t.widget<Text>(find.byKey(const ValueKey('geNamedr0')));
    expect(n.data, name);
    expect(n.maxLines, greaterThan(1), reason: 'a long name wraps instead of being cut to nothing');
    expect(t.getSize(find.byKey(const ValueKey('geNamedr0'))).width, greaterThan(100));
    expect(find.text('Party · GST · Debtor'), findsOneWidget);
    expect(find.text('Party · STP · Debtor'), findsOneWidget);
  });

  testWidgets('Alt + A presses the page\'s main button; Ctrl + R with no entry picked is not a hide', (t) async {
    var pressed = 0;
    await desk(t, Column(children: [Btn.primary('New receipt', icon: 'Plus', onTap: () => pressed++), Tbl(h: const ['No'], rows: const [['1']], ids: const ['a'], onRow: (_) {})]));
    expect(addVoucherKey(), isTrue);
    expect(pressed, 1);
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
    expect(listHideKey(true), isFalse, reason: 'the app then opens New Receipt');
  });
}
