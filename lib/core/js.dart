// Small helpers that give Dart the same loose behaviour the React app relies on
// (records are plain JSON maps, `+x` number coercion, truthiness, deep copies).
import 'dart:convert';
import 'dart:math' as math;

typedef M = Map<String, dynamic>;

/// JS `+x`: '' / null / false → 0, true → 1, numeric strings → number, anything else → NaN.
double num0(dynamic x) {
  if (x == null) return 0;
  if (x is num) return x.toDouble();
  if (x is bool) return x ? 1 : 0;
  if (x is String) {
    final t = x.trim();
    if (t.isEmpty) return 0;
    return double.tryParse(t) ?? double.nan;
  }
  return double.nan;
}

/// JS `+x || 0`
double n0(dynamic x) {
  final v = num0(x);
  return v.isNaN ? 0 : v;
}

/// JS truthiness
bool truthy(dynamic x) {
  if (x == null || x == false) return false;
  if (x is num) return x != 0 && !x.isNaN;
  if (x is String) return x.isNotEmpty;
  return true;
}

/// String of a value ('' for null), like `String(x ?? '')`
String str(dynamic x) => x == null ? '' : (x is double && x == x.truncateToDouble() && x.abs() < 1e15 ? x.toInt().toString() : x.toString());

/// loose equality `a == b` for ids (numbers vs strings)
bool eqId(dynamic a, dynamic b) {
  if (a == null || b == null) return a == b;
  return str(a) == str(b);
}

M asMap(dynamic x) => x is Map ? Map<String, dynamic>.from(x) : <String, dynamic>{};
List<dynamic> asList(dynamic x) => x is List ? x : const [];
List<M> maps(dynamic x) => asList(x).whereType<Map>().map((e) => e is M ? e : Map<String, dynamic>.from(e)).toList();

dynamic deepCopy(dynamic x) {
  if (x is Map) return x.map<String, dynamic>((k, v) => MapEntry(k.toString(), deepCopy(v)));
  if (x is List) return x.map(deepCopy).toList();
  return x;
}

String jsonOf(dynamic x) => jsonEncode(x, toEncodable: (o) => o.toString());

/// JSON.stringify-like equality (key order matters as in JS)
/// round 115 (speed): compared value by value, stopping at the first difference. It wrote both sides out as JSON text
/// first – on a save the app compared whole tables of the book that way, several times (seconds on a phone).
/// Same result as before except that the order of a map's keys no longer matters, and 1 equals 1.0.
bool same(dynamic a, dynamic b) => deepEq(a, b);

bool deepEq(dynamic a, dynamic b) {
  if (identical(a, b)) return true;
  if (a is Map) {
    if (b is! Map || a.length != b.length) return false;
    for (final e in a.entries) {
      final k = e.key;
      if (!b.containsKey(k)) return false;
      if (!deepEq(e.value, b[k])) return false;
    }
    return true;
  }
  if (a is List) {
    if (b is! List || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!deepEq(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is num && b is num) return a == b || (a.isNaN && b.isNaN);
  return a == b;
}

double sum<T>(Iterable<T> a, double Function(T) f) => a.fold(0.0, (s, x) => s + f(x));

String pad(dynamic v, int n, [String ch = '0']) => str(v).padLeft(n, ch);

double maxOf(Iterable<double> a, [double base = double.negativeInfinity]) => a.fold(base, (m, x) => math.max(m, x));

/// `parseInt` that tolerates trailing text, returns 0 when nothing parses (like `parseInt(x) || 0`)
int parseIntJs(String s) {
  final m = RegExp(r'^\s*[-+]?\d+').firstMatch(s);
  return m == null ? 0 : int.parse(m.group(0)!.trim());
}

extension MapGet on Map {
  String s(String k) => str(this[k]);
  double n(String k) => n0(this[k]);
  bool t(String k) => truthy(this[k]);
}

extension StrIfEmpty on String {
  String ifEmpty(String o) => isEmpty ? o : this;
}

/// debug trace to the file named in the PLY_TRACE environment variable (development only)
void Function(String)? _traceSink;
void setTraceSink(void Function(String) w) => _traceSink = w;
void trace(Object? m) => _traceSink?.call('$m');
