// Round 14: the same smarter search as the server, for lists filtered in the app (dropdowns, stock, categories).
// Extra spaces never matter; every word must match (in any order, written together or apart); when nothing matches
// exactly, related items are shown best first (typing mistakes, the start of a word, singular / plural).

String _clean(String q) => q.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}./\-]+', unicode: true), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
String _compact(String s) => s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');

List<String> searchWords(String q) => _clean(q).split(' ').where((w) => w.isNotEmpty).take(6).toList();

int _lev(String a, String b) {
  if ((a.length - b.length).abs() > 2) return 3;
  var prev = List<int>.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final c = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + c].reduce((x, y) => x < y ? x : y);
    }
    prev = cur;
  }
  return prev[b.length];
}

/// every word is in the text (spaces inside the text or the word do not matter: "18 mm" = "18mm")
bool exactMatch(String q, String text) {
  final ws = searchWords(q);
  if (ws.isEmpty) return true;
  final t = text.toLowerCase(), tc = _compact(text);
  return ws.every((w) {
    if (t.contains(w)) return true;
    final wc = _compact(w);
    if (wc.isNotEmpty && tc.contains(wc)) return true;
    return w.length > 3 && w.endsWith('s') && t.contains(w.substring(0, w.length - 1));
  });
}

/// how related a text is to the search (0 = not related); exact words score highest
double searchScore(String q, String text) {
  final ws = searchWords(q);
  if (ws.isEmpty) return 1;
  final tc = _compact(text), tw = _clean(text).split(' ').where((w) => w.isNotEmpty).toList();
  var total = 0.0, hit = 0;
  for (final w in ws) {
    final wc = _compact(w);
    var s = 0.0;
    if (wc.isNotEmpty && tc.contains(wc)) {
      s = 3;
    } else {
      for (final x in tw) {
        if (x.length >= 3 && (x.startsWith(wc) || wc.startsWith(x))) {
          s = s < 2 ? 2 : s;
        } else {
          final allow = wc.length >= 7 || (wc.length >= 5 && x.isNotEmpty && x[0] == wc[0]) ? 2 : wc.length >= 4 ? 1 : 0;
          if (allow > 0 && _lev(wc, x) <= allow) {
            s = s < 1.5 ? 1.5 : s;
          } else if (allow > 0 && x.length > wc.length && _lev(wc, x.substring(0, wc.length)) <= allow) {
            s = s < 1.2 ? 1.2 : s;
          }
        }
      }
    }
    if (s > 0) hit++;
    total += s;
  }
  return hit * 2 >= ws.length ? total / ws.length : 0;
}

/// filter a list: exact matches (in their order); when there are none, related ones best first
List<T> smartFilter<T>(Iterable<T> items, String q, String Function(T) textOf) {
  if (searchWords(q).isEmpty) return items.toList();
  final exact = items.where((x) => exactMatch(q, textOf(x))).toList();
  if (exact.isNotEmpty) return exact;
  final scored = <(T, double, int)>[];
  var i = 0;
  for (final x in items) {
    final s = searchScore(q, textOf(x));
    if (s > 0) scored.add((x, s, i));
    i++;
  }
  scored.sort((a, b) => b.$2 != a.$2 ? b.$2.compareTo(a.$2) : a.$3.compareTo(b.$3));
  return scored.map((e) => e.$1).toList();
}


/// round 131: a sound-alike key for Indian names typed in English – "Shree" = "Shri" = "Sree", "Agrawal" = "Aggarwal",
/// "Bhagwati" = "Bhagvati", "Traders" = "Tredars" is still caught by [similarScore]. Letters that sound the same are
/// made one, doubled letters one, and vowels inside a word dropped (they are spelt in many ways).
String phonKey(String s) {
  var t = s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]+'), ' ');
  const pairs = [
    ['ph', 'f'], ['bh', 'b'], ['dh', 'd'], ['th', 't'], ['kh', 'k'], ['gh', 'g'], ['jh', 'j'], ['ch', 'c'], ['sh', 's'],
    ['ck', 'k'], ['q', 'k'], ['w', 'v'], ['z', 'j'], ['x', 'ks'], ['ee', 'i'], ['oo', 'u'], ['y', 'i'],
  ];
  for (final p in pairs) {
    t = t.replaceAll(p[0], p[1]);
  }
  t = t.replaceAllMapped(RegExp(r'([a-z])\1+'), (m) => m[1]!);
  return t
      .split(' ')
      .where((w) => w.isNotEmpty)
      .map((w) => w.length <= 2 ? w : w[0] + w.substring(1).replaceAll(RegExp(r'[aeiou]'), ''))
      .join(' ');
}

/// round 131: how close a typed name is to a name (0 = not related): the normal [searchScore], else the sound-alike
/// keys (each typed word near a word of the name, small spelling differences allowed)
double similarScore(String q, String text) {
  final s = searchScore(q, text);
  if (s > 0) return s;
  final qw = phonKey(q).split(' ').where((w) => w.isNotEmpty).toList();
  if (qw.isEmpty) return 0;
  final tw = phonKey(text).split(' ').where((w) => w.isNotEmpty).toList();
  var hit = 0;
  for (final w in qw) {
    if (tw.any((x) => x == w || (w.length >= 3 && (x.startsWith(w) || w.startsWith(x) && x.length >= 3)) || (w.length >= 4 && _lev(w, x) <= 1))) hit++;
  }
  return hit * 2 >= qw.length && hit > 0 ? hit / qw.length : 0;
}
