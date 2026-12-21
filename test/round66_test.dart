// Round 66: Dashboard From / To on one line (desktop), page numbers on whole lists and the "Show N" limit (desktop),
// and the phone's Approvals tabs sharing the whole row.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/logic.dart' show sno, snoOffset;
import 'package:plywood_accounts/ui/theme.dart' show desktopApp;
import 'package:plywood_accounts/ui/widgets.dart';
import 'package:plywood_accounts/pages/daybook.dart' show DayBookPage;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;

Widget host(Widget w, {double width = 1300}) => MaterialApp(
      navigatorKey: navKey,
      home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: width, child: w))),
    );

Future<void> desk(WidgetTester t, [Size s = const Size(1400, 900)]) async {
  debugDefaultTargetPlatformOverride = TargetPlatform.linux;
  await t.binding.setSurfaceSize(s);
}

Future<void> done(WidgetTester t) async {
  await t.binding.setSurfaceSize(null);
  debugDefaultTargetPlatformOverride = null;
}

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);
  dayBookTests();

  testWidgets('desktop Dashboard: From and To dates stay on ONE line, in smaller boxes', (t) async {
    for (final w in [800.0, 1050.0, 1300.0, 1500.0]) {
      await desk(t, Size(w + 100, 900));
      final v = {'from': '2026-11-01', 'to': '2026-11-30', 'party': ''};
      await t.pumpWidget(host(FilterBar(v: v, c: (_) {}, parties: const [], children: const [], compactDates: true), width: w));
      await t.pump();
      expect(find.byKey(const ValueKey('dash-dates')), findsOneWidget);
      final boxes = t.widgetList<DateBox>(find.byType(DateBox)).toList();
      expect(boxes.length, 2);
      expect(boxes.every((b) => b.compact && (b.width ?? 999) <= 110), isTrue);
      final y1 = t.getTopLeft(find.byType(DateBox).at(0)).dy, y2 = t.getTopLeft(find.byType(DateBox).at(1)).dy;
      expect(y1, y2, reason: 'From and To on the same line at width $w');
      if (w >= 1300) expect(y1, lessThan(20), reason: 'a wide window: period, From, To and Party all on the first row');
      expect(t.takeException(), isNull);
    }
    await done(t);
  });

  testWidgets('other pages keep their date boxes as before', (t) async {
    await desk(t);
    await t.pumpWidget(host(FilterBar(v: const {'from': '', 'to': '', 'party': ''}, c: (_) {}, children: const [])));
    expect(find.byKey(const ValueKey('dash-dates')), findsNothing);
    expect(t.widgetList<DateBox>(find.byType(DateBox)).every((b) => !b.compact && b.width == 128), isTrue);
    await done(t);
  });

  testWidgets('desktop: a whole list (pageRows) shows one page, S No goes on, a row tap opens the right row', (t) async {
    await desk(t);
    snoOffset = (page, ps) => 0; // the table's own rows carry their S No
    final tapped = <int>[];
    var size = 10;
    Pager.globalSize = () => size;
    Pager.setGlobalSize = (n) => size = n;
    Widget tbl() => Tbl(
          pageRows: true,
          h: const ['S No', 'Party', 'Amount'],
          onRow: tapped.add,
          rows: [for (var i = 0; i < 23; i++) [sno(i), 'Party ${i + 1}', 'Rs ${i + 1}']],
        );
    await t.pumpWidget(host(tbl()));
    expect(find.text('Party 1'), findsOneWidget);
    expect(find.text('Party 10'), findsOneWidget);
    expect(find.text('Party 11'), findsNothing);
    expect(find.text('23 records · page 1 / 3'), findsOneWidget);
    expect(find.text('Show '), findsOneWidget, reason: 'the data limit can be picked');
    await t.tap(find.text('»'));
    await t.pumpAndSettle();
    expect(find.text('Party 21'), findsOneWidget);
    expect(find.text('Party 23'), findsOneWidget);
    expect(find.text('Party 20'), findsNothing);
    expect(find.text('21'), findsOneWidget, reason: 'S No 21 on page 3');
    // round 151: a double click opens (one click picks)
    await t.tap(find.text('Party 22'));
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.text('Party 22'));
    await t.pump(const Duration(milliseconds: 400));
    expect(tapped, [21], reason: 'the 22nd row (index 21) is opened, not the 2nd');
    await t.tap(find.text('‹ Previous'));
    await t.pumpAndSettle();
    expect(find.text('Party 11'), findsOneWidget);
    // a limit of 25: one page
    size = 25;
    await t.pumpWidget(host(Container(key: const ValueKey('x'), child: tbl())));
    await t.pumpAndSettle();
    expect(find.text('Party 23'), findsOneWidget);
    expect(find.text('23 records · page 1 / 1'), findsOneWidget);
    Pager.globalSize = () => 10;
    await done(t);
  });

  testWidgets('phone: a whole list still shows every row (no page numbers)', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await t.binding.setSurfaceSize(const Size(1400, 900));
    await t.pumpWidget(host(Tbl(pageRows: true, h: const ['S No', 'Party'], rows: [for (var i = 0; i < 23; i++) [sno(i), 'Party ${i + 1}']])));
    expect(desktopApp, isFalse);
    expect(find.text('Party 23'), findsOneWidget);
    expect(find.text('Next ›'), findsNothing);
    await done(t);
  });

  testWidgets('desktop: every Pager offers the "Show N" limit; a new limit goes back to page 1', (t) async {
    await desk(t);
    final pages = <int>[], sizes = <int>[];
    await t.pumpWidget(host(Pager(page: 3, pages: 5, total: 48, noLen: true, size: 10, onSize: sizes.add, onPage: pages.add)));
    expect(find.text('Show '), findsOneWidget);
    await t.tap(find.text('10').first);
    await t.pumpAndSettle();
    await t.tap(find.text('25').last);
    await t.pumpAndSettle();
    expect(sizes, [25]);
    expect(pages, [1]);
    await done(t);
  });

  testWidgets('phone Approvals tabs: the four tabs share the whole row evenly, no space at the right', (t) async {
    for (final w in [320.0, 360.0, 412.0]) {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await t.binding.setSurfaceSize(Size(w, 800));
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Seg(key: const ValueKey('seg'), v: 'Pending', c: (_) {}, fill: true, o: const [
                ['Pending', 'Waiting'],
                ['Approved', 'Approved'],
                ['Rejected', 'Rejected'],
                ['all', 'All'],
              ]),
            ]),
          ),
        ),
      ));
      expect(t.takeException(), isNull);
      final seg = t.getRect(find.byKey(const ValueKey('seg')));
      expect(seg.width, closeTo(w - 24, 0.5), reason: 'the tabs take the full row at $w');
      final cells = [for (final l in ['Waiting', 'Approved', 'Rejected', 'All']) t.getRect(find.ancestor(of: find.text(l), matching: find.byType(Hover)).first)];
      for (final c in cells) {
        expect(c.width, closeTo(cells.first.width, 1), reason: 'even widths at $w');
      }
      expect(seg.right - cells.last.right, lessThan(5), reason: 'no blank space on the right at $w');
      expect(cells.map((c) => c.top).toSet().length, 1);
    }
    await done(t);
  });
}

// Day Book (desktop): only the Year dropdown (no "Year" label), no Entries / Receipts / Sales / General entries cards,
// and the dates of the month in two rows lined up in the same columns
void dayBookTests() {
  testWidgets('desktop Day Book layout', (t) async {
    await desk(t, const Size(1500, 1000));
    await t.pumpWidget(MaterialApp(navigatorKey: navKey, home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 1250, child: DayBookPage(const PageArgs()))))));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('db-year')), findsOneWidget);
    expect(find.text('Year'), findsNothing, reason: 'no separate Year label');
    expect(find.byType(StatStrip), findsNothing, reason: 'the four cards are gone on desktop');
    // this month is picked by default: its dates in two rows
    final d1 = t.getCenter(find.text('2').last), d16 = t.getCenter(find.text('15').last), d17 = t.getCenter(find.text('17').last); // November: 1–15 and 16–30
    expect(d1.dy, d16.dy, reason: 'the first half of the month on the first row');
    expect(d17.dy, greaterThan(d1.dy), reason: 'the second half on the second row');
    expect(d17.dx, closeTo(d1.dx, 1), reason: 'the rows line up column by column');
    final seg = t.getCenter(find.byType(Seg).first).dy, yr = t.getCenter(find.byKey(const ValueKey('db-year'))).dy;
    expect((seg - yr).abs(), lessThan(4), reason: 'the Year dropdown sits on the filter row');
    expect(t.takeException(), isNull);
    await done(t);
  });
}
