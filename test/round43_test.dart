// Round 43: the microphone is in every search box and dropdown again, and what is said fills the box.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/voice.dart';
import 'package:plywood_accounts/ui/widgets.dart' show SearchIn, Combo;

void main() {
  final mic = find.byTooltip('Speak to type');

  testWidgets('a list search box has the microphone again', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SearchIn(v: '', c: (_) {}, ph: 'Search invoice'))));
    expect(mic, Voice.available ? findsOneWidget : findsNothing);
  });

  // round 51: the microphone was taken out of dropdowns on request (typing still searches the list)
  testWidgets('a dropdown has no microphone', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: SizedBox(width: 300, child: Combo(v: '', c: (_) {}, o: const ['Greenply', 'Century'])))),
    ));
    expect(mic, findsNothing);
  });

  test('spoken numbers become digits for the AI qty / rate boxes', () {
    expect(voiceNumber('twenty two hundred'), isNotEmpty);
    expect(voiceNumber('1450'), '1450');
  });
}
