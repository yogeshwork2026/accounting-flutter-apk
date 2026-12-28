// Round 61: "Capital – no bank change" / "Capital – no cash change" is offered every time in the opening balance
// pickers (Add and Edit, customer and supplier), and choosing it never touches Cash or a bank.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/pages/parties.dart';
import 'package:plywood_accounts/ui/widgets.dart' show Combo;

M book() => {
      'settings': [
        {
          'obDate': '2026-04-01',
          'banks': [
            {'id': 'B1', 'name': 'Central Bank', 'kind': 'Bank'},
          ],
        },
      ],
      'parties': <M>[],
      'vouchers': <M>[
        {'id': 'o1', 'type': 'Opening', 'dr': 'Cash', 'cr': 'Capital', 'amt': 50000.0, 'date': '2026-04-01', 'ob': 'Cash'},
        {'id': 'o2', 'type': 'Opening', 'dr': 'B1', 'cr': 'Capital', 'amt': 80000.0, 'date': '2026-04-01', 'ob': 'B1'},
      ],
      'challans': <M>[],
    };

M party(String type, {String gBank = '', String cBank = '', double g = 10000, double c = 4000, String side = 'Dr'}) => {
      'name': 'Test Party',
      'mobile': '9876543210',
      'address': 'Street 1',
      'group': 'Pandri',
      'loc': 'City',
      'type': type,
      'obG': g,
      'obGSide': side,
      'obGBank': gBank,
      'obC': c,
      'obCSide': side,
      'obCBank': cBank,
    };

Finder combo(List<String> cap) =>
    find.byWidgetPredicate((w) => w is Combo && w.o.any((x) => x is List && x.length > 1 && x[1] == cap[1]));

void main() {
  Api.bookView.value = 'all'; // round 91: these checks are of the GST + STP view (every entry, as before)
  for (final side in ['Dr', 'Cr']) {
    for (final type in ['Customer', 'Supplier']) {
      test('$type $side: Capital on add moves no Cash / bank; only the party and Capital', () {
        final d = book();
        final r = saveParty(d, party(type, gBank: 'Capital', cBank: 'Capital', side: side));
        final id = str(r['id']);
        expect(bal(d, 'Cash'), 50000);
        expect(bal(d, 'B1'), 80000);
        expect(getPartyOb(d, id, 'GST')['bank'], 'Capital');
        expect(getPartyOb(d, id, 'CASH')['bank'], 'Capital');
        expect(getPartyOb(d, id, 'GST')['side'], side);
        expect(asList(d['vouchers']).where((v) => v['cat'] == 'ob-via'), isEmpty);
      });
    }
  }

  test('Edit: bank / Cash → Capital gives the earlier money back; Capital → bank moves it', () {
    final d = book();
    final id = str(saveParty(d, party('Customer', gBank: 'B1', cBank: 'Cash'))['id']);
    expect(bal(d, 'B1'), 70000); // Dr: paid out of the bank
    expect(bal(d, 'Cash'), 46000);
    saveParty(d, {...party('Customer', gBank: 'Capital', cBank: 'Capital'), 'id': id});
    expect(bal(d, 'B1'), 80000);
    expect(bal(d, 'Cash'), 50000);
    expect(asList(d['vouchers']).where((v) => str(v['ob']).startsWith('P:')).length, 2);
    saveParty(d, {...party('Customer', gBank: 'B1', cBank: 'Capital'), 'id': id});
    expect(bal(d, 'B1'), 70000);
    expect(bal(d, 'Cash'), 50000);
  });

  Future<void> form(WidgetTester t, {M? init, String kind = 'Creditor'}) async {
    t.view.physicalSize = const Size(1200, 2600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: PartyForm(init: init, kind: kind, save: (_) {}))),
    ));
    await t.pump(const Duration(milliseconds: 100));
  }

  testWidgets('New Creditor: both pickers offer Capital (no saved capital needed)', (t) async {
    store.db = book();
    await form(t, init: {'obG': '5000', 'obC': '2000', 'type': 'Supplier'});
    // Received in (bank) – Cr side
    await t.tap(find.descendant(of: combo(CAP_BANK), matching: find.byType(TextField)));
    await t.pumpAndSettle();
    expect(find.text('Capital – no bank change'), findsWidgets);
    await t.tap(find.text('Capital – no bank change').last);
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: combo(CAP_CASH), matching: find.byType(TextField)));
    await t.pumpAndSettle();
    expect(find.text('Capital – no cash change'), findsWidgets);
    expect(find.text('STP'), findsWidgets);
  });

  testWidgets('Edit customer with no saved capital: cash picker still offers Capital; saving with it passes', (t) async {
    final d = book();
    store.db = d;
    final id = str(saveParty(d, party('Customer', gBank: 'B1', cBank: 'Cash', c: 0))['id']);
    M? saved;
    t.view.physicalSize = const Size(1200, 2600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final init = {...partiesOf(d).firstWhere((p) => p['id'] == id), 'obC': '3000', 'urp': true}; // round 169: no GSTIN → URP ticked
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: PartyForm(init: init, kind: 'Debtor', save: (f) => saved = f))),
    ));
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.descendant(of: combo(CAP_CASH), matching: find.byType(TextField)));
    await t.pumpAndSettle();
    expect(find.text('Capital – no cash change'), findsWidgets);
    await t.tap(find.text('Capital – no cash change').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Save changes'));
    await t.pumpAndSettle();
    expect(saved, isNotNull);
    expect(saved!['obCBank'], 'Capital');
  });
}
