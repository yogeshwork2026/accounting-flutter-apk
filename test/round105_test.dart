// Round 105: Receipt amount filled from the party's outstanding, the mouse wheel changes a Challan / Purchase qty, and the
// AI confirmation form: Qty and Rate shown in full, a Sq.Ft product's line in PCS or SQFT (as the user said), pieces
// worked out from sq.ft shown whole when that close (0.99968 → 1).
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/pages/assistant.dart' show ChatForm, aiNearWhole;
import 'package:plywood_accounts/pages/payments.dart' show receiptAutoAmount;
import 'package:plywood_accounts/ui/widgets.dart' show Fld, wheelStep;

M book() => {
      'parties': [
        {'id': 'C1', 'name': 'Anjani Traders', 'type': 'Customer'},
      ],
      'challans': [
        {'id': 'H1', 'no': 'H-1', 'date': '2026-12-01', 'party': 'C1', 'bill': 'GST', 'status': 'Approved', 'items': [{'pid': 'P1', 'qty': 2, 'rate': 100, 'gst': 18}]},
      ],
      'vouchers': [],
      'purchases': [],
      'cats': [],
      'products': [
        {'id': 'P1', 'name': 'Ply', 'unit': 'Pcs', 'gst': 18},
        {'id': 'P2', 'name': 'Laminate 1mm 8x4', 'unit': 'Sq.Ft', 'alt': 'Pcs', 'af': 32, 'gst': 18, 'sell': 25},
      ],
      'settings': [
        {'godowns': [{'id': 'G1', 'name': 'Main'}]},
      ],
    };

M aiForm(List<M> lines) => {
      'module': 'Challan',
      'final': true,
      'inc': true,
      'incSwitch': true,
      'ro': true,
      'gstBill': false,
      'products': ['Ply', 'Laminate 1mm 8x4'],
      'fields': [
        {'key': 'bill', 'label': 'Bill type', 'type': 'select', 'value': 'CASH', 'options': [['GST', 'Tax Challan'], ['CASH', 'STP Challan']]},
        {'key': 'customer', 'label': 'Party', 'type': 'select', 'value': 'Anjani Traders', 'options': [['Anjani Traders', 'Anjani Traders']]},
        {'key': 'date', 'label': 'Date', 'type': 'date', 'value': '2026-12-05'},
        {'key': 'items', 'label': 'Products', 'type': 'items', 'value': '', 'lines': lines},
      ],
    };

List<String> boxTexts(WidgetTester t) => t.widgetList<TextField>(find.byType(TextField)).map((f) => f.controller?.text ?? '').toList();

void main() {
  setUp(() {
    store.db = book();
    Api.bookView.value = 'gst';
  });

  test('mouse wheel step: +1 / −1, never below 0, decimals kept', () {
    expect(wheelStep('2', 1), '3');
    expect(wheelStep('2', -1), '1');
    expect(wheelStep('0', -1), '0');
    expect(wheelStep('', 1), '1');
    expect(wheelStep('2.5', 1), '3.5');
  });

  testWidgets('a Qty box with the wheel: up → +1, down → −1 while the cursor is in it; elsewhere the wheel does nothing to it', (t) async {
    var q = '2';
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (c, set) => Column(children: [
            Fld(l: 'Qty', t: 'number', wheel: true, v: q, c: (x) => set(() => q = x)),
            Fld(l: 'Note', v: '', c: (_) {}),
          ]),
        ),
      ),
    ));
    final box = find.byType(TextField).first;
    final at = t.getCenter(box);
    Future<void> wheel(double dy) async {
      t.binding.handlePointerEvent(PointerScrollEvent(position: at, scrollDelta: Offset(0, dy)));
      await t.pump();
    }

    await wheel(-100); // not in the box yet
    expect(q, '2');
    await t.tap(box);
    await t.pump();
    await wheel(-100);
    expect(q, '3', reason: 'wheel up adds 1');
    await wheel(-100);
    expect(q, '4');
    await wheel(100);
    expect(q, '3', reason: 'wheel down takes 1 off');
    expect(boxTexts(t).first, '3');
  });

  test('Receipt: the amount starts with the outstanding of the account picked (Tax), empty when nothing is due (STP)', () {
    final db = book();
    expect(receiptAutoAmount(db, 'C1', 'GST'), '236');
    expect(receiptAutoAmount(db, 'C1', 'CASH'), '');
    expect(receiptAutoAmount(db, '', 'GST'), '');
  });

  test('pieces from sq.ft: near-whole → whole, a real fraction kept', () {
    expect(aiNearWhole(0.99968), '1');
    expect(aiNearWhole(2.9996), '3');
    expect(aiNearWhole(0.5), '0.5');
    expect(aiNearWhole(1.25), '1.25');
  });

  testWidgets('AI form: Qty and Rate show their whole value (no "Qty" / "Rate ₹" eating the box), 0.99968 Pcs shows 1', (t) async {
    t.view.physicalSize = const Size(1100, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 1000,
            child: ChatForm(
              form: aiForm([
                {'product': 'Ply', 'qty': '10', 'rate': '1050.75', 'gst': '18', 'unit': 'Pcs'},
                {'product': 'Laminate 1mm 8x4', 'qty': '0.99968', 'rate': '25', 'gst': '18', 'unit': 'Pcs', 'sq': 32, 'rateUnit': 'sq.ft', 'qu': 'pcs', 'pu': 'Pcs'},
              ]),
              active: true,
              onSend: (_) {},
            ),
          ),
        ),
      ),
    ));
    await t.pump();
    final tx = boxTexts(t);
    expect(tx, containsAll(['10', '1050.75', '1', '25']));
    final qtyBox = t.widgetList<TextField>(find.byType(TextField)).firstWhere((f) => f.controller?.text == '10');
    expect(qtyBox.decoration?.prefixText, isNull, reason: 'the column head says Qty – the box shows only the number');
    final w = t.getSize(find.byWidget(qtyBox)).width;
    expect(w, greaterThanOrEqualTo(100), reason: 'a wider Qty box ($w)');
  });

  testWidgets('AI form: a line the user said is in SQFT shows Sq.ft qty and rate per sq.ft; the switch turns it into pieces and back', (t) async {
    t.view.physicalSize = const Size(1100, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final form = aiForm([
      {'product': 'Laminate 1mm 8x4', 'qty': '384', 'rate': '25', 'gst': '18', 'unit': 'Sq.ft', 'rateUnit': 'sq.ft', 'per': 32, 'qu': 'sqft', 'pu': 'Pcs'},
    ]);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 1000, child: ChatForm(form: form, active: true, onSend: (_) {}))))));
    await t.pump();
    expect(boxTexts(t), containsAll(['384', '25']));
    expect(find.textContaining('384 sq.ft = 12 Pcs'), findsOneWidget);
    expect(find.text('₹9,600.00'), findsWidgets, reason: '384 sq.ft × ₹25');
    await t.tap(find.text('PCS'));
    await t.pump();
    expect(boxTexts(t), contains('12'));
    expect(find.text('₹9,600.00'), findsWidgets, reason: '12 Pcs × 32 sq.ft × ₹25 – the same amount');
    final lines = maps(form['_lines']);
    expect(lines.first['qu'], 'pcs');
    await t.tap(find.text('SQFT'));
    await t.pump();
    expect(boxTexts(t), contains('384'));
    expect(maps(form['_lines']).first['qu'], 'sqft');
  });
}
