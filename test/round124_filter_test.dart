// Round 124: on the Dashboard's Filters sheet (phone), switching GST ⇄ GST + STP closes the sheet at once – in BOTH
// directions. Round 121 used maybePop, which pops a moment later; GST → GST + STP opens the password step first, so
// the pop found another sheet on top and did nothing: the Filters sheet stayed open.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/app/shell.dart' show BookModeMenu, StpGuard;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart' show M;
import 'package:plywood_accounts/ui/widgets.dart';

Widget host(Widget w) => MaterialApp(
      navigatorKey: navKey,
      home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: 360, child: w))),
    );

Future<void> openFilters(WidgetTester t) async {
  await t.tap(find.byTooltip('Filters').first);
  await t.pumpAndSettle();
  expect(find.text('Period'), findsOneWidget, reason: 'the Filters sheet is open');
  await t.tap(find.text('Filters').last);
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() => StpGuard.install());

  testWidgets('GST → GST + STP: the Filters sheet closes at once and the password step shows', (t) async {
    t.view.physicalSize = const Size(360 * 3, 760 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1', 'username': 'admin'};
    Api.bookView.value = 'gst';
    M v = {'from': '', 'to': '', 'party': ''};
    await t.pumpWidget(host(FilterBar(v: v, c: (x) => v = x, parties: const [], modeMenu: true)));
    await openFilters(t);
    await t.tap(find.text('GST + STP'));
    await t.pumpAndSettle();
    expect(find.text('Period'), findsNothing, reason: 'the Filters sheet must be closed (it stayed open in round 121–123)');
    expect(find.text('Password'), findsOneWidget, reason: 'the GST + STP password step is shown');
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(navKey.currentState!.canPop(), isFalse, reason: 'nothing is left open');
  });

  testWidgets('GST + STP → GST: the Filters sheet closes at once', (t) async {
    t.view.physicalSize = const Size(360 * 3, 760 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1', 'username': 'admin'};
    Api.bookView.value = 'all';
    M v = {'from': '', 'to': '', 'party': ''};
    await t.pumpWidget(host(FilterBar(v: v, c: (x) => v = x, parties: const [], modeMenu: true)));
    await openFilters(t);
    await t.tap(find.text('GST'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Period'), findsNothing, reason: 'the Filters sheet must be closed');
    await t.pump(const Duration(minutes: 2)); // the switch's own call to the server (none in a test) runs out
    Api.bookView.value = 'gst';
  });

  testWidgets('the view that is already on: the sheet stays open', (t) async {
    t.view.physicalSize = const Size(360 * 3, 760 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1', 'username': 'admin'};
    Api.bookView.value = 'gst';
    M v = {'from': '', 'to': '', 'party': ''};
    await t.pumpWidget(host(FilterBar(v: v, c: (x) => v = x, parties: const [], modeMenu: true)));
    await openFilters(t);
    await t.tap(find.text('GST'));
    await t.pumpAndSettle();
    expect(find.text('Period'), findsOneWidget);
    expect(find.byType(BookModeMenu), findsOneWidget);
  });
}
