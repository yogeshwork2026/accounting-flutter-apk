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

  testWidgets('piece product: rate is per piece', (t) async {
    await pump(t, qtyRate(db, {'pid': 'PC', 'uu': 'Pcs', 'uq': '2', 'rm': 'u', 'rv': '45', 'gst': '18'}, (_, __) {}, gst: false));
    expect(find.text('per piece'), findsOneWidget);
  });

  testWidgets('sheet with sq.ft size: per piece and Rate per locked on per piece', (t) async {
    await pump(t, qtyRate(db, {'pid': 'SH', 'uu': 'Sheet', 'uq': '1', 'rm': 'u', 'rv': '3200', 'gst': '18'}, (_, __) {}, gst: false));
    expect(find.textContaining('per piece'), findsOneWidget);
    expect(find.textContaining('= ₹100.00 per sq.ft'), findsOneWidget);
    expect(find.text('Rate per'), findsOneWidget);
    expect(find.text('Per Sheet'), findsOneWidget);
  });

  testWidgets('new challan: Exclusive GST cannot be picked', (t) async {
    var inc = true;
    await pump(t, [gstIncChoice(inc, (v) => inc = v, lockInc: true)]);
    await t.tap(find.text('Exclusive GST'));
    expect(inc, true);
    await pump(t, [gstIncChoice(inc, (v) => inc = v)]);
    await t.tap(find.text('Exclusive GST'));
    expect(inc, false);
  });
}
