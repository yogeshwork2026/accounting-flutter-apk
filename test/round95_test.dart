// Round 95: no GST / GST + STP label anywhere; the mode is switched from the Dashboard filter (phone: tap "Filters" in
// the filter sheet; desktop: tap the filter icon) – a dropdown with GST and GST + STP.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/app/shell.dart' show BookModeMenu, StpGuard;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart' show M;
import 'package:plywood_accounts/ui/widgets.dart';

Widget host(Widget w, {double width = 360}) => MaterialApp(
      navigatorKey: navKey,
      home: Scaffold(body: SingleChildScrollView(child: SizedBox(width: width, child: w))),
    );

void main() {
  setUpAll(() => StpGuard.install()); // sets the Dashboard hook (as main.dart does)

  testWidgets('phone Dashboard: Filter → tap "Filters" → GST / GST + STP', (t) async {
    t.view.physicalSize = const Size(360 * 3, 760 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    Api.bookView.value = 'gst';
    M v = {'from': '', 'to': '', 'party': ''};
    await t.pumpWidget(host(FilterBar(v: v, c: (x) => v = x, parties: const [], modeMenu: true)));
    expect(find.text('GST'), findsNothing);
    expect(find.text('GST + STP'), findsNothing);
    await t.tap(find.byTooltip('Filters').first);
    await t.pumpAndSettle();
    expect(find.text('Period'), findsOneWidget);
    expect(find.byType(BookModeMenu), findsOneWidget);
    expect(find.text('GST + STP'), findsNothing, reason: 'nothing shown until "Filters" is tapped');
    await t.tap(find.text('Filters').last);
    await t.pumpAndSettle();
    expect(find.text('GST'), findsOneWidget);
    expect(find.text('GST + STP'), findsOneWidget);
  });

  testWidgets('other pages: the "Filters" title is plain (no mode choice)', (t) async {
    t.view.physicalSize = const Size(360 * 3, 760 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    M v = {'from': '', 'to': '', 'party': ''};
    await t.pumpWidget(host(FilterBar(v: v, c: (x) => v = x, parties: const [])));
    await t.tap(find.byTooltip('Filters').first);
    await t.pumpAndSettle();
    expect(find.byType(BookModeMenu), findsNothing);
  });

  testWidgets('desktop Dashboard: the filter icon opens GST / GST + STP', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await t.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() async {
      debugDefaultTargetPlatformOverride = null;
      await t.binding.setSurfaceSize(null);
    });
    M v = {'from': '', 'to': '', 'party': ''};
    await t.pumpWidget(host(FilterBar(v: v, c: (x) => v = x, parties: const [], compactDates: true, modeMenu: true), width: 1300));
    expect(find.byType(BookModeMenu), findsOneWidget);
    expect(find.text('GST + STP'), findsNothing);
    await t.tap(find.byType(BookModeMenu));
    await t.pumpAndSettle();
    expect(find.text('GST + STP'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });
}
