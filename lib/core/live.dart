// Round 81: the live connection to the server (GET /api/live, Server-Sent Events). While the app is open the server
// writes an event here the moment something happens – a new Pending Orders / SPH Orders message, a Dispatch started
// or released, a message gone after its challan was made, an approval waiting (admin). No refresh, no polling.
//
// Android: the connection is closed when the app goes to the background (the phone would cut it anyway); from then on
// the server sends a Firebase push instead (core/push.dart), and the connection opens again when the app is back.
// Windows / Linux: the connection stays open while the app runs (minimised too) – there is no Firebase push on desktop.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'api.dart';
import 'js.dart';

class LiveEvent {
  final String type;
  final M data;
  const LiveEvent(this.type, this.data);
}

class Live {
  Live._();
  static final _ctl = StreamController<LiveEvent>.broadcast();
  static Stream<LiveEvent> get events => _ctl.stream;
  static final connected = ValueNotifier<bool>(false);
  static bool _want = false, _paused = false;
  static http.Client? _client;
  static int _gen = 0, _fails = 0;
  static AppLifecycleListener? _life;

  /// one id per installed app (the server sends a push only to devices that are not connected now)
  static String deviceId() {
    var d = Api.prefs.getString('deviceId') ?? '';
    if (d.isEmpty) {
      final r = math.Random.secure();
      d = '${Platform.operatingSystem}-${List.generate(12, (_) => r.nextInt(36).toRadixString(36)).join()}';
      Api.prefs.setString('deviceId', d);
    }
    return d;
  }

  static void start() {
    _want = true;
    _life ??= AppLifecycleListener(
      onPause: () {
        if (!Platform.isAndroid && !Platform.isIOS) return;
        _paused = true;
        _close();
      },
      onResume: () {
        if (!_paused) return;
        _paused = false;
        if (_want) _open();
      },
    );
    if (_client == null && !_paused) _open();
  }

  static void stop() {
    _want = false;
    _close();
  }

  static void _close() {
    _gen++;
    _client?.close();
    _client = null;
    if (connected.value) connected.value = false;
  }

  /// for tests: put an event into the stream as if the server sent it
  static void debugEmit(String type, M data) => _ctl.add(LiveEvent(type, data));

  static Future<void> _open() async {
    final my = ++_gen;
    final tok = Api.getToken();
    if (!_want || tok == null) return;
    final c = http.Client();
    _client = c;
    try {
      final req = http.Request('GET', Uri.parse('${Api.base}/live?device=${Uri.encodeQueryComponent(deviceId())}'))
        ..headers.addAll({'Authorization': 'Bearer $tok', 'Accept': 'text/event-stream', 'Cache-Control': 'no-cache'});
      final res = await c.send(req).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw HttpException('live ${res.statusCode}');
      connected.value = true;
      _fails = 0;
      var ev = 'message';
      final data = StringBuffer();
      // a quiet connection gets a ping every 25 s; nothing for 70 s means it is dead → open again
      await for (final line in res.stream.transform(utf8.decoder).transform(const LineSplitter()).timeout(const Duration(seconds: 70))) {
        if (my != _gen) break;
        if (line.isEmpty) {
          if (data.isNotEmpty) {
            try {
              final d = jsonDecode(data.toString());
              _ctl.add(LiveEvent(ev, d is Map ? Map<String, dynamic>.from(d) : {'value': d}));
            } catch (_) {}
          }
          ev = 'message';
          data.clear();
        } else if (line.startsWith('event:')) {
          ev = line.substring(6).trim();
        } else if (line.startsWith('data:')) {
          if (data.isNotEmpty) data.write('\n');
          data.write(line.substring(5).trimLeft());
        }
      }
    } catch (e) {
      trace('live: $e');
    }
    if (my != _gen) return;
    connected.value = false;
    c.close();
    _client = null;
    if (!_want || _paused) return;
    // try again: 2 s, 4 s, 8 s … at most 30 s
    _fails++;
    final wait = Duration(seconds: math.min(30, 1 << math.min(_fails, 5)));
    Future.delayed(wait, () {
      if (my == _gen && _want && !_paused && _client == null) _open();
    });
  }
}
