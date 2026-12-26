// Round 167: party ledger custom dates survive the calendar; auto permission modules for uncovered pages; order message
// Copy keeps the text exactly; Settings tabs all visible on a phone.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/pages/order_chat.dart' show copyTextOf;
import 'round156_test.dart' as r156;

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'a1'};
    store.db = r156.book();
    store.full = true;
    stpHidden = () => false;
  });

  test('every menu page with no module gets one by itself (Users › Permissions and Super Admin)', () {
    final auto = autoPages();
    expect(auto, containsAll(['Party-Wise Product Rates', 'Activity Log', 'Capital']));
    expect(auto, isNot(contains('Users')), reason: 'Admin-only page');
    expect(auto, isNot(contains('Challans')), reason: 'covered by Challan');
    expect(pageModKey('Party-Wise Product Rates'), 'pg_party_wise_product_rates');
    expect(permModules.length, R45_MODULES.length + auto.length);
    // a Manager sees such a page only with its View tick
    final m = {'role': 'manager', 'perms': ['r45', 'r84', 'v.challan']};
    expect(pagesOf(m).contains('Party-Wise Product Rates'), isFalse);
    expect(pagesOf({...m, 'perms': ['r45', 'r84', 'v.challan', 'v.pg_party_wise_product_rates']}).contains('Party-Wise Product Rates'), isTrue);
    // the Super Admin's list gets the pages the server does not list
    final cat = autoCatalogModules([
      {'key': 'challan', 'pages': ['Challans']},
    ]);
    expect(cat.map((x) => x['label']), contains('Party-Wise Product Rates'));
    expect(cat.map((x) => x['label']), isNot(contains('Challans')));
    // turned off by the Super Admin → hidden even for the Admin
    final a = {'role': 'admin', 'modules': {'mode': 'custom', 'off': ['pg_capital']}};
    expect(pagesOf(a).contains('Capital'), isFalse);
    expect(pagesOf({'role': 'admin'}).contains('Capital'), isTrue);
  });

  test('Copy: the message text exactly as written; a photo message: its caption', () {
    const t = 'Yogesh Pandya\n\n6562 - 03\n  1409 SHN 07 pc';
    expect(copyTextOf({'text': t}), t);
    expect(copyTextOf({'text': '', 'file': {'caption': 'bilty'}, 'photos': [{'caption': 'second'}]}), 'bilty\nsecond');
    expect(copyTextOf({'text': ''}), '');
  });

  testWidgets('Copy puts the text on the clipboard', (t) async {
    String? got;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'Clipboard.setData') got = (c.arguments as Map)['text'] as String?;
      return null;
    });
    await Clipboard.setData(ClipboardData(text: copyTextOf({'text': 'a\n b'})));
    expect(got, 'a\n b');
  });
}
