// Round 9: voice input. Every text / number input on the phone has a mic button: tap it, speak, and the words are
// typed into that field. It uses the phone's own speech recognition (Google voice typing) through the
// "plywood/voice" channel in MainActivity.kt, so no extra package is needed.
// Round 13: Windows and Linux have the mic too (see voice_desktop.dart and ui/voice_dialog.dart).
import 'dart:ffi' show Abi;
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

class Voice {
  static const _ch = MethodChannel('plywood/voice');

  /// round 13: the mic is shown on Android, Windows and Linux (64-bit Intel/AMD; the Linux engine has no ARM build here)
  static bool get available => !kIsWeb && (Platform.isAndroid || Platform.isWindows || (Platform.isLinux && Abi.current() == Abi.linuxX64));
  static bool get isDesktop => !kIsWeb && !Platform.isAndroid;

  /// every guess of the last [listen], best first (the phone gives up to 5)
  static List<String> lastAlternatives = const [];

  /// round 14: the first guess that gives something for this field (e.g. the first one with a number in an amount field)
  static String best(List<String> alts, String Function(String) convert) {
    for (final a in alts) {
      if (convert(a).isNotEmpty) return a;
    }
    return alts.isEmpty ? '' : alts.first;
  }

  /// opens the phone's "Speak now" screen and returns what was said (null when cancelled)
  static Future<String?> listen({String? prompt}) async {
    try {
      final r = await _ch.invokeMethod<String>('listen', {'prompt': prompt ?? 'Speak now', 'lang': 'en-IN'});
      // round 14: the phone sends up to 5 guesses, one per line, best first
      final alts = (r ?? '').split('\n').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
      lastAlternatives = alts;
      return alts.isEmpty ? null : alts.first;
    } on PlatformException catch (e) {
      throw VoiceError(e.message ?? 'Voice typing is not available on this phone');
    } on MissingPluginException {
      throw VoiceError('Voice typing is not available on this device');
    }
  }
}

/// round 110: continuous dictation on the phone (Android's own SpeechRecognizer, no "Speak now" pop-up). The words
/// are sent to [onEvent] as they are heard: ('partial', text), ('final', text) at each pause, ('state', 'listening'),
/// ('error', message) and ('end', why). It goes on listening after every pause until [dictateStop].
class VoiceDictation {
  static const _ch = Voice._ch;
  static void Function(String kind, String value)? onEvent;
  static bool _wired = false;
  static void _wire() {
    if (_wired) return;
    _wired = true;
    _ch.setMethodCallHandler((call) async {
      final kind = call.method.startsWith('dict') ? call.method.substring(4).toLowerCase() : call.method;
      try {
        onEvent?.call(kind, call.arguments?.toString() ?? '');
      } catch (_) {
        // a dictation event never breaks the app
      }
      return null;
    });
  }

  /// 'ok' (listening), 'unavailable' (no speech service: use [Voice.listen]) or 'denied' (no microphone permission)
  static Future<String> start({String lang = 'en-IN'}) async {
    _wire();
    try {
      return (await _ch.invokeMethod<String>('dictateStart', {'lang': lang})) ?? 'unavailable';
    } on MissingPluginException {
      return 'unavailable';
    } on PlatformException catch (e) {
      if (e.code == 'NO_METHOD') return 'unavailable';
      throw VoiceError(e.message ?? 'Voice typing is not available on this phone');
    }
  }

  static Future<void> stop() async {
    try {
      await _ch.invokeMethod('dictateStop');
    } catch (_) {
      // already stopped
    }
  }
}

class VoiceError implements Exception {
  final String message;
  VoiceError(this.message);
  @override
  String toString() => message;
}

const _ones = {
  'zero': 0, 'oh': 0, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10,
  'eleven': 11, 'twelve': 12, 'thirteen': 13, 'fourteen': 14, 'fifteen': 15, 'sixteen': 16, 'seventeen': 17, 'eighteen': 18, 'nineteen': 19,
  'twenty': 20, 'thirty': 30, 'forty': 40, 'fifty': 50, 'sixty': 60, 'seventy': 70, 'eighty': 80, 'ninety': 90,
};
// round 14: Hindi / Hinglish number words as heard by the recogniser ("do hazaar paanch sau" → 2500) – number fields only
const _hiOnes = {
  'ek': 1, 'do': 2, 'teen': 3, 'tin': 3, 'char': 4, 'chaar': 4, 'paanch': 5, 'panch': 5, 'pach': 5, 'chhe': 6, 'chhah': 6, 'che': 6, 'saat': 7, 'sat': 7,
  'aath': 8, 'aat': 8, 'nau': 9, 'das': 10, 'gyarah': 11, 'barah': 12, 'baarah': 12, 'pandrah': 15, 'bees': 20, 'bis': 20, 'pachchis': 25, 'pachis': 25,
  'tees': 30, 'chalis': 40, 'chaalis': 40, 'pachas': 50, 'pachaas': 50, 'saath': 60, 'sattar': 70, 'assi': 80, 'nabbe': 90,
};
const _hiScales = {'sau': 100, 'hazaar': 1000, 'hazar': 1000, 'hajar': 1000, 'hajaar': 1000, 'hazaar.': 1000, 'karod': 10000000, 'karor': 10000000};
const _halves = {'dedh': 1.5, 'derh': 1.5, 'dhai': 2.5, 'dhaai': 2.5, 'adhai': 2.5, 'half': 0.5, 'aadha': 0.5};
const _scales = {'hundred': 100, 'thousand': 1000, 'lakh': 100000, 'lakhs': 100000, 'lac': 100000, 'crore': 10000000, 'crores': 10000000, 'million': 1000000};

/// spoken words → a number for a number field: "5,200" → 5200, "₹ 1.5 lakh" → 150000, "twelve point five" → 12.5,
/// "two thousand five hundred" → 2500. Returns '' when nothing numeric was heard.
String voiceNumber(String said) {
  var s = said.toLowerCase().replaceAll(RegExp(r'[₹,]'), '').replaceAll(RegExp(r'\b(rs|rupees?|rupaye|only|percent|%)\b\.?'), ' ').trim();
  s = s.replaceAll(RegExp(r'(\d)\s*(k)\b'), r'$1 thousand');
  final words = s.split(RegExp(r'[\s\-]+')).where((w) => w.isNotEmpty).toList();
  double total = 0, cur = 0;
  bool any = false, neg = false, frac = false;
  var fracDigits = '';
  for (final w0 in words) {
    final w = w0.replaceAll(RegExp(r'[^a-z0-9.]'), '');
    if (w.isEmpty || w == 'and') continue;
    if (w == 'minus' || w == 'negative') {
      neg = true;
      continue;
    }
    if (w == 'point' || w == 'dot' || w == 'decimal') {
      frac = true;
      continue;
    }
    final n = double.tryParse(w) ?? (_halves[w] ?? (_hiOnes[w]?.toDouble()));
    if (frac && (n != null || _ones.containsKey(w))) {
      fracDigits += double.tryParse(w) != null ? w.replaceAll('.', '') : '${_ones[w] ?? _hiOnes[w] ?? ''}';
      any = true;
      continue;
    }
    if (n != null) {
      cur += n;
      any = true;
    } else if (_ones.containsKey(w)) {
      cur += _ones[w]!;
      any = true;
    } else if (_scales.containsKey(w) || _hiScales.containsKey(w)) {
      final sc = _scales[w] ?? _hiScales[w]!;
      if (cur == 0) cur = 1;
      if (sc == 100) {
        cur *= 100;
      } else {
        total += cur * sc;
        cur = 0;
      }
      any = true;
    } else if (any) {
      break; // a word after the number ends it ("5 pieces")
    }
  }
  if (!any) return '';
  var v = total + cur;
  if (fracDigits.isNotEmpty) v = double.parse('${v.truncate()}.$fracDigits') + (v - v.truncate());
  if (neg) v = -v;
  if (v == v.truncateToDouble() && v.abs() < 1e15) return v.toInt().toString();
  return v.toString();
}

/// spoken words → text for a field, following the field's kind
String voiceText(String said, {required String label, String? type}) {
  final l = label.toLowerCase();
  if (type == 'number') return voiceNumber(said);
  if (type == 'email' || l.contains('email')) {
    return said.toLowerCase().replaceAll(RegExp(r'\s+at\s+|\s+at the rate( of)?\s+'), '@').replaceAll(RegExp(r'\s+dot\s+'), '.').replaceAll(RegExp(r'\s+'), '');
  }
  if (RegExp(r'phone|mobile|pincode|pin code|account\s*no|cheque|upi', caseSensitive: false).hasMatch(l) && !l.contains('upi id')) {
    var d = said.replaceAll(RegExp(r'[^0-9]'), '');
    if (d.isEmpty) d = voiceDigits(said); // round 13: the desktop engine hears "nine eight seven…" as words
    if (d.isNotEmpty) return d;
  }
  if (RegExp(r'^(gstin|gst\s*(no|number)|pan(\s*no)?|ifsc(\s*code)?|vehicle\s*no|hsn|code)\b', caseSensitive: false).hasMatch(label.trim())) {
    return said.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  }
  return said;
}

/// round 13: "nine eight seven double six" → "98766" (phone, account and cheque numbers said digit by digit);
/// anything else falls back to [voiceNumber] ("twenty five" → "25")
String voiceDigits(String said) {
  final words = said.toLowerCase().split(RegExp(r'[\s,\-]+')).where((w) => w.isNotEmpty).toList();
  var out = '', rep = 1;
  for (final w in words) {
    if (w == 'double') {
      rep = 2;
    } else if (w == 'triple') {
      rep = 3;
    } else if (_ones.containsKey(w) && _ones[w]! < 10) {
      out += '${_ones[w]}' * rep;
      rep = 1;
    } else if (RegExp(r'^[0-9]+$').hasMatch(w)) {
      out += w * rep;
      rep = 1;
    } else {
      return voiceNumber(said).replaceAll(RegExp(r'[^0-9]'), '');
    }
  }
  return out;
}

/// round 37: a whole spoken sentence for the AI chat – the number words inside it become digits, the rest stays as
/// said: "challan for Sanjay five pieces locks" → "… 5 pieces …", "mobile nine eight seven six five four three two one
/// zero" → "mobile 9876543210", "two thousand five hundred cash" → "2500 cash". Words that are also normal Hindi words
/// ("do", "sat", "che") are left alone unless they come with "sau / hazaar".
String voiceSentence(String said) {
  // round 59: "Tax challan" is often heard as "text challan" / "text chalane" / "tex challan"
  said = said.replaceAllMapped(RegExp(r'\b(?:text|texts|tex|taks|tacks)\s+(chal+a+n\w*|chalan\w*|challan\w*|bill|invoice)\b', caseSensitive: false), (m) => 'tax ${m[1]!.toLowerCase().startsWith('chal') ? 'challan' : m[1]}');
  const amb = {'do', 'sat', 'che', 'tin', 'bis', 'saath', 'oh', 'aat', 'pach', 'char'};
  bool isNum(String w) => _ones.containsKey(w) || _hiOnes.containsKey(w) || _hiScales.containsKey(w) || const {'hundred', 'thousand', 'lakh', 'lac', 'lakhs', 'crore', 'double', 'triple', 'and'}.contains(w) || _halves.containsKey(w);
  final words = said.trim().split(RegExp(r'\s+'));
  final out = <String>[];
  var k = 0;
  // round 58: a qty unit after a Hindi number word makes it a number ("do piece" = 2 piece, "char sheet" = 4 sheet)
  final unit = RegExp(r'^(piece|pieces|pcs|pc|nag|sheet|sheets|qty|roll|rolls|box|set|sets|patti|nos|packet|packets)$');
  while (k < words.length) {
    final w = words[k].toLowerCase().replaceAll(RegExp(r'[,.!?]$'), '');
    // round 58: "point seven two" → ".72" (a design code like .72 White Matt: each digit after the point as said)
    if ((w == 'point' || w == 'dot') && k + 1 < words.length) {
      var j = k + 1;
      final ds = StringBuffer();
      while (j < words.length) {
        final x = words[j].toLowerCase().replaceAll(RegExp(r'[,.!?]$'), '');
        final d = RegExp(r'^\d+$').hasMatch(x) ? x : ((_ones[x] ?? 99) < 10 ? '${_ones[x]}' : null);
        if (d == null) break;
        ds.write(d);
        j++;
      }
      if (ds.isNotEmpty) {
        final prev = out.isNotEmpty && RegExp(r'^\d+$').hasMatch(out.last) ? out.removeLast() : '';
        out.add('$prev.$ds');
        k = j;
        continue;
      }
    }
    if (amb.contains(w) && _hiOnes.containsKey(w) && k + 1 < words.length && unit.hasMatch(words[k + 1].toLowerCase())) {
      out.add('${_hiOnes[w]}');
      k++;
      continue;
    }
    if (!isNum(w) || w == 'and' || (amb.contains(w) && !(k + 1 < words.length && _hiScales.containsKey(words[k + 1].toLowerCase())))) {
      out.add(words[k]);
      k++;
      continue;
    }
    var j = k;
    final run = <String>[];
    while (j < words.length) {
      final x = words[j].toLowerCase().replaceAll(RegExp(r'[,.!?]$'), '');
      if (!isNum(x)) break;
      if (x == 'and' && (j + 1 >= words.length || !isNum(words[j + 1].toLowerCase()))) break;
      run.add(x);
      j++;
    }
    final singles = run.where((x) => (_ones[x] ?? 99) < 10 || x == 'double' || x == 'triple').length;
    final v = singles >= 3 && singles == run.length ? voiceDigits(run.join(' ')) : voiceNumber(run.join(' '));
    out.add(v.isEmpty ? run.join(' ') : v);
    k = j;
  }
  return out.join(' ');
}
