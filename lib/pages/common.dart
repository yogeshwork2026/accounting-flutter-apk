// Shared bits for the screens: page arguments, and "refetch when the key or the data version changes"
// (React's useEffect(..., [deps, dv]) with useDataVersion()).
import 'dart:async';
import 'dart:math' as math;
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/widgets.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'print.dart' show tablePdfBytes;
import 'statement.dart' show savePdf;

/// round 116 (loading only what is needed): true once the whole book is in. While it is still coming (right after
/// sign-in or a GST / GST + STP switch) the app-wide loader shows until it is; false when it could not be loaded (the
/// reason is shown). Forms and detail pages that still work on the whole book call this first.
Future<bool> bookReady() async {
  if (store.full) return true;
  if (store.db == null) return false;
  Api.hold();
  try {
    await store.ensureFull();
  } finally {
    Api.release();
  }
  if (!store.full) notify(store.fullErr.isNotEmpty ? store.fullErr : 'Could not load the entries – please try again');
  return store.full;
}

/// round 119: a form whose figures depend on the party picked on it (dues, advance, credit limit, last rates): the
/// party's own rows are loaded when it is picked, then the form redraws ([then] runs first, e.g. to fill the amount)
mixin NeedParty<W extends StatefulWidget> on State<W> {
  final Set<String> _askedParties = {};
  void needParty(Iterable<dynamic> parties, [VoidCallback? then]) {
    final ids = [for (final p in parties) if (str(p).isNotEmpty && !store.hasParty(p) && !_askedParties.contains(str(p))) str(p)];
    if (ids.isEmpty) return;
    _askedParties.addAll(ids);
    store.need(parties: ids).then((ok) {
      if (ok && mounted) setState(() => then?.call());
    });
  }
}

/// round 116: a page that still works on the whole book: its own small loader until the book is in (the rest of the
/// app – menu, Dashboard, reports – works meanwhile)
class NeedsBook extends StatelessWidget {
  final WidgetBuilder builder;
  const NeedsBook({super.key, required this.builder});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: store,
        builder: (ctx, _) {
          if (store.full) return builder(ctx);
          if (store.fullErr.isNotEmpty) {
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(store.fullErr, textAlign: TextAlign.center, style: ts(color: C.mu)),
                const SizedBox(height: 12),
                Btn.primary('Try again', key: const ValueKey('book-retry'), icon: 'RotateCcw', onTap: () => store.ensureFull()),
              ]),
            );
          }
          store.ensureFull();
          return const Padding(padding: EdgeInsets.symmetric(vertical: 40), child: Center(child: Loader(label: 'Loading entries…')));
        },
      );
}

/// round 120: a page that needs a few rows more than the masters (e.g. every opening entry): its own small loader
/// while [load] brings them, then the page
class NeedsRows extends StatefulWidget {
  final Future<bool> Function() load;
  final WidgetBuilder builder;
  const NeedsRows({super.key, required this.load, required this.builder});
  @override
  State<NeedsRows> createState() => _NeedsRowsState();
}

class _NeedsRowsState extends State<NeedsRows> {
  late Future<bool> _f = widget.load();
  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
        future: _f,
        builder: (ctx, s) {
          if (s.connectionState != ConnectionState.done) {
            return const Padding(padding: EdgeInsets.symmetric(vertical: 40), child: Center(child: Loader(label: 'Loading entries…')));
          }
          if (s.data == true) return widget.builder(ctx);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('Could not load the entries', textAlign: TextAlign.center, style: ts(color: C.mu)),
              const SizedBox(height: 12),
              Btn.primary('Try again', key: const ValueKey('rows-retry'), icon: 'RotateCcw', onTap: () => setState(() => _f = widget.load())),
            ]),
          );
        },
      );
}

class PageArgs {
  final M? nav;
  const PageArgs({this.nav});
}

mixin Refetch<W extends StatefulWidget> on State<W> {
  final Map<String, String> _keys = {};

  // round 11: the page redraws (and so refetches) whenever data changes anywhere: a delete, a save from the + menu,
  // an approval… The dashboard and every list showed old data until the page was opened again.
  int _dv = store.dataVersion;
  bool _full = store.full;
  void _onStore() {
    if (mounted && (store.dataVersion != _dv || store.full != _full)) {
      _dv = store.dataVersion;
      _full = store.full; // round 117: the whole book came in the background – redraw with its figures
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

  /// round 11: lists that load more rows as you scroll started again from page 1 after any change, so a deleted or
  /// edited row on an earlier page was not left on screen.
  /// round 178: they no longer do. Going back to page 1 cut a long list down to its first rows: the list jumped to the
  /// top and the rows the user had scrolled to were gone. The page number now stays, and the page loads every row it
  /// shows again in one go ([pageKeeping]) – so each row gets its new details, a deleted row goes, and the list keeps
  /// its length, order, filters and scroll place. Desktop page numbers stay on their page as before (round 65).
  dynamic keepPage(dynamic page) => page;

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

/// round 178: the rows of a list loaded again keep the order they had on screen. An edited row stays where it was
/// (even when its new date or amount would sort it elsewhere), a row that is gone leaves, and a row that is new to the
/// list goes where the server puts it (a new receipt at the top). Rows without an id (or with the same id twice) are
/// left in the server's order.
List<M> keepRowOrder(List<M> old, List<M> fresh) {
  String id(M r) => str(r['id']);
  final at = <String, int>{};
  for (var i = 0; i < old.length; i++) {
    final k = id(old[i]);
    if (k.isEmpty || at.containsKey(k)) return fresh;
    at[k] = i;
  }
  final seen = <String>{};
  for (final r in fresh) {
    if (id(r).isEmpty || !seen.add(id(r))) return fresh;
  }
  final kept = [for (final r in fresh) if (at.containsKey(id(r))) r]..sort((a, b) => at[id(a)]!.compareTo(at[id(b)]!));
  var k = 0;
  return [for (final r in fresh) at.containsKey(id(r)) ? kept[k++] : r];
}

/// round 178: one answer for a list page, and how it goes into the rows on screen ([into])
class Kept {
  final M d;
  final bool all; // true: [d] holds every row shown (pages 1 … N) and replaces them
  final int? ps;
  const Kept(this.d, this.all, [this.ps]);
  M into(M cur) => all ? d : more(cur, d, ps);
}

/// round 178: the largest number of rows one list call asks for (the server's lists allow 200)
const KEEP_MAX = 200;

/// round 178 (lists keep their place after an edit): page [page] of [ps] rows, asked with [ask] (page, size).
/// When the list on screen already shows pages 1 … [page] (a phone list scrolled down) and is loaded again – after an
/// edit, a delete, an approval or a save elsewhere – all of those rows come again in as few calls as possible (up to
/// [KEEP_MAX] rows a call) and replace the rows on screen: the list keeps its length and order, every row gets its new
/// details, a deleted row goes. Before, the list went back to its first page (the scroll place and the rows below
/// were lost). A first load, the next page while scrolling, or a new filter ask for one page as before.
/// [grows]: the list adds pages under the rows shown (default: phone lists, which load more as you scroll).
/// [order]: the rows already on screen keep their order (see [keepRowOrder]); off for ledgers and the Day Book, whose
/// running balances and date groups follow the server's order.
Future<Kept> pageKeeping(M old, int page, int ps, Future<dynamic> Function(int page, int size) ask, {bool? grows, bool order = true}) async {
  final again = page > 1 && ps > 0 && (grows ?? (scrollPaging || phoneLayout)) && n0(old['page']).toInt() >= page && maps(old['rows']).isNotEmpty;
  if (!again) return Kept(listOf(await ask(page, ps)), false, ps);
  final want = page * ps;
  final chunk = ps >= KEEP_MAX ? ps : ps * (KEEP_MAX ~/ ps);
  final calls = (want / chunk).ceil();
  var parts = await Future.wait([for (var k = 1; k <= calls; k++) ask(k, math.min(chunk, want)).then(listOf)]);
  // a server that sends fewer rows a call than asked (its own limit): every page on screen, one call each
  final got = n0(parts.first['pageSize']).toInt();
  if (got > 0 && got < math.min(chunk, want)) {
    parts = await Future.wait([for (var k = 1; k <= page; k++) ask(k, ps).then(listOf)]);
  }
  var rows = [for (final x in parts) ...maps(x['rows'])];
  if (order) rows = keepRowOrder(maps(old['rows']), rows);
  final total = n0(parts.first['total'] ?? rows.length).toInt();
  final pages = math.max(1, (total / ps).ceil());
  return Kept({
    ...parts.first,
    'rows': rows.length > want ? rows.take(want).toList() : rows,
    'page': math.min(page, pages),
    'pageSize': ps,
    'pages': pages,
  }, true, ps);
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
    final co = str(firstSettings(store.db)?['name']).ifEmpty('Accounting');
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

/// round 65 (Windows / Linux app): Share opened Gmail; since round 148 it opens WhatsApp (see [whatsappShareFile]). The PDF is saved in Downloads, a new Gmail message opens in the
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

/// round 148: Share on the Windows / Linux app goes to WhatsApp. The file is saved in Downloads, WhatsApp Web opens in
/// the browser with a short note ready (and the chat of [phone] when it is known); when the browser cannot be opened the
/// WhatsApp desktop app is used (whatsapp://). On Windows the file is also put on the clipboard, so Ctrl+V in the chat
/// attaches it; the Downloads folder opens with the file picked, so it can be dragged in too.
String whatsappWebUrl({String phone = '', String text = ''}) => Uri(
      scheme: 'https',
      host: 'web.whatsapp.com',
      path: '/send',
      queryParameters: {if (waPhone(phone).isNotEmpty) 'phone': waPhone(phone), 'text': text},
    ).toString();

String whatsappAppUrl({String phone = '', String text = ''}) =>
    'whatsapp://send?${waPhone(phone).isNotEmpty ? 'phone=${waPhone(phone)}&' : ''}text=${Uri.encodeComponent(text)}';

/// digits only, with 91 in front of a 10 digit Indian number
String waPhone(String p) {
  final d = p.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.length == 10) return '91$d';
  if (d.length == 11 && d.startsWith('0')) return '91${d.substring(1)}';
  return d.length >= 11 ? d : '';
}

/// Windows: put the saved file on the clipboard (as a file, like Ctrl+C in Explorer)
Future<bool> copyFileToClipboard(String path) async {
  if (!Platform.isWindows) return false;
  try {
    final r = await Process.run('powershell', ['-NoProfile', '-Command', "Set-Clipboard -Path '${path.replaceAll("'", "''")}'"]);
    return r.exitCode == 0;
  } catch (_) {
    return false;
  }
}

/// any file (PDF, bilty photo …) through WhatsApp – see [gmailSharePdf] (the name is kept for the old call sites)
Future<void> gmailShareFile(String file, List<int> bytes, {String? subject, String? body, String phone = ''}) => whatsappShareFile(file, bytes, subject: subject, body: body, phone: phone);

Future<void> whatsappShareFile(String file, List<int> bytes, {String? subject, String? body, String phone = ''}) async {
  final clean = file.replaceAll(RegExp(r'\.[A-Za-z0-9]+$'), '');
  try {
    Directory? dir = await getDownloadsDirectory();
    dir ??= await getApplicationDocumentsDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}$file');
    await f.writeAsBytes(bytes);
    final co = str(firstSettings(store.db)?['name']);
    final su = subject ?? clean.replaceAll(RegExp(r'[-_]+'), ' ').trim();
    final tx = body ?? '$su\nPlease find the attached $file.${co.isEmpty ? '' : '\n$co'}';
    final clip = await copyFileToClipboard(f.path);
    var how = 'WhatsApp Web';
    var ok = await openOnDesktop(whatsappWebUrl(phone: phone, text: tx));
    if (!ok) {
      how = 'WhatsApp';
      ok = await openOnDesktop(whatsappAppUrl(phone: phone, text: tx));
    }
    await revealOnDesktop(f.path);
    Toasts.push(
        ok
            ? '$how is open. ${clip ? 'Press Ctrl+V in the chat to attach $file' : 'Attach $file from Downloads (the folder is open)'}.'
            : 'File saved: ${f.path}. Could not open WhatsApp – open it and attach the file from Downloads.',
        ok ? 'ok' : 'info');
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

/// round 21 / 131: a party's name in the colour of its due step – orange at 30 days, red after 40, blinking after 50,
/// locked (a lock after the name) at 60. Debtors and Creditors alike; never for Personal.
Widget partyWho(M db, dynamic id, String name, {String? s, M? row}) {
  // round 117: a server row brings the party's due age with it (dueDays / dueSince / dueLevel), so the list needs no whole book
  if (row != null && row.containsKey('dueDays') && !store.full) {
    final n = n0(row['dueDays']).toInt();
    final lv = row.containsKey('dueLevel') ? str(row['dueLevel']) : dueTier(n);
    return Who(name, s: s, level: lv, tip: lv.isNotEmpty ? dueNoteOf(n, row['dueSince'], sup: str(row['partyType']).ifEmpty(str(row['type'])) == 'Supplier') : null);
  }
  if (!store.full && _dashDue(id) != null) return partyWho(db, id, name, s: s, row: {..._dashDue(id)!, 'type': partyById(db, id)?['type']}); // round 137
  final lv = id == null ? '' : dueLevel(db, id);
  return Who(name, s: s, level: lv, tip: lv.isNotEmpty ? dueNote(db, id) : null);
}

/// round 137: party id → {days, since, level} of the Dashboard's Due / Locked Debtors (the same server rules), so a list
/// whose rows carry no due step (an older server, a page without the whole book) still shows the colours
final Map<String, M> dueDash = {};
void noteDueDebtors(M dd, {bool all = true}) {
  if (all) dueDash.clear();
  for (final k in const ['due', 'high', 'locked']) { // round 178: + High Due
    for (final p in maps(asMap(dd[k])['parties'])) {
      if (str(p['id']).isNotEmpty) dueDash[str(p['id']).toLowerCase()] = {'dueDays': p['days'], 'dueSince': p['since'], 'dueLevel': p['level']};
    }
  }
}

/// round 137: the due step of a party known from the Dashboard ('' when it is not 30 days due there)
M? _dashDue(dynamic id) => id == null ? null : dueDash[str(id).toLowerCase()];

/// round 136: the due step of a party: from the server's row (dueLevel / dueDays, worked out on the whole book) when it
/// has one, else from the book on the phone (once the whole book is in)
String dueLevelOf(M db, dynamic id, [M? row]) {
  if (row != null && (row.containsKey('dueLevel') || row.containsKey('dueDays'))) {
    return row.containsKey('dueLevel') ? str(row['dueLevel']) : dueTier(n0(row['dueDays']).toInt());
  }
  if (id != null && store.full) return dueLevel(db, id);
  final dd = _dashDue(id);
  return dd != null ? str(dd['dueLevel']) : '';
}

/// round 136: the note for a coloured name ("Payment due for 52 days (oldest unpaid challan …)")
String dueTipOf(M db, dynamic id, [M? row]) {
  if (row != null && row.containsKey('dueDays')) {
    final n = n0(row['dueDays']).toInt();
    return n > 0 ? dueNoteOf(n, row['dueSince'], sup: str(row['partyType']).ifEmpty(str(row['type'])) == 'Supplier') : '';
  }
  if (id != null && store.full) return dueNote(db, id);
  final dd = _dashDue(id);
  return dd != null ? dueNoteOf(n0(dd['dueDays']).toInt(), dd['dueSince']) : '';
}

/// round 136: a party's name as plain text by its due step (colour, blinking, Locked)
Widget dueName(M db, dynamic id, String name, {M? row, TextStyle? style, int maxLines = 1}) {
  final lv = dueLevelOf(db, id, row);
  return DueName(name, level: lv, tip: lv.isNotEmpty ? dueTipOf(db, id, row) : null, style: style, maxLines: maxLines);
}

/// the colour of a party's name as plain text (orange / red by its due step), or [def]
Color? dueColor(M db, dynamic id, [Color? def]) => id == null ? def : (dueTone(dueLevelOf(db, id)) ?? def); // round 137: the whole book, or the Dashboard's Due / Locked Debtors

/// round 164: a page's own back steps (a tab, a drill-down, a picked party / product, the dates): the phone's Back and
/// the desktop's Esc / Backspace undo them one at a time, newest first – each step brings back the tab, the selection,
/// the filters and the scroll position as they were – before the page itself is left. The Back arrow in the page's
/// header leaves the page at once.
///
/// A page changes its view through [stepTo]; [stepSnap] / [stepRestore] say what a step holds. A page shown in the
/// shell registers [stepBack] with `innerBack` (ui/desk_keys.dart); a page opened on top (Party / Product Summary)
/// wraps its body in [stepScope] so the route's Back is caught.
mixin StepBack<W extends StatefulWidget> on State<W> {
  final List<(String, M, double?)> _stepList = [];
  M stepSnap();
  void stepRestore(M s);
  bool get hasSteps => _stepList.isNotEmpty;

  ScrollPosition? get _stepPos {
    final s = Scrollable.maybeOf(context);
    return s != null && s.position.hasContentDimensions ? s.position : null;
  }

  /// changes the view with [f]; a real change becomes one back step
  void stepTo(VoidCallback f) {
    final b = stepSnap(), k = jsonEncode(b), off = _stepPos?.pixels;
    setState(f);
    if (jsonEncode(stepSnap()) != k) {
      _stepList.add((k, b, off));
      if (_stepList.length > 60) _stepList.removeAt(0);
    }
  }

  /// one step back; false when there is none (or the page is not in front)
  bool stepBack() {
    if (!mounted || _stepList.isEmpty) return false;
    if (!TickerMode.valuesOf(context).enabled) return false;
    final r = ModalRoute.of(context);
    if (r != null && !r.isCurrent) return false;
    final (_, s, off) = _stepList.removeLast();
    setState(() => stepRestore(s));
    if (off != null) {
      // the list may come from the server again: keep trying for a moment until it is long enough
      var tries = 0;
      void jump(Duration _) {
        if (!mounted) return;
        final p = _stepPos;
        if (p != null && (p.maxScrollExtent >= off || tries > 20)) {
          p.jumpTo(off.clamp(p.minScrollExtent, p.maxScrollExtent));
          return;
        }
        tries++;
        Future.delayed(const Duration(milliseconds: 60), () => WidgetsBinding.instance.addPostFrameCallback(jump));
      }

      WidgetsBinding.instance.addPostFrameCallback(jump);
    }
    return true;
  }

  /// catches the route's Back (phone Back, Esc) while there are steps to undo
  Widget stepScope(Widget child) => PopScope(
        canPop: _stepList.isEmpty,
        onPopInvokedWithResult: (did, _) {
          if (did) return;
          if (headerLeaving) {
            // the header's Back: leave the page now, whatever steps were taken in it
            _stepList.clear();
            final nav = Navigator.of(context);
            Future.microtask(() {
              if (nav.mounted && mounted) nav.pop();
            });
            return;
          }
          stepBack();
        },
        child: child,
      );
}
