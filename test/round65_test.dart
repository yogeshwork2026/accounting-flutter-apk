// Round 65: the desktop (Windows / Linux) list layout – page numbers, the Action column first with icons and the name
// on hover, the two-row list top, the sideways scrollbar – and that the phone / Android layout did not change.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/core/logic.dart' show sno, snoOffset, stockQty, stockQtyFast, gdOf;
import 'package:plywood_accounts/pages/approvals.dart' show ApprovalDetail, approvalLines;
import 'package:plywood_accounts/pages/common.dart' show gmailComposeUrl, gmailShareOn;
import 'package:plywood_accounts/ui/theme.dart' show desktopApp;
import 'package:plywood_accounts/ui/widgets.dart';

Widget host(Widget w, {double width = 1300}) => MaterialApp(
      navigatorKey: navKey,
      home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: width, child: w))),
    );

Tbl table(List<String> log) => Tbl(
      h: const ['S No', 'No', 'Party', 'Total', ''],
      rows: [
        [
          '01',
          'CH-1',
          'Bhagwati Traders',
          '₹1,000',
          Wrap(children: [
            Btn('Edit', icon: 'Pencil', sm: true, onTap: () => log.add('edit')),
            Btn.bad('Delete', icon: 'Trash', sm: true, tip: 'Delete this challan', onTap: () => log.add('delete')),
            Btn('Approve', sm: true, onTap: () => log.add('approve')), // no icon: one is picked from its name
          ]),
        ],
      ],
    );

Future<void> desk(WidgetTester t) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  await t.binding.setSurfaceSize(const Size(1400, 900));
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  testWidgets('desktop: Action column right after S No, icons only, name on hover, every icon works', (t) async {
    await desk(t);
    final log = <String>[];
    await t.pumpWidget(host(table(log)));
    expect(desktopApp, isTrue);
    final heads = t.widgetList<Text>(find.textContaining(RegExp(r'^(S NO|ACTION|NO|PARTY|TOTAL)$'))).map((x) => x.data).toList();
    expect(heads, ['S NO', 'ACTION', 'NO', 'PARTY', 'TOTAL']);
    expect(find.text('Edit'), findsNothing, reason: 'no text labels');
    expect(find.text('Delete'), findsNothing);
    expect(find.byWidgetPredicate((w) => w is Tooltip && w.message == 'Edit'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Tooltip && w.message == 'Delete – Delete this challan'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is Tooltip && w.message == 'Approve'), findsOneWidget);
    await t.tap(find.byWidgetPredicate((w) => w is Tooltip && w.message == 'Edit'));
    await t.tap(find.byWidgetPredicate((w) => w is Tooltip && w.message == 'Approve'));
    expect(log, ['edit', 'approve']);
    await t.binding.setSurfaceSize(null);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Android: the table is exactly as before (actions last, with their names)', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await t.binding.setSurfaceSize(const Size(1400, 900));
    await t.pumpWidget(host(table([])));
    expect(desktopApp, isFalse);
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('ACTION'), findsNothing);
    await t.binding.setSurfaceSize(null);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop: page numbers with Previous / Next; the phone keeps loading more as it scrolls', (t) async {
    await desk(t);
    final asked = <int>[];
    await t.pumpWidget(host(Pager(page: 2, pages: 5, total: 48, onPage: asked.add)));
    expect(find.text('Next ›'), findsOneWidget);
    expect(find.text('‹ Previous'), findsOneWidget);
    for (final n in ['1', '2', '3', '4', '5']) {
      expect(find.text(n), findsOneWidget);
    }
    await t.tap(find.text('3'));
    await t.tap(find.text('Next ›'));
    await t.tap(find.text('‹ Previous'));
    expect(asked, [3, 3, 1]);
    expect(scrollPaging, isFalse);
    // S No goes on from the pages before (10 a page: the 1st row of page 3 is 21)
    snoOffset = (page, ps) => scrollPaging ? 0 : (page - 1) * ps;
    expect(sno(0, 3, 10), '21');

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await t.binding.setSurfaceSize(const Size(400, 800));
    await t.pumpWidget(host(Pager(page: 1, pages: 5, total: 48, onPage: (_) {}), width: 400));
    await t.pump();
    expect(find.text('Next ›'), findsNothing);
    expect(scrollPaging, isTrue);
    expect(sno(0, 3, 10), '01', reason: 'the phone keeps every page under the other');
    await t.binding.setSurfaceSize(null);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop: a wide table shows its sideways scrollbar', (t) async {
    await desk(t);
    await t.pumpWidget(host(
      Tbl(h: [for (var j = 0; j < 14; j++) 'Column number $j'], rows: [
        [for (var j = 0; j < 14; j++) 'A fairly long value $j'],
      ]),
      width: 700,
    ));
    await t.pump();
    final bar = t.widget<Scrollbar>(find.descendant(of: find.byType(HScroll), matching: find.byType(Scrollbar)).first);
    expect(bar.thumbVisibility, isTrue);
    await t.binding.setSurfaceSize(null);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop list top: row 1 tabs · Share icon · PDF, row 2 Search · period · New', (t) async {
    await desk(t);
    final did = <String>[];
    await t.pumpWidget(host(Builder(
      builder: (ctx) => Column(
        children: listTop(
          ctx,
          filter: FilterBar(
            v: const {'from': '', 'to': '', 'party': ''},
            c: (_) {},
            filterFirst: true,
            lead: Seg(v: '', c: (_) {}, o: const [
              ['', 'All'],
              ['GST', 'Tax'],
              ['CASH', 'Cash'],
            ]),
            children: [Btn('Share', icon: 'Share2', onTap: () => did.add('share'))],
          ),
          search: const SizedBox(height: 36, child: Placeholder()),
          buttons: [sqBtn('Download', 'Download the filtered list as a PDF', () => did.add('pdf'))],
          onNew: () => did.add('new'),
          newLabel: 'New challan',
        ),
      ),
    )));
    expect(find.byType(DeskBar), findsOneWidget);
    expect(find.byType(FilterBar), findsNothing);
    expect(find.text('Tax'), findsOneWidget);
    expect(find.text('Share'), findsNothing, reason: 'Share is an icon');
    expect(find.text('PDF'), findsOneWidget);
    expect(find.text('New challan'), findsOneWidget);
    await t.tap(find.text('PDF'));
    await t.tap(find.text('New challan'));
    await t.tap(find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').startsWith('Share')));
    expect(did, ['pdf', 'new', 'share']);
    await t.binding.setSurfaceSize(null);
    debugDefaultTargetPlatformOverride = null;
  });

  test('Gmail compose address has the subject and body; Share uses Gmail only on the Windows / Linux app', () {
    final u = Uri.parse(gmailComposeUrl(subject: 'Challan CH-12', body: 'Hello,\nPlease find attached CH-12.pdf'));
    expect(u.host, 'mail.google.com');
    expect(u.queryParameters['view'], 'cm');
    expect(u.queryParameters['su'], 'Challan CH-12');
    expect(u.queryParameters['body'], contains('CH-12.pdf'));
    expect(gmailShareOn, isFalse, reason: 'tests run as Android: the phone keeps its share sheet');
  });

  test('Godowns: the fast stock count gives the same figures as the full scan (the Settings hang)', () {
    final db = <String, dynamic>{
      'settings': [
        {
          'godowns': [
            {'id': 'G1', 'name': 'Main'},
            {'id': 'G2', 'name': 'Urla'},
          ],
        },
      ],
      'products': [for (var i = 0; i < 30; i++) {'id': 'p$i', 'name': 'P$i', 'unit': 'Pcs'}],
      'purchases': [
        for (var i = 0; i < 30; i++) {'id': 'b$i', 'pid': 'p$i', 'qty': 10 + i, 'gd': i.isEven ? 'G1' : 'G2'},
        {'id': 'bx', 'pid': 'p1', 'qty': 5}, // no godown: the first one
        {'id': 'by', 'pid': 'p2', 'qty': 99, 'pend': true}, // waiting: not in stock
      ],
      'challans': [
        {
          'id': 'c1',
          'status': 'Completed',
          'items': [
            {'pid': 'p0', 'qty': 10, 'gd': 'G1'},
            {'pid': 'p3', 'qty': 4, 'gd': 'G2'},
          ],
        },
      ],
      'vouchers': [],
    };
    expect(gdOf(db, {'pid': 'x'}), 'G1');
    for (final p in db['products'] as List) {
      for (final g in ['G1', 'G2', null]) {
        expect(stockQtyFast(db, p['id'], g), stockQty(db, p['id'], g), reason: '${p['id']} $g');
      }
    }
  });

  testWidgets('Approvals: View shows the whole request – fields, products, who sent and decided it', (t) async {
    store.db = {
      'settings': [
        {
          'godowns': [
            {'id': 'G1', 'name': 'Main godown'},
          ],
        },
      ],
      'parties': [
        {'id': 'pa', 'name': 'Bhagwati Traders', 'type': 'Customer'},
      ],
      'products': [
        {'id': 'p1', 'name': '18mm BWP Ply', 'unit': 'Sheet'},
      ],
      'challans': [],
      'purchases': [],
      'vouchers': [],
    };
    await t.binding.setSurfaceSize(const Size(1000, 1400));
    final d = {
      'batch': 'b1',
      'status': 'Rejected',
      'module': 'challan',
      'label': 'Challan',
      'action': 'add',
      'summary': 'New challan · Bhagwati Traders · ₹2,000',
      'amount': 2000,
      'by': 'Ravi',
      'at': '2026-11-20T10:00:00.000Z',
      'decidedBy': 'Admin',
      'decidedAt': '2026-11-20T11:00:00.000Z',
      'note': 'Wrong rate',
      'parts': [
        {
          'seq': 0,
          'module': 'challan',
          'action': 'add',
          'summary': 'New challan · Bhagwati Traders',
          'status': 'Rejected',
          'data': {
            'date': '2026-11-20',
            'party': 'pa',
            'bill': 'GST',
            'nar': 'urgent',
            'items': [
              {'pid': 'p1', 'qty': 4, 'rate': 500, 'gd': 'G1', 'gst': 18},
            ],
          },
        },
      ],
    };
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: ApprovalDetail(d: d)))));
    for (final x in ['Ravi', 'Wrong rate', 'Bhagwati Traders', 'Tax Challan', '18mm BWP Ply', 'Main godown', 'urgent', 'Nothing of it was saved in the books.']) {
      expect(find.textContaining(x), findsWidgets, reason: x);
    }
    expect(find.textContaining('Admin'), findsWidgets);
    // a voucher request uses the same lines as its own Pending tab
    final lines = approvalLines('receipt', {'type': 'Receipt', 'date': '2026-11-20', 'cr': 'P:pa', 'dr': 'Cash', 'amt': 750, 'bill': 'CASH'});
    expect(lines.map((x) => x[0]), containsAll(['Date', 'Received from', 'Received in', 'Amount']));
    await t.binding.setSurfaceSize(null);
  });
}
