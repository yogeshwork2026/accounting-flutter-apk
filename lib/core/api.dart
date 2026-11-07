// Port of src/apiRoutes.js + src/offline.js: every backend call the app makes, the auth token,
// the server address (saved on this device) and the standard response envelope. Round 3: offline mode removed —
// every read and write goes to the live API. Entries left in an old offline outbox are still sent once, then it is empty.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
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
    if (u != null && u.isNotEmpty) {
      await prefs.setString('serverUrl', u.replaceAll(RegExp(r'/+$'), ''));
    } else {
      await prefs.remove('serverUrl');
    }
  }

  static String get base => '${serverUrl()}/api';
  static String? getToken() => _token;
  static Future<void> setToken(String? t) async {
    _token = (t == null || t.isEmpty) ? null : t;
    if (_token != null) {
      await prefs.setString('token', _token!);
    } else {
      await prefs.remove('token');
    }
  }

  static Map<String, String> _headers() => {'Content-Type': 'application/json', if (_token != null) 'Authorization': 'Bearer $_token'};

  /// page length picked in a table pager applies to every paged list
  static int pageSizePref() => prefs.getInt('pgsz') ?? 0;

  static String _qs(Map<String, dynamic>? params) {
    if (params == null) return '';
    final e = params.entries.where((e) => e.value != null && e.value != '').map((e) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(str(e.value))}');
    final s = e.join('&');
    return '?$s';
  }

  /// the plain HTTP call (also used to send the offline entries)
  static Future<dynamic> rawApi(String path, {String method = 'GET', dynamic body, Map<String, dynamic>? params}) async {
    if (params != null && params['page'] != null && (params['pageSize'] == 10 || params['pageSize'] == 20) && !path.startsWith('/reports/alerts')) {
      final n = pageSizePref();
      if (n != 0) params = {...params, 'pageSize': n};
    }
    final uri = Uri.parse(base + path + _qs(params));
    active.value++;
    try {
      return await _send(uri, path, method, body);
    } finally {
      active.value--;
    }
  }

  /// requests in flight (reads too): drives the thin progress bar under the top bar
  static final active = ValueNotifier<int>(0);

  static Future<dynamic> _send(Uri uri, String path, String method, dynamic body) async {
    if (method != 'GET') trace('API $method $path');
    http.Response r;
    try {
      final req = http.Request(method, uri)..headers.addAll(_headers());
      if (body != null) req.body = jsonOf(body);
      final streamed = await req.send().timeout(const Duration(seconds: 45));
      r = await http.Response.fromStream(streamed);
    } on SocketException {
      throw _NetError();
    } on http.ClientException {
      throw _NetError();
    } on TimeoutException {
      throw _NetError();
    } on HandshakeException {
      throw _NetError();
    }
    if (r.statusCode == 401) {
      await setToken(null);
      await prefs.remove('me');
      if (!path.startsWith('/auth/login')) scheduleMicrotask(() => onAuthFail?.call());
      throw ApiError('Session expired', status: 401, auth: true);
    }
    dynamic d;
    try {
      final sw = Stopwatch()..start();
      d = jsonDecode(utf8.decode(r.bodyBytes));
      if (r.bodyBytes.length > 50000) trace('decode $path ${r.bodyBytes.length}B ${sw.elapsedMilliseconds}ms');
    } catch (_) {
      d = <String, dynamic>{};
    }
    if (r.statusCode < 200 || r.statusCode >= 300 || (d is Map && d['status'] == false)) {
      final m = d is Map ? (d['message'] ?? d['error'] ?? 'Request failed') : 'Request failed';
      throw ApiError(str(m), status: r.statusCode);
    }
    if (method != 'GET' && !RegExp(r'^/(logs|ai|auth)\b').hasMatch(path)) changes.add('api-write');
    if (d is Map && d['status'] != null && d.containsKey('data') && d['data'] != null) {
      if (d['data'] is List && d['total'] != null) {
        return <String, dynamic>{'rows': d['data'], 'total': d['total'], 'page': d['page'], 'pageSize': d['pageSize'], 'pages': d['pages'], if (d['summary'] != null) 'summary': d['summary']};
      }
      return d['data'];
    }
    return d;
  }

  /// authed call, always against the live server (round 3: no offline mode, no cached business data)
  static Future<dynamic> api(String path, {String method = 'GET', dynamic body, Map<String, dynamic>? params}) async {
    // a write shows the app-wide "working" loader until the server answers
    final show = method != 'GET' && !RegExp(r'^/(logs|ai)\b').hasMatch(path);
    if (show) busy.value++;
    try {
      return await rawApi(path, method: method, body: body, params: params);
    } on _NetError {
      throw ApiError('Could not reach the server. Check the internet connection and try again.', offline: true);
    } finally {
      if (show) busy.value--;
    }
  }

  /// number of writes in flight (create / update / delete / submit) — drives the app-wide loader
  static final busy = ValueNotifier<int>(0);

  // ── auth ──
  static Future<M> login(String username, String password) async {
    http.Response r;
    try {
      r = await http.post(Uri.parse('$base/auth/login'), headers: {'Content-Type': 'application/json'}, body: jsonEncode({'username': username, 'password': password})).timeout(const Duration(seconds: 30));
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
    return u;
  }

  /// round 7 backend: a user changes their own default godown
  static Future<M> updateMe(M body) async {
    final u = asMap(await api('/auth/me', method: 'PUT', body: body));
    if (u['id'] != null) await prefs.setString('me', jsonEncode(u));
    return u;
  }

  static Future<void> logout() async {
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
}

class _NetError implements Exception {}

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
