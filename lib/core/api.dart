// Port of src/apiRoutes.js + src/offline.js: every backend call the app makes, the auth token,
// the server address (saved on this device) and the standard response envelope. Round 3: offline mode removed —
// every read and write goes to the live API. Entries left in an old offline outbox are still sent once, then it is empty.
import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data' show BytesBuilder;
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' show IOClient;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'js.dart';
import 'logic.dart' show nextNo;

class ApiError implements Exception {
  final String message;
  final int? status;
  final bool auth, offline;
  ApiError(this.message, {this.status, this.auth = false, this.offline = false});
  @override
  String toString() => message;
}

/// Build-time default server (flutter build ... --dart-define=API=https://accounts.myshop.in)
const kDefaultServer = String.fromEnvironment('API', defaultValue: 'http://localhost:4000');

class Api {
  Api._();
  static late SharedPreferences prefs;
  static String? _token;
  static final changes = StreamController<String>.broadcast(); // 'api-write' after a successful write
  static final offlineState = ValueNotifier<int>(0); // bumps on offline / outbox changes

  static void Function()? onAuthFail; // 401 on any call → back to the login screen
  static void Function()? onModuleOff; // round 140: 403 for a module turned off for the shop

  /// round 116 (loading on phones): ONE connection pool for every call. Before, each call made its own client and
  /// closed it (package:http's Request.send does that), so every call paid a new DNS lookup + TCP + TLS handshake –
  /// 0.3 to 2 s each on a mobile network – although the server answered in a few ms. The app starts with about ten
  /// calls, so phones on a slow network sat on "Loading your data…" for a long time. Now the connections are kept
  /// open and re-used (keep-alive), at most 6 at a time to the server, and a connection that cannot be opened in
  /// 15 s fails instead of waiting for the phone's own (very long) TCP time-out.
  static http.Client? _http;
  static HttpClient? _io;
  static http.Client get client {
    // http.Client() follows http.runWithClient (the tests' fake server); the app gets the shared pool
    final z = http.Client();
    if (z is! IOClient) return z;
    z.close();
    return _http ??= _newClient();
  }
  static http.Client _newClient() {
    if (kIsWeb) return http.Client();
    final h = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 4) // under Node's 5 s keep-alive: never re-use a socket the server is closing
      ..maxConnectionsPerHost = 6;
    _io = h;
    return IOClient(h);
  }

  /// a fresh pool (the server address changed, or a connection stalled after the network changed). The old pool is
  /// closed gently: calls still running on it finish, its idle connections are dropped.
  static void resetClient({bool abort = false}) {
    final old = _io;
    _http = null;
    _io = null;
    try {
      old?.close(force: abort); // abort: the calls still running are stopped too (Try again, logout)
    } catch (_) {}
  }

  static Future<void> init() async {
    prefs = await SharedPreferences.getInstance();
    _token = prefs.getString('token');
    await _Offline.init();
  }

  static String serverUrl() {
    final s = prefs.getString('serverUrl') ?? '';
    return (s.isNotEmpty ? s : kDefaultServer).replaceAll(RegExp(r'/+$'), '');
  }

  static Future<void> setServerUrl(String? u) async {
    resetClient(); // round 116: no connection to the old address is re-used
    if (u != null && u.isNotEmpty) {
      await prefs.setString('serverUrl', u.replaceAll(RegExp(r'/+$'), ''));
    } else {
      await prefs.remove('serverUrl');
    }
  }

  static String get base => '${serverUrl()}/api';

  /// round 113: answers bigger than this (bytes) are decoded on a background thread
  static int bigJson = 256 * 1024;

  /// round 115: run on the background thread after a big /data answer is decoded (store.dart sets prepareBook)
  static dynamic Function(dynamic)? dataPost;

  /// round 97: build with  --dart-define=HTTPS_ONLY=true  (once the server has HTTPS) and the app refuses a plain
  /// http:// server address that is not on this computer or the local network
  static const httpsOnly = bool.fromEnvironment('HTTPS_ONLY');

  /// round 97: true when [url] sends logins and data unencrypted over the internet (http:// to a public address)
  static bool insecure([String? url]) {
    final u = Uri.tryParse(url ?? serverUrl());
    if (u == null || u.scheme != 'http') return false;
    final h = u.host.toLowerCase();
    if (h == 'localhost' || h == '::1' || h.endsWith('.local')) return false;
    final ip = RegExp(r'^(\d+)\.(\d+)\.\d+\.\d+$').firstMatch(h);
    if (ip != null) {
      final a = int.parse(ip.group(1)!), b = int.parse(ip.group(2)!);
      if (a == 127 || a == 10 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b <= 31)) return false;
    }
    return true;
  }
  static String? getToken() => _token;
  static Future<void> setToken(String? t) async {
    _token = (t == null || t.isEmpty) ? null : t;
    if (_token != null) {
      await prefs.setString('token', _token!);
    } else {
      await prefs.remove('token');
    }
  }

  static Map<String, String> _headers([String method = 'GET', String path = '']) {
    // round 87: Alter (Approvals page) and the Party Ledger's Edit – only the writes of the entry's own form
    final w = method != 'GET' && path.isNotEmpty && !RegExp(r'^/(approvals|logs|ai|auth|order-chat|push)\b').hasMatch(path) && !path.endsWith('/whatsapp'); // round 108: the WhatsApp of an approval is never an approval request
    return {
      'Content-Type': 'application/json',
      if (_token != null) 'Authorization': 'Bearer $_token',
      if (bookView.value == 'all') 'X-Book-View': 'all', // round 91: GST + STP (the server checks the STP View right)
      if (bookView.value == 'all' && viewKey != null) 'X-View-Key': viewKey!, // round 92: from the password step
      if (saveBatch != null) 'X-Save-Batch': saveBatch!,
      if (w && alters != null) 'X-Approval-Alter': alters!,
      if (w && alters == null && viaApproval) 'X-Approval-Request': '1',
      'X-App': appKind, // round 114: the server's API log says which app called
    };
  }

  /// round 114: 'android' | 'ios' | 'windows' | 'linux' | 'macos' | 'web' (+ the app version when known)
  static String get appKind {
    if (kIsWeb) return 'web';
    try {
      return Platform.operatingSystem;
    } catch (_) {
      return 'app';
    }
  }

  /// round 91: the view of the books – 'gst' (GST only, the default after every login and app start) or 'all'
  /// (GST + STP). Round 100: an app opened again within the time-out keeps GST + STP (StpGuard.restore); logging out
  /// always comes back to GST only.
  static final bookView = ValueNotifier<String>('gst');
  static bool get gstOnly => bookView.value != 'all';
  /// round 92: the key the server gives after the user's own login password (GST + STP only works with it)
  static String? viewKey;

  /// round 91: switch the view. The server checks the STP View right and writes the switch to the Activity Log.
  /// round 92: GST + STP needs the user's login password every time ([password]); [reason] is logged with a switch back.
  static Future<void> setBookView(String v, {String? password, String? reason}) async {
    final want = v == 'all' ? 'all' : 'gst';
    final r = await api('/auth/view', method: 'POST', body: {'view': want, if (password != null) 'password': password, if (reason != null) 'reason': reason});
    viewKey = want == 'all' && r is Map ? r['key']?.toString() : null;
    if (r is Map) _idleMin(r['idleMin']); // round 100
    clearCache();
    bookView.value = want;
  }

  /// round 92: back to GST at once, on this device (round 100: 10 minutes with no activity or away from the app).
  /// The server is told afterwards (for the Activity Log); the key is dropped first, so nothing STP is read again.
  static void dropToGst(String reason) {
    if (bookView.value != 'all') return;
    viewKey = null;
    clearCache();
    bookView.value = 'gst';
    api('/auth/view', method: 'POST', body: {'view': 'gst', 'reason': reason}).catchError((_) => null);
  }

  /// round 87: a waiting request is being altered on the Approvals page (its batch id). Every write of the form is sent
  /// with X-Approval-Alter: the server changes that request instead of the books; the Admin then approves it.
  static String? alters;
  /// round 87: how many writes changed a waiting request (Alter) – the Approvals page asks "Approve now?" after one
  static int altered = 0;
  /// round 87: the Admin edits an entry from the Party Ledger – the change waits on the Approvals page
  static bool viaApproval = false;

  /// round 45: the calls of one save carry the same id, so the server keeps a Manager's change together on the
  /// Approvals page (a receipt and the challans it clears are approved as one)
  static String? saveBatch;
  /// round 45: writes the server put on the Approvals page instead of saving (a Manager's add / edit)
  static int queued = 0;
  static void Function()? onQueued;
  /// round 46: a request on a Pending tab is being edited. The first save of the form (the Admin's straight into the
  /// books, or a Manager's sent again for approval) closes that request (POST /approvals/<batch>/settle).
  static String? replaces;
  static void Function(String batch)? onReplaced;
  static DateTime _queuedAt = DateTime(2000);

  /// page length picked in a table pager applies to every paged list
  static int pageSizePref() => prefs.getInt('pgsz') ?? 0;

  static String _qs(Map<String, dynamic>? params) {
    if (params == null) return '';
    final e = params.entries.where((e) => e.value != null && e.value != '').map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(str(e.value))}');
    final s = e.join('&');
    return '?$s';
  }

  /// the plain HTTP call (also used to send the offline entries)
  static Future<dynamic> rawApi(String path, {String method = 'GET', dynamic body, Map<String, dynamic>? params, Duration? timeout, _Tag? tag}) async {
    // round 30: '_fix' keeps the page size as asked (dropdowns load exactly 10 at a time); it is not sent to the server
    final fix = params != null && params['_fix'] != null;
    if (fix) params = {...params}..remove('_fix');
    if (!fix && params != null && params['page'] != null && (params['pageSize'] == 10 || params['pageSize'] == 20) && !path.startsWith('/reports/alerts')) {
      final n = pageSizePref();
      if (n != 0) params = {...params, 'pageSize': n};
    }
    final uri = Uri.parse(base + path + _qs(params));
    active.value++;
    final t0 = DateTime.now();
    final sw = Stopwatch()..start();
    try {
      final r = await _send(uri, path, method, body, timeout, tag);
      _logCall(t0, sw, method, path, params, 'Success', tag?.notModified == true ? 304 : 200, '');
      return r;
    } catch (e) {
      if (e is _NetError) {
        _logCall(t0, sw, method, path, params, e.timeout ? 'Timeout' : 'Failed', null, e.timeout ? 'No answer from the server in time' : 'Could not reach the server (no internet / server down)');
      } else if (e is ApiError) {
        _logCall(t0, sw, method, path, params, 'Failed', e.status, e.message);
      } else {
        _logCall(t0, sw, method, path, params, 'Failed', null, '$e');
      }
      rethrow;
    } finally {
      active.value--;
    }
  }

  /// round 114: this device's own API calls of the last 12 hours (newest last, at most 2000) – the time includes the
  /// network, so it shows what the user waited. Only the address, the query names, the time, the status and the error
  /// are kept: no request body, no answer, no token.
  static final List<M> callLog = [];
  static final calls = ValueNotifier<int>(0);
  static void _logCall(DateTime t0, Stopwatch sw, String method, String path, Map<String, dynamic>? params, String status, int? http, String error) {
    try {
      if (path.startsWith('/api-logs')) return; // the log page itself
      final now = DateTime.now();
      callLog.add({
        'at': t0.toUtc().toIso8601String(),
        'endAt': now.toUtc().toIso8601String(),
        'method': method,
        'endpoint': path,
        if (params != null && params.isNotEmpty) 'query': [for (final k in params.keys) if (!RegExp(r'key|token|secret|pass', caseSensitive: false).hasMatch(k)) k].join(', '),
        'ms': sw.elapsedMilliseconds,
        'status': status,
        if (http != null) 'http': http,
        if (error.isNotEmpty) 'error': error.length > 300 ? error.substring(0, 300) : error,
      });
      final cut = now.subtract(const Duration(hours: 12)).toUtc().toIso8601String();
      var drop = 0;
      while (drop < callLog.length && (drop < callLog.length - 2000 || str(callLog[drop]['at']).compareTo(cut) < 0)) {
        drop++;
      }
      if (drop > 0) callLog.removeRange(0, drop);
      calls.value++;
    } catch (_) {}
  }

  /// requests in flight (reads too): drives the thin progress bar under the top bar
  static final active = ValueNotifier<int>(0);

  /// round 116: reads an answer; fails with a TimeoutException when no data comes for [idle] (the clock starts again with
  /// every piece that arrives, so a slow answer that keeps coming is read to the end)
  static Future<Uint8List> _readBody(Stream<List<int>> s, Duration idle, void Function(int n)? onChunk) {
    final c = Completer<Uint8List>();
    final b = BytesBuilder(copy: false);
    Timer? t;
    late StreamSubscription<List<int>> sub;
    void arm() {
      t?.cancel();
      t = Timer(idle, () {
        sub.cancel();
        if (!c.isCompleted) c.completeError(TimeoutException('No data from the server for ${idle.inSeconds} s', idle));
      });
    }

    sub = s.listen(
      (d) {
        b.add(d);
        onChunk?.call(d.length);
        arm();
      },
      onError: (Object e, StackTrace st) {
        t?.cancel();
        if (!c.isCompleted) c.completeError(e, st);
      },
      onDone: () {
        t?.cancel();
        if (!c.isCompleted) c.complete(b.takeBytes());
      },
      cancelOnError: true,
    );
    arm();
    return c.future;
  }

  /// round 116: a call fails when no data of its answer arrives for this long (see _send)
  static Duration idleRead = const Duration(seconds: 30);

  /// round 116: bytes of the book (/data) received so far – the "Loading your data…" screen shows them, so a slow
  /// network can be seen to be moving
  static final dataBytes = ValueNotifier<int>(0);

  /// round 116: the background decode lives in its own small function, so the closure sent to the background thread
  /// holds only the bytes and the shaping function – never anything of the call around it (a socket, the request…),
  /// which Dart cannot send to another thread. If the background thread fails (e.g. too little memory on a low-end
  /// phone) the answer is decoded here instead of being lost.
  static Future<dynamic> _decodeBig(Uint8List bytes, dynamic Function(dynamic)? post) async {
    try {
      return await Isolate.run(() {
        final x = jsonDecode(utf8.decode(bytes));
        return post == null ? x : post(x);
      });
    } catch (e) {
      trace('background decode failed ($e) – decoding on the main thread');
      return jsonDecode(utf8.decode(bytes));
    }
  }

  static Future<dynamic> _send(Uri uri, String path, String method, dynamic body, [Duration? timeout, _Tag? tag]) async {
    if (method != 'GET') trace('API $method $path');
    if (kDebugMode && Platform.environment['PLY_LOGAPI'] != null) stderr.writeln('[api] ${DateTime.now().toIso8601String().substring(11, 23)} $method $uri');
    // development only: PLY_SLOW=<ms> makes every reply late (to see the loading skeletons on a fast local server)
    if (kDebugMode && (int.tryParse(Platform.environment['PLY_SLOW'] ?? '') ?? 0) > 0) await Future.delayed(Duration(milliseconds: int.parse(Platform.environment['PLY_SLOW']!)));
    http.Response r;
    try {
      final req = http.Request(method, uri)..headers.addAll(_headers(method, path));
      // round 39: ask "changed since this copy?" – the server answers 304 (nothing sent) when it did not
      if (tag?.sent != null) req.headers['If-None-Match'] = tag!.sent!;
      if (body != null) req.body = jsonOf(body);
      // round 116: the time limit [lim] is for the server to START answering. While the answer is being read, the
      // call fails only when NO data arrives for [idleRead] – a slow phone network that is still bringing the book
      // (50 KB/s) keeps going as long as it needs, but a network that stalled half-way no longer waits for ever.
      // (Before round 116 a stalled read waited for ever; a whole-call limit would cut off slow but working phones.)
      final lim = timeout ?? const Duration(seconds: 45); // round 25: the AI may take longer
      final big = path == '/data';
      if (big) dataBytes.value = 0;
      Future<http.Response> once(http.BaseRequest q) async {
        final st = await client.send(q).timeout(lim);
        final bytes = await _readBody(st.stream, idleRead, big ? (n) => dataBytes.value += n : null);
        return http.Response.bytes(bytes, st.statusCode, request: st.request, headers: st.headers, isRedirect: st.isRedirect, persistentConnection: st.persistentConnection, reasonPhrase: st.reasonPhrase);
      }
      try {
        r = await once(req);
      } on TimeoutException {
        rethrow;
      } catch (e) {
        // a kept-alive connection the server had just closed: a read is asked once more on a new connection
        if (method != 'GET' || !(e is SocketException || e is http.ClientException || e is HttpException)) rethrow;
        final again = http.Request(method, uri)..headers.addAll(req.headers);
        r = await once(again);
      }
      // round 91: the server answered in GST only although GST + STP was asked (the STP View tick was taken away):
      // the top bar shows GST only from now on, so it always says what is on the screen
      if (r.headers['x-book-view'] == 'gst' && bookView.value == 'all' && req.headers['X-Book-View'] == 'all') {
        clearCache();
        viewKey = null;
        bookView.value = 'gst';
      }
      if (kDebugMode && Platform.environment['PLY_LOGAPI'] != null) stderr.writeln('[api] done ${DateTime.now().toIso8601String().substring(11, 23)} $path ${r.bodyBytes.length}B');
    } on SocketException {
      throw _NetError();
    } on http.ClientException {
      throw _NetError();
    } on TimeoutException {
      resetClient(); // round 116: a stalled connection is not re-used
      throw _NetError(true);
    } on HandshakeException {
      throw _NetError();
    } on HttpException {
      resetClient();
      throw _NetError();
    }
    noteSalesRev(r.headers['x-sales-rev']); // round 175
    if (tag != null) {
      tag.got = r.headers['etag'];
      tag.rev = r.headers['x-book-rev'];
      if (tag.rev != null) _noteRev(tag.rev!);
    }
    if (r.statusCode == 304 && tag?.sent != null) {
      tag!.notModified = true;
      return null;
    }
    if (r.statusCode == 401) {
      // round 116: only when the call was made with the token the app has NOW. A late 401 of a call made before a
      // logout / new sign-in must not throw away the new login (the app then sat on "Loading your data…")
      final sent = r.request?.headers['Authorization'];
      final now = _token == null ? null : 'Bearer $_token';
      if (sent == now || sent == null && now == null) {
        await setToken(null);
        await prefs.remove('me');
        if (!path.startsWith('/auth/login')) scheduleMicrotask(() => onAuthFail?.call());
      }
      throw ApiError('Session expired', status: 401, auth: true);
    }
    dynamic d;
    try {
      final sw = Stopwatch()..start();
      // round 113 (speed): a big answer (the whole book) is read on a background thread, so the screen does not
      // freeze while it is decoded (it took the app's only UI thread for a moment on every reload)
      final bytes = r.bodyBytes;
      // round 115: the whole book is also put into the app's shape there, with its copies (store.dart prepareBook)
      final post = path == '/data' ? dataPost : null;
      d = bytes.length > bigJson ? await _decodeBig(bytes, post) : jsonDecode(utf8.decode(bytes));
      if (r.bodyBytes.length > 50000) trace('decode $path ${r.bodyBytes.length}B ${sw.elapsedMilliseconds}ms');
    } catch (_) {
      d = <String, dynamic>{};
    }
    if (r.statusCode < 200 || r.statusCode >= 300 || (d is Map && d['status'] == false)) {
      // round 24: the server's own message; only when it sent none, say what failed in plain words
      final m = d is Map ? (d['message'] ?? d['error']) : null;
      // round 140: a module the Super Admin turned off for the shop → the app reads the shop's modules again (menu, cards)
      if (r.statusCode == 403 && d is Map && d['module'] != null) onModuleOff?.call();
      throw ApiError(str(m).trim().isNotEmpty ? str(m) : r.statusCode == 404 ? _plain404(method, path) : _plain(r.statusCode), status: r.statusCode);
    }
    // round 45: a Manager's change that waits for the Admin is not in the books yet – it is not put into the app's copy
    if (method != 'GET' && r.headers['x-approval'] == 'pending') {
      queued++;
      final alt = r.headers['x-approval-altered'] == '1';
      if (alt) altered++;
      // one note per save (a save may send several calls); an Alter has its own note on the Approvals page
      if (!alt && DateTime.now().difference(_queuedAt) > const Duration(seconds: 3)) scheduleMicrotask(() => onQueued?.call());
      _queuedAt = DateTime.now();
      clearCache();
      changes.add('api-write');
    } else if (method != 'GET' && !RegExp(r'^/(logs|ai|auth)\b').hasMatch(path)) {
      clearCache();
      // round 40: the saved record goes straight into the app's copy of the book when this write was the only change
      // since that copy (the server says so); then the whole book is not loaded again
      final after = r.headers['x-book-rev'];
      if (after != null) {
        final info = WriteInfo(path, method, d is Map && d.containsKey('data') ? d['data'] : d, r.headers['x-book-rev-before'], after, int.tryParse(r.headers['x-book-writes'] ?? '') ?? -1, r.headers['x-book-clean'] == '1', body is Map ? Map<String, dynamic>.from(body) : null);
        try {
          if (onWrite?.call(info) == true) {
            _rev = after; // our own change: known, not "another device changed something"
            _revAt = DateTime.now();
          }
        } catch (_) {}
      }
      changes.add('api-write');
    }
    if (method != 'GET' && replaces != null && !path.startsWith('/approvals') && !RegExp(r'^/(logs|ai|auth)\b').hasMatch(path)) {
      final b = replaces!;
      replaces = null;
      try {
        await rawApi('/approvals/$b/settle', method: 'POST', body: {});
      } catch (_) {}
      scheduleMicrotask(() => onReplaced?.call(b));
    }
    if (d is Map && d['status'] != null && d.containsKey('data') && d['data'] != null) {
      if (d['data'] is List && d['total'] != null) {
        return <String, dynamic>{'rows': d['data'], 'total': d['total'], 'page': d['page'], 'pageSize': d['pageSize'], 'pages': d['pages'], if (d['summary'] != null) 'summary': d['summary']};
      }
      return d['data'];
    }
    return d;
  }

  /// authed call, always against the live server (round 3: no offline mode, no cached business data on the device)
  static Future<dynamic> api(String path, {String method = 'GET', dynamic body, Map<String, dynamic>? params, Duration? timeout}) async {
    // round 31: a list / report already loaded (and nothing saved since) comes from memory: switching tabs back and
    // forth makes no new API call and shows no loader. The same request asked twice at once goes to the server once.
    // round 39: a copy stays good for as long as the shop's data has not changed (the server's change number, /rev),
    // not just 45 seconds. When it may have changed, the copy's tag is sent and the server answers 304 if it is still
    // the same, so the list is neither worked out nor sent again.
    if (method == 'GET' && _cacheable(path)) {
      final key = path + _qs(params);
      final hit = _cache[key];
      if (hit != null && _showNow(hit)) return deepCopy(hit.data);
      if (hit != null && await _stillGood(hit)) return deepCopy(hit.data);
      final gen = cacheGen;
      final run = _inflight[key] ??= () async {
        try {
          final tag = _Tag(hit?.etag);
          var d = await _get(path, params, timeout, tag);
          if (tag.notModified && hit != null) {
            d = hit.data;
            hit.etag = tag.got ?? hit.etag;
          }
          if (gen == cacheGen) _cache[key] = _Hit(d, tag.got ?? (tag.notModified ? hit?.etag : null), tag.rev ?? _rev);
          return d;
        } finally {
          _inflight.remove(key);
        }
      }();
      return deepCopy(await run);
    }
    // a write shows the app-wide "working" loader until the server answers
    final show = method != 'GET' && !RegExp(r'^/(logs|ai|order-chat|push)\b').hasMatch(path); // round 86: chats save in the background (no "Saving" loader)
    if (show) busy.value++;
    try {
      return await rawApi(path, method: method, body: body, params: params, timeout: timeout);
    } on _NetError {
      throw ApiError('Could not reach the server. Check the internet connection and try again.', offline: true);
    } finally {
      if (show) busy.value--;
    }
  }

  static Future<dynamic> _get(String path, Map<String, dynamic>? params, Duration? timeout, [_Tag? tag]) async {
    try {
      return await rawApi(path, params: params, timeout: timeout, tag: tag);
    } on _NetError {
      throw ApiError('Could not reach the server. Check the internet connection and try again.', offline: true);
    }
  }

  // ── round 39: the shop's change number ──
  /// the latest change number the server reported (null: not known yet, or an older server without /rev)
  static String? _rev;
  static DateTime _revAt = DateTime(2000);
  static bool _revOk = true; // false: the server has no /rev (older backend) → copies expire after [cacheTtl] instead
  static Future<String?>? _revRun;
  /// how long a checked change number is trusted before asking /rev again (a write from this app clears the copies at once)
  static const revFresh = Duration(seconds: 20);
  static final revChanges = StreamController<String>.broadcast(); // another device changed the data
  static String? get bookRev => _rev;
  /// round 40: set by the store – puts a saved record into the book; true when it did (the book is then up to date)
  static bool Function(WriteInfo w)? onWrite;

  /// round 175: the server's change number for SALES only (challans and sales, with their products, categories and
  /// parties). Today's Sales (card and page) reload when it moves – not on every receipt, payment or other change.
  /// Heard from every answer (X-Sales-Rev), from GET /rev and from the live 'rev' nudge (another phone's sale).
  /// null: an older server that does not send it (then those pages reload on any change, as before).
  static final salesRev = ValueNotifier<String?>(null);
  static void noteSalesRev(dynamic v) {
    final s = str(v);
    if (s.isNotEmpty && s != salesRev.value) salesRev.value = s;
  }

  static void _noteRev(String r) {
    final old = _rev;
    _rev = r;
    _revAt = DateTime.now();
    if (old != null && old != r) revChanges.add(r);
  }

  /// asks the server for its change number (one call, shared by every list asking at the same moment)
  /// round 99: is there internet at all? (the server could not be reached: no internet → "check your internet
  /// connection", internet works → "there may be a server issue"). Looks up two well-known names, 4 s at most.
  static Future<bool> hasInternet() async {
    for (final h in const ['google.com', 'cloudflare.com']) {
      try {
        final r = await InternetAddress.lookup(h).timeout(const Duration(seconds: 4));
        if (r.isNotEmpty && r.first.rawAddress.isNotEmpty) return true;
      } catch (_) {}
    }
    return false;
  }

  static Future<String?> checkRev({bool force = false}) {
    if (!_revOk || _token == null) return Future.value(null);
    if (!force && _rev != null && DateTime.now().difference(_revAt) < revFresh) return Future.value(_rev);
    return _revRun ??= () async {
      try {
        final uri = Uri.parse('$base/rev');
        final r = await client.get(uri, headers: _headers()).timeout(const Duration(seconds: 10));
        if (r.statusCode == 404) {
          _revOk = false;
          return null;
        }
        if (r.statusCode != 200) return null;
        final d = jsonDecode(utf8.decode(r.bodyBytes));
        final v = str(d is Map ? (d['data'] is Map ? d['data']['rev'] : d['rev']) : '');
        if (d is Map && d['data'] is Map) noteSalesRev(d['data']['salesRev']); // round 175
        if (v.isEmpty) return null;
        _noteRev(v);
        return v;
      } catch (_) {
        return null;
      } finally {
        _revRun = null;
      }
    }();
  }

  /// the next checkRev() asks the server (app back in front, pull to refresh)
  static void staleRev() => _revAt = DateTime(2000);

  /// round 40 (like Instagram): a copy made at the change number the app last heard of is shown at once, with no call
  /// and no loader. When that number is older than [revFresh], /rev is asked in the background; if the data changed,
  /// the book reloads and every open page refreshes by itself.
  static bool _showNow(_Hit h) {
    if (!_revOk || h.rev == null || _rev == null || h.rev != _rev) return false;
    if (DateTime.now().difference(h.at) > maxAge) return false;
    if (DateTime.now().difference(_revAt) >= revFresh) checkRev(); // not awaited
    return true;
  }

  static Future<bool> _stillGood(_Hit h) async {
    final age = DateTime.now().difference(h.at);
    if (age > maxAge) return false;
    if (!_revOk || h.rev == null) return age < cacheTtl;
    final r = await checkRev();
    return r != null && r == h.rev;
  }

  /// copies of GET answers, kept in memory only (round 3: no business data stored on the device), dropped when
  /// anything is saved; [cacheTtl] only applies to an older server that cannot say whether data changed
  static const cacheTtl = Duration(seconds: 45);
  static const maxAge = Duration(minutes: 30);
  static int cacheGen = 0;
  static final _cache = <String, _Hit>{};
  static final _inflight = <String, Future<dynamic>>{};
  // round 86: order chats and push are always asked live (their writes do not move the book's change number, so a copy
  // kept here was shown with old counts / old messages)
  // round 131: a challan's activity and the WhatsApp log change without a book write (WhatsApp states) – never kept
  static bool _cacheable(String path) => !RegExp(r'^/(ai|auth|logs|api-logs|data|settings|notifications|users/me|rev|order-chat|push|whatsapp)\b').hasMatch(path) && !path.endsWith('/activity');
  static void clearCache() {
    cacheGen++;
    _cache.clear();
  }

  /// number of writes in flight (create / update / delete / submit) — drives the app-wide loader
  static final busy = ValueNotifier<int>(0);

  /// round 42: one action made of several calls (save the entries, then load the book again…) keeps ONE loader on
  /// from the first call to the last – hold() when it starts, release() when everything is done (also on an error)
  static void hold() => busy.value++;
  static void release() => busy.value = busy.value > 0 ? busy.value - 1 : 0;

  // ── auth ──
  static Future<M> login(String username, String password) async {
    http.Response r;
    try {
      r = await client.post(Uri.parse('$base/auth/login'), headers: {'Content-Type': 'application/json'}, body: jsonEncode({'username': username, 'password': password})).timeout(const Duration(seconds: 30));
    } catch (_) {
      throw ApiError('Could not reach the server at ${serverUrl()}');
    }
    dynamic d;
    try {
      d = jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      d = {};
    }
    if (r.statusCode < 200 || r.statusCode >= 300 || (d is Map && d['status'] == false)) {
      throw ApiError(str(d is Map ? (d['message'] ?? d['error'] ?? 'Login failed') : 'Login failed'));
    }
    final a = asMap(d is Map && d['data'] != null ? d['data'] : d);
    await setToken(str(a['token']));
    bookView.value = 'gst'; // round 91: every login starts in GST only
    viewKey = null;
    clearCache();
    await prefs.setString('me', jsonEncode(a['user']));
    return asMap(a['user']);
  }

  static M? savedUser() {
    try {
      final s = prefs.getString('me');
      return s == null ? null : asMap(jsonDecode(s));
    } catch (_) {
      return null;
    }
  }

  /// the logged-in user as the server has it now (role, permissions, default godown)
  static Future<M> me() async {
    final u = asMap(await rawApi('/auth/me'));
    if (u['id'] != null) await prefs.setString('me', jsonEncode(u));
    _idleMin(u['stpIdleMin']); // round 100
    if (u.containsKey('entryMinDate')) prefs.setString('entryMinDate', str(u['entryMinDate'])); // round 101
    if (u['cashParties'] is List) prefs.setString('cashParties', jsonEncode(u['cashParties'])); // round 101
    return u;
  }

  /// round 7 backend: a user changes their own default godown
  static Future<M> updateMe(M body) async {
    final u = asMap(await api('/auth/me', method: 'PUT', body: body));
    if (u['id'] != null) await prefs.setString('me', jsonEncode(u));
    return u;
  }

  /// round 101: the earliest date an entry may have (ENTRY_MIN_DATE in the server's .env, 7 Nov 2026 by default; '' = no
  /// lock). Challan, Sale, Purchase, Receipt, Payment, Transfer, General Entry and Expense / Income forms offer only this
  /// date or later; the server refuses an earlier one too.
  static String get entryMinDate {
    try {
      final v = prefs.getString('entryMinDate');
      if (v != null && (v.isEmpty || RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v))) return v;
    } catch (_) {}
    return '2026-11-07';
  }

  /// round 101: the parties whose challans are STP (Cash) by default (CASH_DEFAULT_PARTIES in the server's .env)
  static List<String> get cashParties {
    try {
      final v = prefs.getString('cashParties');
      if (v != null) return (jsonDecode(v) as List).map((e) => '$e').toList();
    } catch (_) {}
    return const ['SPH 31/10/2016', 'Sanjay Dhannani', 'Gautam Budh Baap'];
  }

  /// round 101: is this party one of [cashParties] (case, spaces, dots and slashes ignored; "Sanjay Dhannani Raipur" too)
  static bool isCashParty(M? p) {
    String k(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final n = k(str(p?['name']));
    if (n.isEmpty) return false;
    return cashParties.any((x) {
      final c = k(x);
      return c.isNotEmpty && (n == c || n.startsWith(c));
    });
  }

  /// round 100: minutes before GST + STP goes back to GST (STP_IDLE_MINUTES in the server's .env), kept on this device
  static void _idleMin(dynamic v) {
    final n = v is num ? v.round() : int.tryParse('${v ?? ''}');
    if (n != null && n >= 1 && n <= 720) prefs.setInt('stpIdleMin', n);
  }

  static Future<void> logout() async {
    _token = null; // round 116: at once – nothing sent from now on carries the old login
    await prefs.remove('stpMode'); // round 100: the next start never opens in GST + STP
    clearCache();
    bookView.value = 'gst'; // round 91: the next login starts in GST only
    viewKey = null;
    _rev = null;
    await setToken(null);
    await prefs.remove('me');
  }

  static Future<bool> health(String u) async {
    try {
      final r = await http.get(Uri.parse('$u/api/health')).timeout(const Duration(seconds: 10));
      return r.statusCode >= 200 && r.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  // ── REST resources ──
  static final parties = Crud('/parties');
  static final products = Crud('/products');
  static final categories = Crud('/categories');
  static final banks = Crud('/banks');
  static final godowns = Crud('/godowns');
  static final users = Crud('/users');
  static final vouchers = Crud('/vouchers');
  static final challans = Crud('/challans');
  static final purchases = Crud('/purchases');
  static final quotations = Crud('/quotations');
  static final transfers = Crud('/transfers');
  static Future<dynamic> settingsGet() => api('/settings');
  static Future<dynamic> settingsUpdate(M body) => api('/settings', method: 'PUT', body: body);
  static Future<dynamic> headsGet() => api('/heads');
  /// round 106: the registered details of a GSTIN (legal / trade name, status, state) – fills a party's Company name
  /// round 108: WhatsApp (MSG91) to the party of an approved challan, with the challan PDF (base64)
  static Future<dynamic> challanWhatsapp(String id, String pdfBase64) => api('/challans/${Uri.encodeComponent(id)}/whatsapp', method: 'POST', body: {'pdf': pdfBase64}, timeout: const Duration(seconds: 60));
  /// round 109: the WhatsApp state of a challan (accepted / sent / delivered / read / failed + MSG91's reason)
  static Future<dynamic> challanWhatsappState(String id) => api('/challans/${Uri.encodeComponent(id)}/whatsapp');
  /// round 131: the full history of one challan (created / edited / approved / WhatsApp / deleted), kept after a delete
  static Future<dynamic> challanActivity(String id) => api('/challans/${Uri.encodeComponent(id)}/activity');
  /// round 131: Administration › WhatsApp Activity – every WhatsApp message sent (Admin)
  static Future<dynamic> waActivity(M params) => api('/whatsapp/activity', params: params);
  /// round 109: the GST / WhatsApp API logs (Admin)
  static Future<dynamic> apiLogs(String which, {int limit = 200}) => api('/api-logs', params: {'api': which, 'limit': limit});
  /// round 114: the apps' API calls logged by the server (last 12 hours) and the summary per address
  static Future<dynamic> appLogs({String only = '', String q = '', int limit = 300}) => api('/api-logs', params: {'api': 'app', 'limit': limit, 'only': only, 'q': q});
  static Future<dynamic> appLogSummary() => api('/api-logs/summary');
  /// round 109: the GST details of a complete GSTIN. The same GSTIN typed again within 5 minutes is answered from the
  /// answer kept here – no new request (the server keeps one for 5 minutes too, for the other devices). A network /
  /// server error is not kept, so it may be tried again.
  /// round 170: a "no registration found" answer is not kept any more either: removing the GSTIN and typing it again
  /// asks the server again (before, the old "not found" came back for 5 minutes, with no new request).
  static Future<dynamic> gstLookup(String gstin) async {
    final g = gstin.replaceAll(RegExp(r'\s'), '').toUpperCase();
    final now = DateTime.now();
    gstCache.removeWhere((_, v) => now.difference(v.at) >= gstCacheFor);
    final hit = gstCache[g];
    if (hit != null) {
      if (hit.err != null) throw hit.err!;
      return hit.data;
    }
    try {
      // straight to the server (not the app's list cache, which follows the shop's change number, not 5 minutes)
      final r = await _get('/parties/gst-lookup/${Uri.encodeComponent(g)}', null, null);
      gstCache[g] = (at: DateTime.now(), data: r, err: null);
      return r;
    } on ApiError catch (e) {
      if (e.status == 400) gstCache[g] = (at: DateTime.now(), data: null, err: e); // a GSTIN the server calls invalid
      rethrow;
    }
  }

  static const gstCacheFor = Duration(minutes: 5);
  static final Map<String, ({DateTime at, dynamic data, ApiError? err})> gstCache = {};
  static Future<dynamic> headsReplace(M body) => api('/heads', method: 'PUT', body: body);
  static Future<dynamic> logsList(M params) => api('/logs', params: params);
  static Future<dynamic> logsCreate(M body) => api('/logs', method: 'POST', body: body);

  // ── computed read-models (server-side accounting math) ──
  static Future<dynamic> report(String name, [M? params]) => api('/reports/$name', params: params);

  // ── Excel / CSV import ──
  static Future<dynamic> importRows(String kind, List<M> rows, [String? type]) => api('/import/$kind', method: 'POST', body: {'rows': rows, if (type != null) 'type': type});

  // offline outbox access for the sync button
  static int pendingCount() => _Offline.pendingCount();
  static bool isOffline() => false; // round 3: live only
  static bool isSyncing() => _Offline.syncing;
  static DateTime? lastSyncAt() => _Offline.lastSync;
  static List<M> outbox() => _Offline.outbox();
  static Future<void> discard(String key) => _Offline.discard(key);
  static Future<void> retry(String key) => _Offline.retry(key);
  static Future<int> syncNow() => _Offline.syncNow();
  static void Function(int sent)? afterSync;
}

class Crud {
  final String base;
  Crud(this.base);
  Future<dynamic> list([M? params]) => Api.api(base, params: params);
  Future<dynamic> get(String id) => Api.api('$base/$id');
  Future<dynamic> create(M body) => Api.api(base, method: 'POST', body: body);
  Future<dynamic> update(String id, M body) => Api.api('$base/$id', method: 'PUT', body: body);
  Future<dynamic> remove(String id) => Api.api('$base/$id', method: 'DELETE');
  /// round 46: a delete the person made: the entry goes to its page's Deleted tab for 7 days (vouchers only)
  Future<dynamic> trash(String id) => Api.api('$base/$id', method: 'DELETE', params: {'trash': 1});
}

class _NetError implements Exception {
  /// round 114: the server did not answer in time (the API log shows Timeout, not Offline)
  final bool timeout;
  _NetError([this.timeout = false]);
}

/// round 39: one kept GET answer – its data, the server's tag for it, and the change number it belongs to
/// round 40: what a write's answer said (see [Api.onWrite])
class WriteInfo {
  final String path, method;
  final dynamic data;
  final String? before, after;
  final int writes;
  final bool clean;

  /// round 113: the body that was sent (a Settings switch is put into the book from it)
  final M? sent;
  WriteInfo(this.path, this.method, this.data, this.before, this.after, this.writes, this.clean, [this.sent]);
}

class _Hit {
  final dynamic data;
  String? etag;
  final String? rev;
  final DateTime at = DateTime.now();
  _Hit(this.data, this.etag, this.rev);
}

/// the tag sent with a GET (If-None-Match) and what came back
class _Tag {
  final String? sent;
  String? got, rev;
  bool notModified = false;
  _Tag(this.sent);
}

/// round 186: a 404 with no message of the server's own did not come from this software's backend (it always says
/// what was not found) – the web server in front answered. The message names the address, so it can be found in the
/// server's settings (nginx) or the backend can be updated.
String _plain404(String method, String path) =>
    'The server did not find $method ${path.split('?').first} (404 from the web server). Update the backend on the server and restart it.';

/// round 24: a short, clear message for a server reply that carried no message of its own
String _plain(int code) => switch (code) {
      400 => 'The server could not accept these details. Please check the form and try again.',
      403 => 'You do not have access to do this. Ask the admin.',
      404 => 'This record or page was not found on the server.',
      409 => 'This conflicts with an existing record.',
      413 => 'The file or data is too large to send.',
      >= 500 => 'The server had a problem ($code). Please try again in a moment.',
      _ => 'The server did not accept the request ($code).',
    };

/// Round 6 offline engine (cache + outbox), kept in a JSON file in the app's support folder.
class _Offline {
  static bool offline = false, syncing = false;
  static DateTime? lastSync;
  static List<M> _box = [];
  static M _idMap = {};
  static File? _cacheFile, _boxFile;
  static Timer? _timer;

  static Future<void> init() async {
    try {
      final dir = await getApplicationSupportDirectory();
      _cacheFile = File('${dir.path}/offline-cache.json');
      _boxFile = File('${dir.path}/offline-outbox.json');
      // round 3: no offline cache — remove the old one so no stale business data stays on the device
      if (await _cacheFile!.exists()) await _cacheFile!.delete();
      if (await _boxFile!.exists()) {
        final j = asMap(jsonDecode(await _boxFile!.readAsString()));
        _box = maps(j['box']);
        _idMap = asMap(j['idMap']);
      }
    } catch (_) {}
    Timer.periodic(const Duration(seconds: 30), (_) {
      if (_box.any((i) => i['status'] == 'pending')) syncNow();
    });
  }

  static void _emit() => Api.offlineState.value++;
  static Future<void> _saveBox() async {
    try {
      await _boxFile?.writeAsString(jsonOf({'box': _box, 'idMap': _idMap}));
    } catch (_) {}
  }

  static void setOffline(bool v) {
    if (offline != v) {
      offline = v;
      _emit();
      if (!v) syncSoon(200);
    }
  }

  static int pendingCount() => _box.where((i) => i['status'] == 'pending').length;
  static List<M> outbox() => [..._box]..sort((a, b) => n0(a['at']).compareTo(n0(b['at'])));

  static Future<void> discard(String key) async {
    _box.removeWhere((i) => i['key'] == key);
    await _saveBox();
    _emit();
  }

  static Future<void> retry(String key) async {
    final it = _box.where((x) => x['key'] == key).firstOrNull;
    if (it == null) return;
    it['status'] = 'pending';
    it.remove('error');
    await _saveBox();
    _emit();
    syncSoon(100);
  }

  static void syncSoon([int ms = 1500]) {
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: ms), syncNow);
  }

  // a number used on another device meanwhile → the next free one (offlineSync.jsx renumber)
  static final _moved = <String, String>{};
  static M? _renumber(M it, M fresh) {
    final b = {...asMap(it['body'])}, path = it['path'];
    for (final k in ['no', 'ref', 'vno']) {
      if (truthy(b[k]) && _moved.containsKey(b[k])) b[k] = _moved[b[k]];
    }
    bool taken(List<M> list, String key, dynamic val, dynamic id) => list.any((x) => x[key] == val && x['id'] != id);
    void bump(String key, List<M> list, String prefix) {
      final old = str(b[key]);
      if (old.isEmpty || !old.startsWith(prefix) || !taken(list, key, old, b['id'])) return;
      final n = nextNo([...list, ..._moved.values.map((v) => <String, dynamic>{key: v})], prefix, key);
      _moved[old] = n;
      b[key] = n;
    }

    if (path == '/challans' && truthy(b['no'])) {
      bump('no', maps(fresh['challans']), str(b['no']).replaceFirst(RegExp(r'\d+$'), ''));
    } else if (path == '/quotations' && truthy(b['no'])) {
      bump('no', maps(fresh['quotes']), 'QT-');
    } else if (path == '/purchases' && truthy(b['no'])) {
      bump('no', maps(fresh['purchases']).map((p) => <String, dynamic>{'id': p['inv'], 'no': p['invNo']}).toList(), str(b['no']).replaceFirst(RegExp(r'\d+$'), ''));
    } else if (path == '/vouchers') {
      final vs = maps(fresh['vouchers']);
      if (b['type'] == 'Receipt' && truthy(b['ref'])) bump('ref', vs.where((v) => v['type'] == 'Receipt').toList(), 'RCP-');
      if (b['type'] == 'Payment' && truthy(b['vno'])) bump('vno', vs.where((v) => v['type'] == 'Payment').toList(), 'PAY-');
    }
    return same(b, it['body']) ? null : b;
  }

  static Future<int> syncNow() async {
    if (syncing) return 0;
    final items = _box.where((i) => i['status'] == 'pending').toList()..sort((a, b) => n0(a['at']).compareTo(n0(b['at'])));
    if (items.isEmpty) return 0;
    syncing = true;
    _moved.clear();
    _emit();
    var sent = 0;
    var stop = false;
    try {
      M? fresh;
      for (final it in items) {
        final body = asMap(it['body']);
        final id = str(body['id']);
        if (id.isNotEmpty && it['path'] != '/logs') {
          try {
            final got = await Api.rawApi('${it['path']}/$id');
            if (got is Map && got['id'] != null) {
              await discard(str(it['key']));
              sent++;
              continue;
            }
          } on _NetError {
            stop = true;
            break;
          } catch (_) {}
        }
        try {
          fresh ??= asMap(await Api.rawApi('/data'));
          final nb = _renumber(it, fresh);
          if (nb != null) {
            it['note'] = 'Saved offline as ${str(body['no'] ?? body['vno'] ?? body['ref'])}, synced as ${str(nb['no'] ?? nb['vno'] ?? nb['ref'])} (number used on another device)';
            it['body'] = nb;
            await _saveBox();
          }
        } on _NetError {
          stop = true;
          break;
        } catch (_) {}
        try {
          await Api.rawApi(str(it['path']), method: 'POST', body: it['body']);
          await discard(str(it['key']));
          sent++;
          fresh = null;
        } on _NetError {
          stop = true;
          break;
        } on ApiError catch (e) {
          if (e.status == 401) {
            stop = true;
            break;
          }
          it['status'] = 'failed';
          it['error'] = e.message;
          await _saveBox();
        }
      }
      if (!stop) {
        lastSync = DateTime.now();
        setOffline(false);
      } else {
        setOffline(true);
      }
    } finally {
      syncing = false;
      _emit();
    }
    if (sent > 0) Api.afterSync?.call(sent);
    if (stop) syncSoon(20000);
    return sent;
  }
}
