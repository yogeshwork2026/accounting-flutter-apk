// Round 104 (desktop app only): Enter in pop-ups, the cursor on a missing input after Save, the keyboard is never lost,
// Purchase Inclusive GST by default (→ Exclusive), the product list opens by itself, General Entry Party + Amount on one line.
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
import 'package:plywood_accounts/ui/entry_keys.dart';
import 'package:plywood_accounts/app/login.dart' show LoginScreen;
import 'package:shared_preferences/shared_preferences.dart';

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
  testDesk('pop-up with one input (GST + STP password): Enter presses OK', (t) async {
    await open(t, const SizedBox());
    String pw = '';
    final r = openModal<String>(
      (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
        Fld(l: 'Password', v: '', t: 'password', autoFocus: true, noCheck: true, c: (x) => pw = x),
        Row(children: [Btn('Cancel', onTap: () => Navigator.of(ctx).pop()), Btn.primary('OK', onTap: () => Navigator.of(ctx).pop(pw))]),
      ]),
      title: 'GST + STP',
    );
    await t.pump(const Duration(milliseconds: 400));
    expect(FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>(), isNotNull, reason: 'the password box has the cursor');
    await t.enterText(find.byType(TextField), 'secret');
    await enter(t);
    await t.pumpAndSettle();
    expect(await r, 'secret');
    await done(t);
  });

  testDesk('pop-up with two inputs: Enter → next input → OK (ring) → Enter presses it; ← moves to Cancel', (t) async {
    await open(t, const SizedBox());
    var a = '', b = '';
    final r = openModal<String>(
      (ctx) => Column(mainAxisSize: MainAxisSize.min, children: [
        Fld(l: 'Name', v: '', autoFocus: true, c: (x) => a = x),
        Fld(l: 'City', v: '', c: (x) => b = x),
        Row(children: [Btn('Cancel', onTap: () => Navigator.of(ctx).pop('cancel')), Btn.primary('Save', onTap: () => Navigator.of(ctx).pop('$a/$b'))]),
      ]),
      title: 'Two boxes',
    );
    await t.pump(const Duration(milliseconds: 400));
    await t.enterText(find.byType(TextField).first, 'Ram');
    await enter(t);
    await t.enterText(find.byType(TextField).last, 'Jaipur');
    await enter(t);
    expect(find.byKey(const ValueKey('modalBtn-on')), findsOneWidget, reason: 'the keyboard is on Save');
    await key(t, LogicalKeyboardKey.arrowLeft);
    await key(t, LogicalKeyboardKey.arrowRight);
    await key(t, LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(await r, 'Ram/Jaipur');
    await done(t);
  });

  testDesk('a confirm box: the keyboard is on OK when it opens, Enter presses it', (t) async {
    await open(t, const SizedBox());
    final r = askConfirm('Delete this entry?', okText: 'Delete');
    await t.pump(const Duration(milliseconds: 400));
    await t.pump();
    await t.pump();
    expect(find.byKey(const ValueKey('modalBtn-on')), findsOneWidget);
    await key(t, LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(await r, true);
    await done(t);
  });

  testDesk('after Save with a missing input the cursor goes to that input', (t) async {
    final owner = Object();
    var party = 'Sharma', amt = '';
    await open(
      t,
      StatefulBuilder(
        builder: (c, set) => EntryKeys(
          onSave: () => saveOnce(owner, () async {
            if (amt.isEmpty) notify('Enter the amount');
          }),
          child: Column(children: [
            Fld(l: 'Party', req: true, v: party, c: (x) => party = x),
            Fld(l: 'Narration', v: '', c: (_) {}),
            Fld(l: 'Amount (₹)', t: 'number', req: true, v: amt, c: (x) => amt = x),
          ]),
        ),
      ),
    );
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyS);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    final f = FocusManager.instance.primaryFocus;
    final tf = t.widgetList<TextField>(find.byType(TextField)).toList();
    expect(f, tf[2].focusNode, reason: 'Amount has the cursor');
    await done(t);
  });

  testDesk('the keyboard is not lost: a click outside the inputs gives it back to the input used last', (t) async {
    await open(
      t,
      EntryKeys(
        onSave: () {},
        child: Column(children: [Fld(l: 'One', v: '', c: (_) {}), Fld(l: 'Two', v: '', c: (_) {})]),
      ),
    );
    final tf = t.widgetList<TextField>(find.byType(TextField)).toList();
    tf[1].focusNode!.requestFocus();
    await t.pump();
    tf[1].focusNode!.unfocus(); // what a click on an empty part of the window does
    for (var i = 0; i < 5; i++) {
      await t.pump();
    }
    expect(FocusManager.instance.primaryFocus, tf[1].focusNode);
    await done(t);
  });

  testDesk('Purchase: Inclusive GST by default on the desktop; → switches to Exclusive', (t) async {
    Api.bookView.value = 'gst';
    ignoreOverflow();
    await open(t, const PurchaseForm());
    expect(find.text('Rates include GST, nothing is added'), findsOneWidget);
    // the GST choice by keyboard
    final seg = find.ancestor(of: find.text('Inclusive GST'), matching: find.byType(Focus)).first;
    (t.widget<Focus>(seg).focusNode ?? Focus.of(t.element(seg))).requestFocus();
    await t.pump();
    await key(t, LogicalKeyboardKey.arrowRight);
    expect(find.text('GST is added on the rates'), findsOneWidget);
    await done(t);
  });

  testDesk('Purchase: the Select Product list opens by itself the first time the cursor reaches the Product box', (t) async {
    Api.bookView.value = 'gst';
    ignoreOverflow();
    await open(t, const PurchaseForm());
    for (var i = 0; i < 14; i++) {
      if (find.byType(ProductPicker).evaluate().isNotEmpty) break;
      await enter(t);
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(ProductPicker), findsOneWidget, reason: 'opened without Enter on the Product box');
    await key(t, LogicalKeyboardKey.enter); // the first product is added
    await t.pumpAndSettle(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 800));
    expect(find.byType(ProductPicker), findsNothing);
    expect(find.text('Hinges SS'), findsWidgets);
    await done(t);
  });

  testDesk('General Entry: Party and Amount on one line in the two-column layout', (t) async {
    ignoreOverflow();
    await open(t, const JournalEntryForm());
    // add a party line on the Credit side
    await t.tap(find.byKey(const ValueKey('gejAddcr')));
    await t.pumpAndSettle();
    await t.tap(find.text('Add Party').last);
    await t.pumpAndSettle();
    final col = find.byKey(const ValueKey('geColCr'));
    final party = find.descendant(of: col, matching: find.text('Party *', findRichText: true));
    final amt = find.descendant(of: col, matching: find.text('Amount (₹) *', findRichText: true));
    expect(party, findsOneWidget);
    expect(amt, findsOneWidget);
    expect((t.getTopLeft(party).dy - t.getTopLeft(amt).dy).abs() < 4, true, reason: 'same line');
    expect(t.getTopLeft(amt).dx > t.getTopLeft(party).dx, true);
    await done(t);
  });

  testDesk('sign-in page: no default login details; a double click on the logo opens the Server address', (t) async {
    ignoreOverflow();
    SharedPreferences.setMockInitialValues({});
    Api.prefs = await SharedPreferences.getInstance();
    await open(t, const SizedBox(height: 900, child: LoginScreen()), h: 900);
    expect(find.textContaining('Default admin login'), findsNothing);
    expect(find.text('admin'), findsNothing);
    final logo = find.byKey(const ValueKey('login-logo-hero'));
    expect(logo, findsOneWidget);
    await t.tap(logo);
    await t.pump(const Duration(milliseconds: 60));
    await t.tap(logo);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('server-url')), findsOneWidget);
    await done(t);
  });
}
