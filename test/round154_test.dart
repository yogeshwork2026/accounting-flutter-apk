// Round 154: Quotation – the same fields as a Challan (Narration, Bilty photo, Freight amount, Claim / Discount,
// Inclusive / Exclusive GST, Create new product), sent to the server and carried to the challan made from it.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/store.dart' show DataLayer;
import 'package:plywood_accounts/pages/bilty.dart' show BiltyPick, isQuoteDoc;
import 'package:plywood_accounts/pages/doc.dart' show DocForm;
import 'package:plywood_accounts/ui/entry_keys.dart' show EntryKeys;
import 'package:plywood_accounts/ui/widgets.dart' show Fld;

M book() => {
  'parties': [
    {'id': 'a', 'name': 'Sharma Traders', 'type': 'Customer'},
  ],
  'settings': [
    {'godowns': [{'id': 'G1', 'name': 'Main'}], 'gst': '08ABCDE1234F1Z5'},
  ],
  'vouchers': [],
  'challans': [],
  'quotes': [
    {'id': 'q1', 'no': 'QT-007', 'bill': 'GST', 'inc': true, 'status': 'Open', 'party': 'a', 'date': '2026-12-20', 'dlv': 500, 'dlvGst': 18, 'disc': 50, 'nar': 'Rate as per phone talk', 'items': [{'pid': 'x1', 'qty': 2, 'rate': 100, 'gst': 18, 'gd': 'G1'}]},
  ],
  'purchases': [],
  'cats': [],
  'products': [
    {'id': 'x1', 'name': 'Hinges SS', 'unit': 'Pcs', 'gst': 18, 'sell': 100, 'hsn': '8302', 'sqft': 0},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    store.db = book();
  });

  Future<void> page(WidgetTester t, Widget w) async {
    t.view.physicalSize = const Size(1200, 3200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));
    await t.pump(const Duration(milliseconds: 200));
  }

  testWidgets('New Quotation: Narration, Bilty photo, Add product + Create new product, like New Challan', (t) async {
    await page(t, const DocForm(kind: 'quote'));
    expect(find.text('Narration (optional)'), findsOneWidget);
    expect(find.text('Bilty photo'), findsOneWidget);
    expect(find.byKey(const ValueKey('r99-prod-btns')), findsOneWidget, reason: 'the same two buttons as on a challan');
    expect(find.byKey(const ValueKey('r98-Create new product')), findsOneWidget);
    t.takeException();
  });

  testWidgets('Edit Quotation: Freight amount, Claim / Discount and Inclusive / Exclusive GST are shown with the saved values', (t) async {
    await page(t, DocForm(kind: 'quote', init: maps(store.db!['quotes']).first));
    expect(find.text('Freight amount (₹)'), findsOneWidget);
    expect(find.text('Claim'), findsWidgets);
    expect(find.text('Discount (₹)'), findsOneWidget);
    expect(find.text('Inclusive GST'), findsOneWidget);
    expect(find.text('Exclusive GST'), findsOneWidget);
    expect(find.text('Rate as per phone talk'), findsOneWidget, reason: 'the saved narration');
    expect(find.text('500'), findsOneWidget, reason: 'the saved freight');
    t.takeException();
  });

  test('a quotation sends Freight, Discount / Claim, Narration and round off to the server', () {
    final b = DataLayer.quoteBody({'id': 'q', 'no': 'QT-1', 'dlv': 200, 'dlvGst': 18, 'discPct': 5, 'claim': true, 'nar': 'n', 'ro': true, 'items': []});
    expect(b['dlv'], 200);
    expect(b['dlvGst'], 18);
    expect(b['discPct'], 5);
    expect(b['claim'], true);
    expect(b['nar'], 'n');
    expect(b['ro'], true);
  });

  test('the bilty photo of a quotation goes to /quotations', () {
    expect(BiltyPick(base: '/quotations').word, 'quotation');
    expect(BiltyPick().base, '/challans');
    expect(isQuoteDoc({'id': 'q1', 'no': 'QT-007'}), isTrue);
    expect(isQuoteDoc({'id': 'h1', 'no': 'GST-001'}), isFalse);
  });

  testWidgets('leaving the app and coming back: the text is not selected again, the cursor stays', (t) async {
    final fn = FocusNode();
    var v = 'Sharma Traders';
    await t.pumpWidget(MaterialApp(home: Scaffold(body: EntryKeys(child: StatefulBuilder(builder: (ctx, ss) => Fld(l: 'Name', v: v, fn: fn, c: (x) => ss(() => v = x)))))));
    fn.requestFocus();
    await t.pump();
    final c = t.widget<TextField>(find.byType(TextField)).controller!;
    Future<void> awayAndBack() async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      fn.unfocus();
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      fn.requestFocus();
      await t.pump();
      await t.pump();
    }
    c.selection = const TextSelection.collapsed(offset: 6); // the cursor after "Sharma"
    await t.pump();
    await awayAndBack();
    expect(c.selection, const TextSelection.collapsed(offset: 6), reason: 'the cursor where it was, nothing selected');
    // the whole text was selected (the desktop selects it when the cursor comes in): back → only the cursor, at the end
    c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
    await t.pump();
    await awayAndBack();
    expect(c.selection.isCollapsed, isTrue, reason: 'not selected again after coming back');
    expect(c.selection.baseOffset, c.text.length);
    expect(c.text, 'Sharma Traders');
  });
}
