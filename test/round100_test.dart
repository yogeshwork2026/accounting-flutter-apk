// Round 100: Sq.Ft products in the AI forms (qty in pieces → sq.ft), the challan confirmation window of the AI thread
// (Save as shown / Make Any Changes), GST + STP kept for 10 minutes away from the app (time-out from the server's .env),
// no mode label on the desktop, and the Ctrl keyboard shortcuts.
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/app/shell.dart' show StpGuard, AiModeButton, KEY_GROUPS, CTRL_CREATE, CTRL_PAGES, ctrlKeyOf;
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart' show aiSqPer, aiPieceUnit;
import 'package:plywood_accounts/pages/challan_review.dart';
import 'package:plywood_accounts/pages/registry.dart' show createForm;
import 'package:plywood_accounts/pages/order_chat.dart' show openDispatchThread, seedDispatchState;
import 'package:plywood_accounts/ui/widgets.dart' show navKey;

M book() => {
  'parties': [
    {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer'},
  ],
  'settings': [
    {'godowns': [{'id': 'G1', 'name': 'Main'}]},
  ],
  'vouchers': [],
  'challans': [],
  'purchases': [],
  'cats': [],
  'products': [
    {'id': 'x1', 'name': 'Hinges SS', 'unit': 'Pcs', 'gst': 18, 'sell': 100, 'hsn': '8302', 'sqft': 0},
    {'id': 'x2', 'name': '2814 MBK', 'unit': 'Sq.Ft', 'gst': 18, 'sell': 25, 'hsn': '4823', 'sqft': 1, 'alt': 'Pcs', 'af': 32},
    {'id': 'x3', 'name': 'Liner 8x4', 'unit': 'Sq.Ft', 'gst': 18, 'sell': 10, 'hsn': '4823', 'sqft': 1},
  ],
};

M form({String bill = 'CASH'}) => {
  'module': 'Challan',
  'final': true,
  'inc': true,
  'incSwitch': true,
  'ro': true,
  'gstBill': bill == 'GST',
  'products': ['Hinges SS', '2814 MBK', 'Liner 8x4'],
  'fields': [
    {'key': 'bill', 'label': 'Bill type', 'type': 'select', 'value': bill, 'options': [['GST', 'Tax Challan'], ['CASH', 'STP Challan']]},
    {'key': 'customer', 'label': 'Party', 'type': 'select', 'value': 'Sharma Traders', 'options': [['Sharma Traders', 'Sharma Traders'], ['Gupta Ply', 'Gupta Ply']]},
    {'key': 'date', 'label': 'Date', 'type': 'date', 'value': '2026-12-05'},
    {
      'key': 'items',
      'label': 'Products',
      'type': 'items',
      'value': '2814 MBK x 2 @ 25; Hinges SS x 3 @ 100',
      'lines': [
        {'product': '2814 MBK', 'qty': '2', 'rate': '25', 'gst': '18', 'unit': 'Pcs', 'sq': 32, 'rateUnit': 'sq.ft'},
        {'product': 'Hinges SS', 'qty': '3', 'rate': '100', 'gst': '18', 'unit': 'Pcs'},
      ],
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    store.db = book();
    Api.bookView.value = 'gst';
    Api.viewKey = null;
  });

  test('Sq.Ft product: sq.ft per piece from "Sq.ft per piece" or the sheet size; a Pcs product is never converted', () {
    final p = maps(book()['products']);
    expect(aiSqPer(p[0]), 0);
    expect(aiSqPer(p[1]), 32);
    expect(aiPieceUnit(p[1]), 'Pcs');
    expect(aiSqPer(p[2]), 32, reason: '8x4 in the name');
  });

  Future<M?> pumpReview(WidgetTester t, M f, {List<String> checks = const [], double w = 1200}) async {
    await t.binding.setSurfaceSize(Size(w, 1400));
    addTearDown(() => t.binding.setSurfaceSize(null));
    M? out;
    var done = false;
    await t.pumpWidget(MaterialApp(
      navigatorKey: navKey,
      home: Scaffold(body: SingleChildScrollView(child: ChallanReview(form: f, checks: checks, onDone: (r) {
        out = r;
        done = true;
      }))),
    ));
    await t.pump();
    return done ? out : null;
  }

  testWidgets('confirmation window: all the challan details, sq.ft worked out, Save as shown + Make Any Changes, no Try Again', (t) async {
    await pumpReview(t, form());
    expect(find.text('Sharma Traders'), findsOneWidget);
    expect(find.text('STP Challan'), findsOneWidget);
    expect(find.text('1. 2814 MBK'), findsOneWidget);
    expect(find.text('2. Hinges SS'), findsOneWidget);
    expect(find.textContaining('64 sq.ft'), findsWidgets, reason: '2 Pcs × 32 sq.ft');
    expect(find.text('₹1,600.00'), findsOneWidget, reason: '64 sq.ft × ₹25');
    expect(find.text('₹1,900.00'), findsWidgets, reason: 'sub total and total 1,600 + 300');
    expect(find.text('Save as shown'), findsOneWidget);
    expect(find.text('Make Any Changes'), findsOneWidget);
    expect(find.text('Try Again'), findsNothing);
    expect(find.textContaining('If everything is right'), findsNothing, reason: 'no long instructions in the window');
  });

  testWidgets('lines the AI was not sure about are listed and the button says Checked – Save', (t) async {
    await pumpReview(t, form(), checks: ['2814 MBK: qty 2 or 3?']);
    expect(find.text('• 2814 MBK: qty 2 or 3?'), findsOneWidget);
    expect(find.text('Checked – Save'), findsOneWidget);
  });

  testWidgets('Make Any Changes: the details become a form; Save sends the changed lines', (t) async {
    M? out;
    await t.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(navigatorKey: navKey, home: Scaffold(body: SingleChildScrollView(child: ChallanReview(form: form(), onDone: (r) => out = r)))));
    await t.tap(find.byKey(const ValueKey('reviewChange')));
    await t.pumpAndSettle();
    expect(find.text('Add product'), findsOneWidget);
    expect(find.byKey(const ValueKey('reviewSaveEdits')), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('rv-qty-0')), '5');
    await t.pump();
    expect(find.textContaining('160 sq.ft'), findsWidgets);
    await t.tap(find.byKey(const ValueKey('reviewSaveEdits')));
    await t.pump();
    expect(out?['action'], 'edits');
    final e = asMap(out?['edits']);
    expect(maps(e['lines']).first['qty'], '5');
    expect(asMap(e['fields'])['customer'], 'Sharma Traders');
    expect(asMap(e['fields'])['bill'], 'CASH');
  });

  test('GST + STP time-out: 10 minutes by default, from the server when it sends one', () async {
    expect(StpGuard.idle, const Duration(minutes: 10));
    await Api.prefs.setInt('stpIdleMin', 15);
    expect(StpGuard.idle, const Duration(minutes: 15));
  });

  test('app opened again within the time-out → the same mode (GST + STP); later → GST', () async {
    final me = {'id': 'u1', 'role': 'admin'};
    await Api.prefs.setString('stpMode', jsonEncode({'uid': 'u1', 'key': 'K1', 'at': DateTime.now().subtract(const Duration(minutes: 4)).millisecondsSinceEpoch}));
    StpGuard.restore(me);
    expect(Api.bookView.value, 'all');
    expect(Api.viewKey, 'K1');
    Api.bookView.value = 'gst';
    Api.viewKey = null;
    await Api.prefs.setString('stpMode', jsonEncode({'uid': 'u1', 'key': 'K1', 'at': DateTime.now().subtract(const Duration(minutes: 11)).millisecondsSinceEpoch}));
    StpGuard.restore(me);
    expect(Api.bookView.value, 'gst');
    expect(Api.prefs.getString('stpMode'), isNull);
    await Api.prefs.setString('stpMode', jsonEncode({'uid': 'other', 'key': 'K1', 'at': DateTime.now().millisecondsSinceEpoch}));
    StpGuard.restore(me);
    expect(Api.bookView.value, 'gst', reason: 'another login never gets it');
  });

  testWidgets('desktop: the AI Assistant button shows no GST / GST + STP label (only its colour)', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Center(child: AiModeButton(phone: false, onTap: () {})))));
    expect(find.text('AI Assistant'), findsOneWidget);
    expect(find.text('GST'), findsNothing);
    Api.bookView.value = 'all';
    await t.pump();
    expect(find.text('GST + STP'), findsNothing);
    Api.bookView.value = 'gst';
    debugDefaultTargetPlatformOverride = null;
  });

  test('Ctrl shortcuts: Challan, Purchase, Receipt, Payment, Transfer, General Entry … and the list shows them', () {
    final m = {for (final c in CTRL_CREATE) c[1]: c[0]};
    expect(m['challan'], 'N');
    expect(m['purchase'], 'P');
    expect(m['receipt'], 'R');
    expect(m['payment'], 'M');
    expect(m['transfer'], 'T');
    expect(m['party'], 'G');
    expect(ctrlKeyOf('challan'), 'Ctrl + N');
    final keys = CTRL_CREATE.map((c) => c[0]).toList() + CTRL_PAGES.map((c) => c[0]).toList();
    expect(keys.toSet().length, keys.length, reason: 'no key used twice');
    for (final c in CTRL_CREATE) {
      expect(createForm(c[1]), isNotNull, reason: '${c[1]} has a form');
    }
    final listed = [for (final g in KEY_GROUPS) for (final k in g.$2) k[0]];
    expect(listed, containsAll(['Ctrl + N', 'Ctrl + P', 'Ctrl + R', 'Ctrl + M', 'Ctrl + T', 'Ctrl + G', 'Ctrl + I', 'Ctrl + F', 'Ctrl + S', 'F1  or  Ctrl + /']));
  });

  testWidgets('AI thread: the challan is shown inside the AI message with Save as shown / Make Any Changes below it (no pop-up)', (t) async {
    await t.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(navigatorKey: navKey, home: Scaffold(body: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    }))));
    seedDispatchState('M9', {
      'status': 'pending',
      'canSave': true,
      'form': form(),
      'view': [
        {'role': 'user', 'text': 'photo', 'by': 'Ravi'},
        {'role': 'bot', 'text': 'This is what was read from the photo – please check it. If everything is right, press Save as shown.'},
      ],
    });
    openDispatchThread(ctx, {'id': 'M9', 'userName': 'Ravi', 'kind': 'image', 'text': '', 'dispatch': {'status': 'pending'}}, 'pending');
    await t.pump(const Duration(milliseconds: 300));
    final card = find.byKey(const ValueKey('threadReviewCard'));
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('1. 2814 MBK')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.byKey(const ValueKey('reviewSave'))), findsOneWidget);
    expect(find.descendant(of: card, matching: find.byKey(const ValueKey('reviewChange'))), findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget, reason: 'only the thread window itself – no second pop-up');
    expect(find.text('Confirm challan'), findsNothing);
    expect(find.text('Review & Save'), findsNothing);
    expect(find.textContaining('If everything is right'), findsNothing, reason: 'the long text is replaced by the challan');
    expect(find.byKey(const ValueKey('threadTryAgain')), findsOneWidget, reason: 'Try Again stays in the thread');
    await t.ensureVisible(find.byKey(const ValueKey('reviewChange')));
    await t.pump();
    await t.tap(find.byKey(const ValueKey('reviewChange')));
    await t.pump();
    expect(find.descendant(of: card, matching: find.byKey(const ValueKey('reviewSaveEdits'))), findsOneWidget, reason: 'changes are made right there');
  });
}
