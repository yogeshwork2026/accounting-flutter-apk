// Round 106: the phone's New General Entry has the desktop's one search for Party / Expense / Income / Bank, the
// Debtor / Creditor form starts with an optional GST number and Company name (filled from the GSTIN), a party without a
// GSTIN is URP, and clickable things show the pointer cursor on the desktop app.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart' show partyUrp;
import 'package:plywood_accounts/pages/parties.dart' show PartyForm;
import 'package:plywood_accounts/pages/transfers.dart' show JournalEntryForm;
import 'package:plywood_accounts/pages/payments.dart' show ReceiptForm;
import 'package:plywood_accounts/pages/doc.dart' show DocForm;
import 'package:plywood_accounts/ui/theme.dart' show buildTheme;
import 'package:plywood_accounts/pages/global_search.dart' show searchBook;

M book() => {
  'parties': [
    {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer', 'gst': ''},
    {'id': 'b', 'name': 'Greenply', 'type': 'Supplier', 'gst': '27AAPFU0939F1ZV'},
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
  'cats': [],
};

Future<void> open(WidgetTester t, Widget w, {Size size = const Size(1300, 2600)}) async {
  store.db = book();
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));
  await t.pump(const Duration(milliseconds: 400));
  await t.pump();
}

final lookups = <String>[];
MockClient server() => MockClient((req) async {
  final p = req.url.path;
  if (p.contains('/parties/gst-lookup/')) {
    final g = p.split('/').last;
    lookups.add(g);
    if (g == '29AAGCB7383J1Z4') {
      return http.Response(jsonEncode({'status': false, 'message': 'No GST registration found for $g'}), 404, headers: {'content-type': 'application/json'});
    }
    return http.Response(
      jsonEncode({
        'status': true,
        'data': {'gstin': g, 'legalName': 'ANAND PLY PRIVATE LIMITED', 'tradeName': 'Anand Plywood House', 'company': 'Anand Plywood House', 'status': 'Active', 'state': 'Maharashtra'},
      }),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
  return http.Response(jsonEncode({'status': true, 'data': {}}), 200, headers: {'content-type': 'application/json'});
});

/// the mouse cursor shown over the middle of [f]
Future<MouseCursor?> cursorOver(WidgetTester t, Finder f, TestGesture g) async {
  await g.moveTo(t.getCenter(f));
  await t.pump();
  return RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    Api.bookView.value = 'all';
    lookups.clear();
  });

  testWidgets('phone: New General Entry – one search finds Party, Expense, Income and Bank and adds the line', (t) async {
    await open(t, const JournalEntryForm(), size: const Size(400, 2400));
    expect(find.byKey(const ValueKey('geSearchcr')), findsOneWidget);
    expect(find.byKey(const ValueKey('geSearchdr')), findsOneWidget);
    expect(find.byKey(const ValueKey('gejAddcr')), findsOneWidget); // the (+) is still there
    // a party (GST and STP results)
    await t.enterText(find.byKey(const ValueKey('geSearchcr')), 'sharma');
    await t.pump();
    expect(find.text('Party · GST · Debtor'), findsOneWidget);
    expect(find.text('Party · STP · Debtor'), findsOneWidget);
    expect(find.text('Tap a result to add the line'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('geHitcr0')));
    await t.pump();
    expect(find.text('Cr 1'), findsOneWidget);
    expect(find.text('Sharma Traders'), findsWidgets);
    // an expense on the Debit side, picked with the keyboard's Search key
    await t.enterText(find.byKey(const ValueKey('geSearchdr')), 'frei');
    await t.pump();
    expect(find.text('Expense'), findsOneWidget);
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pump();
    expect(find.text('Dr 1'), findsOneWidget);
    // income and bank are found too
    await t.enterText(find.byKey(const ValueKey('geSearchdr')), 'commi');
    await t.pump();
    expect(find.text('Income'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('geSearchdr')), 'hdfc');
    await t.pump();
    expect(find.text('Bank'), findsOneWidget);
  });

  // round 169: URP only when the URP box is ticked (no GST number alone no longer makes a party URP)
  test('URP: a party with no GST number and URP ticked', () {
    expect(partyUrp({'gst': '', 'urp': true}), isTrue);
    expect(partyUrp({'gst': '  ', 'urp': true}), isTrue);
    expect(partyUrp({}), isFalse);
    expect(partyUrp({'gst': ''}), isFalse);
    expect(partyUrp({'gst': '27AAPFU0939F1ZV', 'urp': true}), isFalse);
  });

  testWidgets('Debtor form: GST number first, Company name under it, URP when empty, saved without a GST number', (t) async {
    M? saved;
    // round 153: the Area / Category is a dropdown now – the form starts with one picked
    await open(t, PartyForm(kind: 'Debtor', init: const {'group': 'Pandri'}, save: (f) => saved = f));
    final gst = find.widgetWithText(TextField, 'e.g. 22ABCDE1234F1Z5');
    final co = find.widgetWithText(TextField, 'Optional · registered company / firm name');
    final name = find.widgetWithText(TextField, 'Enter customer name');
    expect(gst, findsOneWidget);
    expect(co, findsOneWidget);
    // order on the page: GST number, then Company name (round 107: on the same line), then the name
    expect(t.getTopLeft(gst).dy, t.getTopLeft(co).dy);
    expect(t.getTopLeft(gst).dx, lessThan(t.getTopLeft(co).dx));
    expect(t.getTopLeft(co).dy, lessThan(t.getTopLeft(name).dy));
    // round 169: a new party starts with URP not ticked – it is ticked by hand
    expect(find.text('GST registered'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('partyUrp')));
    await t.pump();
    expect(find.text('URP'), findsOneWidget);
    await t.enterText(name, 'Ramesh Hardware');
    await t.enterText(find.widgetWithText(TextField, '10-digit mobile number'), '9876543210');
    await t.enterText(find.widgetWithText(TextField, 'Full street address, shop / office / warehouse location'), 'Station Road');
    await t.pump();
    await t.pump();
    final st = t.state(find.byType(PartyForm)) as dynamic;
    st.onSave();
    await t.pump();
    expect(saved, isNotNull);
    expect(saved!['gst'], '');
    expect(saved!['company'], '');
    expect(saved!['urp'], isTrue);
  });

  testWidgets('a GST number fills the Company name (it can still be changed); a typed name is never replaced', (t) async {
    await http.runWithClient(() async {
      M? saved;
      await open(t, PartyForm(kind: 'Creditor', save: (f) => saved = f));
      final gst = find.widgetWithText(TextField, 'e.g. 22ABCDE1234F1Z5');
      await t.enterText(gst, '24AAACA1234B1Z');
      await t.pump();
      expect(lookups, isEmpty); // 14 characters: not asked yet
      await t.enterText(gst, '24aaaca1234b1z5');
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      await t.pump();
      expect(lookups, ['24AAACA1234B1Z5']);
      // round 154: the trade name goes in the Company name box and in the empty Party Name box too (no legal name)
      expect(find.text('Anand Plywood House'), findsNWidgets(2));
      expect(find.text('Anand Ply Private Limited'), findsNothing);
      expect(find.text('GST registered'), findsOneWidget);
      expect(find.textContaining('Registered: ANAND PLY PRIVATE LIMITED'), findsOneWidget);
      // the user changes the company name
      await t.enterText(find.text('Anand Plywood House').first, 'Anand Ply (Raipur)');
      await t.pump();
      final st = t.state(find.byType(PartyForm)) as dynamic;
      st.s('name', 'Anand');
      st.s('mobile', '9876543210');
      st.s('group', 'Raipur');
      st.s('address', 'GE Road');
      st.onSave();
      await t.pump();
      expect(saved!['gst'], '24AAACA1234B1Z5');
      expect(saved!['company'], 'Anand Ply (Raipur)');
      expect(saved!['urp'], isFalse);
      // a GSTIN that is not registered: a message, the company name stays as typed
      await t.enterText(gst, '29AAGCB7383J1Z4');
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      await t.pump();
      expect(find.textContaining('No GST registration found'), findsOneWidget);
      expect(find.text('Anand Ply (Raipur)'), findsOneWidget);
      // round 169: cleared → URP stays off (it is ticked by hand)
      await t.enterText(gst, '');
      await t.pump();
      expect(find.text('URP'), findsNothing);
    }, server);
  });

  // every enabled tappable thing on a desktop form shows the hand (a text box shows the text cursor)
  Future<int> audit(WidgetTester t, Widget w) async {
    await open(t, w);
    final g = await t.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: Offset.zero);
    final taps = find.byWidgetPredicate((w) =>
        (w is InkWell && (w.onTap != null || w.onLongPress != null)) || (w is GestureDetector && w.onTap != null) || (w is PopupMenuButton) ||
        (w is ButtonStyleButton && w.onPressed != null) || (w is IconButton && w.onPressed != null));
    var n = 0;
    for (final e in taps.evaluate().toList()) {
      final f = find.byElementPredicate((x) => identical(x, e));
      final r = t.getRect(f);
      if (r.isEmpty || r.left < 0 || r.top < 0 || r.right > 1300 || r.bottom > 2600) continue;
      final c = await cursorOver(t, f, g);
      if (c == SystemMouseCursors.text) continue;
      expect(c, SystemMouseCursors.click, reason: 'no pointer over ${e.widget.runtimeType} at $r');
      n++;
    }
    await g.removePointer();
    return n;
  }

  testWidgets('desktop: the pointer cursor over buttons, the (+), the microphone, search results', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      expect(await audit(t, const JournalEntryForm()), greaterThan(3));
      final g = await t.createGesture(kind: PointerDeviceKind.mouse);
      await g.addPointer(location: Offset.zero);
      await t.enterText(find.byKey(const ValueKey('geSearchcr')), 'sharma');
      await t.pump();
      expect(await cursorOver(t, find.byKey(const ValueKey('geHitcr0')), g), SystemMouseCursors.click);
      await g.removePointer();
      expect(await audit(t, PartyForm(kind: 'Debtor', save: (_) {})), greaterThan(3));
      expect(await audit(t, const ReceiptForm()), greaterThan(1));
      expect(await audit(t, const DocForm(kind: 'challan')), greaterThan(3));
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('desktop: Material buttons show the hand, and the arrow when disabled', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      t.view.physicalSize = const Size(800, 600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Column(children: [
            ElevatedButton(key: const ValueKey('e1'), onPressed: () {}, child: const Text('On')),
            const ElevatedButton(key: ValueKey('e2'), onPressed: null, child: Text('Off')),
            TextButton(key: const ValueKey('t1'), onPressed: () {}, child: const Text('Text')),
            IconButton(key: const ValueKey('i1'), onPressed: () {}, icon: const Icon(Icons.add)),
            ListTile(key: const ValueKey('l1'), title: const Text('Row'), onTap: () {}),
            Checkbox(key: const ValueKey('c1'), value: true, onChanged: (_) {}),
          ]),
        ),
      ));
      final g = await t.createGesture(kind: PointerDeviceKind.mouse);
      await g.addPointer(location: Offset.zero);
      addTearDown(g.removePointer);
      for (final k in ['e1', 't1', 'i1', 'l1', 'c1']) {
        expect(await cursorOver(t, find.byKey(ValueKey(k)), g), SystemMouseCursors.click, reason: k);
      }
      expect(await cursorOver(t, find.byKey(const ValueKey('e2')), g), SystemMouseCursors.basic);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  test('Dashboard search finds parties by name, mobile, code or GST number (a click opens the ledger)', () {
    final db = {
      ...book(),
      'parties': [
        {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer', 'code': 'DEB-007', 'mobile': '9876543210', 'gst': ''},
        {'id': 'b', 'name': 'Greenply', 'type': 'Supplier', 'code': 'CRE-002', 'gst': '27AAPFU0939F1ZV', 'company': 'Greenply Industries Ltd'},
      ],
    };
    final r = searchBook(db, 'sharma');
    expect(r['Party']!.single.name, 'Sharma Traders');
    expect(r['Party']!.single.sub, contains('Debtor'));
    expect(r['Party']!.single.sub, contains('No GST number')); // round 169: URP only when ticked
    expect(searchBook(db, '98765')['Party']!.single.row['id'], 'a');
    expect(searchBook(db, 'DEB-007')['Party']!.single.row['id'], 'a');
    expect(searchBook(db, '27aapfu')['Party']!.single.row['id'], 'b');
    expect(searchBook(db, 'industries')['Party']!.single.sub, contains('Creditor'));
    // only the parties of the pages the user may open
    expect(searchBook(db, 'green', pages: {'Customers'})['Party'], isEmpty);
    // the Party results come first
    expect(r.keys.first, 'Party');
  });
}
