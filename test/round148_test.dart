// Round 148 (desktop app): WhatsApp share address, bank account numbers in dropdowns, Ctrl + Tab through a page's
// tabs, F2-style period focus on the filter bar, ← / → scrolling a wide list, and the Action column keeping its size.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/pages/common.dart' show whatsappWebUrl, whatsappAppUrl, waPhone;
import 'package:plywood_accounts/ui/focus_guard.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

Future<void> desk(WidgetTester t, Widget w, {Size size = const Size(1300, 900)}) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);
  FocusGuard.install();
  addTearDown(FocusGuard.uninstall);
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: w)));
  await t.pump();
  await t.pump();
}

void main() {
  test('WhatsApp addresses: web first, the app as the fallback; Indian numbers get 91', () {
    expect(waPhone('98765 43210'), '919876543210');
    expect(waPhone('09876543210'), '919876543210');
    expect(waPhone('12'), '');
    final w = Uri.parse(whatsappWebUrl(phone: '9876543210', text: 'Bill CH-1'));
    expect(w.host, 'web.whatsapp.com');
    expect(w.path, '/send');
    expect(w.queryParameters['phone'], '919876543210');
    expect(w.queryParameters['text'], 'Bill CH-1');
    expect(Uri.parse(whatsappWebUrl(text: 'x')).queryParameters.containsKey('phone'), isFalse);
    expect(whatsappAppUrl(text: 'a b'), 'whatsapp://send?text=a%20b');
  });

  test('a bank in a dropdown shows its account number; STP and other accounts as before', () {
    final db = <String, dynamic>{
      'settings': [
        {
          'banks': [
            {'id': 'b1', 'name': 'Bank - HDFC Bank', 'kind': 'Bank', 'accountNo': '50100012345678'},
            {'id': 'b2', 'name': 'ICICI OD', 'kind': 'OD', 'accountNo': ''},
          ],
        },
      ],
    };
    expect(accOpt(db, 'b1'), 'HDFC Bank · A/c 50100012345678');
    expect(acc(db, 'b1'), 'HDFC Bank', reason: 'ledgers and prints keep the plain name');
    expect(accOpt(db, 'b2'), 'ICICI OD');
    expect(accOpt(db, 'Cash'), acc(db, 'Cash'));
  });

  testWidgets('Ctrl + Tab / Ctrl + Shift + Tab: the next / previous tab of the page, round and round', (t) async {
    var tab = 'pending';
    await desk(
      t,
      StatefulBuilder(
        builder: (ctx, set) => TabsBar(
          v: tab,
          c: (v) => set(() => tab = v),
          o: const [['pending', 'Pending'], ['approved', 'Approved'], ['all', 'All'], ['deleted', 'Deleted']],
        ),
      ),
    );
    final seen = <String>[];
    for (var n = 0; n < 4; n++) {
      expect(TabsBar.keyStep(1), isTrue);
      await t.pump();
      seen.add(tab);
    }
    expect(seen, ['approved', 'all', 'deleted', 'pending']);
    TabsBar.keyStep(-1);
    await t.pump();
    expect(tab, 'deleted');
  });

  // (the period filter's keys changed in round 149 – see round149_test)

  testWidgets('the Action column keeps full-size buttons next to a long column', (t) async {
    await desk(
      t,
      SingleChildScrollView(
        child: Tbl(
          h: const ['S No', 'Date', 'From → To', 'Narration', 'Amount', ''],
          rows: [
            for (var i = 0; i < 3; i++)
              [
                '0${i + 1}',
                '20 Dec 2026',
                'Kotak Mahindra Bank Ltd. Current Account → ICICIBANK OD ACCOUNT, a very long transfer line ' * 3,
                'Transfer',
                '₹44,000.00',
                Wrap(spacing: 6, children: [
                  for (final l in const ['Details', 'Print', 'Share', 'Edit', 'Delete']) Btn(l, sm: true, onTap: () {}),
                ]),
              ],
          ],
        ),
      ),
      size: const Size(1073, 700),
    );
    final eye = find.byWidgetPredicate((w) => w is Container && w.constraints?.maxWidth == 28 && w.constraints?.maxHeight == 28);
    expect(eye, findsWidgets);
    final r = t.getRect(eye.first);
    expect(r.width, greaterThan(24), reason: 'the icons are not squeezed (they were a few pixels wide)');
  });
  // (← / → in a list move through the columns since round 149 – see round149_test)
}
