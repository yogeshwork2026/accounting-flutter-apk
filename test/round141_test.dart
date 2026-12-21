// Round 141 (desktop app): keyboard everywhere (Tally style).
//  • every button can be reached with the keyboard, shows a ring, and Enter / Space press it
//  • ← / → go to the button / card beside it, ↑ / ↓ to the one above / below when it is on the screen (else scroll)
//  • a button inside a card / entry form / dropdown is not a stop of its own (that one keeps the keys)
//  • an entry list: → goes to the buttons of the row (Edit, Delete …), Enter presses, Esc back to the rows
//  • the keyboard is never lost: the first control of the page gets it (the list first, a Search box last)
//  • Alt + M / Alt + T zones: the left menu (↑ / ↓, → back to the page) and the top bar
//  • Challan / Purchase: the cursor starts on the Party ledger and its list opens
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/pages/doc.dart' show DocForm;
import 'package:plywood_accounts/pages/purchases.dart' show PurchaseForm;
import 'package:plywood_accounts/ui/desk_keys.dart';
import 'package:plywood_accounts/ui/focus_guard.dart';
import 'package:plywood_accounts/ui/key_nav.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

M book() => {
      'parties': [
        {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer', 'gst': '22AAAAA0000A1Z5'},
        {'id': 'b', 'name': 'Greenply', 'type': 'Supplier', 'gst': '27BBBBB0000B1Z5'},
      ],
      'settings': [
        {
          'gst': '22CCCCC0000C1Z5',
          'godowns': [
            {'id': 'G1', 'name': 'Main'},
          ],
          'expCats': ['Freight'],
          'incCats': ['Commission'],
          'banks': [],
        },
      ],
      'vouchers': [],
      'challans': [],
      'purchases': [],
      'cats': [],
      'products': [
        {'id': 'x1', 'name': 'Hinges SS', 'unit': 'Pcs', 'gst': 18, 'sell': 100, 'hsn': '8302'},
      ],
    };

Future<void> show(WidgetTester t, Widget w, {double h = 900}) async {
  store.db = book();
  ctl.me = {'role': 'admin', 'name': 'Admin'};
  t.view.physicalSize = Size(1300, h);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    navigatorKey: navKey,
    theme: buildTheme(),
    builder: (c, child) => DeskKeys(root: navKey, shell: () => shellNavKey, home: () => false, child: child!),
    home: Scaffold(body: w),
  ));
  await t.pump(const Duration(milliseconds: 400));
  await t.pump();
}

Future<void> key(WidgetTester t, LogicalKeyboardKey k, {bool shift = false}) async {
  if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyEvent(k);
  if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await t.pump();
}

/// the text of the button that has the keyboard
String? onBtn() {
  final c = FocusManager.instance.primaryFocus?.context;
  if (c == null) return null;
  final b = c.findAncestorWidgetOfExactType<Btn>();
  return b?.label;
}

void ignoreOverflow() {
  final old = FlutterError.onError;
  FlutterError.onError = (d) => d.exceptionAsString().contains('overflowed') ? null : old?.call(d);
  addTearDown(() => FlutterError.onError = old);
}

void testDesk(String name, Future<void> Function(WidgetTester t) body) => testWidgets(name, (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await body(t);
      } finally {
        FocusGuard.uninstall();
        debugDefaultTargetPlatformOverride = null;
        Api.bookView.value = 'gst';
      }
    });

void main() {
  testDesk('buttons: Tab reaches them, a ring shows, ← / → move along the row, Enter / Space press', (t) async {
    final pressed = <String>[];
    Widget b(String l) => Btn(l, onTap: () => pressed.add(l));
    await show(
      t,
      Column(children: [
        Row(children: [b('Print'), b('Party ledger'), b('Edit'), b('Activity')]),
        const SizedBox(height: 40),
        Row(children: [b('Save')]),
      ]),
    );
    await key(t, LogicalKeyboardKey.tab);
    expect(onBtn(), 'Print');
    // the ring (a 2 px purple border drawn over the button)
    expect(
      find.byWidgetPredicate((w) => w is DecoratedBox && w.position == DecorationPosition.foreground && (w.decoration as BoxDecoration).border != null),
      findsOneWidget,
    );
    await key(t, LogicalKeyboardKey.arrowRight);
    expect(onBtn(), 'Party ledger');
    await key(t, LogicalKeyboardKey.arrowRight);
    await key(t, LogicalKeyboardKey.arrowLeft);
    expect(onBtn(), 'Party ledger');
    await key(t, LogicalKeyboardKey.enter);
    await key(t, LogicalKeyboardKey.space);
    expect(pressed, ['Party ledger', 'Party ledger']);
    await key(t, LogicalKeyboardKey.arrowDown);
    expect(onBtn(), 'Save', reason: '↓ goes to the button below (it is on the screen)');
    await key(t, LogicalKeyboardKey.arrowUp);
    expect(onBtn(), isNotNull);
    await key(t, LogicalKeyboardKey.tab, shift: true);
    expect(onBtn(), isNotNull);
  });

  testDesk('a button inside a card / dropdown is not a stop of its own', (t) async {
    await show(
      t,
      KeyNavScope(
        initial: 'A',
        child: Row(children: [
          Expanded(child: KeyCell(id: 'A', child: Column(children: [const Text('A'), Btn('Inner', onTap: () {})]))),
          Expanded(child: KeyCell(id: 'B', child: const Text('B'))),
        ]),
      ),
    );
    final cell = FocusManager.instance.primaryFocus;
    expect(cell?.debugLabel, 'card A');
    await key(t, LogicalKeyboardKey.tab);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'card B', reason: 'Tab skips the button inside card A');
  });

  testDesk('entry list: → to the Action column, Enter to its buttons, ← / → move, Enter presses, Esc back to the rows', (t) async {
    final done = <String>[];
    final opened = <int>[];
    await show(
      t,
      SingleChildScrollView(
        child: Tbl(
          h: const ['Party', 'Amount', 'Action'],
          onRow: opened.add,
          rows: [
            for (var i = 0; i < 3; i++)
              [
                'Party $i',
                '${i * 100}',
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Btn('Edit', onTap: () => done.add('edit $i')),
                  Btn('Delete', onTap: () => done.add('delete $i')),
                ]),
              ],
          ],
        ),
      ),
    );
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'entry list', reason: 'the list has the keyboard');
    await key(t, LogicalKeyboardKey.arrowDown); // round 152: row 0 (nothing picked on open)
    await key(t, LogicalKeyboardKey.arrowDown); // row 1
    // round 149: → goes along the columns of the row (the Action column is first); Enter there reaches its buttons
    await key(t, LogicalKeyboardKey.arrowRight);
    await key(t, LogicalKeyboardKey.enter);
    expect(onBtn(), 'Edit');
    await key(t, LogicalKeyboardKey.arrowRight);
    expect(onBtn(), 'Delete');
    await key(t, LogicalKeyboardKey.enter);
    expect(done, ['delete 1']);
    await key(t, LogicalKeyboardKey.escape);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'entry list');
    await key(t, LogicalKeyboardKey.enter);
    expect(opened, [1], reason: 'the same row is still picked');
  });

  testDesk('the keyboard is never lost: the first control of the page gets it (not the Search box)', (t) async {
    FocusGuard.wait = const Duration(milliseconds: 50);
    FocusGuard.install();
    await show(
      t,
      Column(children: [
        SearchIn(v: '', c: (_) {}, ph: 'Search'),
        Row(children: [Btn('Filter', onTap: () {}), Btn('New', onTap: () {})]),
      ]),
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump(const Duration(milliseconds: 100));
    await t.pump();
    expect(onBtn(), 'Filter');
  });

  testDesk('Alt + M zone: the open page first, ↓ moves, → goes back onto the page', (t) async {
    final shell = GlobalKey<NavigatorState>();
    FocusGuard.shell = shell;
    final went = <String>[];
    Widget item(String l, {bool on = false}) {
      final w = Hover(onTap: () => went.add(l), builder: (_) => SizedBox(height: 30, child: Text(l)));
      return on ? DeskZoneHome(child: w) : w;
    }

    await show(
      t,
      Row(children: [
        SizedBox(width: 200, child: DeskZone(name: 'menu', child: Column(children: [item('Dashboard'), item('Challans', on: true), item('Sales')]))),
        Expanded(
          child: Navigator(
            key: shell,
            pages: [MaterialPage(child: Material(child: Center(child: Btn('Page button', onTap: () {}))))],
            onDidRemovePage: (_) {},
          ),
        ),
      ]),
    );
    expect(DeskZone.enter('menu'), isTrue);
    await t.pump();
    expect(DeskZone.active(), 'menu');
    String? label() {
      final r = focusRect(FocusManager.instance.primaryFocus!);
      for (final x in ['Dashboard', 'Challans', 'Sales']) {
        if (r != null && r.contains(t.getCenter(find.text(x)))) return x;
      }
      return null;
    }
    expect(label(), 'Challans');
    await key(t, LogicalKeyboardKey.arrowDown);
    expect(label(), 'Sales');
    await key(t, LogicalKeyboardKey.enter);
    expect(went, ['Sales']);
    await key(t, LogicalKeyboardKey.arrowRight);
    expect(DeskZone.active(), isNull);
    expect(onBtn(), 'Page button');
    // Tab on the page never runs into the menu
    for (var i = 0; i < 4; i++) {
      await key(t, LogicalKeyboardKey.tab);
      expect(DeskZone.active(), isNull);
    }
  });

  testDesk('dropdown menu: opened from the keyboard its first item has it, ↓ moves, Esc closes back to the button', (t) async {
    final picked = <String>[];
    var open = false;
    await show(
      t,
      StatefulBuilder(
        builder: (c, set) => Column(children: [
          Btn('Menu', onTap: () => set(() => open = !open)),
          if (open)
            KeyMenu(
              onClose: () => set(() => open = false),
              child: Column(children: [Btn('Profile', onTap: () => picked.add('Profile')), Btn('Logout', onTap: () => picked.add('Logout'))]),
            ),
        ]),
      ),
    );
    await key(t, LogicalKeyboardKey.tab);
    expect(onBtn(), 'Menu');
    await key(t, LogicalKeyboardKey.enter);
    await t.pump();
    expect(onBtn(), 'Profile');
    await key(t, LogicalKeyboardKey.arrowDown);
    expect(onBtn(), 'Logout');
    await key(t, LogicalKeyboardKey.enter);
    expect(picked, ['Logout']);
    await key(t, LogicalKeyboardKey.escape);
    await t.pump();
    expect(find.text('Profile'), findsNothing);
    expect(onBtn(), 'Menu');
  });

  // round 148: GST mode starts on the Party ledger (the bill type is GST by itself); GST + STP mode starts on the Bill
  // type (the last test below)
  testDesk('Challan: the cursor starts on the Party ledger (Customer) and its list is open', (t) async {
    Api.bookView.value = 'gst';
    ignoreOverflow();
    await show(t, const SingleChildScrollView(child: DocForm(kind: 'challan')), h: 2600);
    await t.pump(const Duration(milliseconds: 400));
    final f = FocusManager.instance.primaryFocus;
    expect(f?.context?.findAncestorWidgetOfExactType<Combo>()?.first, isTrue, reason: 'the party box has the cursor');
    expect(find.text('Sharma Traders'), findsWidgets, reason: 'the party list opened by itself');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 8));
  });

  testDesk('Purchase: the cursor starts on the Supplier', (t) async {
    Api.bookView.value = 'gst';
    ignoreOverflow();
    await show(t, const SingleChildScrollView(child: PurchaseForm()), h: 2600);
    await t.pump(const Duration(milliseconds: 400));
    final f = FocusManager.instance.primaryFocus;
    expect(f?.context?.findAncestorWidgetOfExactType<Combo>()?.first, isTrue);
    expect(find.text('Greenply'), findsWidgets);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 8));
  });

  testDesk('round 148: GST + STP mode – a new Challan / Purchase starts on the Bill type', (t) async {
    Api.bookView.value = 'all';
    ignoreOverflow();
    await show(t, const SingleChildScrollView(child: DocForm(kind: 'challan')), h: 2600);
    await t.pump(const Duration(milliseconds: 400));
    expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<KeyChoice>()?.first, isTrue, reason: 'the challan starts on Tax / STP');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 8));
    await show(t, const SingleChildScrollView(child: PurchaseForm()), h: 2600);
    await t.pump(const Duration(milliseconds: 400));
    expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<KeyChoice>()?.first, isTrue, reason: 'the purchase starts on GST / STP');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 8));
    Api.bookView.value = 'gst';
  });
}
