// Round 9: voice input. Every text / number input on the phone has a mic button: tap it, speak, and the words are
// typed into that field. It uses the phone's own speech recognition (Google voice typing) through the
// "plywood/voice" channel in MainActivity.kt, so no extra package is needed. On desktop the mic is not shown.
import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

class Voice {
  static const _ch = MethodChannel('plywood/voice');

  /// the mic is shown on Android only (Windows / Linux have no speech service for the app)
  static bool get available => !kIsWeb && Platform.isAndroid;

  /// opens the phone's "Speak now" screen and returns what was said (null when cancelled)
  static Future<String?> listen({String? prompt}) async {
    try {
      final r = await _ch.invokeMethod<String>('listen', {'prompt': prompt ?? 'Speak now', 'lang': 'en-IN'});
      final t = r?.trim();
      return t == null || t.isEmpty ? null : t;
    } on PlatformException catch (e) {
      throw VoiceError(e.message ?? 'Voice typing is not available on this phone');
    } on MissingPluginException {
      throw VoiceError('Voice typing is not available on this device');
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
    final n = double.tryParse(w);
    if (frac && (n != null || _ones.containsKey(w))) {
      fracDigits += n != null ? w.replaceAll('.', '') : '${_ones[w]}';
      any = true;
      continue;
    }
    if (n != null) {
      cur += n;
      any = true;
    } else if (_ones.containsKey(w)) {
      cur += _ones[w]!;
      any = true;
    } else if (_scales.containsKey(w)) {
      final sc = _scales[w]!;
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
    final d = said.replaceAll(RegExp(r'[^0-9]'), '');
    if (d.isNotEmpty) return d;
  }
  if (RegExp(r'^(gstin|gst\s*(no|number)|pan(\s*no)?|ifsc(\s*code)?|vehicle\s*no|hsn|code)\b', caseSensitive: false).hasMatch(label.trim())) {
    return said.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  }
  return said;
}
