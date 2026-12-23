// Round 157: the AI challan review numbers its products (1, 2, 3 …) and shows how many there are – in the view and
// while changing them.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/pages/challan_review.dart';
import 'package:plywood_accounts/ui/widgets.dart' show navKey;
import 'round100_test.dart' as r100;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    Api.bookView.value = 'all';
  });

  testWidgets('AI challan review: products numbered 1, 2, 3 … with their count', (t) async {
    store.db = r100.book();
    await t.binding.setSurfaceSize(const Size(1200, 1600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final f = r100.form();
    final items = asMap(asList(f['fields']).firstWhere((x) => str(asMap(x)['key']) == 'items'));
    final n = asList(items['lines']).where((x) => str(asMap(x)['product']).isNotEmpty).length;
    expect(n, greaterThan(1));
    await t.pumpWidget(MaterialApp(navigatorKey: navKey, home: Scaffold(body: SingleChildScrollView(child: ChallanReview(form: f, onDone: (_) {})))));
    await t.pump();
    expect(find.text('Products ($n)'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^1\. ')), findsWidgets);
    await t.tap(find.byKey(const ValueKey('reviewChange')));
    await t.pump();
    expect(find.byKey(const ValueKey('rv-count')), findsOneWidget);
    for (var i = 0; i < n; i++) {
      expect(find.byKey(ValueKey('rv-no-$i')), findsOneWidget);
      expect((t.widget(find.byKey(ValueKey('rv-no-$i'))) as Text).data, '${i + 1}.');
    }
  });
}
