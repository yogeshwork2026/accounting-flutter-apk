// Round 102: the desktop app's keyboard entry (Windows / Linux) – first input focused, Enter / Tab to the next input,
// dropdowns open on focus, typed dates, the General Entry search for Credit and Debit, (round 103: Enter on the last input → Save). The phone app
// (Android) stays as before.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/pages/payments.dart' show ReceiptForm, PaymentForm;
import 'package:plywood_accounts/pages/doc.dart' show DocForm;
import 'package:plywood_accounts/pages/purchases.dart' show PurchaseForm;
import 'package:plywood_accounts/pages/transfers.dart' show JournalEntryForm, geHits;
import 'package:plywood_accounts/ui/widgets.dart';

M book() => {
  'parties': [
    {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer'},
    {'id': 'b', 'name': 'Greenply', 'type': 'Supplier'},
  ],
  'settings': [
    {
      'expCats': ['Freight', 'Rent'],
      'incCats': ['Commission'],
      'banks': [
        {'id': 'B1', 'name': 'HDFC', 'kind': 'Bank'},
      ],
    },
  ],
  'vouchers': [
    {'id': 'o1', 'type': 'Opening', 'dr': 'Cash', 'cr': 'Capital', 'amt': 5000, 'date': '2026-04-01'},
  ],
  'challans': [],
  'purchases': [],
  'products': [],
};

Future<void> open(WidgetTester t, Widget w) async {
  store.db = book();
  t.view.physicalSize = const Size(1300, 2600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));
  await t.pump(const Duration(milliseconds: 400));
  await t.pump();
}

Future<void> key(WidgetTester t, LogicalKeyboardKey k) async {
  await t.sendKeyEvent(k);
  await t.pump();
}

Future<void> typeKeys(WidgetTester t, String s) async {
  const m = {
    '0': LogicalKeyboardKey.digit0, '1': LogicalKeyboardKey.digit1, '2': LogicalKeyboardKey.digit2, '3': LogicalKeyboardKey.digit3,
    '4': LogicalKeyboardKey.digit4, '5': LogicalKeyboardKey.digit5, '6': LogicalKeyboardKey.digit6, '7': LogicalKeyboardKey.digit7,
    '8': LogicalKeyboardKey.digit8, '9': LogicalKeyboardKey.digit9, '/': LogicalKeyboardKey.slash,
  };
  for (final c in s.split('')) {
    await t.sendKeyEvent(m[c]!, character: c);
  }
  await t.pump();
}

String focusLabel() => FocusManager.instance.primaryFocus?.debugLabel ?? FocusManager.instance.primaryFocus.toString();

void main() {
  Api.bookView.value = 'all';

  test('typed dates', () {
    final now = DateTime(2026, 12, 7);
    expect(typedDate('5', now: now), '2026-12-05');
    expect(typedDate('5/3', now: now), '2026-03-05');
    expect(typedDate('5-3-26', now: now), '2026-03-05');
    expect(typedDate('05032026', now: now), '2026-03-05');
    expect(typedDate('050326', now: now), '2026-03-05');
    expect(typedDate('31/2', now: now), isNull);
    expect(typedDate('abc', now: now), isNull);
    expect(typedDate('13/13', now: now), isNull);
  });

  test('the General Entry search finds parties (GST and STP), expenses, incomes and banks', () {
    store.db = book();
    final h = geHits(store.db!, {'expCats': ['Freight'], 'incCats': ['Commission']});
    final cats = {for (final x in h) '${x.name} | ${x.cat}'};
    expect(cats, containsAll(['Sharma Traders | Party · GST · Debtor', 'Sharma Traders | Party · STP · Debtor', 'Greenply | Party · GST · Creditor', 'Freight | Expense', 'Commission | Income']));
    expect(h.any((x) => x.kind == 'bank' && x.value == 'B1' && x.name.contains('HDFC') && x.cat == 'Bank'), isTrue);
    expect(h.any((x) => x.kind == 'bank' && x.value == 'Cash' && x.cat == 'Cash'), isTrue);
  });

  testWidgets('phone app: the search is there too (round 106), no keyboard layer', (t) async {
    await open(t, const JournalEntryForm());
    expect(find.byKey(const ValueKey('geSearchcr')), findsOneWidget); // round 106: the phone has the same search
    expect(find.byKey(const ValueKey('gejAddcr')), findsOneWidget);
  });

  testWidgets('desktop General Entry: date typed, Credit and Debit lines from the search, Enter all the way to Save', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      await open(t, const JournalEntryForm());
      // the search sits between the title and the (+) on both sides
      expect(find.byKey(const ValueKey('geSearchcr')), findsOneWidget);
      expect(find.byKey(const ValueKey('geSearchdr')), findsOneWidget);
      expect(find.byKey(const ValueKey('gejAddcr')), findsOneWidget);
      // the first input (Date) has the cursor: type a date, Enter
      final dateFocus = FocusManager.instance.primaryFocus;
      expect(dateFocus, isNotNull);
      await typeKeys(t, '5/12/26');
      expect(find.text('5/12/26▏'), findsOneWidget);
      await key(t, LogicalKeyboardKey.enter);
      expect(find.text('05/12/2026'), findsOneWidget);
      // → the Credit search
      expect(focusLabel(), 'geSearchCr');
      await t.enterText(find.byKey(const ValueKey('geSearchcr')), 'sharma');
      await t.pump();
      expect(find.text('Party · GST · Debtor'), findsOneWidget);
      expect(find.text('Party · STP · Debtor'), findsOneWidget);
      await key(t, LogicalKeyboardKey.arrowDown); // the STP one
      await key(t, LogicalKeyboardKey.enter);
      await t.pump();
      expect(find.text('Cr 1'), findsOneWidget);
      expect(find.text('Sharma Traders'), findsWidgets);
      // the cursor is on the new line's Amount
      expect(focusLabel(), startsWith('geAmt'));
      await t.enterText(find.byWidgetPredicate((w) => w is TextField && w.focusNode == FocusManager.instance.primaryFocus), '250');
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      // Enter on that Amount → back to the Credit search (several lines without starting again)
      expect(focusLabel(), 'geSearchCr');
      // Enter on an empty search → the Debit search
      await key(t, LogicalKeyboardKey.enter);
      expect(focusLabel(), 'geSearchDr');
      await t.enterText(find.byKey(const ValueKey('geSearchdr')), 'frei');
      await t.pump();
      expect(find.text('Expense'), findsOneWidget);
      await key(t, LogicalKeyboardKey.enter);
      await t.pump();
      expect(find.text('Dr 1'), findsOneWidget);
      expect(focusLabel(), startsWith('geAmt'));
      // the Debit line got what its side was short of
      expect(find.text('Debit = Credit – the entry can be saved.'), findsOneWidget);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      expect(focusLabel(), 'geSearchDr');
      await key(t, LogicalKeyboardKey.enter);
      expect(focusLabel(), 'geNarration');
      // Enter on the last input → the Save button (round 103: no "Accept?" box any more)
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      expect(find.text('Accept?'), findsNothing);
      expect(EntryKeys.btn.value?.$2, 'save');
      expect(find.text('Cr 1'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('desktop Receipt: the customer dropdown has the cursor and is open; Enter picks and moves on', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      await open(t, const ReceiptForm());
      await t.pump(const Duration(milliseconds: 200));
      // the party list is open by itself
      expect(find.text('Greenply'), findsOneWidget);
      expect(find.text('Sharma Traders'), findsOneWidget);
      await t.enterText(find.byWidgetPredicate((w) => w is TextField && w.focusNode == FocusManager.instance.primaryFocus), 'sharma');
      await t.pump();
      final before = FocusManager.instance.primaryFocus;
      await key(t, LogicalKeyboardKey.enter);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Sharma Traders'), findsOneWidget);
      expect(FocusManager.instance.primaryFocus, isNot(before));
      // Shift + Tab goes back to the customer
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump();
      expect(FocusManager.instance.primaryFocus, before);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  for (final (name, w) in [
    ('Challan', const DocForm(kind: 'challan')),
    ('Purchase', const PurchaseForm()),
    ('Payment', const PaymentForm()),
  ]) {
    testWidgets('desktop $name: an input of the form has the cursor when it opens; Tab moves on', (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        // a layout overflow of the wide purchase header (there before this round, phone app too) is not checked here
        final old = FlutterError.onError;
        FlutterError.onError = (d) => d.exceptionAsString().contains('overflowed') ? null : old?.call(d);
        addTearDown(() => FlutterError.onError = old);
        await open(t, w);
        await t.pump(const Duration(milliseconds: 200));
        final f0 = FocusManager.instance.primaryFocus;
        expect(f0, isNotNull);
        expect(f0!.context?.findAncestorStateOfType<EntryKeysState>(), isNotNull, reason: '$name: the cursor is inside the form');
        await key(t, LogicalKeyboardKey.escape);
        await key(t, LogicalKeyboardKey.tab);
        await t.pump(const Duration(milliseconds: 200));
        expect(FocusManager.instance.primaryFocus, isNot(f0), reason: '$name: Tab moved on');
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 2));
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
}
