import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/ui/widgets.dart';

void main() {
  testWidgets('round 34: the search box shows an X while it has text, and X clears it', (t) async {
    var got = 'start';
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SearchIn(v: '', c: (v) => got = v, ms: 10))));
    expect(find.byKey(const ValueKey('search-clear')), findsNothing);
    await t.enterText(find.byType(TextField), 'anil');
    await t.pump(const Duration(milliseconds: 50));
    expect(got, 'anil');
    expect(find.byKey(const ValueKey('search-clear')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('search-clear')));
    await t.pump();
    expect(got, '');
    expect(find.byKey(const ValueKey('search-clear')), findsNothing);
  });

  testWidgets('round 34: the filter bar shows a blue dot only while a filter differs from its defaults', (t) async {
    t.view.physicalSize = const Size(1300, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    var fl = <String, dynamic>{'from': '', 'to': '', 'party': ''};
    late StateSetter set;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: StatefulBuilder(builder: (ctx, ss) {
          set = ss;
          return FilterBar(v: fl, c: (v) => ss(() => fl = v));
        }),
      ),
    ));
    expect(find.byTooltip('Filters applied'), findsNothing);
    set(() => fl = {...fl, 'from': '2026-11-01', 'to': '2026-11-14'});
    await t.pump();
    expect(find.byTooltip('Filters applied'), findsOneWidget);
    await t.tap(find.byTooltip('Reset filters'));
    await t.pump();
    expect(fl['from'], '');
    expect(find.byTooltip('Filters applied'), findsNothing);
  });
}
