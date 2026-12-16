// Round 133: AI challan Create / Create + Print (2 copies); the print PDF holds the paper [copies] times.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/core/paper.dart';
import 'package:plywood_accounts/pages/challan_review.dart';
import 'package:plywood_accounts/pages/print.dart' show buildDocPdf;
import 'package:plywood_accounts/ui/widgets.dart' show navKey, CheckTile;
import 'round132_test.dart' as r132;
import 'round100_test.dart' as r100;

int pages(List<int> pdf) => RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(pdf)).length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    Api.bookView.value = 'all';
  });

  test('a challan printed with 2 copies has its page twice', () async {
    final db = r132.book(n: 3);
    final c = maps(db['challans']).last;
    final one = await buildDocPdf(db, c, 'challan', firstSettings(db)!, paper: Paper.a4);
    final two = await buildDocPdf(db, c, 'challan', firstSettings(db)!, paper: Paper.a4, copies: 2);
    expect(pages(one), 1);
    expect(pages(two), 2);
  });

  testWidgets('AI challan review: Create and Create + Print; Create + Print asks for the print', (t) async {
    store.db = r100.book();
    Api.bookView.value = 'gst';
    await t.binding.setSurfaceSize(const Size(1200, 1400));
    addTearDown(() => t.binding.setSurfaceSize(null));
    M? out;
    await t.pumpWidget(MaterialApp(navigatorKey: navKey, home: Scaffold(body: SingleChildScrollView(child: ChallanReview(form: r100.form(), onDone: (r) => out = r)))));
    await t.pump();
    expect(find.text('Create'), findsOneWidget);
    expect(find.text('Create + Print'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('reviewSavePrint')));
    await t.pump();
    expect(out?['action'], 'save');
    expect(out?['print'], true);
    await t.tap(find.byKey(const ValueKey('reviewSave')));
    await t.pump();
    expect(out?['print'], isNull);
  });

  testWidgets('Settings ticks: only the box ticks, a click on the text does nothing', (t) async {
    final got = <bool?>[];
    await t.pumpWidget(MaterialApp(home: Scaffold(body: CheckTile(boxOnly: true, value: false, onChanged: got.add, title: const Text('Birthday Wishes'), subtitle: const Text('birthday_wishes')))));
    await t.tap(find.text('Birthday Wishes'));
    await t.tap(find.text('birthday_wishes'));
    expect(got, isEmpty);
    await t.tap(find.byType(Checkbox));
    expect(got, [true]);
  });
}
