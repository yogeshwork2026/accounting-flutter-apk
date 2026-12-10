// Round 113 (speed): Pending Actions › Incomplete Products on the phone draws the first rows and the next ones while
// scrolling (it drew every product at once and the app hung); the search works on the whole list; a big answer from
// the server is decoded on a background thread.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/pending_actions.dart' show PendingActionsPage;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart' show GrowList;

const N = 300;
List<M> products() => [
  for (var i = 0; i < N; i++)
    {'id': 'P$i', 'code': 'PROD-$i', 'name': 'Product $i', 'category': 'Plywood', 'hsn': '', 'sell': null, 'unit': 'Pcs', 'missing': ['HSN code', 'Selling price']},
];

MockClient server() => MockClient((req) async {
  if (req.url.path.endsWith('/reports/pending-actions')) {
    return http.Response(
      jsonEncode({
        'status': true,
        'data': {
          'counts': {'negativeStock': 0, 'incompleteDealers': 0, 'incompleteProducts': N},
          'incompleteProducts': products(),
        },
      }),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
  return http.Response(jsonEncode({'status': true, 'data': {}}), 200, headers: {'content-type': 'application/json'});
});

Future<void> openPhone(WidgetTester t) async {
  t.view.physicalSize = const Size(400, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Padding(padding: const EdgeInsets.all(8), child: PendingActionsPage(PageArgs(nav: {'tab': 'products'}))),
        ),
      ),
    ),
  );
  await t.pump();
  await t.runAsync(() => Future.delayed(const Duration(milliseconds: 80)));
  await t.pump();
  await t.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    Api.clearCache();
    ctl.me = {'role': 'admin', 'name': 'Admin'};
    store.db = {'parties': [], 'cats': [], 'products': [], 'challans': [], 'purchases': [], 'vouchers': [], 'quotes': [], 'settings': [{'id': 'co', 'name': 'Shop'}]};
  });

  testWidgets('phone: 300 incomplete products – only the first rows are drawn, more come while scrolling', (t) async {
    await http.runWithClient(() async {
      await openPhone(t);
      expect(find.text('Product 0'), findsOneWidget);
      expect(find.byType(GrowList), findsOneWidget);
      // not all 300 cards are built
      expect(find.text('Product 299'), findsNothing);
      expect(find.textContaining('of $N · scroll for more'), findsOneWidget);
      final before = find.textContaining('Product ').evaluate().length;
      expect(before, lessThan(100));
      // scroll down: the next rows are added
      for (var k = 0; k < 6; k++) {
        await t.drag(find.byType(SingleChildScrollView).first, const Offset(0, -2500));
        await t.pump();
        await t.pump();
      }
      final after = find.textContaining('Product ').evaluate().length;
      expect(after, greaterThan(before));
    }, server);
  });

  testWidgets('phone: the search looks through every product, not only the rows drawn', (t) async {
    await http.runWithClient(() async {
      await openPhone(t);
      await t.enterText(find.byType(TextField).first, 'Product 287');
      await t.pump(const Duration(milliseconds: 600)); // the search box waits a moment after the last key
      await t.pump();
      expect(find.text('Product 287'), findsNWidgets(2)); // the card and the search box
      expect(find.text('Product 0'), findsNothing);
      expect(find.textContaining('scroll for more'), findsNothing);
    }, server);
  });

  testWidgets('a big answer is decoded on a background thread and gives the same data', (t) async {
    final old = Api.bigJson;
    Api.bigJson = 10; // every answer counts as big here
    addTearDown(() => Api.bigJson = old);
    dynamic r;
    await t.runAsync(() async {
      await http.runWithClient(() async {
        r = await Api.report('pending-actions', {'tab': 'products'});
      }, server);
    });
    expect(r, isA<Map>());
    expect(asMap(r)['counts']['incompleteProducts'], N);
    expect(maps(asMap(r)['incompleteProducts']).length, N);
  });
}
