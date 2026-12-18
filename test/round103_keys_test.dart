// Round 103 (desktop app only): Bill type picked by itself / ↑ ↓, the product box and the product list by keyboard,
// Save / Cancel by keyboard (no Accept? box), one save only, Backspace back to the input before, Esc closes and goes
// to the Dashboard, ↑ / ↓ scroll, General Entry in two columns (Credit left, Debit right), CGST + SGST only.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl;
import 'package:plywood_accounts/pages/doc.dart' show DocForm;
import 'package:plywood_accounts/pages/purchases.dart' show PurchaseForm;
import 'package:plywood_accounts/pages/product_picker.dart' show ProductPicker;
import 'package:plywood_accounts/pages/transfers.dart' show JournalEntryForm;
import 'package:plywood_accounts/ui/desk_keys.dart';
import 'package:plywood_accounts/ui/widgets.dart';
import 'package:plywood_accounts/ui/theme.dart' show noIgst, desktopApp;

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
    {'id': 'x2', 'name': 'Liner 8x4', 'unit': 'Pcs', 'gst': 18, 'sell': 10, 'hsn': '4823'},
  ],
};

Future<void> open(WidgetTester t, Widget w, {double h = 2600}) async {
  store.db = book();
  ctl.me = {'role': 'admin', 'name': 'Admin'};
  t.view.physicalSize = Size(1300, h);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    navigatorKey: navKey,
    builder: (c, child) => DeskKeys(root: navKey, shell: () => shellNavKey, home: () => false, child: child!),
    home: Scaffold(body: SingleChildScrollView(child: w)),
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

/// Enter as the desktop sends it: the key first; a text box that did not use it gets its "done" action
Future<void> enter(WidgetTester t) async {
  final f = FocusManager.instance.primaryFocus;
  await t.sendKeyEvent(LogicalKeyboardKey.enter);
  await t.pump();
  final tf = find.byWidgetPredicate((w) => w is TextField && w.focusNode == f);
  if (FocusManager.instance.primaryFocus == f && tf.evaluate().isNotEmpty) {
    await t.testTextInput.receiveAction(TextInputAction.done);
  }
  await t.pump(const Duration(milliseconds: 200));
}

String focusLabel() => FocusManager.instance.primaryFocus?.debugLabel ?? FocusManager.instance.primaryFocus.toString();

Future<void> done(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 8));
}

void ignoreOverflow() {
  final old = FlutterError.onError;
  FlutterError.onError = (d) => d.exceptionAsString().contains('overflowed') ? null : old?.call(d);
  addTearDown(() => FlutterError.onError = old);
}

void testDesk(String name, Future<void> Function(WidgetTester t) body) => testWidgets(name, (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        await body(t);
      } finally {
        debugDefaultTargetPlatformOverride = null;
        Api.bookView.value = 'gst';
      }
    });

void main() {

  test('one save only: a second Save while the first runs does nothing (desktop)', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final owner = Object();
    var n = 0;
    Future<void> f() async {
      n++;
      await Future.delayed(const Duration(milliseconds: 50));
    }

    await Future.wait([saveOnce(owner, f), saveOnce(owner, f), saveOnce(owner, f)]);
    expect(n, 1);
    // the phone app is as before
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final o2 = Object();
    await Future.wait([saveOnce(o2, f), saveOnce(o2, f)]);
    expect(n, 3);
    debugDefaultTargetPlatformOverride = null;
  });

  testDesk('GST mode (one bill type): Tax Challan is picked by itself; no Supply type / IGST on the desktop', (t) async {
    Api.bookView.value = 'gst';
    ignoreOverflow();
    await open(t, const DocForm(kind: 'challan'));
    // the bill type is GST already: the product box says "Select product" (not "Select challan type first")
    expect(find.text('Select product'), findsOneWidget);
    expect(find.text('Select challan type first'), findsNothing);
    expect(find.text('Supply type'), findsNothing);
    expect(find.text('Inter-state (IGST)'), findsNothing);
    expect(noIgst, isTrue);
    await done(t);
  });

  testDesk('GST + STP (two bill types): Shift + Tab back to Bill type, ↓ / ↑ switch it, Enter goes on', (t) async {
    Api.bookView.value = 'all';
    ignoreOverflow();
    await open(t, const DocForm(kind: 'challan'));
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Select challan type first'), findsOneWidget);
    // round 141: the cursor starts on the Party ledger (Customer); Shift + Tab goes back up to the Bill type
    for (var i = 0; i < 8; i++) {
      if (FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<KeyChoice>() != null) break;
      await key(t, LogicalKeyboardKey.tab, shift: true);
      await t.pump(const Duration(milliseconds: 200));
    }
    final f0 = FocusManager.instance.primaryFocus;
    expect(f0?.context?.findAncestorWidgetOfExactType<KeyChoice>(), isNotNull, reason: 'Bill type has the cursor');
    await key(t, LogicalKeyboardKey.arrowDown);
    expect(find.text('Select product'), findsOneWidget); // Tax Challan picked
    await key(t, LogicalKeyboardKey.arrowDown);
    await key(t, LogicalKeyboardKey.arrowUp);
    await key(t, LogicalKeyboardKey.enter);
    expect(FocusManager.instance.primaryFocus, isNot(f0), reason: 'Enter moved on');
    // Backspace on the (empty-typed) date goes back to the Bill type (Tally)
    await key(t, LogicalKeyboardKey.backspace);
    expect(FocusManager.instance.primaryFocus, f0);
    await done(t);
  });

  testDesk('Challan: the Product box takes the keyboard; Enter opens the list, Enter adds the product, cursor on Qty', (t) async {
    Api.bookView.value = 'gst';
    ignoreOverflow();
    await open(t, const DocForm(kind: 'challan'));
    await t.pump(const Duration(milliseconds: 400));
    // Enter down the form until the product box has the cursor
    for (var i = 0; i < 12; i++) {
      final f = FocusManager.instance.primaryFocus;
      if (f?.debugLabel == 'keyTap') break;
      await enter(t);
    }
    expect(focusLabel(), 'keyTap', reason: 'the Product box is reached by Enter');
    await key(t, LogicalKeyboardKey.enter);
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(ProductPicker), findsOneWidget);
    expect(find.text('Hinges SS'), findsOneWidget);
    // ↓ to the second product, Enter adds it and goes back to the form
    await key(t, LogicalKeyboardKey.arrowDown);
    await key(t, LogicalKeyboardKey.enter);
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 800));
    expect(find.byType(ProductPicker), findsNothing);
    expect(find.text('Liner 8x4'), findsWidgets);
    // the cursor is on a text input of the new line (Qty), not on the product box
    final f = FocusManager.instance.primaryFocus;
    expect(f?.debugLabel, isNot('keyTap'));
    expect(f?.context?.findAncestorStateOfType<EditableTextState>(), isNotNull);
    await done(t);
  });

  testDesk('Esc closes the product list (and the form keeps its place)', (t) async {
    Api.bookView.value = 'gst';
    ignoreOverflow();
    await open(t, const PurchaseForm());
    await t.pump(const Duration(milliseconds: 400));
    await key(t, LogicalKeyboardKey.altLeft); // nothing
    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyN);
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(ProductPicker), findsOneWidget);
    await key(t, LogicalKeyboardKey.escape);
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.byType(ProductPicker), findsNothing);
    expect(find.text('Items purchased'), findsOneWidget);
    await done(t);
  });

  testDesk('General Entry: Credit left, Debit right; Enter to Save; ← / → Save ⇄ Cancel; Backspace back', (t) async {
    var cancelled = 0;
    await open(t, JournalEntryForm(onCancel: () => cancelled++));
    final cr = t.getRect(find.byKey(const ValueKey('geColCr'))), dr = t.getRect(find.byKey(const ValueKey('geColDr')));
    expect(cr.left, lessThan(dr.left));
    expect((cr.top - dr.top).abs(), lessThan(2));
    // Date → Credit search → (empty) Debit search → Narration → Save
    await key(t, LogicalKeyboardKey.enter);
    expect(focusLabel(), 'geSearchCr');
    await key(t, LogicalKeyboardKey.backspace);
    expect(focusLabel(), isNot('geSearchCr'), reason: 'Backspace on an empty search goes back to the Date');
    await key(t, LogicalKeyboardKey.enter);
    expect(focusLabel(), 'geSearchCr');
    await key(t, LogicalKeyboardKey.enter);
    expect(focusLabel(), 'geSearchDr');
    await key(t, LogicalKeyboardKey.enter);
    expect(focusLabel(), 'geNarration');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(find.text('Accept?'), findsNothing);
    expect(EntryKeys.btn.value?.$2, 'save');
    expect(find.byKey(const ValueKey('entryBtn-save-on')), findsOneWidget);
    await key(t, LogicalKeyboardKey.arrowRight);
    expect(EntryKeys.btn.value?.$2, 'cancel');
    expect(find.byKey(const ValueKey('entryBtn-cancel-on')), findsOneWidget);
    await key(t, LogicalKeyboardKey.arrowLeft);
    expect(EntryKeys.btn.value?.$2, 'save');
    await key(t, LogicalKeyboardKey.tab);
    expect(EntryKeys.btn.value?.$2, 'cancel');
    await key(t, LogicalKeyboardKey.enter);
    expect(cancelled, 1);
    // Backspace from the buttons → back to Narration
    await key(t, LogicalKeyboardKey.backspace);
    expect(focusLabel(), 'geNarration');
    expect(EntryKeys.btn.value, isNull);
    await done(t);
  });

  testDesk('↑ / ↓ scroll the page when no input uses them; Page Down a screen', (t) async {
    final sc = ScrollController();
    t.view.physicalSize = const Size(800, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      navigatorKey: navKey,
      builder: (c, child) => DeskKeys(root: navKey, shell: () => shellNavKey, home: () => false, child: child!),
      home: Scaffold(body: ListView(controller: sc, children: [for (var i = 0; i < 100; i++) SizedBox(height: 40, child: Text('Row $i'))])),
    ));
    await t.pump();
    expect(sc.offset, 0);
    await key(t, LogicalKeyboardKey.arrowDown);
    expect(sc.offset, 60);
    await key(t, LogicalKeyboardKey.arrowUp);
    expect(sc.offset, 0);
    await key(t, LogicalKeyboardKey.pageDown);
    await t.pumpAndSettle();
    expect(sc.offset, greaterThan(400));
    await done(t);
  });

  testDesk('Esc on a page with nothing open goes to the Dashboard; with a pop-up open it closes the pop-up', (t) async {
    var home = 0;
    await t.pumpWidget(MaterialApp(
      navigatorKey: navKey,
      builder: (c, child) => DeskKeys(root: navKey, shell: () => shellNavKey, home: () {
        home++;
        return true;
      }, child: child!),
      home: const Scaffold(body: Text('Page')),
    ));
    await t.pump();
    showDialog(context: navKey.currentContext!, builder: (_) => const AlertDialog(content: Text('Popup')));
    await t.pumpAndSettle();
    expect(find.text('Popup'), findsOneWidget);
    await key(t, LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Popup'), findsNothing);
    expect(home, 0);
    await key(t, LogicalKeyboardKey.escape);
    expect(home, 1);
    await done(t);
  });

  testDesk('↓ in a one-line text box scrolls the page; Backspace in a box with text deletes (does not go back)', (t) async {
    final sc = ScrollController();
    final c = TextEditingController(text: 'abc');
    t.view.physicalSize = const Size(800, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      navigatorKey: navKey,
      builder: (ctx, child) => DeskKeys(root: navKey, shell: () => shellNavKey, home: () => false, child: child!),
      home: Scaffold(
        body: ListView(controller: sc, children: [
          EntryKeys(onSave: () {}, autoFocus: false, child: Column(children: [TextField(controller: c, autofocus: true), const TextField()])),
          for (var i = 0; i < 60; i++) SizedBox(height: 40, child: Text('Row $i')),
        ]),
      ),
    ));
    await t.pump();
    await key(t, LogicalKeyboardKey.arrowDown);
    expect(sc.offset, 60);
    // the caret is at the end of "abc": Backspace deletes a letter
    c.selection = const TextSelection.collapsed(offset: 3);
    await t.pump();
    await key(t, LogicalKeyboardKey.backspace);
    expect(c.text, 'ab');
    await done(t);
  });

  test('phone app: no DeskKeys layer, IGST rules as before', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(noIgst, isFalse);
    expect(desktopApp, isFalse);
    debugDefaultTargetPlatformOverride = null;
  });
}
