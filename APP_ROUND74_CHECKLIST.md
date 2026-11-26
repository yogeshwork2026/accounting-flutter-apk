# Round 74 – App checklist
- lib/pages/assistant.dart – photos made smaller before sending (camera 1600 px / JPEG 80; gallery photos over 600 KB
  shrunk in the background); a "hello" / "thanks" / "ok" after a photo is a normal message, the photo is not sent again;
  a photo sent with words ("read this") is not sent again with the next message.
- pubspec.yaml – `image` package (already in the project, now used directly). Run `flutter pub get`.
- test/round74_test.dart (new). `flutter test` – all 188 tests pass.

Test: attach a big photo + "read this" → answer (or a clear error, never "502"); then "hello" → normal chat reply.
