// Round 170: Hindi printouts. print.dart imports this file under the same `pw` prefix as package:pdf's widgets
// (with Text, TextSpan and TableHelper hidden there), so every pw.Text, pw.TextSpan and pw.TableHelper.fromTextArray
// of a printout goes through [pdfText]: in a Hindi print the labels are translated and shaped for the Hindi PDF font
// (lib/core/print_hi.dart); in an English print nothing changes – the text, the style and the layout are the same
// objects as before.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart' show PdfColor, PdfColors;
import 'package:pdf/widgets.dart' as p;

import '../core/api.dart';
import '../core/print_hi.dart';

/// the two Hindi PDF fonts (assets/fonts/HindiPdf-*.ttf), loaded once per isolate
class HindiPdfFonts {
  static p.Font? regular, bold;
  static Uint8List? regularBytes, boldBytes;

  /// load the fonts from the app's assets (main isolate)
  static Future<void> load() async {
    if (regular != null) return;
    regularBytes = (await rootBundle.load('assets/fonts/HindiPdf-Regular.ttf')).buffer.asUint8List();
    boldBytes = (await rootBundle.load('assets/fonts/HindiPdf-Bold.ttf')).buffer.asUint8List();
    use(regularBytes!, boldBytes!);
  }

  /// set the fonts from bytes (a background isolate gets the bytes from the main one)
  static void use(Uint8List r, Uint8List b) {
    regular = p.Font.ttf(ByteData.sublistView(r));
    bold = p.Font.ttf(ByteData.sublistView(b));
  }
}

/// [st] with the Hindi PDF font as its fallback (bold text gets the bold one); unchanged in an English print
p.TextStyle? hiStyle(p.TextStyle? st) {
  if (!PrintLang.hindi || HindiPdfFonts.regular == null) return st;
  final f = st?.fontWeight == p.FontWeight.bold ? HindiPdfFonts.bold! : HindiPdfFonts.regular!;
  return (st ?? const p.TextStyle()).copyWith(fontFallback: [f, ...?st?.fontFallback]);
}

dynamic _cell(dynamic v) => v is String ? pdfText(v) : v;

class Text extends p.Text {
  Text(
    String text, {
    p.TextStyle? style,
    super.textAlign,
    super.textDirection,
    super.softWrap,
    super.tightBounds,
    super.textScaleFactor,
    super.maxLines,
    super.overflow,
    super.hyphenation,
    super.lineSplitter,
  }) : super(pdfText(text), style: hiStyle(style));
}

class TextSpan extends p.TextSpan {
  TextSpan({p.TextStyle? style, String? text, super.baseline, super.children, super.annotation})
    : super(style: text == null ? style : hiStyle(style), text: text == null ? null : pdfText(text));
}

class TableHelper {
  /// package:pdf's TableHelper.fromTextArray with the headings and the cells (strings) through [pdfText]
  static p.Table fromTextArray({
    required List<List<dynamic>> data,
    p.EdgeInsetsGeometry cellPadding = const p.EdgeInsets.all(5),
    Map<int, p.AlignmentGeometry>? cellAlignments,
    p.TextStyle? cellStyle,
    int headerCount = 1,
    List<dynamic>? headers,
    p.EdgeInsetsGeometry? headerPadding,
    Map<int, p.AlignmentGeometry>? headerAlignments,
    p.TextStyle? headerStyle,
    p.TableBorder? border = const p.TableBorder(
      left: p.BorderSide(),
      right: p.BorderSide(),
      top: p.BorderSide(),
      bottom: p.BorderSide(),
      horizontalInside: p.BorderSide(),
      verticalInside: p.BorderSide(),
    ),
    Map<int, p.TableColumnWidth>? columnWidths,
    p.BoxDecoration? headerDecoration,
    p.OnCellTextStyle? textStyleBuilder,
  }) {
    final hi = PrintLang.hindi;
    return p.TableHelper.fromTextArray(
      data: hi ? [for (final r in data) [for (final c in r) _cell(c)]] : data,
      cellPadding: cellPadding,
      cellAlignments: cellAlignments,
      cellStyle: hiStyle(cellStyle),
      headerCount: headerCount,
      headers: hi && headers != null ? [for (final c in headers) _cell(c)] : headers,
      headerPadding: headerPadding,
      headerAlignments: headerAlignments,
      headerStyle: hiStyle(headerStyle),
      border: border,
      columnWidths: columnWidths,
      headerDecoration: headerDecoration,
      // a row style from the builder (bold rows) gets the Hindi font too; null still means "the cell style"
      textStyleBuilder: textStyleBuilder == null || !hi ? textStyleBuilder : (i, d, r) => hiStyle(textStyleBuilder(i, d, r) ?? cellStyle) ?? cellStyle,
    );
  }
}

// ───────────────────────── round 171: the party name in Hindi letters ─────────────────────────
// In a Hindi print the party name in the Bill To box (and the Supplier box of a purchase) is written in Hindi letters,
// by sound: "Yogesh Pandya" → "योगेश पंड्या". The server's AI writes the name (/ai/hindi-names); when it is not sure,
// or the server cannot be reached, the name stays in English (better English than a wrong Hindi name).
// The PDF library cannot shape free Hindi text (see print_hi.dart), so the Hindi name is drawn by Flutter itself (the
// same text engine as the app's screens, with Noto Sans Devanagari) as a sharp picture at 8× and put in the PDF at the
// size of the text it replaces.
class HindiNames {
  static final Map<String, String?> _hi = {}; // English name → Hindi (null = keep English); this app run
  static final Map<String, Uint8List> _png = {};
  static final Map<String, ({double w, double h})> _size = {};
  /// for tests: the server call
  static Future<dynamic> Function(List<String> names)? fetchHook;
  static void clear() {
    _hi.clear();
    _png.clear();
    _size.clear();
  }

  /// the Hindi of each name (asked from the server once per app run); a failure leaves the names in English
  static Future<void> fetch(List<String> names) async {
    final ask = names.map((n) => n.trim()).where((n) => n.isNotEmpty && !_hi.containsKey(n)).toSet().toList();
    if (ask.isEmpty) return;
    try {
      final r = fetchHook != null ? await fetchHook!(ask) : await Api.api('/ai/hindi-names', method: 'POST', body: {'names': ask}, timeout: const Duration(seconds: 25));
      final m = r is Map ? (r['names'] is Map ? r['names'] as Map : const {}) : const {};
      for (final n in ask) {
        final h = m[n];
        _hi[n] = h is String && h.trim().isNotEmpty ? h.trim() : null;
      }
    } catch (_) {
      // not kept: asked again on the next print
    }
  }

  static String? of(String name) => _hi[name.trim()];

  /// the name as a PDF widget: the Hindi name drawn as a picture when there is one, else the English text
  /// ([prepare] must have run for this name, size and weight before the page is built)
  static p.Widget widget(String name, double size, {bool bold = false, PdfColor? color}) {
    final k = _key(name, size, bold, color);
    final png = _png[k], sz = _size[k];
    if (!PrintLang.hindi || png == null || sz == null) return Text(name, style: p.TextStyle(fontSize: size, fontWeight: bold ? p.FontWeight.bold : null, color: color));
    return p.Image(p.MemoryImage(png), width: sz.w, height: sz.h, fit: p.BoxFit.fill);
  }

  static String _key(String name, double size, bool bold, PdfColor? color) => '${name.trim()}|$size|$bold|${color?.toInt() ?? 0}';

  /// fetch the Hindi of [name] and draw it, ready for [widget]. Does nothing in an English print.
  static Future<void> prepare(String name, double size, {bool bold = false, PdfColor? color}) async {
    if (!PrintLang.hindi || name.trim().isEmpty) return;
    await fetch([name]);
    final hi = of(name);
    final k = _key(name, size, bold, color);
    if (hi == null || _png.containsKey(k)) return;
    try {
      const scale = 8.0;
      final c = color ?? PdfColors.black;
      final pb = ui.ParagraphBuilder(ui.ParagraphStyle(fontFamily: 'NotoSansDevanagari', fontSize: size * scale, fontWeight: bold ? ui.FontWeight.w700 : ui.FontWeight.w400, maxLines: 1))
        ..pushStyle(ui.TextStyle(color: ui.Color.fromARGB(255, (c.red * 255).round(), (c.green * 255).round(), (c.blue * 255).round()), fontFamily: 'NotoSansDevanagari', fontFamilyFallback: const ['Noto Sans Devanagari', 'Nirmala UI', 'Mangal']))
        ..addText(hi);
      final para = pb.build()..layout(const ui.ParagraphConstraints(width: 100000));
      final w = para.maxIntrinsicWidth.ceil() + 2, h = para.height.ceil() + 2;
      if (w < 4 || h < 4) return;
      final rec = ui.PictureRecorder();
      ui.Canvas(rec).drawParagraph(para, const ui.Offset(1, 1));
      final img = await rec.endRecording().toImage(w, h);
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (bd == null) return;
      _png[k] = bd.buffer.asUint8List();
      _size[k] = (w: w / scale, h: h / scale);
    } catch (_) {
      // could not draw it: the English name is printed
    }
  }
}
