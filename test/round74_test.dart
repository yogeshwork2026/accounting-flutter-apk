// Round 74: a big photo is made smaller before it goes to the AI; a "hello" after a photo sent with words is a normal
// chat message (the photo is not sent again).
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:plywood_accounts/pages/assistant.dart' show AiChat;

void main() {
  test('a 4000 px photo becomes 1600 px JPEG, much smaller', () async {
    final big = img.Image(width: 4000, height: 3000);
    var seed = 7;
    for (var y = 0; y < 3000; y++) {
      for (var x = 0; x < 4000; x++) {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        big.setPixelRgb(x, y, seed & 255, (seed >> 8) & 255, (seed >> 16) & 255); // a noisy photo, like a real camera picture
      }
    }
    final png = Uint8List.fromList(img.encodeJpg(big, quality: 95));
    final small = await AiChat.shrinkPhoto(png);
    expect(small, isNotNull);
    final d = img.decodeJpg(small!)!;
    expect(d.width, 1600);
    expect(d.height, 1200);
    expect(small.length, lessThan(png.length));
  });

  test('greetings are never about the attached document', () {
    for (final t in ['hello', 'Hi', 'thanks', 'ok', 'theek hai']) {
      expect(AiChat.docIntent(t, justAttached: true), isNull, reason: t);
    }
    expect(AiChat.docIntent('isme kya hai', justAttached: true), 'ask');
    expect(AiChat.docIntent('purchase entry karo', justAttached: true), 'purchase');
  });
}
