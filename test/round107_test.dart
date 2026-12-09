// Round 107: a Sq.Ft line keeps the bill's amount (sq.ft per piece in full, not 12.0038 → 12), text can be selected with
// the mouse anywhere while buttons keep the hand cursor, the AI Assistant's Tab goes input → microphone → Send, and the
// Debtor / Creditor form has GST number and Company name on one line.
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/main.dart' show SelectAll;
import 'package:plywood_accounts/pages/assistant.dart' show ChatForm, AssistantPage;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/ui/theme.dart' show buildTheme;
import 'package:plywood_accounts/ui/widgets.dart' show FocusRing;

M book() => {
      'parties': [
        {'id': 'C1', 'name': 'Anjani Traders', 'type': 'Customer'},
      ],
      'challans': [],
      'vouchers': [],
      'purchases': [],
      'cats': [],
      'products': [
        {'id': 'P2', 'name': 'Laminate 0.8mm', 'unit': 'Sq.Ft', 'alt': 'Pcs', 'af': 12.0038, 'gst': 18},
      ],
      'settings': [
        {'godowns': [{'id': 'G1', 'name': 'Main'}]},
      ],
    };

M aiForm(List<M> lines) => {
      'module': 'Purchase',
      'final': true,
      'inc': false,
      'ro': true,
      'gstBill': true,
      'products': ['Laminate 0.8mm'],
      'fields': [
        {'key': 'supplier', 'label': 'Supplier', 'type': 'select', 'value': 'Anjani Traders', 'options': [['Anjani Traders', 'Anjani Traders']]},
        {'key': 'date', 'label': 'Date', 'type': 'date', 'value': '2026-12-05'},
        {'key': 'items', 'label': 'Products', 'type': 'items', 'value': '', 'lines': lines},
      ],
    };

void main() {
  setUp(() {
    store.db = book();
    Api.bookView.value = 'gst';
  });

  testWidgets('AI form: 13 Pcs of a 12.0038 sq.ft sheet at ₹62.022026 / sq.ft keeps the bill amount ₹9,678.50', (t) async {
    t.view.physicalSize = const Size(1100, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final form = aiForm([
      {'product': 'Laminate 0.8mm', 'qty': '13', 'rate': '62.022026', 'gst': '18', 'unit': 'Pcs', 'sq': 12.0038, 'rateUnit': 'sq.ft', 'qu': 'pcs', 'pu': 'Pcs'},
    ]);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 1000, child: ChatForm(form: form, active: true, onSend: (_) {}))))));
    await t.pump();
    expect(find.text('₹9,678.50'), findsWidgets, reason: '13 × 12.0038 × 62.022026 = 9,678.50 (12 sq.ft per piece would give 9,675.44)');
    expect(find.text('₹9,675.44'), findsNothing);
  });

  testWidgets('text can be selected with the mouse inside the app; a button inside keeps the hand cursor', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      builder: (c, child) => SelectAll(child: child!),
      home: Scaffold(body: Column(children: [const Text('Invoice INV-0042 total 2,78,302'), ElevatedButton(onPressed: () {}, child: const Text('Save'))])),
    ));
    await t.pump();
    expect(find.byType(SelectionArea), findsOneWidget);
    final txt = find.text('Invoice INV-0042 total 2,78,302');
    final g = await t.startGesture(t.getTopLeft(txt) + const Offset(2, 5), kind: PointerDeviceKind.mouse);
    await t.pump();
    await g.moveTo(t.getBottomRight(txt) - const Offset(2, 5));
    await t.pump();
    await g.up();
    await g.removePointer();
    await t.pump();
    final area = t.state<SelectableRegionState>(find.byType(SelectableRegion));
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    area.copySelection(SelectionChangedCause.keyboard);
    await t.pump();
    expect(copied, contains('INV-0042'));

    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: t.getCenter(find.text('Save')));
    addTearDown(mouse.removePointer);
    await t.pump();
    expect(RendererBinding.instance.mouseTracker.debugDeviceActiveCursor(1), SystemMouseCursors.click);
    debugDefaultTargetPlatformOverride = null; // round 110: reset inside the test (newer Flutter checks before tear-down)
  });

  testWidgets('desktop AI Assistant: Tab goes message box → microphone → Send; Enter keeps making a new line', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    t.view.physicalSize = const Size(1300, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: AssistantPage(PageArgs()))));
    await t.pump(const Duration(milliseconds: 300));
    final box = find.byType(TextField).last;
    await t.tap(box);
    await t.pump();
    await t.enterText(box, 'hello');
    await t.pump();
    bool has(Finder f) {
      final ctx = FocusManager.instance.primaryFocus?.context;
      if (ctx == null) return false;
      final want = t.element(f);
      var hit = false;
      if (ctx == want) return true;
      ctx.visitAncestorElements((e) => !(hit = e == want));
      return hit;
    }
    final mic = find.byKey(const ValueKey('micTabStop'));
    final send = find.byKey(const ValueKey('aiSend'));
    expect(mic, findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    expect(t.widget<FocusRing>(mic), isNotNull);
    expect(has(mic), isTrue, reason: 'Tab from the message box → microphone');
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    expect(has(send), isTrue, reason: 'Tab again → Send');
    // back in the box, Enter adds a line and sends nothing
    await t.tap(box);
    await t.pump();
    await t.testTextInput.receiveAction(TextInputAction.newline);
    await t.pump();
    expect(t.widget<TextField>(box).controller!.text, startsWith('hello'));
    debugDefaultTargetPlatformOverride = null; // round 110: reset inside the test (newer Flutter checks before tear-down)
  });
}
