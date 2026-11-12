// Round 10: challan line hints ("per sq.ft" / "per piece"), the read-only "Rate per", and the locked Exclusive GST choice
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/pages/doc.dart';

void main() {
  final db = <String, dynamic>{
    'products': [
      {'id': 'SQ', 'name': 'Laminate', 'unit': 'Sq.Ft', 'sqft': 1, 'alt': 'Pcs', 'af': 32, 'gst': 18},
      {'id': 'PC', 'name': 'Hinge', 'unit': 'Pcs', 'gst': 18},
      {'id': 'SH', 'name': 'Ply 8x4', 'unit': 'Sheet', 'sqft': 32, 'gst': 18},
    ],
    'settings': [{}],
  };
  Future<void> pump(WidgetTester t, List<Widget> w) async {
    t.view.physicalSize = const Size(1600, 1200);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: Wrap(children: w)))));
  }

  testWidgets('sq.ft product: rate is per sq.ft', (t) async {
    await pump(t, qtyRate(db, {'pid': 'SQ', 'uu': 'Pcs', 'uq': '2', 'rm': 's', 'rv': '45', 'gst': '18'}, (_, __) {}, gst: false));
    expect(find.textContaining('per sq.ft'), findsWidgets);
    expect(find.textContaining('1 Pcs = ₹1,440.00'), findsOneWidget);
  });

  testWidgets('round 11: piece product shows no sq.ft and no per-piece note', (t) async {
    await pump(t, qtyRate(db, {'pid': 'PC', 'uu': 'Pcs', 'uq': '14', 'rm': 'u', 'rv': '1740.5', 'gst': '18'}, (_, __) {}, gst: false));
    expect(find.textContaining('sq.ft'), findsNothing);
    expect(find.textContaining('per piece'), findsNothing);
  });

  testWidgets('round 11: sheet with a size shows no sq.ft and no Rate per', (t) async {
    await pump(t, qtyRate(db, {'pid': 'SH', 'uu': 'Sheet', 'uq': '14', 'rm': 'u', 'rv': '1740.5', 'gst': '18'}, (_, __) {}, gst: false));
    expect(find.textContaining('sq.ft'), findsNothing);
    expect(find.text('Rate per'), findsNothing);
  });

  testWidgets('older line priced per sq.ft keeps its Rate per (read-only)', (t) async {
    await pump(t, qtyRate(db, {'pid': 'SH', 'uu': 'Sheet', 'uq': '1', 'rm': 's', 'rv': '100', 'gst': '18'}, (_, __) {}, gst: false));
    expect(find.text('Rate per'), findsOneWidget);
  });

  testWidgets('locked choice (sale without challan): Exclusive GST cannot be picked', (t) async {
    var inc = true;
    await pump(t, [gstIncChoice(inc, (v) => inc = v, lockInc: true)]);
    await t.tap(find.text('Exclusive GST'));
    expect(inc, true);
    await pump(t, [gstIncChoice(inc, (v) => inc = v)]);
    await t.tap(find.text('Exclusive GST'));
    expect(inc, false);
  });
}
