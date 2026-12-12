// Round 121: on the Dashboard's Filters sheet (phone), switching GST ⇄ GST + STP closes the sheet.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/app/shell.dart' show BookModeMenu;
import 'package:plywood_accounts/core/api.dart' show Api;

void main() {
  testWidgets('picking the other view on the Filters sheet closes the sheet; the same view keeps it open', (t) async {
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    Api.bookView.value = 'all';
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            // round 124: the Filters title lives in a pop-up (sheet on a phone, dialog on desktop) – only that is closed
            onPressed: () => showModalBottomSheet<void>(
              context: ctx,
              builder: (_) => const SizedBox(height: 300, child: Align(alignment: Alignment.topLeft, child: BookModeMenu(beside: true, child: Text('Filters')))),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    // the view that is open: the sheet stays
    await t.tap(find.text('Filters'));
    await t.pumpAndSettle();
    await t.tap(find.text('GST + STP'));
    await t.pumpAndSettle();
    expect(find.text('Filters'), findsOneWidget);
    // the other view: the sheet closes
    await t.tap(find.text('Filters'));
    await t.pumpAndSettle();
    await t.tap(find.text('GST'));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Filters'), findsNothing);
    await t.pump(const Duration(minutes: 2)); // the switch's own call to the server (none in a test) runs out
    Api.bookView.value = 'gst';
  });
}
