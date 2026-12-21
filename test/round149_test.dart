// Round 149 (desktop app): typing goes into the page's Search box; Tab switches the page's tabs and ← / → move
// through the columns of the picked entry; the period filter opens its keyboard calendar (Enter → To, Enter applies,
// Tab → Reset); a date box on a page does not keep ↑ / ↓; a converted entry opens with the keyboard on Save.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/ui/focus_guard.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

Future<void> desk(WidgetTester t, Widget w, {Size size = const Size(1300, 900)}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  FocusGuard.install();
  addTearDown(FocusGuard.uninstall);
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: w)));
  await t.pump();
  await t.pump();
}

String? label() => FocusManager.instance.primaryFocus?.debugLabel;

void main() {
  testWidgets('the keyboard calendar: arrows move, Enter takes the date, Tab goes on, Esc closes', (t) async {
    late BuildContext ctx;
    await desk(t, Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    }));
    var f = showKeyCalendar(ctx, v: '2026-05-10');
    await t.pumpAndSettle();
    expect(label(), 'calendar');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight); // 11th
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // 18th
    await t.sendKeyEvent(LogicalKeyboardKey.pageDown); // 18 June
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(await f, ('2026-06-18', false));
    f = showKeyCalendar(ctx, v: '2026-05-10', max: '2026-05-12');
    await t.pumpAndSettle();
    for (var n = 0; n < 5; n++) {
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    }
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(await f, ('2026-05-12', false), reason: 'never past the last allowed date');
    f = showKeyCalendar(ctx, v: '2026-05-10');
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pumpAndSettle();
    expect(await f, (null, true));
  });

  testWidgets('period filter: F2 opens From\'s calendar; Enter → To\'s calendar; Enter → Reset; Enter resets', (t) async {
    var v = <String, dynamic>{'from': '2026-04-01', 'to': '2027-03-31'};
    await desk(
      t,
      StatefulBuilder(
        builder: (ctx, set) => FilterBar(v: v, c: (n) => set(() => v = n), defaults: const {'from': '2026-04-01', 'to': '2027-03-31'}),
      ),
    );
    expect(focusPagePeriod(), isTrue);
    await t.pumpAndSettle();
    expect(label(), 'calendar', reason: 'the From calendar opened by itself');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // a week later
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(v['from'], '2026-04-08');
    expect(label(), 'calendar', reason: 'the To calendar opened next');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(v['to'], '2027-03-30');
    expect(find.text('Reset'), findsOneWidget);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(v['from'], '2026-04-01', reason: 'Enter on Reset puts the period back');
    expect(v['to'], '2027-03-31');
  });

  testWidgets('period filter: Tab in the calendar goes straight to Reset', (t) async {
    var v = <String, dynamic>{'from': '2026-05-01', 'to': '2027-03-31'};
    await desk(
      t,
      StatefulBuilder(
        builder: (ctx, set) => FilterBar(v: v, c: (n) => set(() => v = n), defaults: const {'from': '2026-04-01', 'to': '2027-03-31'}),
      ),
    );
    focusPagePeriod();
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(v['from'], '2026-04-01');
  });

  testWidgets('a date box on a page lets ↑ / ↓ go on (it no longer changes the day there)', (t) async {
    var d = '2026-05-10';
    await desk(t, StatefulBuilder(builder: (ctx, set) => Center(child: DateBox(v: d, c: (x) => set(() => d = x), autoFocus: true, width: 140))));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    expect(d, '2026-05-10');
  });

  testWidgets('typing on a list goes into the Search box', (t) async {
    var q = '';
    await desk(
      t,
      Column(children: [
        SearchIn(v: q, c: (x) => q = x, ms: 10),
        Tbl(h: const ['No', 'Name'], rows: const [['1', 'One'], ['2', 'Two']], onRow: (_) {}),
      ]),
    );
    expect(label(), 'entry list');
    await t.sendKeyEvent(LogicalKeyboardKey.keyS, character: 's');
    await t.pump(const Duration(milliseconds: 50));
    expect(label(), 'search', reason: 'the Search box has the keyboard now (the next letters are typed there)');
    expect(q, 's');
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, 's');
  });

  testWidgets('a list: Tab switches the tabs, ← / → the columns, Enter on the Action column reaches its buttons', (t) async {
    var tab = 'pending', pressed = 0, opened = -1;
    await desk(
      t,
      StatefulBuilder(
        builder: (ctx, set) => Column(children: [
          TabsBar(v: tab, c: (v) => set(() => tab = v), o: const [['pending', 'Pending'], ['approved', 'Approved'], ['all', 'All']]),
          Tbl(
            h: const ['S No', 'No', 'Name', ''],
            rows: [
              for (var i = 0; i < 3; i++) ['0$i', 'CH-$i', 'Party $i', Wrap(children: [Btn('Print', icon: 'Printer', sm: true, onTap: () => pressed++)])],
            ],
            onRow: (i) => opened = i,
          ),
        ]),
      ),
    );
    expect(label(), 'entry list');
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    expect(tab, 'approved', reason: 'Tab goes to the next tab, not the next entry');
    expect(label(), 'entry list');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // round 152: row 0 (nothing picked on open)
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('tblColOn')), findsOneWidget, reason: 'the first column of the entry is marked');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight); // the Action column (moved after S No)
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(opened, -1, reason: 'Enter on the Action column does not open the entry');
    expect(label(), 'button');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(pressed, 1);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    // Esc came back to the whole entry; S No → Action → No, then Enter opens the entry
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(opened, 1);
  });

  testWidgets('a form with startOnSave opens with the keyboard on Save; Enter saves', (t) async {
    var saved = 0;
    await desk(
      t,
      EntryKeys(
        startOnSave: true,
        onSave: () => saved++,
        child: Column(children: [
          Fld(l: 'Amount', v: '100', c: (_) {}),
          const EntryBtn.save(child: Text('Save')),
        ]),
      ),
    );
    await t.pump(const Duration(milliseconds: 400));
    expect(EntryKeys.btn.value?.$2, 'save');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(saved, 1);
    await t.pump(const Duration(seconds: 1));
  });
}
