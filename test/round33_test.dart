import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/pages/assistant.dart';
import 'package:plywood_accounts/pages/print.dart';
import 'package:printing/printing.dart';

// a 1x1 white PNG
final _png = Uint8List.fromList([
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0, 31, 21, 196, 137, 0, 0, 0, 13, 73,
  68, 65, 84, 120, 156, 99, 248, 255, 255, 63, 0, 5, 254, 2, 254, 167, 53, 129, 132, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
]);

void main() {
  testWidgets('round 33: a zoomed PDF scrolls left / right and up / down inside a scrolling page', (t) async {
    t.view.physicalSize = const Size(390, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final pages = [PdfPreviewPageData(image: MemoryImage(_png), width: 1240, height: 1754)];
    // like the phone page: the preview inside the page's own scroll view, a bit taller than the screen
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 10, 8, 60),
            child: SizedBox(height: 700, child: Builder(builder: (c) => zoomPages(c, pages))),
          ),
        ),
      ),
    );
    await t.pump();
    ScrollPosition pos(String k) => t.state<ScrollableState>(find.descendant(of: find.byKey(ValueKey(k)), matching: find.byType(Scrollable)).first).position;

    for (var i = 0; i < 3; i++) {
      await t.tap(find.byKey(const ValueKey('pdf-ZoomIn')));
      await t.pump();
      await t.pump();
    }
    expect(find.text('274%'), findsOneWidget);
    final x0 = pos('pdf-h').pixels, y0 = pos('pdf-v').pixels;
    expect(x0, greaterThan(0)); // the middle stayed in the middle
    // drag left → see the right side
    await t.dragFrom(const Offset(200, 300), const Offset(-150, 0));
    await t.pumpAndSettle();
    expect(pos('pdf-h').pixels, greaterThan(x0 + 100));
    // drag right → back to the left side
    await t.dragFrom(const Offset(200, 300), const Offset(300, 0));
    await t.pumpAndSettle();
    expect(pos('pdf-h').pixels, lessThan(x0));
    // drag up → further down the paper
    await t.dragFrom(const Offset(200, 400), const Offset(0, -200));
    await t.pumpAndSettle();
    expect(pos('pdf-v').pixels, greaterThan(y0 + 150));
    // drag down → back up
    await t.dragFrom(const Offset(200, 300), const Offset(0, 300));
    await t.pumpAndSettle();
    expect(pos('pdf-v').pixels, lessThan(y0));
    // zoom out fully: fits the width again
    for (var i = 0; i < 4; i++) {
      await t.tap(find.byKey(const ValueKey('pdf-ZoomOut')));
      await t.pump();
      await t.pump();
    }
    expect(pos('pdf-h').maxScrollExtent, 0);
  });

  testWidgets('round 33: pinch zooms the PDF', (t) async {
    t.view.physicalSize = const Size(390, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final pages = [PdfPreviewPageData(image: MemoryImage(_png), width: 1240, height: 1754)];
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(height: 700, child: Builder(builder: (c) => zoomPages(c, pages))))));
    await t.pump();
    final a = await t.startGesture(const Offset(150, 300), pointer: 1);
    final b = await t.startGesture(const Offset(250, 300), pointer: 2);
    for (var i = 1; i <= 10; i++) {
      await a.moveTo(Offset(150 - i * 5.0, 300));
      await b.moveTo(Offset(250 + i * 5.0, 300));
      await t.pump();
    }
    await a.up();
    await b.up();
    await t.pumpAndSettle();
    expect(find.text('200%'), findsOneWidget);
  });

  test('round 33: a message after attaching a photo always uses the photo', () {
    // right after attaching, whatever is typed is about the document
    expect(AiChat.docIntent('stock add karna hai', justAttached: true), 'purchase');
    expect(AiChat.docIntent('Maine image diya na', justAttached: true), 'ask');
    expect(AiChat.docIntent('isme total kitna hai', justAttached: true), 'ask');
    expect(AiChat.docIntent('Anil Patel ka challan bana do', justAttached: true), 'challan');
    // later, only when the message points at it
    expect(AiChat.docIntent('is bill ka total kya hai'), 'ask');
    expect(AiChat.docIntent('show pending challans'), isNull);
    expect(AiChat.docIntent('aaj ki sale kitni hui'), isNull);
    expect(AiChat.docAsk('Create a purchase from this bill'), 'purchase');
  });
}
