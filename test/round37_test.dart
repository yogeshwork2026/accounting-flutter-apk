// Round 37: one refresh per challan action, spoken numbers for the AI chat, photo + text routing, chat forms that keep
// what was typed.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/voice.dart';
import 'package:plywood_accounts/pages/assistant.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Api.prefs = await SharedPreferences.getInstance();
  });

  test('a server action (delete / restore) tells the pages ONCE that data changed', () async {
    final v0 = store.dataVersion;
    await store.action(() async {
      Api.changes.add('api-write'); // the write call itself
      Api.changes.add('api-write');
    });
    await Future<void>.delayed(const Duration(milliseconds: 350)); // past the 200 ms debounce
    expect(store.dataVersion, v0 + 1);
    // a write outside an action still refreshes (other devices / other pages)
    Api.changes.add('api-write');
    await Future<void>.delayed(const Duration(milliseconds: 350));
    expect(store.dataVersion, v0 + 2);
  });

  test('spoken numbers become digits inside a sentence', () {
    expect(voiceSentence('challan for Sanjay Sharma locks five pieces'), 'challan for Sanjay Sharma locks 5 pieces');
    expect(voiceSentence('mobile nine eight seven six five four three two one zero'), 'mobile 9876543210');
    expect(voiceSentence('two thousand five hundred cash mila'), '2500 cash mila');
    expect(voiceSentence('do hazaar paanch sau receipt'), '2500 receipt');
    expect(voiceSentence('kar do 10 sheet'), 'kar do 10 sheet'); // "do" stays a word
  });

  test('a photo sent with a message goes to the right reader', () {
    expect(AiChat.docIntent('is bill se purchase banao', justAttached: true), 'purchase');
    expect(AiChat.docIntent('create a challan from this', justAttached: true), 'challan');
    expect(AiChat.docIntent('isko entry kar do', justAttached: true), 'auto');
    expect(AiChat.docIntent('add this as an expense', justAttached: true), 'auto');
    expect(AiChat.docIntent('isme total kitna hai?', justAttached: true), 'ask');
    expect(AiChat.docIntent('show pending challans'), isNull); // not about the photo
  });

  testWidgets('a chat form keeps what was typed when it is drawn again', (t) async {
    final form = <String, dynamic>{
      'module': 'Customer',
      'title': 'New Customer',
      'fields': [
        {'key': 'name', 'label': 'Customer name', 'req': true, 'value': ''},
        {'key': 'mobile', 'label': 'Mobile no', 'req': true, 'value': ''},
      ],
    };
    String? sent;
    Widget app() => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: ChatForm(key: UniqueKey(), form: form, active: true, onSend: (x) => sent = x))));
    await t.pumpWidget(app());
    await t.enterText(find.byType(TextField).first, 'Ravi Kumar');
    await t.pump();
    // a new card for the same message (scrolled away and back, page opened again) shows the same value
    await t.pumpWidget(app());
    await t.pump();
    expect(find.text('Ravi Kumar'), findsOneWidget);
    await t.enterText(find.byType(TextField).at(1), '9876543210');
    await t.pump();
    await t.tap(find.text('Review & confirm'));
    await t.pump();
    expect(sent, contains('Ravi Kumar'));
    expect(sent, contains('9876543210'));
  });
}
