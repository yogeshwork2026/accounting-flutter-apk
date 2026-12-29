// Round 170: printouts in Hindi. The print preview has a Language box (English / Hindi) next to the paper size; the
// choice is kept on this device, like the paper. In Hindi every label the app itself prints (titles, column headings,
// totals, "Amount in words", signatures…) is printed in Hindi; names, addresses, product names, numbers, GSTIN / HSN /
// CGST / SGST / IGST / PAN, STP and anything without a Hindi word here stay as they are (English).
//
// Why a special font: the PDF library (package:pdf) does not "shape" Hindi – it would print each letter on its own,
// so ि comes after its consonant and conjuncts (क्ष, त्र, र्) fall apart. tool/hindi_pdf_font.py shapes every Hindi
// word used below with HarfBuzz (the same engine Android and Chrome use) and writes:
//   • assets/fonts/HindiPdf-Regular.ttf / HindiPdf-Bold.ttf – Noto Sans Devanagari, each shaped glyph (with its exact
//     position) under a private code (U+E400…), and
//   • lib/core/print_hi_glyphs.dart – the Hindi word → private codes table.
// So a Hindi word in the PDF looks exactly as Android shows it. After adding or changing a Hindi word here, run
//   python3 tool/hindi_pdf_font.py
// (needs: pip install uharfbuzz fonttools). test/round170_hindi_print_test.dart fails when a word has no glyphs.
import 'dart:async' show Zone, runZoned;

import 'api.dart';
import 'print_hi_glyphs.dart';

/// the language of a printout: 'en' (the existing English print) or 'hi'
class PrintLang {
  static const ids = ['en', 'hi'];
  static const labels = {'en': 'English', 'hi': 'Hindi'};
  static const _key = 'printLang';

  /// the language this device prints in (English until Hindi is chosen in a print preview or Printing setup)
  static String get saved {
    try {
      final s = Api.prefs.getString(_key);
      return s == 'hi' ? 'hi' : 'en';
    } catch (_) {
      return 'en';
    }
  }

  static Future<void> save(String id) async {
    try {
      await Api.prefs.setString(_key, id == 'hi' ? 'hi' : 'en');
    } catch (_) {}
  }

  /// the language of the PDF being made right now: the preview runs each build inside [run] with its own choice
  /// (so two previews never mix); a PDF made without a preview (Share, Download) uses the saved language
  static String get current {
    final z = Zone.current[#printLang];
    if (z is String) return z;
    return saved;
  }

  static bool get hindi => current == 'hi';

  /// make a PDF in [lang]
  static Future<T> run<T>(String lang, Future<T> Function() f) => runZoned(f, zoneValues: {#printLang: lang == 'hi' ? 'hi' : 'en'});
}

/// the text as printed: translated to Hindi and shaped for the Hindi PDF font when the print is in Hindi, else
/// unchanged
String pdfText(String t) => PrintLang.hindi ? shapeHi(hiText(t)) : t;

/// "For (company)" under the signature: कृते (company) in Hindi
String forCo(String company) => PrintLang.hindi ? 'कृते $company' : 'For $company';

/// the amount in words in the print's language
String printWords(num amt, String Function(num) english) => PrintLang.hindi ? inWordsHi(amt) : english(amt);

// ───────────────────────── translation ─────────────────────────

/// English label (lower case) → Hindi. Only whole labels are looked up, so a name or an address is never changed
/// word by word. Terms with no common Hindi word (GST, GSTIN, HSN, CGST, SGST, IGST, PAN, STP, Dr / Cr amounts in
/// a column called GST…) stay in English.
const HI = <String, String>{
  // paper titles
  'tax challan': 'कर चालान',
  'cash challan': 'नकद चालान',
  'cash challan (cash part)': 'नकद चालान (नकद भाग)',
  'estimated challan': 'अनुमानित चालान',
  'estimated challan (stp part)': 'अनुमानित चालान (STP भाग)',
  'quotation': 'भाव पत्र',
  'quotation (gst)': 'भाव पत्र (GST)',
  'sale return / credit note': 'बिक्री वापसी / क्रेडिट नोट',
  'tax invoice': 'कर बीजक',
  'cash sale': 'नकद बिक्री',
  'receipt voucher': 'रसीद वाउचर',
  'payment voucher': 'भुगतान वाउचर',
  'expense voucher': 'खर्च वाउचर',
  'income voucher': 'आय वाउचर',
  'transfer voucher': 'ट्रांसफर वाउचर',
  'general entry': 'सामान्य प्रविष्टि',
  'purchase invoice': 'खरीद बीजक',
  'original for recipient': 'प्राप्तकर्ता के लिए मूल प्रति',
  'pending approval': 'स्वीकृति बाकी',
  'waiting for approval': 'स्वीकृति की प्रतीक्षा',
  'deleted': 'हटाया गया',
  'rejected': 'अस्वीकृत',
  'internal copy': 'आंतरिक प्रति',
  'supplier payment': 'सप्लायर भुगतान',
  'receipt': 'रसीद',
  'tax challan no': 'कर चालान नं.',
  'challan no': 'चालान नं.',
  'quotation no': 'भाव पत्र नं.',
  'stp sale no': 'STP बिक्री नं.',
  'stp part of': 'STP भाग',
  'receipt no': 'रसीद नं.',
  'voucher no': 'वाउचर नं.',
  'purchase no': 'खरीद नं.',
  'supplier bill no': 'सप्लायर बिल नं.',
  'no': 'नं.',
  'thank you': 'धन्यवाद',
  // company block and details
  'phone': 'फ़ोन',
  'email': 'ईमेल',
  'state code': 'राज्य कोड',
  'date': 'दिनांक',
  'made by': 'बनाने वाला',
  'against': 'किसके बदले',
  'paper challan': 'कागज़ी चालान',
  'narration': 'विवरण',
  'note': 'टिप्पणी',
  'bill to': 'बिल प्राप्तकर्ता',
  'dispatch': 'माल भेजा',
  'driver': 'ड्राइवर',
  'vehicle': 'वाहन',
  'mode': 'माध्यम',
  'account': 'खाता',
  'received from': 'प्राप्त किया',
  'note / remarks': 'टिप्पणी',
  'paid to': 'भुगतान पाने वाला',
  'paid by': 'भुगतान करने वाला',
  'paid from': 'भुगतान खाता',
  'received in': 'प्राप्ति खाता',
  'details': 'विवरण',
  'category': 'श्रेणी',
  'from account': 'किस खाते से',
  'to account': 'किस खाते में',
  'cheque no': 'चेक नं.',
  'bill': 'बिल',
  'rates': 'दरें',
  'inclusive of gst': 'GST सहित',
  'exclusive of gst': 'GST रहित',
  'source': 'स्रोत',
  'supplier': 'सप्लायर',
  'supply': 'आपूर्ति',
  'inter-state (igst)': 'अंतर-राज्यीय (IGST)',
  'intra-state (cgst + sgst)': 'राज्य के भीतर (CGST + SGST)',
  'stp purchase (no supplier)': 'STP खरीद (कोई सप्लायर नहीं)',
  'not yet (waiting for approval)': 'अभी नहीं (स्वीकृति की प्रतीक्षा)',
  'received': 'प्राप्त',
  'prepared by': 'तैयार करने वाला',
  'address': 'पता',
  'mobile': 'मोबाइल',
  'name': 'नाम',
  'customer': 'ग्राहक',
  // item table
  'product': 'उत्पाद',
  'description': 'विवरण',
  'unit': 'इकाई',
  'qty': 'मात्रा',
  'rate': 'दर',
  'rate (incl. gst)': 'दर (GST सहित)',
  'rate (excl. gst)': 'दर (GST रहित)',
  'incl. gst': 'GST सहित',
  'excl. gst': 'GST रहित',
  'taxable': 'कर योग्य',
  'amount': 'राशि',
  'freight amount': 'भाड़ा राशि',
  'freight': 'भाड़ा',
  'other expenses': 'अन्य खर्च',
  's no': 'क्र.सं.',
  'stock': 'स्टॉक',
  'selling price': 'बिक्री मूल्य',
  // totals
  'total qty': 'कुल मात्रा',
  'gst on rates': 'दरों पर GST',
  'inclusive': 'सहित',
  'exclusive': 'रहित',
  'discount': 'छूट',
  'claim': 'क्लेम',
  'taxable value': 'कर योग्य मूल्य',
  'sub total': 'उप योग',
  'round off': 'राउंड ऑफ',
  'gst bill total': 'GST बिल कुल',
  'stp part': 'STP भाग',
  'stp amount': 'STP राशि',
  'gst amount': 'GST राशि',
  'grand total': 'कुल योग',
  'total': 'कुल',
  'total tax': 'कुल कर',
  'credit to party': 'पार्टी को जमा',
  'total received': 'कुल प्राप्त',
  'balance due': 'शेष देय',
  'balance due now': 'अब शेष देय',
  'before balance': 'पिछला बकाया',
  'after balance': 'कुल बकाया',
  'amount in words': 'राशि शब्दों में',
  'bank details': 'बैंक विवरण',
  'terms & conditions': 'नियम एवं शर्तें',
  "receiver's signature": 'प्राप्तकर्ता के हस्ताक्षर',
  "customer's signature": 'ग्राहक के हस्ताक्षर',
  'authorised signatory': 'अधिकृत हस्ताक्षरकर्ता',
  'authorised signature': 'अधिकृत हस्ताक्षर',
  'this is a computer generated tax challan.': 'यह कंप्यूटर से बना कर चालान है।',
  // payments on a paper
  'cleared': 'चुकता बिल',
  'bill total': 'बिल कुल',
  'from this receipt': 'इस रसीद से',
  'opening balance': 'प्रारंभिक शेष',
  'advance (kept on account)': 'अग्रिम (खाते में रखा)',
  'purchase invoice no': 'खरीद बीजक नं.',
  'supplier bill': 'सप्लायर बिल',
  'invoice total': 'बीजक कुल',
  'total paid': 'कुल भुगतान',
  'paid': 'भुगतान',
  'balance': 'शेष',
  'on account': 'खाते पर',
  'stp paid': 'STP भुगतान',
  'bank paid': 'बैंक भुगतान',
  'cheque paid': 'चेक भुगतान',
  'advance adjusted': 'अग्रिम समायोजित',
  'sale return': 'बिक्री वापसी',
  // books and reports
  'type': 'प्रकार',
  'type / no': 'प्रकार / नं.',
  'vch no': 'वाउचर नं.',
  'debit': 'नामे',
  'credit': 'जमा',
  'opening': 'प्रारंभिक',
  'closing': 'अंतिम शेष',
  'gst debit': 'GST नामे',
  'gst credit': 'GST जमा',
  'stp debit': 'STP नामे',
  'stp credit': 'STP जमा',
  'sale': 'बिक्री',
  'payment': 'भुगतान',
  'purchase': 'खरीद',
  'expense': 'खर्च',
  'income': 'आय',
  'contra': 'कॉन्ट्रा',
  'journal': 'जर्नल',
  'pending': 'बाकी',
  'day book': 'रोज़नामचा',
  'ledger': 'खाता बही',
  'party': 'पार्टी',
  'code': 'कोड',
  'debtors & creditors': 'देनदार और लेनदार',
  'debtors': 'देनदार',
  'creditors': 'लेनदार',
  'receivable': 'प्राप्य',
  'payable': 'देय',
  'net': 'शुद्ध',
  'gst party': 'GST पार्टी',
  'stp party': 'STP पार्टी',
  'all categories': 'सभी श्रेणियाँ',
  'no category': 'कोई श्रेणी नहीं',
  'none': 'कोई नहीं',
  'category · city/outer': 'श्रेणी · शहर/बाहर',
  'total receivable': 'कुल प्राप्य',
  'total payable': 'कुल देय',
  'net receivable': 'शुद्ध प्राप्य',
  'net payable': 'शुद्ध देय',
  'a. debtors – amount to receive': 'A. देनदार – मिलने वाली राशि',
  'a. receivable – amount to receive': 'A. प्राप्य – मिलने वाली राशि',
  'b. creditors – amount to pay': 'B. लेनदार – देने वाली राशि',
  'a. payable – amount to pay': 'A. देय – देने वाली राशि',
  'b. summary': 'B. सारांश',
  'c. summary': 'C. सारांश',
  'b. summary by category': 'B. श्रेणी अनुसार सारांश',
  'c. summary by category': 'C. श्रेणी अनुसार सारांश',
  'receivable only: the parties with an amount to receive (net dr balance).': 'केवल प्राप्य: जिन पार्टियों से राशि मिलनी है (शुद्ध नामे शेष)।',
  'payable only: the parties with an amount to pay (net cr balance).': 'केवल देय: जिन पार्टियों को राशि देनी है (शुद्ध जमा शेष)।',
  'dr = net amount to receive, cr = net amount to pay. a party on the other side is marked, e.g. "name (customer)" under creditors is a customer who paid an advance.':
      'नामे = मिलने वाली शुद्ध राशि, जमा = देने वाली शुद्ध राशि। दूसरी ओर की पार्टी पर निशान है, जैसे लेनदार में "नाम (ग्राहक)" वह ग्राहक है जिसने अग्रिम दिया है।',
};

/// amounts end in Dr / Cr: नामे / जमा
const _DRCR = {'Dr': 'नामे', 'Cr': 'जमा'};

const _MON_HI = {
  'jan': 'जनवरी', 'feb': 'फ़रवरी', 'mar': 'मार्च', 'apr': 'अप्रैल', 'may': 'मई', 'jun': 'जून', //
  'jul': 'जुलाई', 'aug': 'अगस्त', 'sep': 'सितंबर', 'oct': 'अक्टूबर', 'nov': 'नवंबर', 'dec': 'दिसंबर',
};

/// words used by the patterns below
const _W = {'page': 'पृष्ठ', 'products': 'उत्पाद', 'entries': 'प्रविष्टियाँ', 'made': 'बनाया', 'tak': 'तक', 'se': 'से', 'stock': 'स्टॉक'};

String? _exact(String c) => HI[c.toLowerCase()];

final _date = RegExp(r'\b(\d{1,2}) (Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) (\d{4})\b');
String _dates(String s) => s.replaceAllMapped(_date, (m) => '${m[1]} ${_MON_HI[m[2]!.toLowerCase()]} ${m[3]}');

String _amt(String s) => _dates(s).replaceAllMapped(RegExp(r'(\d) (Dr|Cr)\b'), (m) => '${m[1]} ${_DRCR[m[2]]}');

final _pats = <(RegExp, String Function(Match))>[
  (RegExp(r'^Page (\d+) of (\d+)$'), (m) => '${_W['page']} ${m[1]} / ${m[2]}'),
  (RegExp(r'^As on (.+)$'), (m) => '${_dates(m[1]!)} ${_W['tak']}'),
  (RegExp(r'^generated (.+)$'), (m) => '${_dates(m[1]!)} ${_W['made']}'),
  (RegExp(r'^made (.+)$'), (m) => '${_dates(m[1]!)} ${_W['made']}'),
  (RegExp(r'^From (\d{1,2} [A-Z][a-z]{2} \d{4}|\d{2}-\d{2}-\d{4})$'), (m) => '${_dates(m[1]!)} ${_W['se']}'),
  (RegExp(r'^To (\d{1,2} [A-Z][a-z]{2} \d{4}|\d{2}-\d{2}-\d{4})$'), (m) => '${_dates(m[1]!)} ${_W['tak']}'),
  (RegExp(r'^(\d+) products?$'), (m) => '${m[1]} ${_W['products']}'),
  (RegExp(r'^(\d+) entr(?:y|ies)$'), (m) => '${m[1]} ${_W['entries']}'),
  (RegExp(r'^Stock: (.+)$'), (m) => '${_W['stock']}: ${m[1]}'),
  // a product line on a thermal roll: "5. Freight amount"
  (RegExp(r'^(\d+)\. (.+)$'), (m) => '${m[1]}. ${_exact(m[2]!) ?? m[2]}'),
  // "<category> total (3)" under Debtors / Creditors
  (RegExp(r'^(.+) total \((\d+)\)$'), (m) => '${m[1]} ${HI['total']} (${m[2]})'),
];

String _core(String c) {
  if (c.isEmpty) return c;
  final e = _exact(c);
  if (e != null) return e;
  // parts joined by " · " or "|"
  if (c.contains(' · ')) return c.split(' · ').map(_core).join(' · ');
  if (c.contains('|')) return c.split('|').map(_line).join('|');
  for (final (re, f) in _pats) {
    final m = re.firstMatch(c);
    if (m != null) return f(m);
  }
  // "Label: value" – only the label is translated
  final kv = RegExp(r'^([^:\n]{1,40}):(\s.*|)$').firstMatch(c);
  if (kv != null) {
    final k = _exact(kv[1]!.trim());
    if (k != null) return '$k:${_amt(kv[2]!)}';
  }
  // "Label (…)": Discount (5%), Total (12), Total receivable (3)
  final pr = RegExp(r'^(.+?) \((.*)\)$').firstMatch(c);
  if (pr != null) {
    final k = _exact(pr[1]!);
    if (k != null) return '$k (${_core(pr[2]!)})';
  }
  // "Label 1,234" / "Label ₹1,234 Dr": Opening ₹5,000 Dr, GST ₹1,200
  final lv = RegExp(r'^(.+?) ([₹\d+\-–].*)$').firstMatch(c);
  if (lv != null) {
    final k = _exact(lv[1]!);
    if (k != null) return '$k ${_amt(lv[2]!)}';
  }
  // "Name (Customer)" – the party's type in brackets
  final tail = RegExp(r'^(.*) \((Customer|Supplier)\)$').firstMatch(c);
  if (tail != null) return '${tail[1]} (${_exact(tail[2]!)})';
  return _amt(c);
}

String _line(String l) {
  final m = RegExp(r'^(\s*)(.*?)(\s*)$').firstMatch(l)!;
  return '${m[1]}${_core(m[2]!)}${m[3]}';
}

/// [t] with its labels in Hindi (line by line); anything not known stays as it is
String hiText(String t) => t.split('\n').map(_line).join('\n');

// ───────────────────────── amount in words (Indian system) ─────────────────────────
const _ONES = [
  '', 'एक', 'दो', 'तीन', 'चार', 'पाँच', 'छह', 'सात', 'आठ', 'नौ', 'दस', //
  'ग्यारह', 'बारह', 'तेरह', 'चौदह', 'पंद्रह', 'सोलह', 'सत्रह', 'अठारह', 'उन्नीस', 'बीस',
  'इक्कीस', 'बाईस', 'तेईस', 'चौबीस', 'पच्चीस', 'छब्बीस', 'सत्ताईस', 'अट्ठाईस', 'उनतीस', 'तीस',
  'इकतीस', 'बत्तीस', 'तैंतीस', 'चौंतीस', 'पैंतीस', 'छत्तीस', 'सैंतीस', 'अड़तीस', 'उनतालीस', 'चालीस',
  'इकतालीस', 'बयालीस', 'तैंतालीस', 'चवालीस', 'पैंतालीस', 'छियालीस', 'सैंतालीस', 'अड़तालीस', 'उनचास', 'पचास',
  'इक्यावन', 'बावन', 'तिरपन', 'चौवन', 'पचपन', 'छप्पन', 'सत्तावन', 'अट्ठावन', 'उनसठ', 'साठ',
  'इकसठ', 'बासठ', 'तिरसठ', 'चौंसठ', 'पैंसठ', 'छियासठ', 'सड़सठ', 'अड़सठ', 'उनहत्तर', 'सत्तर',
  'इकहत्तर', 'बहत्तर', 'तिहत्तर', 'चौहत्तर', 'पचहत्तर', 'छिहत्तर', 'सतहत्तर', 'अठहत्तर', 'उन्यासी', 'अस्सी',
  'इक्यासी', 'बयासी', 'तिरासी', 'चौरासी', 'पचासी', 'छियासी', 'सत्तासी', 'अट्ठासी', 'नवासी', 'नब्बे',
  'इक्यानबे', 'बानबे', 'तिरानबे', 'चौरानबे', 'पचानबे', 'छियानबे', 'सत्तानबे', 'अट्ठानबे', 'निन्यानबे',
];

String _hi3(int n) => [if (n >= 100) '${_ONES[n ~/ 100]} सौ', if (n % 100 > 0) _ONES[n % 100]].join(' ');

/// ₹6,584.50 → "रुपये छह हज़ार पाँच सौ चौरासी और पचास पैसे मात्र" (crore, lakh, hazaar as in [inWords])
String inWordsHi(num amt) {
  final r = (amt.abs() * 100).round();
  var n = r ~/ 100;
  final p = r % 100;
  if (r == 0) return 'शून्य रुपये मात्र';
  final out = <String>[];
  for (final (d, w) in const [(10000000, 'करोड़'), (100000, 'लाख'), (1000, 'हज़ार')]) {
    final q = n ~/ d;
    if (q != 0) {
      // more than 99 crore: the crores in words as hundreds / thousands ("एक सौ बीस करोड़")
      out.add('${q >= 1000 ? inWordsHi(q).replaceAll(RegExp(r'^रुपये | मात्र$'), '') : _hi3(q)} $w');
      n %= d;
    }
  }
  if (n != 0) out.add(_hi3(n));
  return 'रुपये ${out.isEmpty ? 'शून्य' : out.join(' ')}${p != 0 ? ' और ${_ONES[p]} पैसे' : ''} मात्र';
}

// ───────────────────────── shaping for the PDF font ─────────────────────────
final _deva = RegExp('[\u0900-\u097F\u200C\u200D]+');

/// each Hindi word → its shaped glyphs (private codes of assets/fonts/HindiPdf-*.ttf). A word that is not in the
/// table (should not happen – the test checks) is left as it is.
String shapeHi(String s) => s.replaceAllMapped(_deva, (m) => HI_GLYPHS[m[0]] ?? m[0]!);

/// every Hindi word this file can print (for the font tool and the test)
Iterable<String> hiWords() sync* {
  final all = [...HI.values, ..._DRCR.values, ..._MON_HI.values, ..._W.values, ..._ONES, 'सौ', 'करोड़', 'लाख', 'हज़ार', 'रुपये', 'पैसे', 'मात्र', 'और', 'शून्य', 'कृते'];
  for (final t in all) {
    for (final m in _deva.allMatches(t)) {
      yield m[0]!;
    }
  }
}
