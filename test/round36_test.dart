// Round 36: printing setup (paper sizes, roll layout), drafts, the invoice-style product list, lazy long lists and
// the silent pull-to-refresh.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/drafts.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/core/paper.dart';
import 'package:plywood_accounts/pages/print.dart' show buildDocPdf, tablePdfBytes;
import 'package:plywood_accounts/ui/widgets.dart';
import 'package:plywood_accounts/pages/details.dart' show InvLine, InvoiceLines;
import 'package:plywood_accounts/app/shell.dart' show SilentPull;

M book() {
  final c = {
    'id': 'H1', 'no': 'GST-2026-27-0001', 'date': '2026-11-14', 'party': 'C1', 'bill': 'GST', 'status': 'Approved', 'ro': true,
    'items': [
      for (var i = 0; i < 25; i++) {'pid': 'P1', 'qty': 2, 'rate': 84.75, 'gst': 18},
    ],
  };
  return {
    'parties': [{'id': 'C1', 'name': 'Kanti Trading Co', 'type': 'Customer', 'mobile': '9827012345', 'gst': '22ABCDE1234F1Z5'}],
    'products': [{'id': 'P1', 'name': 'Century Ply 18 mm 8x4', 'unit': 'Pcs', 'gst': 18, 'hsn': '4412'}],
    'challans': [c], 'purchases': [], 'settings': [{'name': 'Shree Plywood', 'gst': '22AAAAA0000A1Z5', 'state': 'Chhattisgarh'}],
    'vouchers': saleEntries(c), 'godowns': [{'id': 'G1', 'name': 'Main'}],
  };
}

int pages(List<int> pdf) => RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(pdf)).length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Api.prefs = await SharedPreferences.getInstance();
  });

  test('paper: saved per device, custom sizes checked, rolls use the compact layout', () async {
    expect(Paper.saved, Paper.a4);
    await Paper.save(const Paper('80'));
    expect(Paper.saved.id, '80');
    expect(Paper.saved.roll, isTrue);
    expect(Paper.saved.forReport, Paper.a4);
    expect(Paper.saved.fmt.width, closeTo(80 * PdfPageFormat.mm, .01));
    await Paper.save(const Paper('custom', 120, 180));
    expect(Paper.saved, const Paper('custom', 120, 180));
    expect(Paper.saved.roll, isFalse);
    expect(Paper.saved.name, 'Custom 120 × 180 mm');
    expect(const Paper('custom', 75, 200).roll, isTrue);
    expect(Paper.valid(30, 100), isNotEmpty);
    expect(Paper.valid(100, 3000), isNotEmpty);
    expect(Paper.fromJson({'id': 'custom', 'w': 10, 'h': 10}), Paper.a4); // a bad size falls back to A4
    expect(Paper.fromJson('junk'), Paper.a4);
  });

  test('challan PDF on A4, A5, 80 mm, 58 mm and custom paper', () async {
    final db = book(), c = (db['challans'] as List).first as M;
    for (final p in [Paper.a4, const Paper('a5'), const Paper('80'), const Paper('58'), const Paper('custom', 100, 150)]) {
      final b = await buildDocPdf(db, c, 'challan', firstSettings(db)!, paper: p);
      expect(String.fromCharCodes(b.take(5)), '%PDF-', reason: p.name);
      // a roll is one long receipt; A4 / A5 / custom run on to more pages for 25 lines
      if (p.roll) expect(pages(b), 1, reason: p.name);
      final s = String.fromCharCodes(b);
      final box = RegExp(r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)').firstMatch(s)!;
      expect(double.parse(box.group(1)!), closeTo(p.fmt.width, 1), reason: p.name);
    }
  });

  test('reports print on A4 when a roll is chosen', () async {
    final b = await tablePdfBytes('Stock', ['Stock'], ['A', 'B'], [['x', '1']], paper: const Paper('58'));
    final box = RegExp(r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)').firstMatch(String.fromCharCodes(b))!;
    expect(double.parse(box.group(1)!), closeTo(PdfPageFormat.a4.width, 1));
  });

  test('drafts: saved per user and form, cleared on save', () async {
    expect(Drafts.load('u1', 'doc-challan'), isNull);
    await Drafts.save('u1', 'doc-challan', {'party': 'C1', 'items': [{'pid': 'P1', 'uq': '3', 'rv': '120'}]});
    final g = Drafts.load('u1', 'doc-challan')!;
    expect(g['party'], 'C1');
    expect((g['items'] as List).first['uq'], '3');
    expect(Drafts.ago(g['_at']), 'just now');
    expect(Drafts.load('u2', 'doc-challan'), isNull); // another user
    expect(Drafts.load('u1', 'purchase'), isNull); // another form
    await Drafts.clear('u1', 'doc-challan');
    expect(Drafts.load('u1', 'doc-challan'), isNull);
  });

  testWidgets('invoice lines: name, label, qty and rate on phone and desktop', (t) async {
    final ls = [const InvLine(name: 'Century Ply 18 mm', label: 'Plywood · CP18 · GST 18%', qty: '2 Pcs', rate: '₹1,200.00', amount: '₹2,400.00')];
    for (final w in [380.0, 1200.0]) {
      t.view.physicalSize = Size(w, 900);
      t.view.devicePixelRatio = 1;
      await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: InvoiceLines(lines: ls)))));
      expect(find.textContaining('Century Ply 18 mm'), findsOneWidget);
      expect(find.textContaining('Plywood · CP18 · GST 18%'), findsOneWidget);
      expect(find.textContaining('₹2,400.00'), findsOneWidget);
    }
    t.view.reset();
  });

  testWidgets('lazy rows: after the first frame only the rows near the screen are built again', (t) async {
    var built = 0;
    late StateSetter again;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(builder: (ctx, ss) {
          again = ss;
          return SingleChildScrollView(
            child: LazyRows(
              count: 2000,
              item: (ctx, i) {
                built++;
                return SizedBox(height: 60, child: Text('row $i'));
              },
            ),
          );
        }),
      ),
    ));
    await t.pump();
    expect(find.text('row 0'), findsOneWidget);
    built = 0;
    again(() {}); // e.g. "load more" or a data refresh rebuilds the list
    await t.pump();
    expect(built, lessThan(200));
    expect(find.text('row 0'), findsOneWidget);
    // scrolling to the end: the last rows are drawn
    await t.drag(find.byType(SingleChildScrollView), const Offset(0, -200000));
    await t.pump();
    await t.pump();
    expect(find.text('row 1999'), findsOneWidget);
  });

  testWidgets('pull-to-refresh: no spinner, the refresh runs once', (t) async {
    var n = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SilentPull(
          onPull: () async => n++,
          child: ListView(physics: const AlwaysScrollableScrollPhysics(), children: [for (var i = 0; i < 5; i++) SizedBox(height: 100, child: Text('r$i'))]),
        ),
      ),
    ));
    await t.fling(find.text('r0'), const Offset(0, 400), 1000);
    await t.pumpAndSettle();
    expect(n, 1);
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
