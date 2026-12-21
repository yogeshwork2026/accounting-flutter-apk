// Round 47: the same top of every entry list – Challan, Sales, Receipt, Payment, Purchase, Expense, Income, Transfer,
// General Entry and Quotations:
//
//   A (Challan, Sales, Receipt)   row 1  Filter · All / Tax / Cash · Share
//                                  row 2  Search · PDF · + New
//   B (the others)                 row 1  Filter · period · Share · PDF
//                                  row 2  Search · + New
//                                  row 3  Pending approval (n) · Approved (n) · All (n) · Deleted (n)
//
// PDF (download) and Share make the same PDF: every entry that matches the filters on screen (period, party, Tax /
// Cash, search and the tab), not only the rows loaded so far. With no filter it is every entry.
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:printing/printing.dart';

import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../app/ctl.dart';
import '../ui/widgets.dart';
import 'common.dart' show listOf, gmailShareOn, gmailSharePdf;
import 'print.dart' show tablePdfBytes;
import 'statement.dart' show savePdf;

/// the filters on screen
class ListFilter {
  final String q, from, to, party, bill, cat;
  const ListFilter({this.q = '', this.from = '', this.to = '', this.party = '', this.bill = '', this.cat = ''});
  static ListFilter of(M fl, {String q = '', String bill = '', String cat = ''}) => ListFilter(
        cat: cat,
        q: q.trim(),
        from: str(fl['from']),
        to: str(fl['to']),
        party: str(fl['party']),
        bill: bill == 'ALL' ? '' : bill,
      );

  /// does an entry (date, party ids, bill, its words) match?
  bool match({String date = '', List<String> parties = const [], String bill = '', String text = '', String cat = ''}) {
    if (this.cat.isNotEmpty && cat != this.cat) return false;
    final d = date.length >= 10 ? date.substring(0, 10) : date;
    if (from.isNotEmpty && d.isNotEmpty && d.compareTo(from) < 0) return false;
    if (to.isNotEmpty && d.isNotEmpty && d.compareTo(to) > 0) return false;
    if (party.isNotEmpty && !parties.any((p) => eqId(p.startsWith('P:') || p.startsWith('p:') ? p.substring(2).split('#').first : p, party))) return false;
    if (this.bill.isNotEmpty && bill.isNotEmpty && bill != this.bill) return false;
    if (q.isNotEmpty) {
      final t = text.toLowerCase();
      if (!q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).every(t.contains)) return false;
    }
    return true;
  }

  /// the lines under the PDF's title: what was filtered
  List<String> lines(M db, {String tab = ''}) {
    final p = party.isEmpty ? '' : pname(db, party);
    return [
      [
        if (from.isNotEmpty || to.isNotEmpty) 'Period: ${from.isEmpty ? '…' : fmtD(from)} – ${to.isEmpty ? '…' : fmtD(to)}' else 'All dates',
        if (p.isNotEmpty) 'Party: $p',
        if (bill.isNotEmpty) 'Bill: ${bill == 'GST' ? 'Tax' : 'STP'}',
        if (cat.isNotEmpty) 'Category: $cat',
        if (q.isNotEmpty) 'Search: "$q"',
        if (tab.isNotEmpty) tab,
      ].join(' · '),
    ];
  }
}

/// every row of a paged list (200 at a time) – the PDF / Share of the whole filtered list
Future<List<M>> fetchAll(Future<dynamic> Function(M params) list, M params) async {
  final out = <M>[];
  for (var page = 1; page <= 500; page++) {
    final d = listOf(await list({...params, 'page': page, 'pageSize': 200}));
    out.addAll(maps(d['rows']));
    if (page >= n0(d['pages']).toInt() || maps(d['rows']).isEmpty) break;
  }
  return out;
}

final _moneyHead = RegExp(r'amount|amt|total|balance|debit|credit|value|gst|taxable|paid|due|received|₹', caseSensitive: false);

/// the list as a PDF: [share] sends it (phone: the share sheet), otherwise it is downloaded. Numbers in money columns
/// in Indian style on the right; a total row under the money columns.
Future<void> listPdf(String title, List<String> lines, List<String> head, List<List<dynamic>> rows, {bool share = false, String file = ''}) async {
  try {
    final w = head.length;
    final numCol = <int>{
      for (var c = 0; c < w; c++)
        if (rows.any((r) => c < r.length && r[c] is num) && rows.every((r) => c >= r.length || r[c] == null || r[c] is num || str(r[c]).isEmpty)) c,
    };
    String cell(dynamic v, int c) {
      if (v is num && _moneyHead.hasMatch(head[c])) return inGroup(v.toDouble());
      if (v is num) return v == v.roundToDouble() ? '${v.toInt()}' : '${r2(v)}';
      final t = str(v);
      if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(t)) return dmy(t);
      // a long text (narration, cleared bills) is cut so the other columns keep their width
      return t.length > 46 ? '${t.substring(0, 45).trimRight()}…' : t;
    }

    final body = [for (final r in rows) [for (var c = 0; c < w; c++) c < r.length ? cell(r[c], c) : '']];
    final moneyCols = numCol.where((c) => _moneyHead.hasMatch(head[c])).toSet();
    final foot = rows.isEmpty || moneyCols.isEmpty
        ? null
        : [
            for (var c = 0; c < w; c++)
              moneyCols.contains(c)
                  ? inGroup(rows.fold<double>(0, (a, r) => a + (c < r.length && r[c] is num ? (r[c] as num).toDouble() : 0)))
                  : c == 0
                  ? 'Total (${rows.length})'
                  : '',
          ];
    final co = str(firstSettings(store.db)?['name']).ifEmpty('Accounting');
    final all = [co, title, ...lines.where((l) => l.isNotEmpty), '${rows.length} entr${rows.length == 1 ? 'y' : 'ies'} · made ${fmtD(today())}'];
    // each column as wide as its longest value (a date or an amount never breaks over two lines)
    final flex = [
      for (var c = 0; c < w; c++)
        [head[c].length, for (final r in body) r[c].length, if (foot != null) foot[c].length].fold<int>(4, (a, x) => x > a ? x : a).clamp(9, 24).toDouble() + 2,
    ];
    Future<List<int>> make() => tablePdfBytes(title, all, head, body, foot: foot, right: numCol, flex: flex);
    final name = (file.isEmpty ? title : file).replaceAll(RegExp(r'[^A-Za-z0-9._ -]+'), '-').trim();
    if (share) {
      if (Platform.isAndroid || Platform.isIOS) {
        await Printing.sharePdf(bytes: Uint8List.fromList(await make()), filename: '$name.pdf');
      } else if (gmailShareOn) {
        // round 65 / 148 (Windows / Linux app): Share opens WhatsApp with the PDF ready to attach
        await gmailSharePdf(name, await make(), subject: title);
      } else {
        // desktop has no share sheet: the PDF is saved, ready to attach
        await savePdf(name, make);
      }
      return;
    }
    await savePdf(name, make);
  } catch (e) {
    notify(e is ApiError ? e.message : 'Could not make the PDF: $e');
  }
}

/// the Share / PDF buttons of row 1 (a phone shows them as square icons) and the PDF icon of row 2
Widget shareBtn(VoidCallback onTap) => Btn('Share', icon: 'Share2', tip: 'Share the filtered list as a PDF', onTap: onTap);
Widget pdfBtn(VoidCallback onTap) => Btn('PDF', icon: 'Download', tip: 'Download the filtered list as a PDF', onTap: onTap);
Widget pdfSq(VoidCallback onTap) => sqBtn('Download', 'Download the filtered list as a PDF', onTap);
