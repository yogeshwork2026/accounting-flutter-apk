// Entries of a book from GET /api/reports/statement (the server works out totals and the running balance over all
// matching rows, so page 2 carries on from page 1). Every row opens its own details page.
// Round 40: the ruled statement grid of round 39 is gone. A book is shown as the usual list (one card per entry on a
// phone), or, for a bank statement, grouped by date.
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import '../core/insert_vch.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../app/ctl.dart';
import 'common.dart';
import 'details.dart';
import 'parties.dart' show openPartyLedger;
import 'print.dart' show tablePdfBytes, shareTablePdf;
import 'transfers.dart' show geVoucher;

/// amount as in the statement: Indian grouping, no ₹ sign, empty for 0
String stAmt(dynamic n) {
  final v = r2(n0(n));
  if (v.abs() < 0.005) return '';
  return inGroup(v.abs());
}

/// running balance: 1,23,456.00 Dr / Cr
String stBal(dynamic n) {
  final v = r2(n0(n));
  if (v.abs() < 0.005) return '0.00';
  return '${inGroup(v.abs())} ${v > 0 ? 'Dr' : 'Cr'}';
}

/// a statement row → the page that made it
Future<void> openStmtRow(M r) async {
  final src = str(r['src']);
  // round 120: each page it opens loads the rows it needs (not the whole book)
  final db = store.db;
  switch (src) {
    case 'challan':
      return openChallanNo(r['no'], id: r['ch'] ?? r['id'], party: r['partyId']);
    case 'purchase':
      return openTxn({'type': 'Purchase', 'ref': r['no'], 'id': r['id'], if (truthy(r['partyId'])) 'partyId': r['partyId']}); // round 127: its supplier's bill
    case 'party':
      if (truthy(r['partyId'])) return openPartyLedger(r['partyId']);
      return;
    case 'general':
      M? row;
      try {
        final g = await Api.transfers.get(str(r['id']));
        if (g is Map) row = asMap(g);
      } catch (_) {}
      row ??= {'id': r['id'], 'no': r['no'], 'date': r['date'], 'amt': n0(r['debit']) + n0(r['credit']), 'bill': r['bill']};
      if (db == null) return;
      return openDetail('entry', {...geVoucher(db, row), 'geId': row['id'], 'ge': row});
    default:
      final t = str(r['type']);
      return openTxn({'id': r['id'], 'type': t == 'General entry' ? 'Journal' : t, 'ref': r['ref'], if (truthy(r['ch'])) 'ch': r['ch'], if (truthy(r['partyId'])) 'partyId': r['partyId']});
  }
}

/// 10 Nov 26 (the screenshot's short date)
String fmtShort(dynamic d0) {
  final d = str(d0);
  if (d.length < 10) return d;
  return '${int.parse(d.substring(8, 10))} ${MON[int.parse(d.substring(5, 7)) - 1]} ${d.substring(2, 4)}';
}

/// A statement that loads itself: [book] and [q] (from, to, account, party, category, bill, search) go to the server.
/// [title] heads the card; Export PDF and Share are on it. [onData] gets each answer (totals, categories) for the page.
class StatementView extends StatefulWidget {
  final String book;
  final M q;
  final String title;
  final String? ic;
  final String empty;
  final void Function(M d)? onData;
  final List<Widget> actions;
  final bool share;
  /// the list's columns: header → cell of a row (an 'S No' column comes first by itself)
  final List<(String, dynamic Function(M r))> cols;
  /// the footer under [cols] (null: none)
  final List<dynamic> Function(M d)? foot;
  /// round 40: a bank statement – the entries grouped under their date, with the running balance
  final bool byDate;
  /// no card around the list (the page shows its own title)
  final bool bare;
  const StatementView({super.key, required this.book, required this.q, required this.title, this.ic, this.empty = 'No entries in this period', this.onData, this.actions = const [], this.share = true, this.cols = const [], this.foot, this.byDate = false, this.bare = false});
  @override
  State<StatementView> createState() => StatementViewState();
}

class StatementViewState extends State<StatementView> with Refetch {
  // round 66: the desktop "Show N" limit (the phone keeps 50 at a time)
  static int get pageSize => listSize(50);
  int page = 1;
  String _fk = '';
  bool busy = true;
  M d = {'rows': [], 'total': 0, 'page': 1, 'pages': 1};

  M get _params => {'book': widget.book, for (final e in widget.q.entries) if (str(e.value).isNotEmpty) e.key: e.value};

  /// every row of the period (for the PDF)
  Future<M> all() async {
    final r = await Api.report('statement', {..._params, 'pageSize': 'all'});
    return r is Map ? Map<String, dynamic>.from(r) : d;
  }

  List<String> _lines(M x) {
    final co = str(firstSettings(store.db)?['name']).ifEmpty('Accounting');
    final from = str(widget.q['from']), to = str(widget.q['to']);
    final period = [if (from.isNotEmpty) 'From ${fmtD(from)}', if (to.isNotEmpty) 'To ${fmtD(to)}'].join(' · ');
    return [
      co,
      widget.title,
      if (period.isNotEmpty) period,
      [if (x['opening'] != null) 'Opening ${stBal(x['opening'])}', 'Debit ${inGroup(n0(x['debit']))}', 'Credit ${inGroup(n0(x['credit']))}', 'Closing ${stBal(x['closing'])}'].join(' · '),
    ];
  }

  List<List<String>> _pdfRows(M x) => [
        if (x['opening'] != null) [str(widget.q['from']).isEmpty ? '' : fmtShort(widget.q['from']), 'Opening Balance', '', '', '', n0(x['opening']) > 0 ? stAmt(x['opening']) : '', n0(x['opening']) < 0 ? stAmt(x['opening']) : '', stBal(x['opening'])],
        for (final r in maps(x['rows'])) [fmtShort(r['date']), str(r['type']), str(r['no']), str(r['name']), str(r['nar']), stAmt(r['debit']), stAmt(r['credit']), stBal(r['balance'])],
      ];
  static const _pdfHead = ['Date', 'Type', 'Vch No', 'Name', 'Narration', 'Debit', 'Credit', 'Balance'];

  Future<void> exportPdf() async {
    try {
      Toasts.push('Making the PDF…', 'info'); // round 101: said at once (the list is read from the server first)
      final x = await all().timeout(const Duration(seconds: 60));
      await savePdf(widget.title, () => tablePdfBytes(widget.title, _lines(x), _pdfHead, _pdfRows(x),
          foot: ['', 'Total', '', '', '', inGroup(n0(x['debit'])), inGroup(n0(x['credit'])), stBal(x['closing'])], right: const {5, 6, 7}));
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not make the PDF');
    }
  }

  Future<void> sharePdf() async {
    try {
      final x = await all();
      await shareTablePdf(widget.title, _lines(x), _pdfHead, _pdfRows(x), foot: ['', 'Total', '', '', '', inGroup(n0(x['debit'])), inGroup(n0(x['credit'])), stBal(x['closing'])], right: const {5, 6, 7});
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not share');
    }
  }

  @override
  Widget build(BuildContext context) {
    final fk = jsonOf([widget.book, _params]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
      // round 44: the old list's page count goes too – the phone's "load more" must not ask for page 2 of the new
      // tab before its page 1 has come (that answer was then dropped and the list stayed empty)
      d = {...d, 'page': 1, 'pages': 1};
    }
    page = keepPage(page);
    final key = jsonOf([fk, page]);
    want('st', key, () async {
      setS(() => busy = true);
      try {
        // round 178: after an edit the entries already shown load again in place (the list keeps its place)
        final k = await pageKeeping(d, page, pageSize, (p, s) => Api.report('statement', {..._params, 'page': p, 'pageSize': s}), order: false); // running balances
        if (!still('st', key)) return;
        final m = k.d;
        setS(() => d = k.into(d));
        widget.onData?.call(m);
      } catch (e) {
        if (still('st', key)) notify(e is ApiError ? e.message : 'Could not load the entries');
      } finally {
        if (still('st', key)) setS(() => busy = false);
      }
    });
    final rows = maps(d['rows']);
    final phone = isPhone(context);
    final btns = <Widget>[
      ...widget.actions,
      if (widget.share) Btn(phone ? '' : 'Share', icon: 'Share2', tip: 'Share as PDF', onTap: sharePdf),
      Btn(phone ? '' : 'Export PDF', icon: 'Download', tip: 'Export PDF', onTap: exportPdf),
    ];
    final pg = n0(d['page']).toInt().clamp(1, 1 << 30);
    final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.byDate)
        _ByDate(d: d, rows: rows, loading: busy, empty: widget.empty, from: str(widget.q['from']))
      else
        Tbl(
          loading: busy,
          empty: widget.empty,
          h: ['S No', ...widget.cols.map((c) => c.$1)],
          numCols: {for (var i = 0; i < widget.cols.length; i++) if (const ['Amount', 'Debit', 'Credit', 'Balance', 'Bill', 'Received', 'Due'].contains(widget.cols[i].$1)) i + 1},
          onRow: (i) => openStmtRow(rows[i]),
          // round 139: Alt + I – Insert Voucher on the picked entry's date
          onInsert: (i) {
            final row = i >= 0 && i < rows.length ? rows[i] : null;
            final t = str(row?['type']).isNotEmpty ? row : (row == null ? null : {...row, 'type': switch (str(row['src'])) { 'challan' => 'Sale', 'purchase' => 'Purchase', 'general' => 'General entry', _ => '' }});
            final p = str(widget.q['party']).isNotEmpty ? str(widget.q['party']) : (str(widget.q['account']).startsWith('P:') ? str(widget.q['account']).substring(2) : '');
            InsertVch.insertAt(t, InsertVch.dateAt(rows, i < 0 ? 0 : i, fallback: str(widget.q['from'])), party: p);
          },
          rows: [
            for (var i = 0; i < rows.length; i++) [sno(i, pg, pageSize), ...widget.cols.map((c) => c.$2(rows[i]))],
          ],
          foot: widget.foot == null || rows.isEmpty ? null : ['', ...widget.foot!(d)],
        ),
      Pager(page: pg, pages: n0(d['pages']).toInt(), total: n0(d['total']).toInt(), onPage: (p) => setState(() => page = p), noLen: true),
    ]);
    if (widget.bare) return body;
    return AppCard(
      title: widget.title,
      ic: widget.ic,
      // round 42: a long bank / party name is cut with "…" and the share / download buttons stay on the same line
      oneLine: widget.actions.isEmpty,
      action: widget.actions.isEmpty
          ? Row(mainAxisSize: MainAxisSize.min, children: [for (var i = 0; i < btns.length; i++) ...[if (i > 0) const SizedBox(width: 8), btns[i]]])
          : Wrap(spacing: 8, runSpacing: 6, children: btns),
      child: body,
    );
  }
}

/// round 40: a bank statement grouped by date – each date with its entries (Receipt, Payment, Transfer / Contra,
/// Expense, Income… together, in the order they were made) and the balance at the end of the day
class _ByDate extends StatelessWidget {
  final M d;
  final List<M> rows;
  final bool loading;
  final String empty, from;
  const _ByDate({required this.d, required this.rows, required this.loading, required this.empty, required this.from});

  static Color typeCol(String t) => t == 'Receipt' ? C.ok : t == 'Payment' ? C.bad : t == 'Contra' ? C.vio : t == 'Expense' ? C.warn : C.tx2;
  static String typeName(String t) => t == 'Contra' ? 'Transfer' : t;

  @override
  Widget build(BuildContext context) {
    if (loading && rows.isEmpty) {
      return Column(children: [for (var k = 0; k < 5; k++) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Skel(260, h: 14))]);
    }
    final groups = <String, List<M>>{};
    for (final r in rows) {
      groups.putIfAbsent(str(r['date']), () => []).add(r);
    }
    final phone = isPhone(context);
    Widget money2(num v, {Color? c, bool b = false}) => Text(v.abs() < 0.005 ? '–' : money(v), style: ts(size: phone ? 13 : 13.5, w: b ? FontWeight.w700 : FontWeight.w600, color: c ?? C.tx));
    final out = <Widget>[];
    if (d['opening'] != null) {
      out.add(Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(color: C.hd, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Expanded(child: Text('Opening balance${from.isEmpty ? '' : ' · ${fmtD(from)}'}', style: ts(w: FontWeight.w700))),
          Text(stBal(d['opening']), style: ts(w: FontWeight.w700)),
        ]),
      ));
    }
    if (rows.isEmpty) out.add(Padding(padding: const EdgeInsets.all(22), child: Center(child: Text(empty, style: ts(color: C.mu)))));
    for (final e in groups.entries) {
      final list = e.value;
      final inn = list.fold<num>(0, (a, r) => a + n0(r['debit'])), outn = list.fold<num>(0, (a, r) => a + n0(r['credit']));
      final end = list.last['balance'];
      out.add(Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            color: C.hd,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Wrap(spacing: 12, runSpacing: 4, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('${fmtD(e.key)} · ${list.length} ${list.length == 1 ? 'entry' : 'entries'}', style: ts(w: FontWeight.w700)),
              Text.rich(TextSpan(children: [
                if (inn > 0.005) TextSpan(text: 'In ${money(inn)}   ', style: ts(size: 12.5, w: FontWeight.w600, color: C.ok)),
                if (outn > 0.005) TextSpan(text: 'Out ${money(outn)}   ', style: ts(size: 12.5, w: FontWeight.w600, color: C.bad)),
                if (end != null) TextSpan(text: 'Balance ${stBal(end)}', style: ts(size: 12.5, w: FontWeight.w700)),
              ])),
            ]),
          ),
          for (var i = 0; i < list.length; i++)
            () {
              final r = list[i], t = str(r['type']), col = typeCol(t);
              final dr = n0(r['debit']), cr = n0(r['credit']);
              return InkWell(mouseCursor: kClick, 
                onTap: () => openStmtRow(r),
                hoverColor: C.acSoft,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: C.bd))),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(
                      width: phone ? 78 : 96,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Tag(typeName(t), fg: col, bg: col.withValues(alpha: .1), border: col.withValues(alpha: .25)),
                        if (str(r['no']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(str(r['no']), style: ts(size: 11, color: C.mu))),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(str(r['name']).ifEmpty('–'), style: ts(w: FontWeight.w600)),
                        if (str(r['nar']).isNotEmpty) Text(str(r['nar']), style: ts(size: 12, color: C.mu)),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      dr > 0.005 ? money2(dr, c: C.ok) : money2(-cr, c: C.bad),
                      if (r['balance'] != null) Text(stBal(r['balance']), style: ts(size: 11.5, color: C.mu)),
                    ]),
                  ]),
                ),
              );
            }(),
        ]),
      ));
    }
    if (rows.isNotEmpty) {
      out.add(Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: C.hd, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(10)),
        child: Wrap(spacing: 16, runSpacing: 4, alignment: WrapAlignment.spaceBetween, children: [
          Text('In ${money(n0(d['debit']))}', style: ts(w: FontWeight.w700, color: C.ok)),
          Text('Out ${money(n0(d['credit']))}', style: ts(w: FontWeight.w700, color: C.bad)),
          Text('Closing ${stBal(d['closing'])}', style: ts(w: FontWeight.w700)),
        ]),
      ));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
  }
}

/// save a PDF straight away (round 40: no preview, no extra screen): Android – into the phone's Downloads folder;
/// desktop – the Downloads folder; iPhone (no Downloads folder) – the system Save / Share sheet
/// round 101: one PDF at a time; a second tap while one is being made only says so
bool _pdfBusy = false;
Future<void> savePdf(String name, Future<dynamic> Function() bytes) async {
  if (_pdfBusy) {
    Toasts.push('The PDF is being made – please wait', 'info');
    return;
  }
  _pdfBusy = true;
  try {
    Toasts.push('Making the PDF…', 'info');
    await _savePdf(name, bytes).timeout(const Duration(seconds: 120));
  } on TimeoutException {
    notify('The PDF took too long and was stopped. Pick a shorter period or filter, then try again.');
  } catch (e) {
    notify(e is ApiError ? e.message : 'Could not make the PDF: $e');
  } finally {
    _pdfBusy = false;
  }
}

Future<void> _savePdf(String name, Future<dynamic> Function() bytes) async {
  final file = '${name.replaceAll(RegExp(r'[^A-Za-z0-9._ -]+'), '-').trim().ifEmpty('export')}_${DateTime.now().toIso8601String().substring(0, 19).replaceAll(':', '-')}.pdf';
  final b = await bytes();
  // dev only: screenshots / checks write the PDF to PLY_PDFOUT
  final dev = kDebugMode ? Platform.environment['PLY_PDFOUT'] : null;
  if (dev != null) {
    await File(dev).writeAsBytes(List<int>.from(b));
    Toasts.push('PDF saved: $dev', 'ok');
    return;
  }
  if (Platform.isAndroid) {
    try {
      final where = await const MethodChannel('plywood/files').invokeMethod<String>('saveDownload', {'name': file, 'bytes': Uint8List.fromList(List<int>.from(b)), 'mime': 'application/pdf'});
      Toasts.push('PDF downloaded: ${where ?? file}', 'ok');
      return;
    } catch (_) {
      // an old phone without storage permission: fall back to the share sheet (Save to Files / Drive / WhatsApp)
    }
  }
  if (Platform.isAndroid || Platform.isIOS) {
    await Printing.sharePdf(bytes: b, filename: file);
    return;
  }
  await saveExportFile(file, b, 'PDF');
}

/// round 40: a table as a PDF, saved straight away (the Download icons; Print still opens the preview)
Future<void> downloadTablePdf(String name, List<String> lines, List<String> head, List<List<String>> rows, {List<String>? foot, Set<int> right = const {}}) async {
  try {
    await savePdf(name, () => tablePdfBytes(name, lines, head, rows, foot: foot, right: right));
  } catch (e) {
    notify('Could not make the PDF: $e');
  }
}

// ───────────────────────── Bank statement (round 39: its own page, with Share) ─────────────────────────
/// a bank / OD / UPI / Cash account's statement on a page of its own
Future<void> openAccountStatement(String account, {String? title, M? fl}) => openModal(
      (ctx) => AccountStatementPage(account: account, fl: fl),
      title: title ?? 'Statement · ${account.isEmpty ? 'All bank accounts' : acc(store.db!, account)}',
      page: true,
      wide: true,
    );

class AccountStatementPage extends StatefulWidget {
  final String account;
  final M? fl;
  const AccountStatementPage({super.key, required this.account, this.fl});
  @override
  State<AccountStatementPage> createState() => _AccountStatementPageState();
}

class _AccountStatementPageState extends State<AccountStatementPage> {
  late M fl = widget.fl ?? {'from': range('month')[0], 'to': range('month')[1]};
  String q = '';
  final _st = GlobalKey<StatementViewState>();
  @override
  Widget build(BuildContext context) {
    final db = store.db!;
    final a = widget.account;
    final b = a.isEmpty ? null : banks(db).where((x) => eqId(x['id'], a)).firstOrNull;
    final name = a.isEmpty ? 'All bank accounts' : acc(db, a);
    final kind = a.isEmpty ? 'Banks' : b == null ? (a == 'Cash' ? 'STP' : 'Account') : str(b['kind']).ifEmpty('Bank');
    final balNow = a.isEmpty ? sum(banks(db), (x) => bal(db, str(x['id']))) : bal(db, a);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(14),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12)),
        // round 42: on a phone the bank name wraps inside the card (no overflow) and Share / Download sit side by side
        child: LayoutBuilder(builder: (context, box) {
          final narrow = box.maxWidth < 560;
          final info = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Flexible(child: Text(name, style: ts(size: 17, w: FontWeight.w700), maxLines: 2, overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 8),
              Padding(padding: const EdgeInsets.only(top: 2), child: toneTag(kind, kind == 'OD' ? 'bad' : kind == 'UPI' ? 'info' : 'ok')),
            ]),
            if (b != null && str(b['accountNo']).isNotEmpty) Text('A/c ${b['accountNo']}', style: ts(size: 12, color: C.mu), overflow: TextOverflow.ellipsis),
            Text('Balance today ${stBal(balNow)}', style: ts(size: 13, w: FontWeight.w600, color: balNow < -0.005 ? C.bad : C.ok)),
          ]);
          final share = Btn.primary('Share', icon: 'Share2', tip: 'Share this statement as a PDF', onTap: () => _st.currentState?.sharePdf());
          final pdf = Btn(narrow ? 'Download' : 'Export PDF', icon: 'Download', tip: 'Download this statement as a PDF', onTap: () => _st.currentState?.exportPdf());
          if (narrow) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              info,
              const SizedBox(height: 10),
              Row(children: [Expanded(child: share), const SizedBox(width: 8), Expanded(child: pdf)]),
            ]);
          }
          return Row(children: [
            Expanded(child: info),
            const SizedBox(width: 16),
            share,
            const SizedBox(width: 8),
            pdf,
          ]);
        }),
      ),
      FilterBar(v: fl, c: (v) => setState(() => fl = v)),
      Padding(padding: const EdgeInsets.only(bottom: 10), child: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search name, narration, number, amount', maxWidth: 420)),
      StatementView(
        key: _st,
        book: 'bank',
        title: 'Account Statement · $name',
        ic: 'Landmark',
        share: false,
        byDate: true,
        q: {'account': a, 'from': str(fl['from']), 'to': str(fl['to']), 'search': q},
        empty: 'No transactions in this period',
      ),
    ]);
  }
}

// ───────────────────────── forms from the bottom ─────────────────────────

/// a form that slides up from the bottom (phone and desktop)
Future<R?> openBottomForm<R>(String title, Widget Function(BuildContext ctx, VoidCallback close) build) {
  final w = MediaQuery.sizeOf(rootCtx).width;
  // round 65 (desktop app): the Add / Edit entry form (Expense, Income, General Entry, Transfer …) opens as a box near
  // the top of the window, as high as the window allows; from the bottom it sat too low and its end was cut off
  if (deskLayout) {
    return showDialog<R>(
      context: rootCtx,
      barrierColor: C.overlay,
      builder: (ctx) {
        final h = MediaQuery.sizeOf(ctx).height;
        return Dialog(
          alignment: Alignment.topCenter,
          backgroundColor: C.card,
          insetPadding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: C.bd)),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: w > 900 ? 820 : w, maxHeight: math.max(240, h - 48)),
            child: FootHost(build: (_, bar) => FormScope(
              id: ctx,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 8, 6),
                  child: Row(children: [
                    Expanded(child: Text(title, style: ts(size: 17, w: FontWeight.w700))),
                    IconButton(tooltip: 'Close', onPressed: () => Navigator.of(ctx).pop(), icon: Ic('X', size: 22, color: C.mu)),
                  ]),
                ),
                Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 18), child: build(ctx, () => Navigator.of(ctx).pop()))),
                bar,
              ]),
            )),
          ),
        );
      },
    );
  }
  return showModalBottomSheet<R>(
    context: rootCtx,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: C.card,
    barrierColor: C.overlay,
    constraints: BoxConstraints(maxWidth: w > 900 ? 820 : w, maxHeight: MediaQuery.sizeOf(rootCtx).height * .92),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    // round 41: kept above the keyboard and the phone's own buttons; the form's Save row is pinned at the bottom
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: math.max(MediaQuery.viewInsetsOf(ctx).bottom, MediaQuery.viewPaddingOf(ctx).bottom)),
      child: FootHost(build: (_, bar) => FormScope(
        id: ctx,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 8, 6),
            child: Row(children: [
              Expanded(child: Text(title, style: ts(size: 17, w: FontWeight.w700))),
              IconButton(tooltip: 'Close', onPressed: () => Navigator.of(ctx).pop(), icon: Ic('X', size: 22, color: C.mu)),
            ]),
          ),
          Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 18), child: build(ctx, () => Navigator.of(ctx).pop()))),
          bar,
        ]),
      )),
    ),
  );
}

/// category cards in one row that scrolls sideways by itself (stops while a finger / mouse is on it)
class AutoScrollCards extends StatefulWidget {
  final List<Widget> children;
  final double height;
  const AutoScrollCards({super.key, required this.children, this.height = 92});
  @override
  State<AutoScrollCards> createState() => _AutoScrollCardsState();
}

class _AutoScrollCardsState extends State<AutoScrollCards> {
  final sc = ScrollController();
  Timer? t;
  bool hold = false;
  DateTime _touched = DateTime(2000);
  @override
  void initState() {
    super.initState();
    t = Timer.periodic(const Duration(milliseconds: 2800), (_) => _step());
  }

  void _step() {
    if (!mounted || !sc.hasClients || hold || DateTime.now().difference(_touched).inSeconds < 6) return;
    final m = sc.position.maxScrollExtent;
    if (m <= 0) return;
    final next = sc.offset + 180;
    sc.animateTo(next >= m + 1 ? 0 : next.clamp(0, m), duration: const Duration(milliseconds: 650), curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    t?.cancel();
    sc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => hold = true,
        onExit: (_) => hold = false,
        child: Listener(
          onPointerDown: (_) => _touched = DateTime.now(),
          child: SizedBox(
            height: widget.height,
            child: VFirst(
              child: ListView.separated(
                controller: sc,
                scrollDirection: Axis.horizontal,
                itemCount: widget.children.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, i) => widget.children[i],
              ),
            ),
          ),
        ),
      );
}

/// one category card: name, amount, entries; the picked one is outlined
Widget catCard(String name, num amt, int count, {bool on = false, VoidCallback? tap, String? tone}) => SizedBox(
      width: 170,
      child: Material(
        color: on ? C.acSoft : C.card,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(mouseCursor: kClick, 
          borderRadius: BorderRadius.circular(12),
          onTap: tap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
            decoration: BoxDecoration(border: Border.all(color: on ? C.ac : C.bdCard, width: on ? 1.6 : 1), borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(name, style: ts(size: 12.5, w: FontWeight.w600, color: on ? C.acTx : C.tx2), maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              Text(money(amt), style: ts(size: 16, w: FontWeight.w700, color: tone == 'bad' ? C.bad : tone == 'ok' ? C.ok : C.tx), maxLines: 1, overflow: TextOverflow.ellipsis),
              Text('$count entr${count == 1 ? 'y' : 'ies'}', style: ts(size: 11, color: C.mu)),
            ]),
          ),
        ),
      ),
    );
