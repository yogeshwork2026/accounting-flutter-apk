// Round 139: the text box keeps its text, cursor and keyboard across an app switch; Alt + I (Insert Voucher) in a
// ledger opens the same kind of entry on the picked entry's date.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/app/resume_state.dart';
import 'package:plywood_accounts/core/insert_vch.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

void main() {
  testWidgets('app switch: the same box gets the cursor back at the same place and the keyboard opens again', (t) async {
    final a = TextEditingController(text: 'first'), b = TextEditingController(text: 'Sharma Plywood 12 pcs');
    final fb = FocusNode();
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: Column(children: [TextField(controller: a), TextField(controller: b, focusNode: fb)]))));
    await t.tap(find.byType(TextField).last);
    await t.pump();
    b.selection = const TextSelection.collapsed(offset: 6);
    await t.pump();
    expect(fb.hasFocus, isTrue);
    // the app goes away: the box keeps the cursor (round 89 took it away); Android closes the keyboard
    ResumeState.away(keyboardUp: true);
    await t.pump();
    expect(fb.hasFocus, isTrue);
    t.testTextInput.hide();
    // back in front
    ResumeState.back();
    await t.pump(const Duration(milliseconds: 1000));
    expect(fb.hasFocus, isTrue);
    expect(b.text, 'Sharma Plywood 12 pcs');
    expect(b.selection, const TextSelection.collapsed(offset: 6));
    expect(t.testTextInput.isVisible, isTrue);
  });

  testWidgets('app switch with no box being typed in: nothing is focused afterwards', (t) async {
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: TextField())));
    ResumeState.away(keyboardUp: false);
    ResumeState.back();
    await t.pump(const Duration(milliseconds: 1000));
    expect(t.testTextInput.isVisible, isFalse);
  });

  test('Insert Voucher: the same kind of entry, the picked date, taken once', () {
    expect(InsertVch.kindOf('Receipt'), 'receipt');
    expect(InsertVch.kindOf('Payment'), 'payment');
    expect(InsertVch.kindOf('Sale'), 'challan');
    expect(InsertVch.kindOf('Purchase'), 'purchase');
    expect(InsertVch.kindOf('Contra'), 'transfer');
    expect(InsertVch.kindOf('Expense'), 'general');
    expect(InsertVch.kindOf('General entry'), 'party');
    expect(InsertVch.kindOf('Opening'), '');
    final rows = <Map<String, dynamic>>[
      {'date': '2026-12-10', 'type': 'Sale'},
      {'date': '', 'type': ''}, // a continuation line
      {'date': '2026-12-05', 'type': 'Receipt'},
    ];
    expect(InsertVch.dateAt(rows, 1), '2026-12-10');
    expect(InsertVch.dateAt(rows, 2), '2026-12-05');
    InsertVch.arm('2026-12-05', party: 'p1');
    expect(InsertVch.take(), '2026-12-05');
    expect(InsertVch.takeParty(), 'p1');
    expect(InsertVch.take(), isNull); // only the first form takes it
  });

  testWidgets('Alt + I in a ledger list: the entry the cursor is on', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    final got = <int>[];
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Tbl(
            h: const ['Date', 'Type', 'Amount'],
            rows: [for (var i = 0; i < 4; i++) ['2026-12-1$i', 'Receipt', '${i + 1}00']],
            onRow: (_) {},
            onInsert: got.add,
          ),
        ),
      ),
    ));
    await t.pump(const Duration(milliseconds: 200));
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // round 152: the first ↓ picks the first entry
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyI);
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await t.pump();
    expect(got, [2]);
    debugDefaultTargetPlatformOverride = null;
  });
}
