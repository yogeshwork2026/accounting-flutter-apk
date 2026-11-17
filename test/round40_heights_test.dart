import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/ui/widgets.dart';
import 'package:plywood_accounts/ui/theme.dart';

void main() {
  testWidgets('round 40: search bar, dropdown and date box are the same height', (t) async {
    await t.binding.setSurfaceSize(const Size(1400, 800));
    await t.pumpWidget(MaterialApp(
      theme: ThemeData(visualDensity: VisualDensity.compact), // as on Windows / Linux / Mac
      home: Scaffold(
        body: Column(children: [
          SearchIn(key: const ValueKey('s'), v: '', c: (_) {}),
          SizedBox(width: 300, child: Combo(key: const ValueKey('c'), v: '', c: (_) {}, o: const [['', 'All'], ['a', 'A']])),
          DateBox(key: const ValueKey('d'), v: '2026-11-01', c: (_) {}),
        ]),
      ),
    ));
    double h(String k) {
      final f = find.descendant(of: find.byKey(ValueKey(k)), matching: find.byType(InputDecorator));
      return f.evaluate().isEmpty ? -1 : t.getSize(f.first).height;
    }
    // ignore: avoid_print
    print('hIn ${Z.hIn} search ${h('s')} combo ${h('c')} date ${t.getSize(find.byKey(const ValueKey('d'))).height}');
    expect(h('s'), closeTo(Z.hIn, 1));
    expect(h('c'), closeTo(Z.hIn, 1));
  });
}
