// Round 169 (party management): one GSTIN may be on several parties; URP only when ticked; no Account Name = no account
// picked by itself (Party form, Receipt, Payment).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart' show partyUrp;
import 'package:plywood_accounts/pages/parties.dart' show PartyForm;
import 'package:plywood_accounts/pages/payments.dart' show partyDefaultAcct;
import 'round106_test.dart' as r106;

const gstin = '27AAPFU0939F1ZV'; // Greenply's GSTIN in round 106's book

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a GSTIN that another party has can be saved again (no "already used")', (t) async {
    M? saved;
    await r106.open(t, PartyForm(kind: 'Creditor', init: const {'group': 'Pandri'}, save: (f) => saved = f));
    final st = t.state(find.byType(PartyForm)) as dynamic;
    st.s('name', 'Greenply Branch');
    st.s('mobile', '9876543210');
    st.s('address', 'GE Road');
    st.f['gst'] = gstin; // set directly: no GST lookup in this test
    await t.pump();
    expect(find.textContaining('already used'), findsNothing);
    st.onSave();
    await t.pump();
    expect(saved, isNotNull);
    expect(saved!['gst'], gstin);
    expect(saved!['urp'], isFalse);
  });

  testWidgets('a saved party with no GST number and URP not ticked opens unticked and needs a GST number or the tick', (t) async {
    M? saved;
    await r106.open(t, PartyForm(kind: 'Debtor', init: const {'id': 'a', 'name': 'Sharma Traders', 'gst': '', 'urp': false, 'group': 'Pandri', 'mobile': '9876543210', 'address': 'Station Road'}, save: (f) => saved = f));
    expect(find.text('URP'), findsNothing);
    final st = t.state(find.byType(PartyForm)) as dynamic;
    st.onSave();
    await t.pump();
    expect(saved, isNull);
    expect(find.text('Enter the GST number, or tick URP (Unregistered Person)'), findsOneWidget);
    await t.pump(const Duration(seconds: 5)); // the "Please fill all required fields" note goes away
    await t.tap(find.byKey(const ValueKey('partyUrp')));
    await t.pump();
    st.onSave();
    await t.pump();
    expect(saved, isNotNull);
    expect(saved!['urp'], isTrue);
  });

  testWidgets('a party saved with URP ticked opens ticked', (t) async {
    await r106.open(t, PartyForm(kind: 'Debtor', init: const {'id': 'a', 'name': 'Sharma Traders', 'gst': '', 'urp': true, 'group': 'Pandri'}, save: (_) {}));
    expect(find.text('URP'), findsOneWidget);
  });

  testWidgets('Account Name: nothing picked by itself, saved empty', (t) async {
    M? saved;
    await r106.open(t, PartyForm(kind: 'Debtor', init: const {'group': 'Pandri'}, save: (f) => saved = f));
    expect(find.text('Not set – select an account'), findsOneWidget);
    final st = t.state(find.byType(PartyForm)) as dynamic;
    st.s('name', 'New Party');
    st.s('mobile', '9876543210');
    st.s('address', 'Main Road');
    st.f['urp'] = true;
    st.onSave();
    await t.pump();
    expect(saved!['account'], '');
  });

  test('Receipt / Payment: the account follows the Account Name; none when it is not set', () {
    Api.bookView.value = 'all'; // GST + STP (the GST-only view has only the GST account)
    store.db = {
      ...r106.book(),
      'parties': [
        {'id': 'n', 'name': 'No Account', 'type': 'Customer', 'gst': ''},
        {'id': 'g', 'name': 'Gst Account', 'type': 'Customer', 'gst': '', 'account': 'GST'},
        {'id': 's', 'name': 'Stp Account', 'type': 'Customer', 'gst': '', 'account': 'STP'},
      ],
    };
    expect(partyDefaultAcct(store.db!, 'n'), '');
    expect(partyDefaultAcct(store.db!, 'g'), 'GST');
    expect(partyDefaultAcct(store.db!, 's'), 'CASH');
    expect(partyDefaultAcct(store.db!, ''), '');
    Api.bookView.value = 'gst';
    expect(partyDefaultAcct(store.db!, 'n'), 'GST', reason: 'GST-only view: only the GST account exists');
  });

  test('URP only when ticked', () {
    expect(partyUrp({'gst': '', 'urp': true}), isTrue);
    expect(partyUrp({'gst': ''}), isFalse);
  });
}
