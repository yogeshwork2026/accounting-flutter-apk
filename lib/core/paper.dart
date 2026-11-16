// Round 36: Printing Setup – the paper size this device prints on (A4, A5, 80 mm roll, 58 mm roll or a custom
// width × height). Kept on the device (each counter / printer can have its own paper), chosen in Settings →
// Printing setup and changeable in every print preview.
import 'dart:convert';

import 'package:pdf/pdf.dart';

import 'api.dart';

class Paper {
  final String id; // a4 | a5 | 80 | 58 | custom
  final double wMm, hMm; // custom only
  const Paper(this.id, [this.wMm = 0, this.hMm = 0]);

  static const a4 = Paper('a4');
  static const ids = ['a4', 'a5', '80', '58', 'custom'];
  static const labels = {
    'a4': 'A4 (210 × 297 mm)',
    'a5': 'A5 (148 × 210 mm)',
    '80': '80 mm thermal roll',
    '58': '58 mm thermal roll',
    'custom': 'Custom size',
  };

  /// thermal rolls (and a custom paper narrower than 100 mm) print the compact receipt layout
  bool get roll => id == '80' || id == '58' || (id == 'custom' && wMm > 0 && wMm < 100);

  /// a report (ledger, stock list…) on roll paper prints on A4 – its columns do not fit a roll
  Paper get forReport => roll ? a4 : this;

  String get name => id == 'custom' ? 'Custom ${_n(wMm)} × ${_n(hMm)} mm' : labels[id] ?? labels['a4']!;

  PdfPageFormat get fmt => switch (id) {
        'a5' => PdfPageFormat.a5,
        '80' => const PdfPageFormat(80 * PdfPageFormat.mm, double.infinity, marginAll: 4 * PdfPageFormat.mm),
        '58' => const PdfPageFormat(58 * PdfPageFormat.mm, double.infinity, marginAll: 2.5 * PdfPageFormat.mm),
        'custom' => PdfPageFormat(wMm * PdfPageFormat.mm, hMm * PdfPageFormat.mm),
        _ => PdfPageFormat.a4,
      };

  /// the page margin for the A4 / A5 / custom layouts (28 pt on A4, a little less on smaller paper)
  double get margin {
    if (roll) return id == '58' ? 2.5 * PdfPageFormat.mm : 4 * PdfPageFormat.mm;
    final w = fmt.width;
    return w >= 560 ? 28 : (w >= 400 ? 20 : 14);
  }

  Map<String, dynamic> toJson() => {'id': id, if (id == 'custom') 'w': wMm, if (id == 'custom') 'h': hMm};

  static Paper fromJson(dynamic j) {
    if (j is! Map) return a4;
    final id = '${j['id'] ?? ''}';
    if (!ids.contains(id)) return a4;
    if (id != 'custom') return Paper(id);
    final w = double.tryParse('${j['w']}') ?? 0, h = double.tryParse('${j['h']}') ?? 0;
    return valid(w, h).isEmpty ? Paper(id, w, h) : a4;
  }

  /// custom size limits: 40–420 mm wide, 40–2000 mm long
  static String valid(double w, double h) {
    if (w < 40 || w > 420) return 'Width must be 40 to 420 mm';
    if (h < 40 || h > 2000) return 'Height must be 40 to 2000 mm';
    return '';
  }

  @override
  bool operator ==(Object o) => o is Paper && o.id == id && o.wMm == wMm && o.hMm == hMm;
  @override
  int get hashCode => Object.hash(id, wMm, hMm);

  static String _n(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  static const _key = 'printPaper';

  /// the saved paper of this device (A4 until something else is chosen)
  static Paper get saved {
    try {
      final s = Api.prefs.getString(_key);
      return s == null || s.isEmpty ? a4 : fromJson(jsonDecode(s));
    } catch (_) {
      return a4;
    }
  }

  static Future<void> save(Paper p) async {
    try {
      await Api.prefs.setString(_key, jsonEncode(p.toJson()));
    } catch (_) {}
  }
}
