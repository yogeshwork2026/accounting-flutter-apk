// Round 150 (desktop app): Ctrl + R / Ctrl + U hide / bring back an entry (totals and balances without it); ↑ / ↓ keep
// the keyboard on the list at its ends and come onto the list from a button above it; Backspace closes a details page;
// Dashboard quick keys; the "Opening …" loader ignores a second click.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/ui/desk_keys.dart';
import 'package:plywood_accounts/ui/focus_guard.dart';
import 'package:plywood_accounts/ui/key_nav.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

Future<void> desk(WidgetTester t, Widget w, {Size size = const Size(1300, 900)}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  FocusGuard.install();
  addTearDown(FocusGuard.uninstall);
  addTearDown(HideRows.clear);
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: w)));
  await t.pump();
  await t.pump();
}

String? label() => FocusManager.instance.primaryFocus?.debugLabel;

Future<void> ctrl(WidgetTester t, LogicalKeyboardKey k) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyEvent(k);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pump();
}

// a party ledger: the latest entry first, Dr balance plus / Cr minus
Widget ledger(List<int> opened) => Tbl(
      h: const ['Date', 'Type', 'Debit', 'Credit', 'Balance'],
      ids: const ['e3', 'e2', 'e1'],
      view: 'p1',
      onRow: opened.add,
      rows: [
        ['2026-12-03', 'Receipt', '–', '₹300.00', NumCell(Text('₹1,200.00 Dr'))],
        ['2026-12-02', 'Sale', '₹500.00', '–', NumCell(Text('₹1,500.00 Dr'))],
        ['2026-12-01', 'Sale', '₹1,000.00', '–', NumCell(Text('₹1,000.00 Dr'))],
      ],
      foot: const ['', 'Total', '₹1,500.00', '₹300.00', '₹1,200.00 Dr'],
    );

void main() {
  test('amounts are read from cells: ₹, commas, minus, Dr / Cr', () {
    expect(HideRows.numOf('₹1,88,51,431.00 Cr'), -18851431.0);
    expect(HideRows.numOf(const NumCell(Text('₹1,200.50 Dr'))), 1200.5);
    expect(HideRows.numOf('-₹20'), -20);
    expect(HideRows.numOf('–'), 0);
    expect(HideRows.numOf('Sale'), isNull);
  });

  testWidgets('Ctrl + R hides the picked entry; balances and totals are without it; Ctrl + U brings it back', (t) async {
    final opened = <int>[];
    await desk(t, SingleChildScrollView(child: ledger(opened)));
    expect(label(), 'entry list');
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // round 152: the first entry
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // the 2026-12-02 sale (₹500)
    await t.pump();
    await ctrl(t, LogicalKeyboardKey.keyR);
    await t.pumpAndSettle();
    expect(find.text('Hide entry (Ctrl + R)'), findsNothing, reason: 'round 156: hidden at once – no question');
    expect(find.byKey(const ValueKey('hiddenNote')), findsOneWidget);
    expect(find.text('2026-12-02'), findsNothing, reason: 'hidden from the list');
    expect(find.text('₹700.00 Dr'), findsWidgets, reason: 'the later receipt\'s balance is worked out again: 1,200 − 500');
    expect(find.text('₹1,000.00'), findsWidgets, reason: 'the Debit total without the ₹500 sale');
    expect(label(), 'entry list', reason: 'the keyboard stays on the list');
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(opened.last, 2, reason: 'the picked row is the 2026-12-01 sale – its own row number in the full list');
    await ctrl(t, LogicalKeyboardKey.keyU);
    await t.pump();
    expect(find.text('2026-12-02'), findsOneWidget, reason: 'back, nothing was deleted');
    expect(find.byKey(const ValueKey('hiddenNote')), findsNothing);
    expect(find.text('₹1,200.00 Dr'), findsWidgets);
    await t.pump(const Duration(seconds: 5)); // the toasts go
  });

  testWidgets('round 156: the hide lasts only while the list is on the screen – leave and come back, every entry is there', (t) async {
    final on = ValueNotifier<bool>(true);
    await desk(t, ValueListenableBuilder<bool>(valueListenable: on, builder: (_, v, _) => v ? SingleChildScrollView(child: ledger([])) : const Text('other page')));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await ctrl(t, LogicalKeyboardKey.keyR);
    await t.pumpAndSettle();
    expect(find.text('2026-12-02'), findsNothing, reason: 'hidden at once');
    expect(HideRows.count, 1);
    // a rebuild of the same page keeps it hidden
    on.value = true;
    await t.pump();
    expect(find.text('2026-12-02'), findsNothing);
    // another page, then back
    on.value = false;
    await t.pump();
    await t.pump();
    expect(HideRows.count, 0, reason: 'reset when the page is left');
    on.value = true;
    await t.pump();
    expect(find.text('2026-12-02'), findsOneWidget, reason: 'visible again');
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('↑ on the first / ↓ on the last entry: the page scrolls, the keyboard stays on the list', (t) async {
    final sc = ScrollController();
    await desk(
      t,
      SingleChildScrollView(
        controller: sc,
        child: Column(children: [
          const SizedBox(height: 300),
          ledger([]),
          const SizedBox(height: 1400),
        ]),
      ),
      size: const Size(1300, 700),
    );
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    final at = sc.offset;
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(label(), 'entry list');
    expect(sc.offset, greaterThan(at), reason: 'the page scrolls on under the last entry');
    await t.sendKeyEvent(LogicalKeyboardKey.home);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    expect(label(), 'entry list', reason: 'not onto the Search box or nothing');
  });

  testWidgets('↓ from a button above the list (or the Search box) goes onto the entries', (t) async {
    final btn = FocusNode(debugLabel: 'new');
    addTearDown(btn.dispose);
    await desk(
      t,
      Column(children: [
        Focus(focusNode: btn, child: const SizedBox(width: 120, height: 40)),
        SearchIn(v: '', c: (_) {}),
        ledger([]),
      ]),
    );
    btn.requestFocus();
    await t.pump();
    expect(toPageList(btn, true), isTrue);
    await t.pump();
    expect(label(), 'entry list');
    btn.requestFocus();
    await t.pump();
    expect(toPageList(btn, false), isFalse, reason: '↑ from above the list stays the usual move');
  });

  testWidgets('Backspace on a details page goes back; in a box it types', (t) async {
    await desk(t, const SizedBox());
    navKey.currentState!.push(MaterialPageRoute(builder: (_) => const _Detail()));
    await t.pumpAndSettle();
    expect(find.text('details'), findsOneWidget);
    final r = deskKey(const KeyDownEvent(physicalKey: PhysicalKeyboardKey.backspace, logicalKey: LogicalKeyboardKey.backspace, timeStamp: Duration.zero), root: navKey, shell: GlobalKey<NavigatorState>(), home: () => false);
    expect(r, KeyEventResult.handled);
    await t.pumpAndSettle();
    expect(find.text('details'), findsNothing);
  });

  testWidgets('Dashboard quick keys: C, G, G O D, P', (t) async {
    await desk(
      t,
      KeyNavScope(
        quick: const [
          ('Challans', ['challans']),
          ('Pending Challan', ['pending']),
          ('Outstanding payable', ['outstandingpayable', 'payable']),
          ('Net GST', ['gst']),
          ('Stock in godown', ['godown', 'stock']),
        ],
        child: Wrap(children: [
          for (final id in ['Challans', 'Pending Challan', 'Outstanding payable', 'Net GST', 'Stock in godown']) KeyCell(id: id, child: SizedBox(width: 150, height: 80, child: Text(id))),
        ]),
      ),
    );
    await t.sendKeyEvent(LogicalKeyboardKey.keyG);
    await t.pump();
    expect(label(), 'card Net GST');
    await t.sendKeyEvent(LogicalKeyboardKey.keyO);
    await t.sendKeyEvent(LogicalKeyboardKey.keyD);
    await t.pump();
    expect(label(), 'card Stock in godown');
    await t.pump(const Duration(seconds: 2));
    await t.sendKeyEvent(LogicalKeyboardKey.keyC);
    await t.pump();
    expect(label(), 'card Challans');
    await t.pump(const Duration(seconds: 2));
    await t.sendKeyEvent(LogicalKeyboardKey.keyO);
    await t.pump();
    expect(label(), 'card Outstanding payable');
    await t.pump(const Duration(seconds: 2));
    await t.sendKeyEvent(LogicalKeyboardKey.keyP);
    await t.pump();
    expect(label(), 'card Pending Challan');
  });

  testWidgets('Opening: a loader after a moment; a second click meanwhile is ignored; a failure is shown', (t) async {
    await desk(t, const Stack(children: [Positioned.fill(child: OpeningNote())]));
    final c = Completer<bool>();
    final a = Opening.run('challan', () => c.future);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Opening challan…'), findsOneWidget);
    expect(await Opening.run('challan', () async => true), isFalse, reason: 'the double click');
    c.complete(true);
    expect(await a, isTrue);
    await t.pump();
    expect(find.text('Opening challan…'), findsNothing);
    expect(await Opening.run('entry', () async => throw Exception('x')), isFalse);
    await t.pump(const Duration(seconds: 5));
  });
}

class _Detail extends StatefulWidget {
  const _Detail();
  @override
  State<_Detail> createState() => _DetailState();
}

class _DetailState extends State<_Detail> {
  @override
  void initState() {
    super.initState();
    backPages.add(this);
  }

  @override
  void dispose() {
    backPages.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('details'));
}
