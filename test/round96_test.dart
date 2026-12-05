// Round 96: several photos in one Pending Orders / SPH Orders message; the AI thread's Try Again and the mic in its box
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/pages/order_chat.dart';

Map<String, dynamic> ph(String n) => {'name': n, 'mime': 'image/jpeg', 'bytes': Uint8List(4)};
Map<String, dynamic> doc(String n) => {'name': n, 'mime': 'application/pdf', 'bytes': Uint8List(4)};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Api.prefs = await SharedPreferences.getInstance();
  });

  testWidgets('AI thread of a Pending order: Try Again button, mic inside the box, Send next to it', (t) async {
    await t.binding.setSurfaceSize(const Size(1200, 900));
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    }))));
    final m = {'id': 'M1', 'userName': 'Ravi', 'kind': 'image', 'text': 'Sharma Plywood', 'file': {'name': 'a.jpg', 'mime': 'image/jpeg'}, 'dispatch': {'status': 'pending', 'note': 'An STP Challan can only be made in GST + STP mode'}};
    openDispatchThread(ctx, m, 'pending');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('threadTryAgain')), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);
    expect(find.byKey(const ValueKey('threadSend')), findsOneWidget);
    // the mic is inside the text box (its suffix), not in place of the Send button
    final mic = find.byKey(const ValueKey('threadMic'));
    expect(mic, findsOneWidget);
    expect(find.ancestor(of: mic, matching: find.byType(TextField)), findsOneWidget);
    await t.binding.setSurfaceSize(null);
  });

  test('photos picked add up (one message), up to 10', () {
    var r = mergeStaged([], [ph('a'), ph('b')]);
    expect(r.files.length, 2);
    r = mergeStaged(r.files, [ph('c')]);
    expect(r.files.map((x) => x['name']), ['a', 'b', 'c']);
    expect(r.note, '');
    r = mergeStaged(r.files, List.generate(9, (i) => ph('x$i')));
    expect(r.files.length, 10);
    expect(r.note, contains('Up to 10'));
  });

  test('a PDF / document still goes on its own', () {
    var r = mergeStaged([ph('a')], [doc('order.pdf')]);
    expect(r.files.map((x) => x['name']), ['order.pdf']);
    expect(r.note, contains('on its own'));
    r = mergeStaged([doc('order.pdf')], [ph('b')]);
    expect(r.files.map((x) => x['name']), ['b']);
    expect(mergeStaged([], [ph('a'), doc('x.pdf')]).files.map((x) => x['name']), ['x.pdf']);
  });

  test('the bell / toast line counts the photos', () {
    expect(orderPreview({'kind': 'image', 'text': 'Sharma Plywood', 'photos': [{'id': '2'}, {'id': '3'}]}), '📷 3 Photos: Sharma Plywood');
    expect(orderPreview({'kind': 'image', 'text': ''}), '📷 Photo');
  });
}
