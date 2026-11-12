// Round 13: voice typing on the desktop apps (Windows and Linux), so every input has the same mic button as the phone.
//
// Windows: the speech recogniser built into Windows (System.Speech, part of every Windows 10 / 11), run through
//   PowerShell. Nothing to install; it works offline. It stops by itself when you pause.
// Linux:   the offline Vosk engine (libvosk + a small English-India model, about 45 MB). It is downloaded once, the
//   first time the mic is used, into ~/.local/share/plywood_accounts/voice. Sound is recorded with arecord, parecord or
//   pw-record (one of them ships with every desktop Linux). Words appear live while you speak.
//   A bundle can also ship them: <app>/lib/libvosk.so and <app>/data/vosk-model/ are used first when present.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:ffi/ffi.dart';
import 'package:http/http.dart' as http;

/// what the listening dialog shows
sealed class VoiceEvent {}

class VoiceStatus extends VoiceEvent {
  final String text;
  final double? progress; // 0..1 while downloading
  final bool listening;
  VoiceStatus(this.text, {this.progress, this.listening = false});
}

class VoicePartial extends VoiceEvent {
  final String text;
  VoicePartial(this.text);
}

class VoiceFinal extends VoiceEvent {
  final String text;
  VoiceFinal(this.text);
}

class VoiceFail extends VoiceEvent {
  final String message;
  VoiceFail(this.message);
}

/// one listening session: [events] ends with a [VoiceFinal] or [VoiceFail]; [stop] ends it early with what was heard
abstract class VoiceSession {
  Stream<VoiceEvent> get events;
  bool get canStop; // false when the engine can only stop by itself (Windows)
  void stop();
  void cancel();

  /// the recogniser's guesses for the last finished session, best first (Windows gives several)
  static List<String> alternatives = const [];

  static VoiceSession start() {
    alternatives = const [];
    return _start();
  }

  static VoiceSession _start() => Platform.isWindows ? _WinSession() : _LinuxSession();
}

// ───────────────────────── Windows ─────────────────────────

const _psScript = r'''
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
function Say($s) { [Console]::Out.WriteLine($s); [Console]::Out.Flush() }
try { Add-Type -AssemblyName System.Speech } catch { Say 'E:NOSPEECH'; exit 2 }
$recs = [System.Speech.Recognition.SpeechRecognitionEngine]::InstalledRecognizers()
if ($recs.Count -eq 0) { Say 'E:NORECOGNIZER'; exit 2 }
$pick = $recs | Where-Object { $_.Culture.Name -eq 'en-IN' } | Select-Object -First 1
if (-not $pick) { $pick = $recs | Where-Object { $_.Culture.TwoLetterISOLanguageName -eq 'en' } | Select-Object -First 1 }
if (-not $pick) { $pick = $recs[0] }
$e = New-Object System.Speech.Recognition.SpeechRecognitionEngine($pick)
$e.LoadGrammar((New-Object System.Speech.Recognition.DictationGrammar))
try { $e.SetInputToDefaultAudioDevice() } catch { Say 'E:NOMIC'; exit 3 }
$e.InitialSilenceTimeout = [TimeSpan]::FromSeconds(8)
$e.EndSilenceTimeout = [TimeSpan]::FromMilliseconds(1200)
$e.BabbleTimeout = [TimeSpan]::FromSeconds(20)
Say ('R:' + $pick.Culture.Name)
$r = $e.Recognize([TimeSpan]::FromSeconds(25))
if ($r -ne $null -and $r.Text) {
  foreach ($x in $r.Alternates) { if ($x.Text) { Say ('A:' + $x.Text) } }
  Say ('F:' + $r.Text)
} else { Say 'F:' }
$e.Dispose()
''';

class _WinSession implements VoiceSession {
  final _c = StreamController<VoiceEvent>();
  final _alts = <String>[];
  Process? _p;
  bool _done = false;
  _WinSession() {
    _run();
  }
  @override
  Stream<VoiceEvent> get events => _c.stream;
  @override
  bool get canStop => false;

  void _emit(VoiceEvent e) {
    if (_done) return;
    _c.add(e);
    if (e is VoiceFinal || e is VoiceFail) {
      _done = true;
      _c.close();
    }
  }

  Future<void> _run() async {
    _emit(VoiceStatus('Starting the microphone…'));
    try {
      // -EncodedCommand takes the script as base64 UTF-16LE, so no quoting problems
      final b = <int>[];
      for (final u in _psScript.codeUnits) {
        b..add(u & 0xff)..add(u >> 8);
      }
      _p = await Process.start('powershell.exe', ['-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', base64.encode(b)]);
    } catch (_) {
      return _emit(VoiceFail('Voice typing needs Windows PowerShell, which was not found on this PC'));
    }
    _p!.stderr.drain<void>();
    _p!.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
      if (l.startsWith('R:')) {
        _emit(VoiceStatus('Speak now', listening: true));
      } else if (l.startsWith('A:')) {
        _alts.add(l.substring(2).trim()); // round 14: Windows' other guesses, best first
      } else if (l.startsWith('F:')) {
        final f = l.substring(2).trim();
        VoiceSession.alternatives = [f, ..._alts.where((a) => a != f)];
        _emit(VoiceFinal(l.substring(2).trim()));
      } else if (l.startsWith('E:')) {
        final k = l.substring(2).trim();
        _emit(VoiceFail(k == 'NOMIC'
            ? 'No microphone found. Plug one in or check Settings › Privacy › Microphone.'
            : 'Windows speech recognition is not installed. Add it in Settings › Time & language › Speech (English).'));
      }
    }, onDone: () => _emit(VoiceFail('Voice typing stopped. Please try again.')));
  }

  @override
  void stop() => cancel();
  @override
  void cancel() {
    _done = true;
    _p?.kill();
    if (!_c.isClosed) _c.close();
  }
}

// ───────────────────────── Linux (Vosk) ─────────────────────────

class LinuxVoiceSetup {
  static const libUrl = 'https://github.com/alphacep/vosk-api/releases/download/v0.3.45/vosk-linux-x86_64-0.3.45.zip';
  static List<String> modelUrls = [
    'https://alphacephei.com/vosk/models/vosk-model-small-en-in-0.4.zip', // Indian English
    'https://alphacephei.com/vosk/models/vosk-model-small-en-us-0.15.zip',
  ];

  /// tests can point at their own audio instead of the microphone
  static List<String>? recorderOverride;

  static String get _home => Platform.environment['XDG_DATA_HOME'] ?? '${Platform.environment['HOME'] ?? '.'}/.local/share';
  static String? dirOverride; // tests
  static String get dir => dirOverride ?? '$_home/plywood_accounts/voice';
  static String get _appDir => File(Platform.resolvedExecutable).parent.path;

  static String? findLib() {
    for (final p in ['$_appDir/lib/libvosk.so', '$dir/libvosk.so']) {
      if (File(p).existsSync()) return p;
    }
    return null;
  }

  static String? findModel() {
    for (final p in ['$_appDir/data/vosk-model', '$dir/model']) {
      if (File('$p/am/final.mdl').existsSync() || File('$p/final.mdl').existsSync()) return p;
    }
    return null;
  }

  /// downloads whatever is missing; [onProgress] gets 0..1
  static Future<(String lib, String model)> ensure(void Function(String what, double p) onProgress) async {
    var lib = findLib(), model = findModel();
    if (lib != null && model != null) return (lib, model);
    await Directory(dir).create(recursive: true);
    if (lib == null) {
      final z = await _get(libUrl, (p) => onProgress('Downloading voice engine', p * .15));
      final f = ZipDecoder().decodeBytes(z).files.firstWhere((f) => f.isFile && f.name.endsWith('libvosk.so'));
      await File('$dir/libvosk.so').writeAsBytes(f.content as List<int>, flush: true);
      lib = '$dir/libvosk.so';
    }
    if (model == null) {
      Object? last;
      for (final u in modelUrls) {
        try {
          final z = await _get(u, (p) => onProgress('Downloading English speech model', .15 + p * .8));
          onProgress('Unpacking speech model', .97);
          await _unzipInIsolate(z, '$dir/model.tmp');
          final old = Directory('$dir/model');
          if (old.existsSync()) old.deleteSync(recursive: true);
          Directory('$dir/model.tmp').renameSync('$dir/model');
          model = '$dir/model';
          break;
        } catch (e) {
          last = e;
        }
      }
      if (model == null) throw Exception(last is SocketException || '$last'.contains('Exception') ? 'Could not download the speech model. Check the internet connection and try again.' : 'Could not set up the speech model ($last)');
    }
    return (lib, model);
  }

  /// round 14 fix: the unzip closure must only hold the bytes and the folder. Made inside [ensure] it also held the
  /// dialog's progress callback (and through it the screen's animation), which cannot be sent to another isolate —
  /// that was the "object is unsendable … TickerFuture" error on Linux.
  static Future<void> _unzipInIsolate(Uint8List z, String out) => Isolate.run(() => _unzipModel(z, out));

  static void _unzipModel(Uint8List z, String out) {
    final d = Directory(out);
    if (d.existsSync()) d.deleteSync(recursive: true);
    for (final f in ZipDecoder().decodeBytes(z).files) {
      // strip the top folder (vosk-model-small-en-in-0.4/…)
      final parts = f.name.split('/');
      if (parts.length < 2 || !f.isFile) continue;
      final p = '$out/${parts.sublist(1).join('/')}';
      File(p)
        ..createSync(recursive: true)
        ..writeAsBytesSync(f.content as List<int>);
    }
  }

  static Future<Uint8List> _get(String url, void Function(double) onP) async {
    final client = http.Client();
    try {
      final res = await client.send(http.Request('GET', Uri.parse(url))).timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final total = res.contentLength ?? 0;
      final b = BytesBuilder(copy: false);
      await for (final c in res.stream) {
        b.add(c);
        if (total > 0) onP(b.length / total);
      }
      return b.takeBytes();
    } finally {
      client.close();
    }
  }
}

/// the recogniser runs in its own isolate (loading the model takes a second; it stays loaded for the next field)
class _VoskWorker {
  static _VoskWorker? _one;
  final SendPort _to;
  final ReceivePort _from;
  final Stream<dynamic> _msgs;
  _VoskWorker._(this._to, this._from, this._msgs);

  static Future<_VoskWorker> get(String lib, String model) async {
    if (_one != null) return _one!;
    final rp = ReceivePort();
    final msgs = rp.asBroadcastStream();
    await Isolate.spawn(_voskMain, [rp.sendPort, lib, model]);
    final first = await msgs.first;
    if (first is String) {
      rp.close();
      throw Exception(first);
    }
    return _one = _VoskWorker._(first as SendPort, rp, msgs);
  }

  Stream<dynamic> get messages => _msgs;
  void send(Object? m) => _to.send(m);
  // ignore: unused_element
  void close() => _from.close();
}

typedef _ModelNewN = Pointer<Void> Function(Pointer<Utf8>);
typedef _RecNewN = Pointer<Void> Function(Pointer<Void>, Float);
typedef _RecNewD = Pointer<Void> Function(Pointer<Void>, double);
typedef _AcceptN = Int32 Function(Pointer<Void>, Pointer<Uint8>, Int32);
typedef _AcceptD = int Function(Pointer<Void>, Pointer<Uint8>, int);
typedef _ResN = Pointer<Utf8> Function(Pointer<Void>);
typedef _FreeN = Void Function(Pointer<Void>);
typedef _FreeD = void Function(Pointer<Void>);
typedef _LogN = Void Function(Int32);
typedef _LogD = void Function(int);

/// isolate entry. Messages in: ['start', id] | Uint8List (16 kHz mono s16le audio) | 'stop'.
/// Out: SendPort (ready) or String (load error), then {'p': partial} / {'f': final text}.
void _voskMain(List<dynamic> a) {
  final out = a[0] as SendPort;
  late final Pointer<Void> model;
  late final _RecNewD recNew;
  late final _AcceptD accept;
  late final Pointer<Utf8> Function(Pointer<Void>) partial, result, finalResult;
  late final _FreeD recFree;
  try {
    final l = DynamicLibrary.open(a[1] as String);
    l.lookupFunction<_LogN, _LogD>('vosk_set_log_level')(-1);
    final modelNew = l.lookupFunction<_ModelNewN, _ModelNewN>('vosk_model_new');
    recNew = l.lookupFunction<_RecNewN, _RecNewD>('vosk_recognizer_new');
    accept = l.lookupFunction<_AcceptN, _AcceptD>('vosk_recognizer_accept_waveform');
    partial = l.lookupFunction<_ResN, _ResN>('vosk_recognizer_partial_result');
    result = l.lookupFunction<_ResN, _ResN>('vosk_recognizer_result');
    finalResult = l.lookupFunction<_ResN, _ResN>('vosk_recognizer_final_result');
    recFree = l.lookupFunction<_FreeN, _FreeD>('vosk_recognizer_free');
    final mp = (a[2] as String).toNativeUtf8();
    model = modelNew(mp);
    malloc.free(mp);
    if (model == nullptr) throw Exception('the speech model could not be loaded');
  } catch (e) {
    out.send('Voice engine could not start: $e');
    return;
  }
  final inbox = ReceivePort();
  out.send(inbox.sendPort);
  Pointer<Void> rec = nullptr;
  Object? id;
  var said = <String>[];
  var buf = malloc<Uint8>(1);
  var cap = 1;
  String text(Pointer<Utf8> j, String k) {
    try {
      return str0((jsonDecode(j.toDartString()) as Map)[k]);
    } catch (_) {
      return '';
    }
  }

  inbox.listen((m) {
    if (m is List && m.first == 'start') {
      id = m[1];
      if (rec != nullptr) recFree(rec);
      rec = recNew(model, 16000);
      said = [];
    } else if (m is Uint8List && rec != nullptr) {
      if (m.length > cap) {
        malloc.free(buf);
        buf = malloc<Uint8>(cap = m.length);
      }
      buf.asTypedList(m.length).setAll(0, m);
      if (accept(rec, buf, m.length) == 1) {
        final t = text(result(rec), 'text');
        if (t.isNotEmpty) said.add(t);
        out.send({'id': id, 'p': said.join(' '), 'end': t.isNotEmpty});
      } else {
        final p = text(partial(rec), 'partial');
        out.send({'id': id, 'p': [...said, if (p.isNotEmpty) p].join(' ')});
      }
    } else if (m == 'stop' && rec != nullptr) {
      final t = text(finalResult(rec), 'text');
      if (t.isNotEmpty) said.add(t);
      recFree(rec);
      rec = nullptr;
      out.send({'id': id, 'f': said.join(' ')});
    }
  });
}

String str0(dynamic x) => x == null ? '' : x.toString().trim();

class _LinuxSession implements VoiceSession {
  final _c = StreamController<VoiceEvent>();
  Process? _rec;
  _VoskWorker? _w;
  StreamSubscription? _sub;
  Timer? _limit, _silence;
  bool _done = false, _stopping = false;
  String _heard = '';
  static int _n = 0;
  final int _id = ++_n;
  _LinuxSession() {
    _run();
  }
  @override
  Stream<VoiceEvent> get events => _c.stream;
  @override
  bool get canStop => true;

  void _emit(VoiceEvent e) {
    if (_done) return;
    _c.add(e);
    if (e is VoiceFinal || e is VoiceFail) _finish();
  }

  void _finish() {
    _done = true;
    _limit?.cancel();
    _silence?.cancel();
    _sub?.cancel();
    _rec?.kill();
    if (!_c.isClosed) _c.close();
  }

  Future<void> _run() async {
    try {
      final needs = LinuxVoiceSetup.findLib() == null || LinuxVoiceSetup.findModel() == null;
      _emit(VoiceStatus(needs ? 'Setting up voice typing (one time, about 45 MB)…' : 'Starting the microphone…', progress: needs ? 0 : null));
      final (lib, model) = await LinuxVoiceSetup.ensure((w, p) => _emit(VoiceStatus(w, progress: p)));
      if (_done) return;
      if (needs) _emit(VoiceStatus('Loading speech model…'));
      _w = await _VoskWorker.get(lib, model);
      if (_done) return;
    } on SocketException {
      return _emit(VoiceFail('Voice typing is set up once over the internet. Please connect and try again.'));
    } on http.ClientException {
      return _emit(VoiceFail('Voice typing is set up once over the internet. Please connect and try again.'));
    } catch (e) {
      return _emit(VoiceFail(e.toString().replaceFirst('Exception: ', '')));
    }
    _sub = _w!.messages.listen((m) {
      if (m is! Map || m['id'] != _id) return; // a late answer for an earlier field
      if (m['f'] != null) return _emit(VoiceFinal(str0(m['f'])));
      final p = str0(m['p']);
      if (p.isNotEmpty && p != _heard) {
        _heard = p;
        _emit(VoicePartial(p));
      }
      // like the phone: stop by itself after a pause once something was said
      if (m['end'] == true) {
        _silence?.cancel();
        _silence = Timer(const Duration(milliseconds: 900), stop);
      }
    });
    _w!.send(['start', _id]);
    _rec = await _startRecorder();
    if (_rec == null) {
      _w!.send('stop');
      return _emit(VoiceFail('No sound recorder found. Install alsa-utils (arecord) or pulseaudio-utils.'));
    }
    _emit(VoiceStatus('Speak now', listening: true));
    final err = StringBuffer();
    _rec!.stderr.transform(utf8.decoder).listen(err.write);
    var got = 0;
    _rec!.stdout.listen((d) {
      if (_stopping || _done) return;
      got += d.length;
      _w!.send(Uint8List.fromList(d));
    }, onDone: () {
      if (_done || _stopping) return;
      if (got < 3200 && LinuxVoiceSetup.recorderOverride == null) {
        _w!.send('stop');
        _emit(VoiceFail('The microphone could not be opened. Check that one is connected.${err.isEmpty ? '' : ' (${err.toString().trim().split('\n').first})'}'));
      } else {
        stop();
      }
    });
    _limit = Timer(const Duration(seconds: 20), stop);
  }

  static Future<Process?> _startRecorder() async {
    final cmds = LinuxVoiceSetup.recorderOverride != null
        ? [LinuxVoiceSetup.recorderOverride!]
        : [
            ['arecord', '-q', '-t', 'raw', '-f', 'S16_LE', '-r', '16000', '-c', '1'],
            ['parecord', '--raw', '--format=s16le', '--rate=16000', '--channels=1'],
            ['pw-record', '--format', 's16', '--rate', '16000', '--channels', '1', '-'],
          ];
    for (final c in cmds) {
      try {
        return await Process.start(c.first, c.sublist(1));
      } on ProcessException {
        continue;
      }
    }
    return null;
  }

  @override
  void stop() {
    if (_done || _stopping) return;
    _stopping = true;
    _rec?.kill();
    _w?.send('stop');
  }

  @override
  void cancel() {
    if (!_stopping && !_done) _w?.send('stop');
    _finish();
  }
}
