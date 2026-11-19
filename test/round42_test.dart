// Round 42: one steady loader for a whole action, the statement title on one line, purchase Edit / Delete rights.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/ui/widgets.dart' show BusyOverlay, AppCard;

void main() {
  testWidgets('the loader stays on from the first write until the last refresh, with no gap', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Stack(children: [BusyOverlay()]))));
    Api.hold(); // the action starts (a write)
    await t.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('please wait'), findsOneWidget);
    Api.active.value++; // the reload GET starts…
    Api.release(); // …and the write is done
    await t.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('please wait'), findsOneWidget, reason: 'still on while the refresh runs');
    Api.active.value--; // the refresh is done
    await t.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('please wait'), findsOneWidget, reason: 'no flicker between calls');
    await t.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('please wait'), findsNothing);
    Api.release(); // never below zero
    expect(Api.busy.value, 0);
  });

  testWidgets('a long bank name is cut and the download button stays on the same line', (t) async {
    t.view.physicalSize = const Size(390, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AppCard(
          title: 'Account Statement · HDFC Bank - Raipur Main Branch Current Account No 50200012345678',
          oneLine: true,
          action: IconButton(onPressed: () {}, icon: const Icon(Icons.download)),
          child: const SizedBox(height: 10),
        ),
      ),
    ));
    expect(t.takeException(), isNull); // no overflow
    final title = t.getRect(find.textContaining('Account Statement'));
    final btn = t.getRect(find.byIcon(Icons.download));
    expect(btn.top < title.bottom && btn.bottom > title.top, true, reason: 'same line');
  });

  test('purchase Edit / Delete follow the Purchase ticks', () {
    final m = {'role': 'manager', 'perms': ['r45', 'e.purchase', 'v.purchase']};
    expect(canMod(m, 'purchase', 'e'), true);
    expect(canMod(m, 'purchase', 'd'), false);
    expect(canMod({'role': 'admin'}, 'purchase', 'd'), true);
  });
}
