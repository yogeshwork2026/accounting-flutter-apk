// Round 13: desktop voice typing on Linux (Vosk). The speech tests run only when a speech model and test audio are
// given, e.g.:
//   XDG_DATA_HOME=/path/with/plywood_accounts/voice VOICE_TEST_RAW=/path/to/16k-mono-s16le.raw flutter test test/round13_voice_test.dart
// (the voice engine library is downloaded by the app itself when it is missing).
import 'dart:io';
import 'dart:isolate';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/voice.dart';
import 'package:plywood_accounts/core/voice_desktop.dart';

void main() {
  final raw = Platform.environment['VOICE_TEST_RAW'];
  final ok = Platform.isLinux && raw != null && LinuxVoiceSetup.findModel() != null;

  test('linux: speech is turned into text, words arrive live, and it stops by itself', () async {
    LinuxVoiceSetup.recorderOverride = ['cat', raw!];
    final events = <VoiceEvent>[];
    await VoiceSession.start().events.forEach(events.add);
    expect(events.whereType<VoiceFail>().map((e) => e.message), isEmpty);
    expect(events.whereType<VoicePartial>(), isNotEmpty);
    expect(events.whereType<VoiceFinal>().single.text, isNotEmpty);
    expect(LinuxVoiceSetup.findLib(), isNotNull);
  }, skip: ok ? false : 'no speech model / test audio here', timeout: const Timeout(Duration(minutes: 3)));

  test('linux: a second field reuses the loaded engine and late answers from a cancelled field are ignored', () async {
    LinuxVoiceSetup.recorderOverride = ['cat', raw!];
    final a = VoiceSession.start();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    a.cancel();
    final events = <VoiceEvent>[];
    await VoiceSession.start().events.forEach(events.add);
    expect(events.whereType<VoiceFinal>().single.text, isNotEmpty);
  }, skip: ok ? false : 'no speech model / test audio here', timeout: const Timeout(Duration(minutes: 2)));

  // round 14: the first-time model setup failed with "object is unsendable … TickerFuture" (the unzip ran in an isolate
  // with a closure that also held the dialog's progress callback). Here the callback holds an unsendable ReceivePort.
  final zip = Platform.environment['VOICE_TEST_MODEL_ZIP'];
  test('linux: first-time model download and unzip works when the progress callback holds screen objects', () async {
    final home = await Directory.systemTemp.createTemp('voice');
    final srv = await HttpServer.bind('127.0.0.1', 0);
    srv.listen((r) async {
      r.response.headers.contentLength = File(zip!).lengthSync();
      await r.response.addStream(File(zip).openRead());
      await r.response.close();
    });
    final unsendable = ReceivePort();
    final steps = <String>[];
    try {
      LinuxVoiceSetup.modelUrls = ['http://127.0.0.1:${srv.port}/model.zip'];
      LinuxVoiceSetup.dirOverride = '${home.path}/voice';
      await Directory(LinuxVoiceSetup.dir).create(recursive: true);
      File('${LinuxVoiceSetup.dir}/libvosk.so').writeAsStringSync('placeholder'); // engine present, model missing
      final (_, model) = await LinuxVoiceSetup.ensure((w, p) {
        steps.add(w);
        unsendable.hashCode; // the callback captures an object that cannot cross isolates
      });
      expect(File('$model/am/final.mdl').existsSync(), isTrue);
      expect(steps, contains('Unpacking speech model'));
    } finally {
      unsendable.close();
      LinuxVoiceSetup.dirOverride = null;
      await srv.close(force: true);
      await home.delete(recursive: true);
    }
  }, skip: Platform.isLinux && zip != null ? false : 'no model zip given', timeout: const Timeout(Duration(minutes: 3)));

  test('desktop builds show the mic', () {
    if (Platform.isLinux || Platform.isWindows) expect(Voice.available, isTrue);
    expect(Voice.isDesktop, !Platform.isAndroid);
  });

  test('spoken numbers still go through the number rules', () {
    expect(voiceText('two thousand five hundred', label: 'Amount', type: 'number'), '2500');
    expect(voiceText('nine eight seven six five', label: 'Account no'), '98765');
    // round 14: Hindi / Hinglish amounts, and the best of several guesses
    expect(voiceText('do hazaar paanch sau', label: 'Amount', type: 'number'), '2500');
    expect(voiceText('dedh lakh', label: 'Amount', type: 'number'), '150000');
    expect(voiceText('teen sau pachas rupaye', label: 'Rate', type: 'number'), '350');
    expect(Voice.best(['for', '4'], (x) => voiceText(x, label: 'Qty', type: 'number')), '4');
  });
}
