// Round 41: IST times, the Challan product rows of the AI form, View / Edit / Delete rights, pinned Save row.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/pages/assistant.dart' show parseItemLines, itemLineText;
import 'package:plywood_accounts/ui/widgets.dart' show FootHost, PinnedFoot;

void main() {
  test('server times without a zone are UTC and show in IST', () {
    expect(istYmd('2026-11-17T20:00:00'), '2026-11-18'); // 8 pm UTC = 1:30 am IST next day
    expect(istTime('2026-11-17T05:30:00'), '11:00 am');
    expect(istTime('2026-11-17T05:30:00.000Z'), '11:00 am');
    expect(istTime('2026-11-17T11:00:00+05:30'), '11:00 am');
    expect(istYmd('2026-11-17'), '2026-11-17'); // a plain date stays as it is
    expect(now().endsWith('Z'), true);
  });

  test('Challan items: one row per product with qty and rate', () {
    final l = parseItemLines('19mm Board x 5 @ 1800; Fevicol 5kg x 10');
    expect(l.length, 2);
    expect(l[0]['product'], '19mm Board');
    expect(l[0]['qty'], '5');
    expect(l[0]['rate'], '1800');
    expect(l[1]['rate'] ?? '', '');
    expect(itemLineText(l[0]), '19mm Board x 5 @ 1800');
  });

  test('round 45: Edit and Delete are separate ticks', () {
    final m = {'role': 'manager', 'perms': ['r45', 'e.expense', 'v.expense']};
    expect(canMod(m, 'expense', 'e'), true);
    expect(canMod(m, 'expense', 'd'), false);
    expect(canMod({'role': 'admin'}, 'expense', 'd'), true);
  });

  test('GST bill + Cash part always add up to the challan total; the party is charged both', () {
    final c = {'id': 'C1', 'no': 'GST-1', 'bill': 'GST', 'inc': true, 'status': 'Approved', 'party': 'A', 'items': [{'pid': 'P1', 'qty': 8, 'rate': 763 / 1.18, 'gst': 18}]};
    final full = calc(c).total;
    final split = calc({...c, 'stp': 853});
    expect(r2(split.total + split.stp), full);
    expect(split.stp, 853);
    expect(billAmt({...c, 'stp': 853}, 'CASH'), 853);
    expect(billAmt({...c, 'stp': 853}, 'GST'), r2(full - 853));
    expect(calc({...c, 'bill': 'CASH', 'stp': 853}).stp, 0); // a Cash challan has no cash part
  });

  testWidgets('a pinned Save row shows under the scrolling part of a pop-up', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FootHost(
          build: (_, bar) => Column(children: [
            Expanded(child: SingleChildScrollView(child: Column(children: [const SizedBox(height: 2000), PinnedFoot(child: ElevatedButton(onPressed: () {}, child: const Text('Save')))]))),
            bar,
          ]),
        ),
      ),
    ));
    await t.pump();
    expect(find.text('Save'), findsOneWidget);
    expect(t.getRect(find.text('Save')).bottom <= 600, true); // in sight without scrolling
  });
}
