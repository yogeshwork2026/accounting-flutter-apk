// Round 170: Pending Challan / SPH Orders – a picked or taken photo offers "Convert to Text" and "Keep Photo".
// Convert to Text puts the AI's reading of the photo(s) in the message box (editable, nothing sent); Keep Photo stages the
// photo as before; a photo that cannot be read is kept as a photo.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/order_chat.dart' show OrderChatPage;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==');
Map<String, dynamic> photo(String n) => {'name': '$n.jpg', 'mime': 'image/jpeg', 'bytes': Uint8List.fromList(png)};

List<Map<String, dynamic>> calls = [];
dynamic answer; // the /ai/photo-text answer (a Map) or an http status (int)

MockClient server() => MockClient((req) async {
      final p = req.url.path;
      final j = {'content-type': 'application/json'};
      if (p.endsWith('/ai/photo-text')) {
        calls.add(jsonDecode(req.body) as Map<String, dynamic>);
        if (answer is int) return http.Response(jsonEncode({'success': false, 'message': 'Google Gemini took too long'}), answer as int, headers: j);
        return http.Response(jsonEncode({'status': true, 'data': answer}), 200, headers: j);
      }
      if (p.endsWith('/messages') && req.method == 'GET') return http.Response(jsonEncode({'status': true, 'data': {'rows': [], 'more': false}}), 200, headers: j);
      return http.Response(jsonEncode({'status': true, 'data': {}}), 200, headers: j);
    });

Future<dynamic> open(WidgetTester t, String grp) async {
  store.db = {'parties': [], 'products': [], 'challans': [], 'vouchers': [], 'settings': [{'id': 'co', 'name': 'Shop'}]};
  ctl.me = {'id': 'U1', 'name': 'Admin', 'role': 'admin'};
  t.view.physicalSize = const Size(420, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: Scaffold(body: OrderChatPage(const PageArgs(), grp: grp))));
  await t.pump(const Duration(milliseconds: 300));
  return t.state(find.byType(OrderChatPage));
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 150));
  }
}

Future<void> done(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 6));
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    calls = [];
  });

  for (final grp in ['pending', 'sph']) {
    testWidgets('$grp: Convert to Text puts the photo\'s text in the message box, nothing is staged or sent', (t) async {
      await http.runWithClient(() async {
        answer = {'texts': [{'ok': true, 'text': '75x39 (1)\n78x53 (1)\n\n81x36 (2)', 'lines': 3, 'warn': ''}]};
        final st = await open(t, grp);
        st.takeFiles([photo('a')]);
        await settle(t);
        expect(find.text('Convert to Text'), findsOneWidget);
        expect(find.text('Keep Photo'), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('photoChoice_text')));
        await settle(t);
        expect(calls.length, 1);
        expect((calls.first['images'] as List).single, startsWith('data:image/jpeg;base64,'));
        expect((st.input as TextEditingController).text, '75x39 (1)\n78x53 (1)\n\n81x36 (2)', reason: 'line breaks and blank lines kept');
        expect((st.staged as List).length, 0);
        expect(find.byKey(const ValueKey('photoTextReading')), findsNothing);
        // the text can be edited before it is sent
        (st.input as TextEditingController).text += '\n84x39 (1)';
        expect((st.input as TextEditingController).text.split('\n').length, 5);
        await done(t);
      }, server);
    });
  }

  testWidgets('Keep Photo stages the photo as before; the AI is not called', (t) async {
    await http.runWithClient(() async {
      final st = await open(t, 'sph');
      st.takeFiles([photo('a')]);
      await settle(t);
      await t.tap(find.byKey(const ValueKey('photoChoice_photo')));
      await settle(t);
      expect(calls, isEmpty);
      expect((st.staged as List).length, 1);
      expect((st.input as TextEditingController).text, '');
      await done(t);
    }, server);
  });

  testWidgets('several photos: their texts follow what was typed, a blank line between photos; one unread photo is kept', (t) async {
    await http.runWithClient(() async {
      answer = {
        'texts': [
          {'ok': true, 'text': 'A 1\nB 2', 'warn': ''},
          {'ok': false, 'error': 'Gemini could not read the photo'},
          {'ok': true, 'text': 'C 3', 'warn': ''},
        ],
      };
      final st = await open(t, 'pending');
      (st.input as TextEditingController).text = 'Sharma ji';
      st.takeFiles([photo('a'), photo('b'), photo('c')]);
      await settle(t);
      expect(find.text('3 photos'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('photoChoice_text')));
      await settle(t);
      expect((calls.single['images'] as List).length, 3);
      expect((st.input as TextEditingController).text, 'Sharma ji\nA 1\nB 2\n\nC 3');
      expect((st.staged as List).length, 1, reason: 'the photo that could not be read is kept as a photo');
      await done(t);
    }, server);
  });

  testWidgets('the AI fails: the photo is kept, the box is unchanged', (t) async {
    await http.runWithClient(() async {
      answer = 422;
      final st = await open(t, 'sph');
      st.takeFiles([photo('a')]);
      await settle(t);
      await t.tap(find.byKey(const ValueKey('photoChoice_text')));
      await settle(t);
      expect((st.staged as List).length, 1);
      expect((st.input as TextEditingController).text, '');
      await done(t);
    }, server);
  });

  testWidgets('a PDF picked with a photo is always staged; only the photo is converted', (t) async {
    await http.runWithClient(() async {
      answer = {'texts': [{'ok': true, 'text': 'X 1', 'warn': ''}]};
      final st = await open(t, 'pending');
      st.takeFiles([photo('a'), {'name': 'order.pdf', 'mime': 'application/pdf', 'bytes': Uint8List.fromList(List.filled(300, 1))}]);
      await settle(t);
      await t.tap(find.byKey(const ValueKey('photoChoice_text')));
      await settle(t);
      expect((calls.single['images'] as List).length, 1);
      expect((st.staged as List).map((x) => x['mime']).toList(), ['application/pdf']);
      expect((st.input as TextEditingController).text, 'X 1');
      await done(t);
    }, server);
  });
}
