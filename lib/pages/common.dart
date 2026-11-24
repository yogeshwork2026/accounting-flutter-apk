// Shared bits for the screens: page arguments, and "refetch when the key or the data version changes"
// (React's useEffect(..., [deps, dv]) with useDataVersion()).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/widgets.dart';
import '../app/ctl.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'print.dart' show tablePdfBytes;
import 'statement.dart' show savePdf;

class PageArgs {
  final M? nav;
  const PageArgs({this.nav});
}

mixin Refetch<W extends StatefulWidget> on State<W> {
  final Map<String, String> _keys = {};

  // round 11: the page redraws (and so refetches) whenever data changes anywhere: a delete, a save from the + menu,
  // an approval… The dashboard and every list showed old data until the page was opened again.
  int _dv = store.dataVersion, _pv = -1;
  void _onStore() {
    if (mounted && store.dataVersion != _dv) {
      _dv = store.dataVersion;
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    store.addListener(_onStore);
  }

  @override
  void dispose() {
    store.removeListener(_onStore);
    super.dispose();
  }

  /// round 11: lists that load more rows as you scroll start again from page 1 after any change, so a deleted or
  /// edited row on an earlier page is not left on screen
  dynamic keepPage(dynamic page) {
    final v = store.dataVersion;
    // round 65: desktop page numbers – an edit or delete keeps you on the page you were on
    if (!scrollPaging) {
      _pv = v;
      return page;
    }
    if (_pv == -1 || v == _pv) {
      _pv = v;
      return page;
    }
    _pv = v;
    return 1;
  }

  /// runs [f] once for every new [key] (and again after any save anywhere in the app)
  void want(String slot, String key, Future<void> Function() f) {
    final k = '$key|${store.dataVersion}';
    if (_keys[slot] == k) return;
    _keys[slot] = k;
    scheduleMicrotask(() async {
      try {
        await f();
      } catch (_) {}
    });
  }

  /// current key still the same as when the request started? (drop stale answers)
  bool still(String slot, String key) => _keys[slot] == '$key|${store.dataVersion}';
  void setS(VoidCallback fn) {
    if (mounted) setState(fn);
  }
}

/// list response from the backend → {rows,total,page,pages,summary}
/// phone lists keep scrolling instead of paging: page 2, 3… are added under the rows already shown.
/// A refetch of page N (after a save) replaces only that part. Desktop keeps one page at a time.
M more(M old, M neu, [int? pageSize]) {
  final p = n0(neu['page']).toInt();
  if (!(scrollPaging || phoneLayout) || p <= 1) return neu; // round 10: desktop scrolls too
  final sp = n0(neu['pageSize']).toInt(); // the size the server really used comes first
  final ps = sp > 0 ? sp : (pageSize ?? n0(old['pageSize']).toInt());
  final keep = ps > 0 ? maps(old['rows']).take((p - 1) * ps).toList() : maps(old['rows']);
  return {...neu, 'rows': [...keep, ...maps(neu['rows'])]};
}

M listOf(dynamic d) {
  if (d is Map) return Map<String, dynamic>.from(d);
  final l = maps(d);
  return {'rows': l, 'total': l.length, 'page': 1, 'pages': 1};
}

/// equal-width card grid that wraps on narrow windows (.dash-row r4 / r5, .k-ins three)
class CardGrid extends StatelessWidget {
  final int cols;
  final List<Widget> children;
  final double gap;
  final double minW;
  /// same height for every card in a row (needs intrinsic sizes, so only for simple cards; forms and tables must not use it)
  final bool? equal;
  const CardGrid({super.key, required this.cols, required this.children, this.gap = 14, this.minW = 210, this.equal});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, cs) {
        final eq0 = equal ?? children.every((c) => c is TwoUp);
        final phone = isPhone(context);
        final g = phone ? 10.0 : this.gap;
        var n = cols;
        // phone: stat cards two to a row; other cards one per row
        final mw = phone && eq0 && children.every((c) => c is TwoUp) ? 150.0 : minW;
        while (n > 1 && (cs.maxWidth - g * (n - 1)) / n < mw) {
          n--;
        }
        final gap = g;
        final w = (cs.maxWidth - gap * (n - 1)) / n;
        final rows = <Widget>[];
        for (var i = 0; i < children.length; i += n) {
          final part = children.sublist(i, i + n > children.length ? children.length : i + n);
          final eq = equal ?? children.every((c) => c is TwoUp);
          final row = Row(crossAxisAlignment: eq ? CrossAxisAlignment.stretch : CrossAxisAlignment.start, children: [
            for (var j = 0; j < part.length; j++) ...[if (j > 0) SizedBox(width: gap), SizedBox(width: w, child: part[j])],
          ]);
          rows.add(eq ? IntrinsicHeight(child: row) : row);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < rows.length; i++) ...[if (i > 0) SizedBox(height: gap), rows[i]],
        ]);
      });
}

/// Export (round 39: a PDF instead of an Excel file – the same name as before, so every Export button makes a PDF).
/// The heading row and the rows become one table; numbers are shown in Indian style and put on the right.
/// Android / iOS: the share / "Save to" sheet opens with the PDF; desktop: it is saved in the Downloads folder.
Future<void> csv(String name, List<dynamic> head, List<List<dynamic>> rows) async {
  try {
    final h = head.map(str).toList();
    final w = h.length;
    // a column is "numbers" when every filled value in it is a number
    final numCol = <int>{
      for (var c = 0; c < w; c++)
        if (rows.any((r) => c < r.length && r[c] is num) && rows.every((r) => c >= r.length || r[c] == null || r[c] is num || str(r[c]).isEmpty)) c,
    };
    String cell(dynamic v, int c) {
      // money columns (by their heading) in Indian style with paise; counts and quantities as plain numbers
      if (v is num && _moneyHead.hasMatch(h[c])) return inGroup(v.toDouble());
      if (v is num) return v == v.roundToDouble() ? '${v.toInt()}' : '${r2(v)}';
      final t = str(v);
      return RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(t) ? dmy(t) : t;
    }

    final body = [
      for (final r in rows) [for (var c = 0; c < w; c++) c < r.length ? cell(r[c], c) : ''],
    ];
    final co = str(firstSettings(store.db)?['name']).ifEmpty('Plywood Accounts');
    final title = name.replaceAll(RegExp(r'[-_]+'), ' ').trim();
    final pretty = title.isEmpty ? 'Export' : title[0].toUpperCase() + title.substring(1);
    await savePdf(name, () => tablePdfBytes(pretty, [co, pretty, '${rows.length} row${rows.length == 1 ? '' : 's'} · ${fmtD(today())}'], h, body, right: numCol));
  } catch (e) {
    notify('Could not make the PDF: $e');
  }
}

final _moneyHead = RegExp(r'amount|amt|total|balance|debit|credit|value|price|rate|gst|taxable|paid|due|profit|cost|₹|cash|receiv|payab|outstanding|inflow|outflow|sale|purchase|expense|income|opening|closing|0-30|31-60|60\+|days due|avg', caseSensitive: false);

/// round 39: write an exported file to the Downloads folder (desktop) and say where it went
Future<void> saveExportFile(String file, List<int> bytes, String what) async {
  try {
    Directory? dir = await getDownloadsDirectory();
    dir ??= await getApplicationDocumentsDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}$file');
    await f.writeAsBytes(bytes);
    Toasts.push('$what saved: ${f.path}', 'ok');
  } catch (e) {
    notify('Could not save the $what: $e');
  }
}

/// round 65 (Windows / Linux app): Share opens Gmail. The PDF is saved in Downloads, a new Gmail message opens in the
/// browser (subject and a short note filled in), and the Downloads folder opens with the file picked, so it can be
/// dragged into the mail. Gmail on the web cannot take an attachment from another program, so this is the one step left.
bool get gmailShareOn => desktopApp && defaultTargetPlatform != TargetPlatform.macOS && (Platform.isWindows || Platform.isLinux);

/// the Gmail "new message" address with the subject and body filled in
String gmailComposeUrl({String to = '', String subject = '', String body = ''}) => Uri(
      scheme: 'https',
      host: 'mail.google.com',
      path: '/mail/',
      queryParameters: {'view': 'cm', 'fs': '1', if (to.isNotEmpty) 'to': to, 'su': subject, 'body': body},
    ).toString();

/// open a web address or a folder with the computer's own program (default browser / file manager)
Future<bool> openOnDesktop(String target) async {
  try {
    final r = Platform.isWindows
        ? await Process.run('rundll32', ['url.dll,FileProtocolHandler', target])
        : await Process.run('xdg-open', [target]);
    return r.exitCode == 0;
  } catch (_) {
    return false;
  }
}

/// show the saved file in the file manager (Windows: the folder with the file picked)
Future<void> revealOnDesktop(String path) async {
  try {
    if (Platform.isWindows) {
      await Process.run('explorer', ['/select,$path']);
    } else {
      await Process.run('xdg-open', [File(path).parent.path]);
    }
  } catch (_) {}
}

Future<void> gmailSharePdf(String name, List<int> bytes, {String? subject, String? body}) {
  final clean = name.replaceAll(RegExp(r'[^A-Za-z0-9._ -]+'), '-').trim().ifEmpty('share');
  return gmailShareFile(clean.toLowerCase().endsWith('.pdf') ? clean : '$clean.pdf', bytes, subject: subject, body: body);
}

/// any file (PDF, bilty photo …) through Gmail – see [gmailSharePdf]
Future<void> gmailShareFile(String file, List<int> bytes, {String? subject, String? body}) async {
  final clean = file.replaceAll(RegExp(r'\.[A-Za-z0-9]+$'), '');
  try {
    Directory? dir = await getDownloadsDirectory();
    dir ??= await getApplicationDocumentsDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}$file');
    await f.writeAsBytes(bytes);
    final co = str(firstSettings(store.db)?['name']);
    final su = subject ?? clean.replaceAll(RegExp(r'[-_]+'), ' ').trim();
    final bd = body ?? 'Hello,\n\nPlease find attached $file.\n\nRegards${co.isEmpty ? '' : '\n$co'}';
    final ok = await openOnDesktop(gmailComposeUrl(subject: su, body: bd));
    await revealOnDesktop(f.path);
    Toasts.push(ok ? 'Gmail is open in your browser. Attach $file from Downloads (the folder is open).' : 'PDF saved: ${f.path}. Could not open the browser – open Gmail and attach the file.', ok ? 'ok' : 'info');
  } catch (e) {
    notify('Could not share: $e');
  }
}

/// the old Excel export, kept for reports that need a spreadsheet (not used by any button since round 39)
Future<void> xlsx(String name, List<dynamic> head, List<List<dynamic>> rows) async {
  try {
    final bytes = xlsxBytes(name, head, rows);
    final stamp = DateTime.now().toIso8601String().substring(0, 19).replaceAll(':', '-');
    final file = '${name}_$stamp.xlsx';
    if (Platform.isAndroid || Platform.isIOS) {
      final uri = await FilePicker.saveFile(fileName: file, bytes: bytes, mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', dialogTitle: 'Save Excel file');
      if (uri != null) Toasts.push('Excel file saved: $file', 'ok');
      return;
    }
    await saveExportFile(file, bytes, 'Excel file');
  } catch (e) {
    notify('Could not save the Excel file: $e');
  }
}

String _xe(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

String _colName(int i) {
  var n = i + 1, s = '';
  while (n > 0) {
    final m = (n - 1) % 26;
    s = String.fromCharCode(65 + m) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

/// a one-sheet .xlsx: bold header row, numbers stored as numbers (so Excel can add them up), the rest as text
Uint8List xlsxBytes(String name, List<dynamic> head, List<List<dynamic>> rows) {
  final sb = StringBuffer('<?xml version="1.0" encoding="UTF-8" standalone="yes"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>');
  final all = [head, ...rows];
  for (var r = 0; r < all.length; r++) {
    sb.write('<row r="${r + 1}">');
    for (var c = 0; c < all[r].length; c++) {
      final v = all[r][c], ref = '${_colName(c)}${r + 1}', st = r == 0 ? ' s="1"' : '';
      if (r > 0 && v is num && v.isFinite) {
        sb.write('<c r="$ref"$st><v>${v is double ? r2(v) : v}</v></c>');
      } else {
        final t = str(v);
        if (t.isEmpty) continue;
        sb.write('<c r="$ref" t="inlineStr"$st><is><t xml:space="preserve">${_xe(t)}</t></is></c>');
      }
    }
    sb.write('</row>');
  }
  sb.write('</sheetData></worksheet>');
  final sheet = name.replaceAll(RegExp(r'[\\/?*\[\]:]'), ' ').trim();
  final files = <String, String>{
    '[Content_Types].xml':
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/></Types>',
    '_rels/.rels':
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml':
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets><sheet name="${_xe(sheet.isEmpty ? 'Sheet1' : (sheet.length > 31 ? sheet.substring(0, 31) : sheet))}" sheetId="1" r:id="rId1"/></sheets></workbook>',
    'xl/_rels/workbook.xml.rels':
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>',
    'xl/styles.xml':
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts><fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills><borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs><cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs></styleSheet>',
    'xl/worksheets/sheet1.xml': sb.toString(),
  };
  final arc = Archive();
  files.forEach((k, v) {
    final b = utf8.encode(v);
    arc.addFile(ArchiveFile(k, b.length, b));
  });
  return Uint8List.fromList(ZipEncoder().encode(arc));
}

/// round 21: a customer's name – in red, with a note, when a payment is due for more than 30 days (not Personal)
Widget partyWho(M db, dynamic id, String name, {String? s}) {
  final red = id != null && dueRed(db, id);
  return Who(name, s: s, red: red, tip: red ? dueNote(db, id) : null);
}

/// round 21: the colour of a customer's name as plain text (red when overdue), or [def]
Color? dueColor(M db, dynamic id, [Color? def]) => id != null && dueRed(db, id) ? C.bad : def;
