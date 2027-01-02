// Port of extra.jsx: Ledger, Receivables (unpaid party-wise), Sales Register, and Settings
// (Company profile with logo, Bank / OD / UPI accounts, Godowns).
import 'dart:math' as math;
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/insert_vch.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../app/ctl.dart';
import 'common.dart';
import 'print.dart' show shareTablePdf, ledgerPdfHead, ledgerPdfCols, PrintSetup;
import 'details.dart';
import 'party_summary.dart' show openPartySummary;
import 'statement.dart' show StatementView, StatementViewState;
import 'ledger_tail.dart';

const _BILL_FILTER = [
  ['ALL', 'All'],
  ['GST', 'GST'],
  ['CASH', 'STP'],
];
String crdr(num r) =>
    money(r.abs()) +
    (r > 0.005
        ? ' Dr'
        : r < -0.005
        ? ' Cr'
        : '');
String _err(Object e, String d) => e is ApiError ? e.message : d;
Widget _lbl(String t, Widget w) => Column(
  crossAxisAlignment: CrossAxisAlignment.start,
  mainAxisSize: MainAxisSize.min,
  children: [
    Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        t,
        style: ts(size: Z.fsXs, color: C.mu, w: FontWeight.w600),
      ),
    ),
    w,
  ],
);

// ───────────────────────── Ledger ─────────────────────────
class LedgerPage extends StatefulWidget {
  final PageArgs a;
  const LedgerPage(this.a, {super.key});
  @override
  State<LedgerPage> createState() => _LedgerPageState();
}

class _LedgerPageState extends State<LedgerPage> with Refetch {
  // round 150: the filter key (F2 / Alt + F12) – the From calendar opens; Enter → To's calendar; Enter applies
  int _openFrom = 0, _openTo = 0;
  @override
  void initState() {
    super.initState();
    pagePeriodHooks[this] = () => setState(() => _openFrom++);
  }

  @override
  void dispose() {
    pagePeriodHooks.remove(this);
    super.dispose();
  }

  M get db => store.db!;
  M? get nav => widget.a.nav;
  late String a = str(nav?['acct']).ifEmpty('ALL'), from = str(nav?['from']), to = str(nav?['to']);
  String bf = 'ALL', _fk = '', _pk = '';
  int lp = 1; // round 66: the desktop page shown
  // round 45: the latest 10 entries first; scrolling up loads the 10 before them (no page numbers, so no repeated or
  // missing rows when entries are added elsewhere)
  final tl = TailRows();
  bool busy = true /* skeleton until the first load */;
  M get d => tl.loaded ? {...tl.meta, 'rows': tl.rows} : {'opening': 0, 'rows': [], 'closing': 0, 'debit': 0, 'credit': 0, 'total': 0};
  Future<void> _older() async {
    await tl.older(_q, forKey: tl.key);
    setS(() {});
  }

  /// Opening: every entry of the period (from the first); Closing: back to the latest 10
  Future<void> _reload(dynamic n) async {
    setS(() => busy = true);
    try {
      await tl.latest(_q, n: n, forKey: tl.key);
    } finally {
      setS(() => busy = false);
    }
  }

  // round 146: STP = only the money paid / received through the STP account (via=Cash); the bill is still sent for an
  // older server
  M get _q => {'account': a, 'bill': bf == 'ALL' ? '' : bf, if (bf == 'CASH') 'via': 'Cash', 'from': from, 'to': to};

  Future<void> exportCsv() async {
    var rows = maps(d['rows']);
    try {
      final res = await Api.report('ledger', {..._q, 'pageSize': 'all'});
      if (res is Map && res['rows'] is List) rows = maps(res['rows']);
    } catch (_) {}
    csv('ledger-${a == 'ALL' ? 'all' : acc(db, a)}', [
      'Date',
      'Type',
      'Bill',
      'Details',
      'Debit',
      'Credit',
      'Balance',
    ], rows.map((x) => [x['date'], x['type'], x['bill'], x['details'], x['debit'], x['credit'], x['balance']]).toList());
  }

  /// round 38: the Debit / Credit cards open every debit (or credit) entry of the period, each one tappable
  Future<void> ledgerList(String what) async {
    var rows = maps(d['rows']);
    try {
      final res = await Api.report('ledger', {..._q, 'pageSize': 'all'});
      if (res is Map && res['rows'] is List) rows = maps(res['rows']);
    } catch (_) {}
    final k = what == 'debit' ? 'debit' : 'credit';
    final l = rows.where((x) => n0(x[k]).abs() > 0.005).toList();
    final name = a == 'ALL' ? 'All accounts' : acc(db, a);
    openListPage(
      '$name · ${k == 'debit' ? 'Debit' : 'Credit'} entries',
      sub: '${l.length} entr${l.length == 1 ? 'y' : 'ies'} · tap one to open it',
      h: const ['Date', 'Type', 'Bill', 'Details', 'Amount'],
      rows: [
        for (final x in l) [fmtD(x['date']), str(x['type']), str(x['bill']).ifEmpty('–'), cut(str(x['details']), 260), money(x[k])],
      ],
      taps: [for (final x in l) truthy(x['cont']) ? null : () => openTxn(x)],
      foot: ['', '', '', 'Total', money(sum(l, (x) => n0(x[k])))],
      empty: 'No entries',
    );
  }

  /// round 10: share the ledger (whole period, every page) as a PDF, like an invoice
  Future<void> sharePdf() async {
    var rows = maps(d['rows']);
    var top = d;
    try {
      final res = await Api.report('ledger', {..._q, 'pageSize': 'all'});
      if (res is Map && res['rows'] is List) {
        rows = maps(res['rows']);
        top = Map<String, dynamic>.from(res);
      }
    } catch (_) {}
    final isAll = a == 'ALL';
    final co = str(firstSettings(db)?['name']).ifEmpty('Accounting');
    final name = isAll ? 'All accounts' : acc(db, a);
    final period = [if (from.isNotEmpty) 'From ${fmtD(from)}', if (to.isNotEmpty) 'To ${fmtD(to)}', if (bf != 'ALL') bf == 'GST' ? 'GST account' : 'STP – paid / received in STP'].join(' · ');
    final op = n0(top['opening']), cl = n0(top['closing']);
    // round 21: DD-MM-YYYY dates; no Bill / Details columns – GST Debit, GST Credit, Cash Debit and Cash Credit instead
    final cols = ledgerPdfCols(rows, balance: !isAll, first: !isAll && (op != 0 || from.isNotEmpty) ? [from.isNotEmpty ? dmy(from) : '', 'Opening balance', '', '', '', '', crdr(op)] : null);
    await shareTablePdf(
      'ledger-$name',
      [
        co,
        'Ledger: $name',
        if (period.isNotEmpty) period,
        isAll ? 'Debit ${money(top['debit'])} · Credit ${money(top['credit'])}' : 'Opening ${crdr(op)} · Debit ${money(top['debit'])} · Credit ${money(top['credit'])} · Closing ${crdr(cl)}',
      ],
      ledgerPdfHead,
      cols.rows,
      foot: ['', isAll ? 'Total' : 'Total / closing', ...cols.totals, isAll ? '' : crdr(cl)],
      right: const {2, 3, 4, 5, 6},
    );
  }

  @override
  Widget build(BuildContext context) {
    final A = [
      ['ALL', 'All accounts'],
      ...accounts(db).map((x) => [x, accOpt(db, x)]),
      ...maps(db['parties']).map((p) => ['P:${p['id']}', pname(db, p['id'])]),
    ];
    final fk = jsonOf([a, from, to, bf]);
    if (fk != _fk) {
      _fk = fk;
      tl
        ..key = fk
        ..rows = []
        ..loaded = false
        ..hasMore = false;
    }
    final isAll = a == 'ALL', badRange = from.isNotEmpty && to.isNotEmpty && from.compareTo(to) > 0;
    // round 66 (desktop app): page numbers (page 1 = the latest entries) with the "Show N" limit; the phone keeps
    // loading older entries as you scroll
    final paged = deskUi(context);
    final size = Pager.globalSize();
    if (fk != _pk) {
      _pk = fk;
      lp = 1;
    }
    if (!badRange) {
      // after a change anywhere the same number of latest entries is loaded again (the view stays where it was)
      want('led', paged ? jsonOf([fk, lp, size]) : fk, () async {
        setS(() => busy = true);
        try {
          if (paged) {
            await tl.gotoPage(_q, lp, size, forKey: fk);
            if (tl.page != lp) lp = tl.page;
          } else {
            await tl.latest(_q, n: math.max(LEDGER_STEP, tl.rows.length), forKey: fk);
          }
        } finally {
          if (mounted) setS(() => busy = false);
        }
      });
    }
    final rows = badRange ? <M>[] : tl.rows;
    const pg = 1;
    // the opening row belongs above the first entry of the period – shown once every earlier entry is loaded
    final atStart = !tl.hasMore;
    final shown = latestFirst(rows, groups: isAll); // round 46: latest first
    final opening = n0(d['opening']), debit = n0(d['debit']), credit = n0(d['credit']), closing = n0(d['closing']);
    final phone = isPhone(context);
    if (phone) return _phoneLedger(A, rows, pg, isAll, badRange, opening, debit, credit, closing, atStart);

    return AppCard(
      title: 'Account ledger',
      ic: 'BookMarked',
      action: Wrap(
        spacing: 8,
        children: [
          Btn('Share', icon: 'Share2', tip: 'Share this ledger as a PDF', onTap: sharePdf),
          Btn('Export PDF', icon: 'Download', onTap: exportCsv),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              SizedBox(
                width: phone ? double.infinity : 280,
                child: Fld(l: 'Account', ns: true, v: a, c: (v) => setState(() => a = v), o: A),
              ),
              SizedBox(
                width: phone ? 150 : 170,
                child: Fld(l: 'From', t: 'date', v: from, c: (v) => setState(() => from = v), openNow: _openFrom, dateEnter: () => setState(() => _openTo++)),
              ),
              SizedBox(
                width: phone ? 150 : 170,
                child: Fld(l: 'To', t: 'date', v: to, c: (v) => setState(() => to = v), openNow: _openTo, dateEnter: () => WidgetsBinding.instance.addPostFrameCallback((_) => pageEntryList(null)?.requestFocus())) /* round 150: Enter on To applies – onto the entries */,
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _lbl('Bill type', Seg(v: bf, c: (v) => setState(() => bf = v), o: billOpts(_BILL_FILTER, bf))),
              ),
            ],
          ),
          if (badRange)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('The From date is after the To date. Change one of them to see entries.', style: ts(color: C.bad, size: 13)),
            ),
          CardGrid(
            cols: isAll ? 3 : 4,
            children: [
              if (!isAll) Stat(k: 'Opening', v: crdr(opening), on: () => paged ? setState(() => lp = tl.pages) : _reload('all')),
              Stat(k: 'Debit total', v: money(debit), on: () => ledgerList('debit')),
              Stat(k: 'Credit total', v: money(credit), on: () => ledgerList('credit')),
              if (isAll) Stat(k: 'Difference', v: money(r2(debit - credit)), tone: r2(debit - credit).abs() > 0.005 ? 'bad' : 'ok', on: () => ledgerList('debit')),
              if (!isAll) Stat(k: 'Closing', v: crdr(closing), tone: 'ok', on: () => paged ? setState(() => lp = 1) : _reload(LEDGER_STEP)),
            ],
          ),
          const SizedBox(height: 12),
          Tbl(
            loading: busy && rows.isEmpty,
            empty: 'No entries',
            // round 142: the list keeps its place (and the entry the keyboard is on) when it loads again
            ids: [
              for (final (r, _) in shown) TailRows.rowKey(r),
              if (!isAll && (opening != 0 || from.isNotEmpty) && atStart) 'opening',
            ],
            view: jsonOf([fk, paged ? lp : 0]),
            // round 21: tap an entry to open its challan / receipt / voucher (the opening row is not an entry)
            // round 46: the latest entry is the first row; the opening balance is the last row (once the start is loaded)
            onRow: (i) {
              if (i >= 0 && i < shown.length) openTxn(shown[i].$1);
            },
            // round 139: Alt + I – Insert Voucher (TallyPrime): a new entry of the same kind, on the picked entry's date
            onInsert: (i) {
              final list = [for (final x in shown) x.$1];
              final row = i >= 0 && i < list.length ? list[i] : null;
              final date = row != null ? InsertVch.dateAt(list, i) : (from.isNotEmpty ? from : InsertVch.dateAt(list, list.length - 1));
              InsertVch.insertAt(row, date, party: a.startsWith('P:') ? a.substring(2) : '');
            },
            h: isAll ? const ['S No', 'Date', 'Type', 'Bill', 'Particulars', 'Debit', 'Credit'] : const ['S No', 'Date', 'Type', 'Bill', 'Details', 'Debit', 'Credit', 'Balance'],
            rows: isAll
                ? [
                    for (final (r, gi) in shown)
                      truthy(r['cont'])
                          ? [
                              '',
                              '',
                              '',
                              '',
                              Padding(
                                padding: const EdgeInsets.only(left: 22),
                                child: Text(str(r['details']), style: ts(color: C.mu)),
                              ),
                              '',
                              money(r['credit']),
                            ]
                          : [
                              sno(tl.before ~/ 2 + gi, pg, 10),
                              str(r['date']),
                              str(r['type']),
                              truthy(r['bill']) ? billTag(str(r['bill'])) : '',
                              cut(str(r['details']), 320),
                              money(r['debit']),
                              '',
                            ],
                  ]
                : [
                    for (final (r, gi) in shown)
                      [
                        sno(tl.before + gi, pg, 20),
                        str(r['date']),
                        str(r['type']),
                        truthy(r['bill']) ? billTag(str(r['bill'])) : '',
                        cut(str(r['details']), 320),
                        n0(r['debit']) != 0
                            ? Text(
                                money(r['debit']),
                                style: ts(w: FontWeight.w600, color: kDr),
                              )
                            : '',
                        n0(r['credit']) != 0
                            ? Text(
                                money(r['credit']),
                                style: ts(w: FontWeight.w600, color: kCr),
                              )
                            : '',
                        Text(
                          crdr(n0(r['balance'])),
                          style: ts(w: FontWeight.w600, color: n0(r['balance']) < -0.005 ? kCr : kDr),
                        ),
                      ],
                    if ((opening != 0 || from.isNotEmpty) && atStart)
                      [
                        '',
                        from,
                        Text(
                          'Opening',
                          style: ts(color: C.mu).copyWith(fontStyle: FontStyle.italic),
                        ),
                        '',
                        Text(
                          'Opening balance',
                          style: ts(color: C.mu).copyWith(fontStyle: FontStyle.italic),
                        ),
                        opening > 0 ? money(opening) : '',
                        opening < 0 ? money(-opening) : '',
                        crdr(opening),
                      ],
                  ],
            foot: isAll ? null : ['', '', '', '', 'Total (this period)', money(debit), money(credit), crdr(closing)],
          ),
          if (paged) TailPager(t: tl, onPage: (p) => setState(() => lp = p)) else OlderLoader(t: tl, onOlder: _older),
        ],
      ),
    );
  }

  /// round 5 (phone): ledger in an accounting layout – account picker, filters in a bottom sheet, an Opening / Debit / Credit / Closing strip,
  /// then one line per entry with the debit in blue, the credit in red and the running Dr / Cr balance
  Widget _phoneLedger(List<List<dynamic>> A, List<M> rows, int pg, bool isAll, bool badRange, double opening, double debit, double credit, double closing, bool atStart) {
    final nf = (from != _fromDefault ? 1 : 0) + (to.isNotEmpty ? 1 : 0) + (bf != 'ALL' ? 1 : 0);
    void filters() {
      var f = from, t = to, b = bf;
      openModal(
        (ctx) => StatefulBuilder(
          builder: (ctx, ss) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Fld(l: 'From', t: 'date', v: f, c: (v) => ss(() => f = v)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Fld(l: 'To', t: 'date', v: t, c: (v) => ss(() => t = v)),
                  ),
                ],
              ),
              _lbl('Bill type', Seg(v: b, c: (v) => ss(() => b = v), o: billOpts(_BILL_FILTER, b))),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: Btn(
                      'Reset',
                      icon: 'RotateCcw',
                      onTap: () {
                        setState(() {
                          from = _fromDefault;
                          to = '';
                          bf = 'ALL';
                        });
                        Navigator.of(ctx).pop();
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Btn.primary(
                      'Apply',
                      icon: 'Check',
                      onTap: () {
                        setState(() {
                          from = f;
                          to = t;
                          bf = b;
                        });
                        Navigator.of(ctx).pop();
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        title: 'Ledger filters',
      );
    }

    Widget sumCell(String k, String v, Color? c, [VoidCallback? on]) => Expanded(
      child: InkWell(mouseCursor: kClick, 
        onTap: on,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              k.toUpperCase(),
              style: ts(size: 9.5, color: C.mu, w: FontWeight.w600, ls: .5),
            ),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                v,
                style: ts(size: 13.5, w: FontWeight.w700, color: c ?? C.tx),
              ),
            ),
          ],
        ),
      ),
    );
    Color balC(double b) => b < -0.005 ? kCr : kDr;
    final period = [if (from.isNotEmpty) fmtD(from), if (to.isNotEmpty) fmtD(to)].join(' – ');

    Widget entry(M r, int i) => ledgerLine(
      date: r['date'],
      type: str(r['type']),
      details: str(r['details']),
      debit: n0(r['debit']),
      credit: n0(r['credit']),
      balance: isAll ? null : n0(r['balance']),
      billTag: truthy(r['bill']) ? billTag(str(r['bill'])) : null,
      onTap: () => openTxn(r),
    ); // round 21

    Widget cont(M r) => Container(
      padding: const EdgeInsets.fromLTRB(58, 0, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              str(r['details']),
              style: ts(size: 11.5, color: C.tx2),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Text(
            '${money(r['credit'])} Cr',
            style: ts(size: 12.5, w: FontWeight.w600, color: kCr),
          ),
        ],
      ),
    );
    Widget band(String l, double v, {bool strong = false}) => ledgerBand(l, v, strong: strong);

    // round 46: the closing balance and the latest entry at the top; older entries below; the opening balance last
    final list = <Widget>[];
    if (!isAll && rows.isNotEmpty) list.add(band('Closing balance', closing, strong: true));
    // round 142: each entry is marked, so the list keeps its place when it loads again (a change anywhere, pull down)
    final ids = <String>[];
    for (final (r, gi) in latestFirst(rows, groups: isAll)) {
      final id = TailRows.rowKey(r);
      ids.add(id);
      list.add(RowMark(id: id, child: truthy(r['cont']) ? cont(r) : entry(r, gi)));
    }
    if (!isAll && atStart && (opening != 0 || from.isNotEmpty)) list.add(band('Opening balance${from.isNotEmpty ? ' · ${fmtD(from)}' : ''}', opening));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        phoneSearchRow(
          search: Combo(v: a, c: (v) => setState(() => a = v), o: A, ph: 'Select account'),
          buttons: [
            sqBtn('Filter', 'Filters', filters, badge: nf),
            sqBtn('Share2', 'Share as PDF', sharePdf),
            sqBtn('Download', 'Export PDF', exportCsv),
          ],
        ),
        if (badRange)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('The From date is after the To date. Change one of them to see entries.', style: ts(color: C.bad, size: 13)),
          ),
        Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            color: C.card,
            border: Border.all(color: C.bdCard),
            borderRadius: BorderRadius.circular(12),
            boxShadow: C.sh,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      isAll ? 'All accounts' : acc(store.db!, a),
                      style: ts(size: 14.5, w: FontWeight.w700),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (bf != 'ALL') billTag(bf),
                ],
              ),
              if (period.isNotEmpty) Text(period, style: ts(size: 11.5, color: C.mu)),
              Container(height: 1, color: C.bdCard, margin: const EdgeInsets.symmetric(vertical: 9)),
              if (!isAll) ...[
                Row(
                  children: [sumCell('Opening', crdr(opening), balC(opening), () => _reload('all')), sumCell('Closing', crdr(closing), balC(closing), () => _reload(LEDGER_STEP))],
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  sumCell('Debit total', money(debit), kDr, () => ledgerList('debit')),
                  sumCell('Credit total', money(credit), kCr, () => ledgerList('credit')),
                  if (isAll) sumCell('Difference', money(r2(debit - credit)), r2(debit - credit).abs() > 0.005 ? kDue : kGood),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        KeepPlace(
          view: _fk,
          ids: busy && rows.isEmpty ? const [] : ids,
          child: ledgerBox(list, loading: busy && rows.isEmpty, empty: 'No entries for this account and period'),
        ),
        OlderLoader(t: tl, onOlder: _older),
      ],
    );
  }

  late final String _fromDefault = from;
}

// ───────────────────────── Receivables (unpaid, party-wise) ─────────────────────────
class ReceivablesPage extends StatefulWidget {
  final PageArgs a;
  const ReceivablesPage(this.a, {super.key});
  @override
  State<ReceivablesPage> createState() => _ReceivablesPageState();
}

class _ReceivablesPageState extends State<ReceivablesPage> with Refetch {
  // round 40: both tabs (Unpaid bills, Party-wise) have the same top: row 1 All / GST / Cash and City / Outstation,
  // row 2 search + Export PDF, then the cards in one row that scrolls, then the list
  String bf = 'ALL', lf = '', view = 'bills', q = '';
  bool busy = true /* skeleton until the first load */;
  List<M> data = [];
  final _bills = GlobalKey<StatementViewState>();
  int age(dynamic d) {
    final t = DateTime.tryParse(str(d));
    return t == null ? 0 : DateTime.parse(today()).difference(t).inDays;
  }

  @override
  Widget build(BuildContext context) {
    want('rc', bf, () async {
      setS(() => busy = true);
      try {
        final x = await Api.report('receivables', {'bill': bf == 'ALL' ? '' : bf});
        if (still('rc', bf)) setS(() => data = maps(x is Map ? x['rows'] : x));
      } finally {
        if (still('rc', bf)) setS(() => busy = false);
      }
    });
    final ql = q.trim().toLowerCase();
    final rows = data.map((r) => {...r, 'p': asMap(r['party']), 'a': asList(r['aging']).map(n0).toList()}).where((r) => lf.isEmpty || str(asMap(r['p'])['loc']).ifEmpty('City') == lf).where((r) {
      if (ql.isEmpty) return true;
      final p = asMap(r['p']);
      return [p['name'], p['mobile'], p['group'], ...maps(r['items']).map((x) => x['no'])].any((x) => str(x).toLowerCase().contains(ql));
    }).toList();
    List<double> ag(M r) {
      final l = (r['a'] as List).cast<double>();
      return [for (var i = 0; i < 3; i++) i < l.length ? l[i] : 0.0];
    }

    void bills(M r) {
      final p = asMap(r['p']);
      openModal(
        (ctx) => Tbl(
          onRow: (i) {
            // round 21: tap a bill to open its challan
            final x = maps(r['items'])[i];
            if (str(x['no']) != 'Opening balance') openChallanNo(x['no']);
          },
          h: const ['Date', 'Bill', 'Account', 'Days', 'Due'],
          rows: maps(r['items']).map((x) => [str(x['date']), str(x['no']), truthy(x['bill']) ? billTag(str(x['bill'])) : 'Opening', '${age(x['date'])}', money(x['amt'])]).toList(),
          foot: ['', '', '', 'Total', money(r['t'])],
        ),
        title: 'Unpaid bills · ${p['name']}',
      );
    }

    void exportParty() => csv(
      'unpaid-party-wise-$bf',
      ['Party', 'City / Outstation', 'Area', 'Mobile', 'Bills due', 'GST', 'STP', '0-30 days', '31-60 days', '60+ days', 'Total'],
      [
        for (final r in rows)
          () {
            final p = asMap(r['p']);
            return [p['name'], str(p['loc']).ifEmpty('City') == 'Outer' ? 'Outstation' : 'City', p['group'], p['mobile'], asList(r['items']).length, r['g'], r['c'], ...ag(r), r['t']];
          }(),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TabsBar(
            v: view,
            c: (v) => setState(() => view = v),
            o: const [
              ['bills', 'Unpaid bills', 'List'],
              ['party', 'Party-wise', 'Users'],
            ],
          ),
        ),
        const SizedBox(height: 12),
        ...() {
          final billSeg = Seg(v: bf, c: (v) => setState(() => bf = v), o: billOpts(_BILL_FILTER, bf));
          final locSeg = Seg(
            v: lf,
            c: (v) => setState(() => lf = v),
            o: const [
              ['', 'All places'],
              ['City', 'City'],
              ['Outer', 'Outstation'],
            ],
          );
          final search = SearchIn(v: q, c: (v) => setState(() => q = v), ph: view == 'bills' ? 'Search party / bill no' : 'Search party / mobile / area', maxWidth: 1000);
          final pdf = view == 'bills' ? () => _bills.currentState?.exportPdf() : exportParty;
          // round 65 (desktop app): all the filters and the search on ONE row
          if (deskUi(context)) {
            return [
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(children: [
                  billSeg,
                  const SizedBox(width: 10),
                  locSeg,
                  const SizedBox(width: 12),
                  Expanded(child: search),
                  const SizedBox(width: 8),
                  Btn('PDF', icon: 'Download', tip: 'Export PDF', onTap: pdf),
                ]),
              ),
            ];
          }
          return [
            // row 1: All / GST / Cash · City / Outstation
            HScroll(thin: true, child: Row(children: [billSeg, const SizedBox(width: 10), locSeg])),
            const SizedBox(height: 10),
            // row 2: search + Export PDF
            searchNewRow(search, extra: [sqBtn('Download', 'Export PDF', pdf)]),
          ];
        }(),
        // round 46: no cards on Receivables (removed on request)
        if (view == 'bills')
          AppCard(
            child: StatementView(
              key: _bills,
              book: 'receivable',
              title: 'Unpaid bills',
              bare: true,
              q: {'bill': bf == 'ALL' ? '' : bf, 'loc': lf, 'search': q},
              empty: 'Nothing unpaid',
              cols: [
                ('Date', (r) => fmtD(r['date'])),
                (
                  'Bill no',
                  (r) => Text(
                    str(r['no']).ifEmpty(str(r['type'])),
                    style: ts(w: FontWeight.w600, color: C.acTx),
                  ),
                ),
                (
                  'Party',
                  (r) => dueName(store.db!, r['partyId'], str(r['name']), row: r), // round 136: colour / blink / Locked
                ),
                ('Account', (r) => truthy(r['bill']) ? billTag(str(r['bill'])) : 'Opening'),
                ('Days', (r) => '${n0(r['days']).toInt()}'),
                ('Bill', (r) => money(r['debit'])),
                ('Received', (r) => n0(r['credit']) > 0.005 ? money(r['credit']) : '–'),
                ('Due', (r) => Text(money(n0(r['debit']) - n0(r['credit'])), style: ts(w: FontWeight.w700))),
              ],
              foot: (d) => ['', '', 'Total', '', '', money(d['debit']), money(d['credit']), money(n0(d['debit']) - n0(d['credit']))],
            ),
          )
        else
          AppCard(
            child: Tbl(
              pageRows: true, // round 66: page numbers on the desktop app
              loading: busy,
              empty: 'Nothing unpaid',
              onRow: (i) => openPartySummary(asMap(rows[i]['p'])['id'], name: str(asMap(rows[i]['p'])['name'])), // round 160: tap a party → its Party Summary
              h: const ['S No', 'Party', 'City / Outstation', 'Bills due', 'GST', 'STP', '0–30 days', '31–60 days', '60+ days', 'Total due', ''],
              rows: [
                for (var i = 0; i < rows.length; i++)
                  () {
                    final r = rows[i], p = asMap(r['p']), a = ag(r);
                    return [
                      sno(i),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          dueName(store.db!, p['id'], str(p['name']), row: r), // round 136: colour / blink / Locked
                          if ([p['mobile'], p['group']].any(truthy)) Text([p['mobile'], p['group']].where(truthy).map(str).join(' · '), style: ts(size: 11, color: C.mu)),
                        ],
                      ),
                      str(p['loc']).ifEmpty('City') == 'Outer' ? 'Outstation' : 'City',
                      '${asList(r['items']).length}',
                      money(r['g']),
                      money(r['c']),
                      money(a[0]),
                      money(a[1]),
                      Text(money(a[2]), style: ts(color: a[2] != 0 ? C.bad : C.tx)),
                      Text(money(r['t']), style: ts(w: FontWeight.w700)),
                      Btn('Bills', sm: true, onTap: () => bills(r)),
                    ];
                  }(),
              ],
              foot: [
                '',
                '${rows.length} parties',
                '',
                '${sum(rows, (r) => asList(r['items']).length.toDouble()).toInt()}',
                money(sum(rows, (r) => n0(r['g']))),
                money(sum(rows, (r) => n0(r['c']))),
                for (var i = 0; i < 3; i++) money(sum(rows, (r) => ag(r)[i])),
                money(sum(rows, (r) => n0(r['t']))),
                '',
              ],
            ),
          ),
      ],
    );
  }
}

// ───────────────────────── Sales register ─────────────────────────
/// a party id from its name (older servers send only the name)
dynamic _pid(String name) => partiesOf(store.db!).where((p) => str(p['name']) == name).firstOrNull?['id'];

class SalesRegisterPage extends StatefulWidget {
  final PageArgs a;
  const SalesRegisterPage(this.a, {super.key});
  @override
  State<SalesRegisterPage> createState() => _SalesRegisterPageState();
}

class _SalesRegisterPageState extends State<SalesRegisterPage> with Refetch {
  M? get nav => widget.a.nav;
  late String bf = str(nav?['bf']).ifEmpty('ALL'), from = str(nav?['from']), to = str(nav?['to']);
  String q = '', _srKey = '';
  /// round 116: '' every bill, 'gst' bills with GST, 'due' bills with something due (the cards above the list)
  String only = '';
  int page = 1;
  bool busy = true /* skeleton until the first load */;
  List<M> data = [];
  M pg = {'page': 1, 'pages': 1, 'total': 0, 'pageSize': 30};
  /// round 116: the totals of ALL the matching bills, from the server (not worked out from the rows on screen)
  M sm = {};

  @override
  Widget build(BuildContext context) {
    final admin = ctl.me?['role'] == 'admin';
    // round 116 (Total sale card froze the app): the server sends ONE page of bills (30 on the phone, the "Show N" on
    // the desktop) and the totals of all of them. Before, every bill of all time came at once and the phone built a
    // card for each – with a search through every party for each bill – so the app froze when the card was tapped.
    final key = jsonOf([bf, from, to, q, only]);
    if (key != _srKey) {
      _srKey = key;
      page = 1;
      data = []; // round 7: a new filter shows the skeleton, not the old list
      pg = {...pg, 'page': 1, 'pages': 1};
    }
    page = keepPage(page);
    final ps = listSize(30);
    final rk = jsonOf([key, page, ps]);
    want('sr', rk, () async {
      setS(() => busy = true);
      try {
        // round 178: after an edit the bills already shown load again in place (the list keeps its place)
        dynamic x;
        final k = await pageKeeping({'rows': data, ...pg}, page, ps, (p, s) async => x = await Api.report('sales-register', {'bill': bf == 'ALL' ? '' : bf, 'from': from, 'to': to, 'search': q, 'only': only, 'page': p, 'pageSize': s, '_fix': 1}));
        if (!still('sr', rk)) return;
        if (x is List) {
          // an older server (before round 116) sends every bill: shown a page at a time here, totals worked out once
          final all = maps(x).where((c) => only == '' || (only == 'gst' ? n0(c['cgst']) + n0(c['sgst']) + n0(c['igst']) > 0.005 : n0(c['due']) > 0.005)).toList();
          double tt(String k) => r2(sum(all, (c) => n0(c[k])));
          final pages = all.isEmpty ? 1 : (all.length / ps).ceil();
          final p = page.clamp(1, pages);
          setS(() {
            data = (scrollPaging || phoneLayout) ? all.take(p * ps).toList() : all.skip((p - 1) * ps).take(ps).toList();
            pg = {'page': p, 'pages': pages, 'total': all.length, 'pageSize': ps};
            sm = {'bills': all.length, for (final k in const ['taxable', 'cgst', 'sgst', 'igst', 'total', 'paid', 'due', 'profit']) k: tt(k)};
          });
          return;
        }
        final m = k.d;
        setS(() {
          final p = n0(m['page']).toInt();
          data = maps(k.into({'rows': data, 'pageSize': ps})['rows']);
          pg = {'page': p < 1 ? 1 : p, 'pages': n0(m['pages']).toInt(), 'total': n0(m['total']).toInt(), 'pageSize': n0(m['pageSize']).toInt()};
          sm = asMap(m['summary']);
        });
      } finally {
        if (still('sr', rk)) setS(() => busy = false);
      }
    });
    final db = store.db!;
    final rows = data.map((c) => [c['date'], c['no'], c['party'], c['gstin'], c['bill'], c['taxable'], c['cgst'], c['sgst'], c['igst'], c['total'], c['paid'], c['due'], c['profit']]).toList();
    // round 116: a card shows its bills in the list below (one page at a time) instead of opening every bill at once
    void srList(String o) => setState(() => only = only == o ? '' : o);
    const sk = {5: 'taxable', 6: 'cgst', 7: 'sgst', 8: 'igst', 9: 'total', 10: 'paid', 11: 'due', 12: 'profit'};
    double t(int i) => n0(sm[sk[i]]);
    // round 103 (desktop): no IGST column (CGST + SGST only) unless an older bill really has IGST
    final hideI = noIgst && t(8).abs() < 0.005;
    final cols = [5, 6, 7, if (!hideI) 8, 9, 10, 11, if (admin) 12];
    final phone = isPhone(context);
    // round 116: the export has every matching bill – asked for 500 at a time when the button is pressed
    Future<void> export() async {
      final all = <M>[];
      try {
        for (var p = 1; p <= 200; p++) {
          final x = await Api.report('sales-register', {'bill': bf == 'ALL' ? '' : bf, 'from': from, 'to': to, 'search': q, 'only': only, 'page': p, 'pageSize': 500, '_fix': 1});
          if (x is List) {
            all..clear()..addAll(maps(x));
            break;
          }
          final m = listOf(x);
          all.addAll(maps(m['rows']));
          if (p >= n0(m['pages']).toInt()) break;
        }
      } catch (e) {
        return notify(e is ApiError ? e.message : 'Could not load the bills');
      }
      final rows = all.map((c) => [c['date'], c['no'], c['party'], c['gstin'], c['bill'], c['taxable'], c['cgst'], c['sgst'], c['igst'], c['total'], c['paid'], c['due'], c['profit']]).toList();
      csv('sales-register', [
      'Date',
      'No',
      'Party',
      'GSTIN',
      'Bill',
      'Taxable',
      'CGST',
      'SGST',
      'IGST',
      'Total',
      'Paid',
      'Due',
      if (admin) 'Profit',
    ], rows.map((r) => admin ? r : r.sublist(0, 12)).toList());
    }
    // round 40: no "Sales register" heading; the cards in one row that scrolls sideways
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // round 6 (phone): search with a filter icon (period, From / To, bill type in a bottom sheet) and export
        if (phone)
          phoneSearchRow(
            search: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Number / party'),
            buttons: [
              sqBtn(
                'Filter',
                'Filters',
                () => openFilterSheet(
                  {'from': from, 'to': to, 'bill': bf},
                  (m) => setState(() {
                    from = str(m['from']);
                    to = str(m['to']);
                    bf = str(m['bill']).ifEmpty('ALL');
                  }),
                  reset: {'from': '', 'to': '', 'bill': 'ALL'},
                  extra: (f, set) => [
                    _lbl(
                      'Bill type',
                      Seg(
                        v: str(f['bill']),
                        c: (v) => set({...f, 'bill': v}),
                        o: billOpts(const [
                          ['ALL', 'All'],
                          ['GST', 'Tax challan'],
                          ['CASH', 'STP challan'],
                        ], str(f['bill'])),
                      ),
                    ),
                  ],
                ),
                badge: (from.isNotEmpty || to.isNotEmpty ? 1 : 0) + (bf != 'ALL' ? 1 : 0),
              ),
              sqBtn('Download', 'Export PDF', export),
            ],
          )
        else
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _lbl(
                  'Bill type',
                  Seg(
                    v: bf,
                    c: (v) => setState(() => bf = v),
                    o: billOpts(const [
                      ['ALL', 'All'],
                      ['GST', 'Tax challan'],
                      ['CASH', 'STP challan'],
                    ], bf),
                  ),
                ),
              ),
              SizedBox(
                width: phone ? 150 : 170,
                child: Fld(l: 'From', t: 'date', v: from, c: (v) => setState(() => from = v)),
              ),
              SizedBox(
                width: phone ? 150 : 170,
                child: Fld(l: 'To', t: 'date', v: to, c: (v) => setState(() => to = v)),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Number / party', maxWidth: 240),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Btn('Export PDF', icon: 'Download', onTap: export),
              ),
            ],
          ),
        StatStrip([
          Stat(loading: busy && data.isEmpty, k: only == 'gst' ? 'Tax challans' : only == 'due' ? 'Bills with dues' : 'Bills', v: '${n0(sm['bills'] ?? pg['total']).toInt()}', tone: only.isEmpty ? null : 'bad', on: () => setState(() => only = '')),
          Stat(loading: busy && data.isEmpty, k: 'Taxable / bill value', v: money(t(5)), on: () => setState(() => only = '')),
          Stat(
            loading: busy && data.isEmpty,
            k: 'GST',
            v: money(t(6) + t(7) + t(8)),
            on: () => srList('gst'),
          ),
          Stat(loading: busy && data.isEmpty, k: 'Total billed', v: money(t(9)), on: () => setState(() => only = '')),
          if (admin) Stat(loading: busy && data.isEmpty, k: 'Profit (at avg cost)', v: money(t(12)), tone: t(12) < 0 ? 'bad' : 'ok', on: () => setState(() => only = '')),
          Stat(loading: busy && data.isEmpty, k: 'Outstanding', v: money(t(11)), tone: t(11) > 0 ? 'bad' : null, on: () => srList('due')),
        ]),
        const SizedBox(height: 12),
        AppCard(
          child: Tbl(
            loading: busy,
            empty: 'No bills',
            // round 21: tap a bill to open its Challan Details page
            onRow: (i) => openChallanNo(data[i]['no'], id: data[i]['id']),
            h: ['S No', 'Date', 'No', 'Party', 'GSTIN', 'Bill', 'Taxable', 'CGST', 'SGST', if (!hideI) 'IGST', 'Total', 'Paid', 'Due', if (admin) 'Profit'],
            rows: [
              for (var i = 0; i < rows.length; i++)
                [
                  (scrollPaging || phoneLayout) ? '${i + 1}' : sno(i, n0(pg['page']).toInt(), n0(pg['pageSize']).toInt()),
                  str(rows[i][0]),
                  Text(
                    str(rows[i][1]),
                    style: ts(w: FontWeight.w600, color: C.acTx),
                  ),
                  partyWho(db, data[i]['partyId'] ?? _pid(str(rows[i][2])), str(rows[i][2])),
                  str(rows[i][3]).ifEmpty('–'),
                  billTag(str(rows[i][4])),
                  for (final k in cols) n0(rows[i][k]) != 0 ? money(rows[i][k]) : '–',
                ],
            ],
            foot: ['', '', '', 'Total', '', '', for (final k in cols) money(t(k))],
          ),
        ),
        Pager(page: n0(pg['page']).toInt().clamp(1, 1 << 30), pages: n0(pg['pages']).toInt(), total: n0(pg['total']).toInt(), onPage: (p) => setState(() => page = p), noLen: true),
      ],
    );
  }
}

// ───────────────────────── Settings ─────────────────────────
const STATES = [
  'Andhra Pradesh', 'Arunachal Pradesh', 'Assam', 'Bihar', 'Chhattisgarh', 'Goa', 'Gujarat', 'Haryana', 'Himachal Pradesh', 'Jharkhand', 'Karnataka', 'Kerala', //
  'Madhya Pradesh', 'Maharashtra', 'Manipur', 'Meghalaya', 'Mizoram', 'Nagaland', 'Odisha', 'Punjab', 'Rajasthan', 'Sikkim', 'Tamil Nadu', 'Telangana', 'Tripura',
  'Uttar Pradesh', 'Uttarakhand', 'West Bengal', 'Andaman & Nicobar', 'Chandigarh', 'Dadra & Nagar Haveli and Daman & Diu', 'Delhi', 'Jammu & Kashmir', 'Ladakh',
  'Lakshadweep', 'Puducherry',
];
// round 110: bank details and terms are saved on Settings › Printing Setup (not with the profile, so neither overwrites the other)
const _settingsTabs = [
  ['profile', 'Company profile', 'Building'],
  ['banks', 'Bank, OD & UPI accounts', 'Landmark'],
  ['godowns', 'Godowns', 'Package'],
  ['printing', 'Settings', 'Printer'], // round 111: renamed from Printing Setup › Printing, WhatsApp messages, GST data API
];
const _CO_FIELDS = ['name', 'phone', 'phone2', 'email', 'website', 'gst', 'pan', 'address', 'city', 'state', 'pincode'];

class SettingsPage extends StatefulWidget {
  final PageArgs a;
  const SettingsPage(this.a, {super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late String tab = str(widget.a.nav?['tab']).ifEmpty('profile');
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      // round 167: every section is always in view – on a phone the four tabs sit in two rows (the sideways-scrolling tab
      // row hid Godowns and Settings), on a wide screen one row as before
      if (isPhone(context) || MediaQuery.sizeOf(context).width < 900) // a narrow desktop window too
        LayoutBuilder(builder: (_, cons) => Wrap(spacing: 8, runSpacing: 8, children: [
          for (final o in _settingsTabs)
            SizedBox(width: (cons.maxWidth - 8) / 2, child: Material(
              key: ValueKey('setTab-${o[0]}'),
              color: tab == o[0] ? C.acSoft : C.card,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: tab == o[0] ? C.ac : C.bdCard)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                mouseCursor: kClick,
                onTap: () => setState(() => tab = o[0]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  child: Row(children: [
                    Ic(o[2], size: 16, color: tab == o[0] ? C.acIc : C.tx2),
                    const SizedBox(width: 8),
                    Expanded(child: Text(o[1], maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: 13, w: FontWeight.w600, color: tab == o[0] ? C.acTx : C.tx))),
                  ]),
                ),
              ),
            )),
        ]))
      else
        TabsBar(v: tab, c: (v) => setState(() => tab = v), o: _settingsTabs), // round 170: the tab row scrolls itself
      const SizedBox(height: 12),
      if (tab == 'profile') const CompanyProfile(),
      if (tab == 'banks') const BankAccounts(),
      if (tab == 'godowns') const Godowns(),
      if (tab == 'printing') const PrintingSetupTab(),
    ],
  );
}

/// round 110 / 183: Settings › Printing Setup – A. Printing (paper / printer, bank details and terms printed on the
/// invoice, the STP logo tick), B. WhatsApp Templates (every event that sends a WhatsApp, each with its own tick),
/// C. Incoming WhatsApp Messages (Number 1 MSG91, Number 2 Meta) and D. GST Data (the GST details lookup on / off). Only the Admin can change them (the server
/// checks); a failed save shows a message and the tick goes back.
class PrintingSetupTab extends StatefulWidget {
  const PrintingSetupTab({super.key});
  @override
  State<PrintingSetupTab> createState() => _PrintingSetupTabState();
}

class _PrintingSetupTabState extends State<PrintingSetupTab> {
  late M f = {...?firstSettings(store.db)};
  bool loaded = false, savingPrint = false, printDirty = false;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    Api.settingsGet()
        .then((res) {
          if (mounted && res is Map) {
            setState(() {
              f = {...f, ...Map<String, dynamic>.from(res)};
              loaded = true;
            });
          }
        })
        .catchError((_) {
          if (mounted) setState(() => loaded = true);
        });
  }

  bool get admin => isAdmin(ctl.me);

  Future<void> _patch(M body, String ok) async {
    final key = body.keys.join(',');
    if (!_busy.add(key)) return;
    final old = {for (final k in body.keys) k: f[k]};
    setState(() => f = {...f, ...body}); // the tick moves at once …
    try {
      final saved = await Api.settingsUpdate(body);
      if (mounted && saved is Map) setState(() => f = {...f, ...Map<String, dynamic>.from(saved)});
      await store.up();
      if (ok.isNotEmpty) notify(ok, 'ok');
    } catch (e) {
      if (mounted) setState(() => f = {...f, ...old}); // … and goes back when the server did not save it
      notify(_err(e, 'Could not update the setting'));
    } finally {
      _busy.remove(key);
    }
  }

  Future<void> _savePrint() async {
    setState(() => savingPrint = true);
    try {
      final body = {'bank': str(f['bank']).trim(), 'terms': str(f['terms']).trim()};
      final saved = await Api.settingsUpdate(body);
      if (mounted) {
        setState(() {
          if (saved is Map) f = {...f, ...Map<String, dynamic>.from(saved)};
          printDirty = false;
        });
      }
      await store.up();
      notify('Saved printing details', 'ok');
    } catch (e) {
      notify(_err(e, 'Could not save the printing details'));
    } finally {
      if (mounted) setState(() => savingPrint = false);
    }
  }

  Widget _tick({required bool value, required String title, String? sub, required void Function(bool v) onChanged, Key? key}) => CheckTile(
    key: key,
    boxOnly: true, // round 133: only a click on the box ticks / unticks
    contentPadding: EdgeInsets.zero,
    controlAffinity: ListTileControlAffinity.leading,
    value: value,
    onChanged: admin ? (v) => onChanged(v == true) : null,
    title: Text(title, style: ts(w: FontWeight.w700)),
    subtitle: sub == null ? null : Text(sub, style: ts(size: Z.fsXs, color: C.mu)),
  );

  /// the events that send a WhatsApp – from the server (round 110); an older server: the one event it has
  List<M> get waEvents {
    final l = f['waEvents'];
    if (l is List && l.isNotEmpty) return maps(l);
    return [
      {'key': 'waAuto', 'event': 'challanApproved', 'label': 'Challan approved', 'detail': "When a challan or a direct sale is approved, the MSG91 WhatsApp template with the challan PDF goes to the party's mobile", 'on': f['waAuto'] != false},
    ];
  }

  Widget _printing() => AppCard(
    title: 'A. Printing',
    ic: 'Printer',
    action: printDirty ? toneTag('Unsaved changes', 'warn') : null,
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Paper and printer (this device)', style: ts(w: FontWeight.w700)),
      const SizedBox(height: 6),
      const PrintSetup(),
      const SizedBox(height: 14),
      Text('Printed on the invoice', style: ts(w: FontWeight.w700)),
      const SizedBox(height: 6),
      Grid(cols: 2, children: [
        Fld(l: 'Bank details (shown on GST invoices)', v: str(f['bank']), dis: !admin, c: (v) => setState(() {
              printDirty = true;
              f['bank'] = v;
            }), ph: 'Bank, A/c no, IFSC'),
        Fld(l: 'Terms & conditions', v: str(f['terms']), dis: !admin, c: (v) => setState(() {
              printDirty = true;
              f['terms'] = v;
            }), ph: 'Goods once sold will not be taken back.'),
      ]),
      if (admin)
        Align(
          alignment: Alignment.centerLeft,
          child: Btn.primary(savingPrint ? 'Saving…' : 'Save printing details', icon: 'Save', onTap: savingPrint || !printDirty ? null : _savePrint),
        ),
      if (!Api.gstOnly) ...[
        // round 92: the STP (Kachha) setting is in GST + STP mode only
        const SizedBox(height: 8),
        _tick(
          value: truthy(f['cashShowCo']),
          title: 'Show company name & logo on STP (Kachha) challan',
          sub: 'Ticked: the logo, company name, address and phone numbers print on STP (Kachha) challans. Unticked: STP challans print without them. Tax challans always show them, quotations never do.',
          onChanged: (v) => _patch({'cashShowCo': v}, v ? 'Saved: company name & logo will show on STP challans' : 'Saved: company name & logo hidden on STP challans'),
        ),
      ],
      const SizedBox(height: 6),
      Text('Company logos and the Kachha challan company details are on Settings › Company profile.', style: ts(size: Z.fsXs, color: C.mu)),
    ]),
  );

  // ───────── round 126: WhatsApp Message Settings – only the number and one tick per template ─────────
  // Each tick turns its message on / off and is saved at once (the server sends by it: challan approved → the template
  // with the challan PDF; birthday / anniversary → the daily 8:00 AM IST job). Template names cannot be edited here.
  static const _waKinds = [
    ('challan', 'Challan Approved', 'pdf_attachment_gst_stp_update'),
    ('birthday', 'Birthday Wishes', 'birthday_wishes'),
    ('anniversary', 'Marriage Anniversary Wishes', 'marriage_anniversary_wishes_template'),
    // round 133: party statements – Share Statement (Debtors & Creditors / Debtors / Creditors ⋮) and the automatic
    // statement of the previous week, every Monday at 10:00 AM (round 169: only Debtors with money to receive)
    ('statement', 'Share Statement (Debtors & Creditors)', 'party_statement_template'),
    ('weekly', 'Weekly Statement – every Monday 10:00 AM', 'party_statement_template'),
    // round 134: payment reminders to Due Debtors (40 days until locked at 60); round 169: Tue / Thu / Sat 10:30 AM
    ('due', 'Payment Due Reminder – Tue, Thu, Sat 10:30 AM', 'payment_due_reminder'),
  ];
  static const _stKinds = {'statement', 'weekly', 'due'};

  /// round 134: Payment Due Reminder – the rule, the next run, the parties being reminded now and "Send now"
  M? _due;
  bool _dueBusy = false;
  Future<void> _loadDue() async {
    try {
      final r = await Api.api('/whatsapp/due-reminders');
      if (mounted && r is Map) setState(() => _due = asMap(r['parties'] != null ? r : r['data']));
    } catch (_) {}
  }

  Future<void> _dueRun() async {
    final r0 = await openModal<bool>(
      (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Send the payment reminder now to every Due, High Due and Locked Debtor (30 days and more, with a WhatsApp number)? All three get the same message. A party already reminded today gets nothing again.', style: ts(size: 14)),
        const SizedBox(height: 16),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          Btn('Cancel', onTap: () => Navigator.of(ctx).pop(false)),
          const SizedBox(width: 8),
          Btn('Send now', kind: BtnKind.primary, icon: 'Send', onTap: () => Navigator.of(ctx).pop(true)),
        ]),
      ]),
      title: 'Payment Due Reminder',
      maxWidth: 440,
    );
    if (r0 != true) return;
    setState(() => _dueBusy = true);
    try {
      final r = asMap(await Api.api('/whatsapp/due-reminders/run', method: 'POST', body: const {}));
      final off = str(r['off']);
      notify(off.isNotEmpty ? 'Not sent: $off' : 'Payment reminders: ${n0(r['sent']).toInt()} sent${n0(r['failed']) > 0 ? ', ${n0(r['failed']).toInt()} failed' : ''}${n0(r['already']) > 0 ? ', ${n0(r['already']).toInt()} already sent today' : ''}', off.isEmpty && n0(r['failed']) == 0 ? 'ok' : null);
      await _loadDue();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not send the reminders');
    } finally {
      if (mounted) setState(() => _dueBusy = false);
    }
  }

  void _dueList() {
    final all = maps(asMap(_due)['parties']);
    var q = '';
    openModal(
      // round 169: a Search box finds a party by name (or mobile) in the list
      (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final words = q.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
        final l = words.isEmpty ? all : all.where((p) {
          final t = '${str(p['name'])} ${str(p['mobile'])}'.toLowerCase();
          return words.every(t.contains);
        }).toList();
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (all.isNotEmpty) ...[
            SearchIn(key: const ValueKey('dueSearch'), v: q, c: (v) => setS(() => q = v), ph: 'Search party', maxWidth: 560, ms: 150),
            if (words.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${l.length} of ${all.length}', style: ts(size: Z.fsXs, color: C.mu))),
            const SizedBox(height: 6),
          ],
          ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 520),
        child: all.isEmpty
            ? Text('No Debtor is due 30 days or more now.', style: ts(size: 13, color: C.mu))
            : l.isEmpty
            ? Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text('No party matches "${q.trim()}".', style: ts(size: 13, color: C.mu)))
            : ListView.separated(
                shrinkWrap: true,
                itemCount: l.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: C.bd),
                itemBuilder: (_, i) {
                  final p = l[i], last = asMap(p['last']);
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(str(p['name']), style: ts(size: 13.5, w: FontWeight.w600)),
                          Text('${n0(p['days']).toInt()} days${truthy(p['locked']) ? ' · locked' : ''}${str(p['mobile']).isEmpty ? ' · no WhatsApp number' : ''}', style: ts(size: Z.fsXs, color: str(p['mobile']).isEmpty ? C.warn : C.mu)),
                          if (last.isNotEmpty) Text('Last reminder ${fmtD(last['day'])} · ${str(last['status'])}${str(last['error']).isNotEmpty ? ' – ${str(last['error'])}' : ''}', style: ts(size: Z.fsXs, color: C.mu)),
                        ]),
                      ),
                      Text(money(p['amount']), style: ts(size: 13.5, w: FontWeight.w600)),
                    ]),
                  );
                },
              ),
      ),
        ]);
      }),
      title: 'Due Debtors being reminded (${all.length})',
      maxWidth: 560,
    );
  }

  Widget _duePanel() {
    final d = _due;
    if (d == null) {
      if (!_dueAsked) {
        _dueAsked = true;
        Future.microtask(_loadDue);
      }
      return const SizedBox.shrink();
    }
    final n = maps(d['parties']).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(34, 0, 0, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Sent with the party statement PDF every Tuesday, Thursday and Saturday at 10:30 AM to the parties of the three Dashboard cards: Due Debtors (30–45 days), High Due Debtors (46–59) and Locked Debtors (60 days and more). Creditors (Suppliers), Personal parties and parties with a zero or settled balance get no reminder; a party that pays drops out at once. All three get the same message (template payment_due_reminder) with the outstanding amount, the days pending and your shop name – no lock date.', style: ts(size: Z.fsXs, color: C.mu)),
        const SizedBox(height: 6),
        Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('${n == 1 ? '1 party' : '$n parties'} due 30 days or more now${str(d['next']).isNotEmpty ? ' · next run ${fmtD(d['next'])}, 10:30 AM' : ''}', style: ts(size: Z.fsXs, w: FontWeight.w600)),
          Btn('View parties', icon: 'Users', sm: true, onTap: _dueList),
          if (admin) Btn(_dueBusy ? 'Sending…' : 'Send now', icon: 'Send', sm: true, onTap: _dueBusy || !_waOn('due') ? null : _dueRun),
        ]),
      ]),
    );
  }

  bool _dueAsked = false;

  bool _waOn(String k) {
    final t = asMap(asMap(f['waTemplates'])[k]);
    if (k == 'challan') return t.isEmpty ? f['waAuto'] != false : t['on'] != false;
    return t['on'] == true;
  }

  /// the tick alone changes; everything else of the templates is kept as the server has it
  Future<void> _waTick(String k, String label, bool v) async {
    final body = {
      for (final (kk, _, _) in _waKinds) kk: {'on': kk == k ? v : _waOn(kk)},
    };
    await _patch({'waTemplates': body}, v ? '$label: WhatsApp turned on' : '$label: WhatsApp turned off');
  }

  /// round 128: the body_2 text of the birthday / anniversary template as the Admin is typing it (not saved yet)
  final Map<String, String> _b2 = {};
  String _b2Saved(String k) => str(asMap(asMap(f['waTemplates'])[k])['body2']);

  Future<void> _saveB2(String k, String label) async {
    final v = (_b2[k] ?? _b2Saved(k)).replaceAll(RegExp(r'\s+'), ' ').trim();
    // the templates as the server has them, with only this body_2 changed (the ticks stay as they are on screen)
    final all = asMap(f['waTemplates']);
    await _patch({
      'waTemplates': {
        for (final (kk, _, _) in _waKinds) kk: {...asMap(all[kk]), 'on': _waOn(kk), if (kk == k) 'body2': v},
      },
    }, v.isEmpty ? '$label: Warm Regards cleared – the company name will be sent' : '$label: Warm Regards saved');
    if (mounted) setState(() => _b2.remove(k));
  }

  // ───────── round 179 / 183: C. Incoming WhatsApp Messages – two numbers, each on its own ─────────
  // Number 1 (MSG91): a WhatsApp sent (or forwarded) to the shop's MSG91 number comes to the server's MSG91 webhook.
  // Number 2 (Meta): a WhatsApp sent to the number on Meta's own WhatsApp Cloud API comes to the server's Meta webhook.
  // Each number has its own tick, group, list of numbers and webhook address. The address (and Number 2's verify token)
  // hold the secret: they are never shown, only copied (Admin only).
  static const _inGroups = [['pending', 'Pending Orders'], ['sph', 'SPH Orders'], ['receipt', 'Receipt']];
  static String _grpName(String g) => g == 'sph' ? 'SPH Orders' : g == 'receipt' ? 'Receipt' : 'Pending Orders';

  /// the settings of one number: 1 = f['waInbound'], 2 = f['waInbound']['two']
  M _line(int n) => n == 1 ? asMap(f['waInbound']) : asMap(asMap(f['waInbound'])['two']);

  /// saves one number's settings ({on, grp, list} – Number 2 also {number}); the card changes at once and goes back if not saved
  Future<void> _put(int n, M v, String ok) async {
    if (n == 1) return _patch({'waInbound': v}, ok);
    final key = 'waInbound2';
    if (!_busy.add(key)) return;
    final old = f['waInbound'];
    final w = asMap(f['waInbound']);
    setState(() => f = {...f, 'waInbound': {...w, 'two': {...asMap(w['two']), ...v}}});
    try {
      final saved = await Api.settingsUpdate({'waInbound2': v});
      if (mounted && saved is Map) setState(() => f = {...f, ...Map<String, dynamic>.from(saved)});
      await store.up();
      if (ok.isNotEmpty) notify(ok, 'ok');
    } catch (e) {
      if (mounted) setState(() => f = {...f, 'waInbound': old});
      notify(_err(e, 'Could not update the setting'));
    } finally {
      _busy.remove(key);
    }
  }

  Widget _incoming() {
    final d = asMap(f['waDefaults']);
    return AppCard(
      key: const ValueKey('waIncomingCard'),
      title: 'C. Incoming WhatsApp Messages',
      ic: 'MessageCircle',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('A WhatsApp sent or forwarded to one of these numbers goes into the chosen chat group by itself – no copy-paste. Each number has its own settings.', style: ts(size: Z.fsXs, color: C.mu)),
        const SizedBox(height: 10),
        _numberBox(1, d),
        const SizedBox(height: 12),
        _numberBox(2, d),
      ]),
    );
  }

  Widget _numberBox(int n, M d) {
    final w = _line(n);
    final on = w['on'] == true;
    final grp = str(w['grp']).ifEmpty('pending');
    final list = maps(w['list']);
    final url = str(w['url']);
    final num = n == 1 ? str(f['waNumber']).ifEmpty(str(w['number'])).ifEmpty(str(d['number'])).ifEmpty('919358500150') : str(w['number']).ifEmpty('919770194565');
    M body({bool? o, String? g, List<M>? l}) => {'on': o ?? on, 'grp': g ?? grp, 'list': [for (final e in l ?? list) {'name': str(e['name']), 'number': str(e['number'])}]};
    // round 184: Number 1 can come through Meta too (WA1_VIA=meta in the server's .env); what comes from .env is shown, not saved
    // round 186: both numbers are on Meta's WhatsApp Cloud API (Number 1 only stays on MSG91 with WA1_VIA=msg91)
    final meta = n == 2 || str(w['via']) != 'msg91';
    final tag = meta ? 'Meta WhatsApp Cloud API' : 'MSG91';
    final env = asMap(w['env']);
    bool fromEnv(String k) => env[k] == true;
    return Container(
      key: ValueKey('waLine$n'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(color: C.bg, border: Border.all(color: on ? C.okBd : C.bd), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text('Number $n', style: ts(size: 15, w: FontWeight.w800)),
          Text(num.isEmpty ? '(number not saved yet)' : waShow(num), key: ValueKey('waLineNum$n'), style: ts(size: 14, w: FontWeight.w600, color: num.isEmpty ? C.warn : C.acTx)),
          Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: C.mutedBg, borderRadius: BorderRadius.circular(99)), child: Text(tag, style: ts(size: 11.5, w: FontWeight.w700, color: C.mu))),
        ]),
        const SizedBox(height: 6),
        if (['number', 'on', 'grp', 'list'].any(fromEnv))
          Padding(
            key: ValueKey('waLineEnv$n'),
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('🔒 Set in the server\'s .env: ${[if (fromEnv('number')) 'number', if (fromEnv('on')) 'on / off', if (fromEnv('grp')) 'group', if (fromEnv('list')) 'numbers list'].join(', ')} – kept after every restart, no need to save here.', style: ts(size: Z.fsXs, color: C.mu)),
          ),
        IgnorePointer(
          ignoring: fromEnv('on'),
          child: _tick(
            key: ValueKey(n == 1 ? 'waInboundTick' : 'waInbound2Tick'),
            value: on,
            title: 'Enable · messages go to ${_grpName(grp)}',
            sub: 'Only the numbers in the list below come in, under the name you give. Others are ignored. Nothing is sent back on WhatsApp.',
            onChanged: (v) => _put(n, body(o: v), v ? 'Number $n turned on' : 'Number $n turned off'),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 34),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('Group', style: ts(size: Z.fsXs, w: FontWeight.w600)),
              Select(
                key: ValueKey(n == 1 ? 'waInboundGrp' : 'waInbound2Grp'),
                ns: true,
                width: 180,
                v: grp,
                c: admin && !fromEnv('grp') ? (v) => _put(n, body(g: v), 'Number $n messages go to ${_grpName(v)}') : (_) {},
                o: _inGroups,
              ),
            ]),
            const SizedBox(height: 8),
            _inboundList(list, n == 2 || w['saved'] == true || fromEnv('list'), (l, ok) => _put(n, body(l: l), ok), locked: fromEnv('list')),
            if (admin) ...[
              const SizedBox(height: 10),
              if (url.isNotEmpty)
                Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Btn('Copy Webhook URL', key: ValueKey(n == 1 ? 'waInboundCopy' : 'waInbound2Copy'), icon: 'Copy', sm: true, onTap: () async {
                    await Clipboard.setData(ClipboardData(text: url));
                    notify('Webhook URL of Number $n copied', 'ok');
                  }),
                  if (meta && str(w['token']).isNotEmpty)
                    Btn('Copy Verify Token', key: ValueKey(n == 2 ? 'waInbound2Token' : 'waInbound1Token'), icon: 'KeyRound', sm: true, onTap: () async {
                      await Clipboard.setData(ClipboardData(text: str(w['token'])));
                      notify('Verify token copied', 'ok');
                    }),
                ])
              else if (w['ready'] == false)
                Text('The webhook URL needs PUBLIC_API_URL and MSG91_WEBHOOK_SECRET in the server\'s .env.', style: ts(size: Z.fsXs, color: C.warn)),
              const SizedBox(height: 4),
              Text(
                !meta ? 'Paste it once in MSG91 › Webhook (New) › On Inbound Request Received.' : 'Paste it in Meta › WhatsApp › Configuration › Callback URL, with the Verify Token, then Verify and save and subscribe to "messages". One webhook for both numbers.',
                style: ts(size: Z.fsXs, color: C.mu),
              ),
              if (n == 1)
                Padding(
                  key: const ValueKey('waSendVia'),
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    str(w['send']) == 'meta'
                        ? 'Sending (challan, statements, reminders, wishes): Meta WhatsApp Cloud API${w['sendReady'] == false ? ' – not ready, check the server\'s .env' : ''}.'
                        : 'Sending (challan, statements, reminders, wishes): still MSG91. For Meta add META_WA_PHONE_ID to the server\'s .env.',
                    style: ts(size: Z.fsXs, color: str(w['send']) == 'meta' && w['sendReady'] != false ? C.mu : C.warn),
                  ),
                ),
              if (meta && w['media'] == false)
                Padding(padding: const EdgeInsets.only(top: 4), child: Text('Photos and PDFs from Number $n need META_WA_TOKEN in the server\'s .env (text messages work without it).', style: ts(size: Z.fsXs, color: C.warn))),
            ],
          ]),
        ),
      ]),
    );
  }

  /// round 180: the names and numbers whose WhatsApp messages come in (saved at once on every add / remove)
  /// round 183: for either number – [save] keeps the list of that number
  Widget _inboundList(List<M> list, bool saved, Future<void> Function(List<M> l, String ok) save, {bool locked = false}) {
    final admin = this.admin && !locked; // round 184: a list set in .env is shown, not changed here
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Numbers (${list.length})', style: ts(size: Z.fsXs, w: FontWeight.w600)),
      const SizedBox(height: 4),
      if (list.isEmpty) Text('No number yet – add the numbers whose messages should come in.', style: ts(size: Z.fsXs, color: C.warn)),
      for (final e in list)
        Padding(
          key: ValueKey('waIn-${str(e['number'])}'),
          padding: const EdgeInsets.only(bottom: 4),
          child: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(str(e['name']), style: ts(size: 13, w: FontWeight.w600)),
            Text(waShow(str(e['number'])), style: ts(size: 13, color: C.mu)),
            if (admin) Btn('Edit', icon: 'Pencil', sm: true, onTap: () => _inboundEdit(list, e, save)),
            if (admin)
              Btn.bad('Remove', key: ValueKey('waInDel-${str(e['number'])}'), icon: 'Trash', sm: true, onTap: () async {
                if (!await askConfirm('Remove ${str(e['name'])} (${waShow(str(e['number']))})? Their WhatsApp messages will not come in any more.')) return;
                await save(list.where((x) => x['number'] != e['number']).toList(), 'Removed ${str(e['name'])}');
              }),
          ]),
        ),
      if (admin)
        Wrap(spacing: 8, runSpacing: 6, children: [
          Btn('Add Number', key: const ValueKey('waInAdd'), icon: 'Plus', sm: true, onTap: () => _inboundEdit(list, null, save)),
          // the numbers came from Users (round 179) and are not saved in the list yet
          if (!saved && list.isNotEmpty) Btn.primary('Save list', key: const ValueKey('waInSave'), icon: 'Save', sm: true, onTap: () => save(list, 'Saved the list')),
        ]),
      if (!saved && list.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('These numbers were given on Users before. Press Save list to keep them here.', style: ts(size: Z.fsXs, color: C.mu))),
    ]);
  }

  /// round 180: add a name + number (e == null) or change one
  Future<void> _inboundEdit(List<M> list, M? e, Future<void> Function(List<M> l, String ok) save) async {
    var name = str(e?['name']), num = e == null ? '' : waShow(str(e['number']));
    final others = list.where((x) => e == null || x['number'] != e['number']).toList();
    final ok = await openModal<bool>(
      (ctx) => StatefulBuilder(builder: (ctx, ss) {
        final err = num.trim().isEmpty ? '' : waNumberError(num, others);
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Fld(key: const ValueKey('waInName'), l: 'Name', v: name, autoFocus: true, c: (v) => ss(() => name = v), ph: 'e.g. Yogesh Pandya'),
          Fld(key: const ValueKey('waInNumber'), l: 'WhatsApp number', e: err.isEmpty ? null : err, v: num, c: (v) => ss(() => num = v), ph: 'e.g. 98765 43210'),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            Btn('Cancel', onTap: () => Navigator.of(ctx).pop(false)),
            const SizedBox(width: 8),
            Btn.primary('Save', key: const ValueKey('waInOk'), icon: 'Save', onTap: () {
              final m = waNumberError(num, others);
              if (m.isNotEmpty) return notify(m, 'bad');
              Navigator.of(ctx).pop(true);
            }),
          ]),
        ]);
      }),
      title: e == null ? 'Add WhatsApp number' : 'Edit WhatsApp number',
      maxWidth: 420,
    );
    if (ok != true) return;
    final n = waNorm(num), nm = name.replaceAll(RegExp(r'\s+'), ' ').trim().ifEmpty(waShow(n));
    final l = [for (final x in list) if (e != null && x['number'] == e['number']) {'name': nm, 'number': n} else x];
    if (e == null) l.add({'name': nm, 'number': n});
    await save(l, e == null ? 'Added $nm' : 'Saved $nm');
  }

  Widget _whatsapp() {
    final d = asMap(f['waDefaults']);
    final blocked = f['waAllowed'] == false; // round 111: the Super Admin turned WhatsApp off for this shop / user
    final saved = asMap(f['waTemplates']);
    return AppCard(
      title: 'B. WhatsApp Templates',
      ic: 'Send',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 12, crossAxisAlignment: WrapCrossAlignment.end, children: [
          Fld(l: 'MSG91 WhatsApp Number', t: 'number', v: str(f['waNumber']), dis: !admin, c: (v) => setState(() => f['waNumber'] = v), ph: str(d['number']).ifEmpty('919358500150'), width: 200),
          if (admin) btnFldW(Btn('Save', icon: 'Save', onTap: () => _patch({'waNumber': str(f['waNumber']).trim()}, 'Saved WhatsApp number'))),
        ]),
        const SizedBox(height: 8),
        for (final (k, label, name) in _waKinds.where((x) => shopTplOn(ctl.me, x.$1))) ...[ // round 140: templates allowed for the shop
          _tick(
            key: ValueKey('waOn-$k'),
            value: _waOn(k),
            title: label,
            sub: str(asMap(saved[k])['name']).ifEmpty(name),
            onChanged: (v) => _waTick(k, label, v),
          ),
          // round 128: the text that goes in body_2 of the wishes template (body_1 is always the party's name)
          // round 133 (update): the statements too (body_5 – "<Warm Regards> Team"); the field and Save on ONE row
          if (k == 'due') _duePanel(),
          // round 153: the updated payment_due_reminder has no body_5 (Warm Regards) – it sends the statement PDF instead
          if (k == 'due')
            Padding(
              padding: const EdgeInsets.fromLTRB(34, 0, 0, 10),
              child: Text('Sends the party\'s account statement PDF (GST + STP, last 90 days) with: party name · outstanding · days pending · your shop name. The same message to Due, High Due and Locked Debtors.', style: ts(size: 12, color: C.mu)),
            ),
          if (k == 'birthday' || k == 'anniversary' || (_stKinds.contains(k) && k != 'due'))
            Padding(
              padding: const EdgeInsets.fromLTRB(34, 0, 0, 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: Fld(
                      key: ValueKey('waBody2-$k'),
                      l: 'Warm Regards',
                      v: _b2[k] ?? _b2Saved(k),
                      dis: !admin,
                      ph: str(f['name']).ifEmpty('Company name'),
                      c: (v) => setState(() => _b2[k] = v),
                    ),
                  ),
                ),
                if (admin) ...[
                  const SizedBox(width: 10),
                  btnFldW(Btn('Save', key: ValueKey('waBody2Save-$k'), icon: 'Save', onTap: _b2[k] == null || _b2[k]!.trim() == _b2Saved(k) ? null : () => _saveB2(k, label))),
                ],
              ]),
            ),
        ],
        if (blocked)
          Text('WhatsApp is turned off for you by the Super Admin.', style: ts(size: Z.fsXs, color: C.warn))
        else if (f['waReady'] == false)
          Text('Not set up on the server (.env).', style: ts(size: Z.fsXs, color: C.warn)),
      ]),
    );
  }

  Widget _gst() => AppCard(
    title: 'D. GST Data',
    ic: 'Search',
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _tick(
        key: const ValueKey('gstApiTick'),
        value: f['gstApi'] != false,
        title: 'Fetch the company details when a GST number is typed',
        onChanged: (v) => _patch({'gstApi': v}, v ? 'GST data API turned on' : 'GST data API turned off – GST numbers are not looked up'),
      ),
      if (f['gstAllowed'] == false) Text('The GST data API is turned off for you by the Super Admin.', style: ts(size: Z.fsXs, color: C.warn)),
    ]),
  );

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    if (!admin)
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text('Only the Admin can change these settings.', style: ts(size: Z.fsXs, color: C.warn)),
      ),
    _printing(),
    // round 140: WhatsApp Message Settings / GST Data API only when the Super Admin allows them for the shop
    if (shopModOn(ctl.me, 'waSettings')) ...[const SizedBox(height: 14), _whatsapp()],
    // round 183: Incoming WhatsApp Messages on its own (Number 1 MSG91, Number 2 Meta) – when the Super Admin allows it
    if (shopModOn(ctl.me, 'waSettings') && shopModOn(ctl.me, 'waInbound')) ...[const SizedBox(height: 14), _incoming()],
    if (shopModOn(ctl.me, 'gstApi')) ...[const SizedBox(height: 14), _gst()],
    // round 148 (desktop app): the keyboard shortcuts – the Tally keys first, then the app's own (the same list as F1)
    if (desktopApp) ...[const SizedBox(height: 14), _keys()],
  ]);

  Widget _keys() => AppCard(
        title: 'Keyboard Shortcuts',
        ic: 'Keyboard',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('The whole app works from the keyboard, like Tally. The Tally keys (F2, F4–F9, Alt + G, Ctrl + A, Ctrl + Q, Alt + C, Alt + P, Alt + D …) come first in the list, then the keys of this app. F1 opens the same list on any page. New: Ctrl + R / Ctrl + U hide / bring back an entry, Ctrl + ` the Dashboard, Ctrl + 1 … 0 its cards, quick letters on the Dashboard (C, O, S, G, God, Pending), Alt + F12 the date filter, Backspace back from a details page.', style: ts(size: Z.fsSm, color: C.tx2)),
          const SizedBox(height: 10),
          Align(alignment: Alignment.centerLeft, child: Btn('Show all shortcuts (F1)', key: const ValueKey('settingsKeys'), icon: 'Keyboard', onTap: openKeyHelpHook)),
        ]),
      );
}

final Map<String, Uint8List> _logoCache = {};
Uint8List _logoBytes(String img) {
  final hit = _logoCache[img];
  if (hit != null) return hit;
  if (_logoCache.length > 12) _logoCache.remove(_logoCache.keys.first);
  return _logoCache[img] = base64Decode(img.substring(img.indexOf(',') + 1));
}

class CompanyProfile extends StatefulWidget {
  const CompanyProfile({super.key});
  @override
  State<CompanyProfile> createState() => _CompanyProfileState();
}

class _CompanyProfileState extends State<CompanyProfile> {
  late M f = {...?firstSettings(store.db)};
  bool loaded = false, saving = false, dirty = false;

  @override
  void initState() {
    super.initState();
    Api.settingsGet()
        .then((res) {
          if (mounted && res is Map) {
            setState(() {
              f = {...f, ...Map<String, dynamic>.from(res)};
              if (!ccDirty) cc = {...asMap(f['cashCo'])};
              loaded = true;
            });
          }
        })
        .catchError((_) {
          if (mounted) setState(() => loaded = true);
        });
  }

  void s(String k, String v) => setState(() {
    dirty = true;
    f[k] = k == 'gst' || k == 'pan' ? v.toUpperCase().replaceAll(RegExp(r'\s'), '') : v;
  });

  Future<void> saveProfile() async {
    final pe = vPhone(str(f['phone'])), ge = vGst(str(f['gst'])), pe2 = vPhone(str(f['phone2']));
    if (str(f['name']).trim().isEmpty) return notify('Company name is required');
    if (pe.isNotEmpty) return notify(pe);
    if (pe2.isNotEmpty) return notify('Second phone: $pe2');
    if (ge.isNotEmpty) return notify(ge);
    setState(() => saving = true);
    try {
      final body = {for (final k in _CO_FIELDS) k: str(f[k]).trim()};
      final saved = await Api.settingsUpdate(body);
      setState(() {
        if (saved is Map) f = {...f, ...Map<String, dynamic>.from(saved)};
        dirty = false;
      });
      await store.up();
      notify('Saved company profile');
    } catch (e) {
      notify(_err(e, 'Could not save company profile'));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  /// round 8: several logos. Until the first change, the single old logo counts as one ticked for both bills.
  List<M> get logos {
    final l = f['logos'];
    if (l is List) return maps(l);
    final one = str(f['logo']);
    return one.startsWith('data:')
        ? [
            {'id': 'L0', 'img': one, 'gst': true, 'cash': true},
          ]
        : [];
  }

  Future<void> saveLogos(List<M> ls, String ok) async {
    // the first logo ticked for GST bills is also kept as the single "logo" (older apps and the web app print that one)
    final main = ls.where((x) => truthy(x['gst'])).firstOrNull ?? ls.firstOrNull;
    final body = {'logos': ls, 'logo': main == null ? '' : str(main['img'])};
    try {
      await Api.settingsUpdate(body);
      setState(() => f = {...f, ...body});
      await store.up();
      if (ok.isNotEmpty) notify(ok, 'ok');
    } catch (e) {
      notify(_err(e, 'Could not save the logos'));
    }
  }

  Future<void> loadLogo() async {
    if (logos.length >= 6) return notify('Up to 6 logos can be kept. Remove one first.');
    final files = await FilePicker.pickFiles(type: FileType.image, dialogTitle: 'Pick a company logo');
    if (files.isEmpty) return;
    try {
      final bytes = await files.first.readAsBytes();
      // resize so the longer side is at most 360 px, then store as a PNG data URL (same as the web app)
      final probe = await ui.instantiateImageCodec(bytes);
      final img0 = (await probe.getNextFrame()).image;
      final k = (360 / (img0.width > img0.height ? img0.width : img0.height)).clamp(0, 1).toDouble();
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: (img0.width * k).round().clamp(1, 4000), targetHeight: (img0.height * k).round().clamp(1, 4000));
      final img = (await codec.getNextFrame()).image;
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) return notify('Could not read this image');
      final url = 'data:image/png;base64,${base64Encode(png.buffer.asUint8List())}';
      final first = logos.isEmpty;
      await saveLogos([
        ...logos,
        {'id': 'L${DateTime.now().millisecondsSinceEpoch}', 'img': url, 'gst': first, 'cash': first},
      ], 'Saved company logo');
    } catch (_) {
      notify('Could not read this image');
    }
  }

  Widget _logosCard() {
    final ls = logos;
    Widget thumb(String img) {
      Widget? w;
      if (img.startsWith('data:')) {
        try {
          // round 65 (Settings opened slowly): the logo is decoded once and kept, and drawn at thumbnail size – it was
          // decoded again from text, at full size, on every rebuild (each key press in the profile)
          w = Image.memory(_logoBytes(img), height: 56, cacheHeight: 112, fit: BoxFit.contain, gaplessPlayback: true);
        } catch (_) {}
      }
      return Container(
        width: 96,
        height: 68,
        alignment: Alignment.center,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: C.hd,
          border: Border.all(color: C.bd),
          borderRadius: BorderRadius.circular(10),
        ),
        child: w ?? const Tile('Building', box: 44, icon: 24),
      );
    }

    void tick(int i, String k, bool v) {
      final n = [
        for (final x in ls) {...x},
      ];
      n[i][k] = v;
      saveLogos(n, v ? 'Saved: this logo prints on ${k == 'gst' ? 'GST' : 'Cash (Kachha)'} invoices' : 'Saved: this logo no longer prints on ${k == 'gst' ? 'GST' : 'Cash (Kachha)'} invoices');
    }

    return AppCard(
      title: 'Company logos',
      ic: 'Image',
      action: Btn(ls.isEmpty ? 'Upload logo' : 'Add logo', icon: 'Upload', sm: true, onTap: loadLogo),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            Api.gstOnly
                ? 'Tick where each logo prints: GST invoice (Tax challan). When more than one is ticked, the first one is used. PNG / JPG, resized to 360 px.'
                : 'Tick where each logo prints: GST invoice (Tax challan) and / or STP invoice (Kachha challan). When more than one is ticked, the first one is used. PNG / JPG, resized to 360 px.',
            style: ts(size: Z.fsXs, color: C.mu),
          ),
          const SizedBox(height: 10),
          if (ls.isEmpty) Text('No logo yet.', style: ts(color: C.mu)),
          for (var i = 0; i < ls.length; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                border: Border.all(color: C.bdCard),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  thumb(str(ls[i]['img'])),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Wrap(
                      spacing: 4,
                      runSpacing: 0,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        for (final k in [
                          const ['gst', 'GST invoice'],
                          if (!Api.gstOnly) const ['cash', 'STP invoice'], // round 92: STP settings in GST + STP mode only
                        ])
                          InkWell(mouseCursor: kClick, 
                            onTap: () => tick(i, k[0], !truthy(ls[i][k[0]])),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Checkbox(value: truthy(ls[i][k[0]]), visualDensity: VisualDensity.compact, onChanged: (v) => tick(i, k[0], v == true)),
                                Text(k[1], style: ts(w: FontWeight.w600)),
                                const SizedBox(width: 6),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconBtn(
                    'Trash',
                    tip: 'Remove this logo',
                    onTap: () async {
                      if (!await askConfirm('Remove this logo?')) return;
                      saveLogos([
                        for (var j = 0; j < ls.length; j++)
                          if (j != i) ls[j],
                      ], 'Removed logo');
                    },
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pe = vPhone(str(f['phone'])), ge = vGst(str(f['gst'])), pe2 = vPhone(str(f['phone2']));
    Widget sec(String t) => Padding(padding: const EdgeInsets.only(top: 12, bottom: 6), child: Sec(t));
    Widget fld(String l, String k, {String? ph, String? e, String? okm, int? ml, String? hint, bool req = false, List<dynamic>? o}) =>
        Fld(l: l, v: str(f[k]), c: (v) => s(k, v), ph: ph, e: e, okm: okm, ml: ml, hint: hint, req: req, o: o);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyS, control: true): saveProfile},
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _logosCard(),
          const SizedBox(height: 14),
          AppCard(
            title: 'Company Profile',
            ic: 'Building',
            action: dirty ? toneTag('Unsaved changes', 'warn') : (loaded ? toneTag('Saved', 'ok') : null),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                sec('Business details'),
                Grid(
                  cols: 2,
                  children: [
                    fld('Company name', 'name', req: true, ph: 'e.g. Shree Ply & Laminates'),
                    fld('Phone', 'phone', e: pe, okm: str(f['phone']).isNotEmpty && pe.isEmpty ? 'Valid phone number' : null, ml: 15, ph: '98765 43210'),
                    fld(
                      'Second phone (optional)',
                      'phone2',
                      e: pe2,
                      okm: str(f['phone2']).isNotEmpty && pe2.isEmpty ? 'Valid phone number' : null,
                      ml: 15,
                      ph: '98765 43211',
                      hint: 'Printed next to the first phone',
                    ),
                    fld('Email', 'email', ph: 'accounts@company.com'),
                    fld('Website', 'website', ph: 'www.company.com'),
                  ],
                ),
                sec('Tax registration'),
                Grid(
                  cols: 2,
                  children: [
                    fld(
                      'GSTIN',
                      'gst',
                      e: ge,
                      okm: str(f['gst']).isNotEmpty && ge.isEmpty ? 'Valid GSTIN · state code ${stateOf(f['gst'])}' : null,
                      ml: 15,
                      hint: 'Required to issue GST invoices',
                      ph: '22ABCDE1234F1Z5',
                    ),
                    fld('PAN', 'pan', ml: 10, ph: 'ABCDE1234F'),
                  ],
                ),
                sec('Address'),
                Grid(
                  cols: 2,
                  children: [
                    fld('Address', 'address', ph: 'Shop / plot, street, area'),
                    fld('City', 'city', ph: 'e.g. Raipur'),
                    fld('State', 'state', ph: 'Select state', o: STATES.map((x) => [x, x]).toList()),
                    fld('Pincode', 'pincode', ml: 6, ph: '492001'),
                  ],
                ),
                // round 110: bank details, terms, the STP logo tick and the WhatsApp settings moved to Settings › Printing Setup
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Btn.primary(saving ? 'Saving…' : 'Save profile', icon: 'Save', onTap: saving ? null : saveProfile),
                    if (!isPhone(context))
                      Text(
                        'Ctrl + S to save',
                        style: ts(size: Z.fsXs, color: C.mu),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (!Api.gstOnly) ...[const SizedBox(height: 14), _cashCoCard()], // round 92: GST + STP mode only
        ],
      ),
    );
  }

  /// round 8: company details printed on the Kachha (Cash) challan instead of the main company profile
  late M cc = {...asMap(f['cashCo'])};
  bool ccDirty = false, ccSaving = false;
  Widget _cashCoCard() {
    if (!ccDirty && f['cashCo'] is Map && cc.isEmpty) cc = {...asMap(f['cashCo'])};
    final pe = vPhone(str(cc['phone'])), pe2 = vPhone(str(cc['phone2']));
    Widget fld(String l, String k, {String? ph, String? e, int? ml, List<dynamic>? o}) => Fld(
      l: l,
      v: str(cc[k]),
      c: (v) => setState(() {
        ccDirty = true;
        cc[k] = v;
      }),
      ph: ph,
      e: e,
      ml: ml,
      o: o,
    );
    Future<void> save() async {
      if (pe.isNotEmpty) return notify(pe);
      if (pe2.isNotEmpty) return notify('Second phone: $pe2');
      setState(() => ccSaving = true);
      try {
        final body = {
          for (final k in const ['name', 'address', 'city', 'state', 'pincode', 'phone', 'phone2', 'email'])
            if (str(cc[k]).trim().isNotEmpty) k: str(cc[k]).trim(),
        };
        await Api.settingsUpdate({'cashCo': body.isEmpty ? null : body});
        setState(() {
          f = {...f, 'cashCo': body.isEmpty ? null : body};
          ccDirty = false;
        });
        await store.up();
        notify(body.isEmpty ? 'Cleared: Kachha challans use the company profile' : 'Saved Kachha challan company details', 'ok');
      } catch (e) {
        notify(_err(e, 'Could not save Kachha challan details'));
      } finally {
        if (mounted) setState(() => ccSaving = false);
      }
    }

    return AppCard(
      title: 'Kachha challan company details',
      ic: 'Receipt',
      action: ccDirty ? toneTag('Unsaved changes', 'warn') : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Printed on STP (Kachha) challans in place of the company profile above. Leave the name empty to use the company profile.',
            style: ts(size: Z.fsXs, color: C.mu),
          ),
          const SizedBox(height: 6),
          Grid(
            cols: 2,
            children: [
              fld('Name on Kachha challan', 'name', ph: 'e.g. Balaji Traders'),
              fld('Phone', 'phone', e: pe, ml: 15, ph: '98765 43210'),
              fld('Second phone (optional)', 'phone2', e: pe2, ml: 15, ph: '98765 43211'),
              fld('Email', 'email', ph: 'name@company.com'),
              fld('Address', 'address', ph: 'Shop / plot, street, area'),
              fld('City', 'city', ph: 'e.g. Raipur'),
              fld('State', 'state', ph: 'Select state', o: STATES.map((x) => [x, x]).toList()),
              fld('Pincode', 'pincode', ml: 6, ph: '492001'),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Btn.primary(ccSaving ? 'Saving…' : 'Save Kachha details', icon: 'Save', onTap: ccSaving ? null : save),
          ),
        ],
      ),
    );
  }
}

// Bank, OD and UPI accounts
class _AccountForm extends StatefulWidget {
  final M? init;
  final List<M> list;
  final VoidCallback done;
  const _AccountForm({this.init, required this.list, required this.done});
  @override
  State<_AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<_AccountForm> {
  late M f = {'name': '', 'kind': 'Bank', 'accountNo': '', 'ifsc': '', 'branch': '', 'holder': '', 'upiId': '', ...?widget.init, 'odLimit': str(widget.init?['odLimit'])};
  bool busy = false;
  void set(String k, String v) => setState(() => f[k] = k == 'ifsc' ? v.toUpperCase() : v);
  @override
  Widget build(BuildContext context) {
    final init = widget.init;
    final name = fmtBankName(str(f['name']));
    final dup = name.isNotEmpty && widget.list.any((b) => b['id'] != init?['id'] && fmtBankName(b['name']).toLowerCase() == name.toLowerCase());
    final nameE = dup ? 'An account with this name already exists' : '';
    final kind = str(f['kind']);
    Future<void> save() async {
      if (name.isEmpty) return notify('Enter the account name, e.g. SBI, BOI, HDFC');
      if (dup) return notify(nameE);
      for (final p in const [
        ['IFSC', 'ifsc'],
        ['Account no', 'accountNo'],
        ['UPI id', 'upiId'],
      ]) {
        final er = autoCheck(p[0], null, f[p[1]], false);
        if (er.isNotEmpty) return notify(er);
      }
      setState(() => busy = true);
      try {
        final body = {
          'name': name,
          'kind': kind,
          'accountNo': f['accountNo'],
          'ifsc': f['ifsc'],
          'branch': f['branch'],
          'holder': f['holder'],
          'upiId': f['upiId'],
          'odLimit': kind == 'OD' ? f['odLimit'] : '',
        };
        if (init?['id'] != null) {
          await Api.banks.update(str(init!['id']), body);
        } else {
          await Api.banks.create(body);
        }
        notify('Saved account $name');
        if (context.mounted) Navigator.of(context).pop();
        widget.done();
      } catch (e) {
        notify(_err(e, 'Could not save account'));
      } finally {
        if (mounted) setState(() => busy = false);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Grid(
          cols: 2,
          children: [
            Fld(
              l: 'Account name',
              req: true,
              e: nameE,
              v: f['name'],
              c: (v) => set('name', v),
              autoFocus: true,
              ph: 'e.g. SBI, BOI, Kotak, PhonePe',
              hint: 'Saved as typed — the type is shown separately',
            ),
            Fld(l: 'Type', ns: true, v: kind, c: (v) => set('kind', v), o: BANK_KINDS),
            if (kind != 'UPI') Fld(l: 'Account no', v: f['accountNo'], c: (v) => set('accountNo', v), ml: 20, ph: 'Optional'),
            if (kind != 'UPI') Fld(l: 'IFSC', v: f['ifsc'], c: (v) => set('ifsc', v), ml: 11, ph: 'Optional, e.g. BKID0001234'),
            if (kind != 'UPI') Fld(l: 'Branch', v: f['branch'], c: (v) => set('branch', v), ph: 'Optional'),
            Fld(l: 'Account holder', v: f['holder'], c: (v) => set('holder', v), ph: 'Optional'),
            if (kind == 'UPI') Fld(l: 'UPI id', v: f['upiId'], c: (v) => set('upiId', v), ph: 'shop@ybl', noCaps: true),
            if (kind == 'OD') Fld(l: 'OD limit (₹)', t: 'number', v: f['odLimit'], c: (v) => set('odLimit', v), ph: 'Optional'),
          ],
        ),
        Text(
          'Opening balances are entered in Payments › Opening Balance.',
          style: ts(size: Z.fsXs, color: C.mu),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Btn('Cancel', onTap: () => Navigator.of(context).pop()),
            const SizedBox(width: 8),
            Btn.primary(init?['id'] != null ? 'Save changes' : 'Add account', icon: 'Save', onTap: busy ? null : save),
          ],
        ),
      ],
    );
  }
}

class BankAccounts extends StatefulWidget {
  const BankAccounts({super.key});
  @override
  State<BankAccounts> createState() => _BankAccountsState();
}

class _BankAccountsState extends State<BankAccounts> with Refetch {
  late List<M> list = banks(store.db);
  int reload = 0;
  Future<void> done() async {
    setState(() => reload++);
    await store.up();
  }

  void edit([M? b]) => openModal(
    (ctx) => _AccountForm(init: b, list: list, done: done),
    title: b != null ? 'Edit account · ${fmtBankName(b['name'])}' : 'New bank / OD / UPI account',
  );

  Future<void> del(M b) async {
    if (!await askConfirm('Remove account ${fmtBankName(b['name'])}?')) return;
    try {
      await Api.banks.remove(str(b['id']));
      await done();
      notify('Removed account ${fmtBankName(b['name'])}');
    } catch (e) {
      notify(_err(e, 'Account has entries and cannot be deleted'));
    }
  }

  @override
  Widget build(BuildContext context) {
    want('banks', '$reload', () async {
      final b = await Api.banks.list();
      if (b is List) setS(() => list = maps(b));
    });
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyN, alt: true): () => edit()},
      child: AppCard(
        title: 'Bank, OD & UPI accounts (${list.length})',
        ic: 'Landmark',
        action: Btn.primary('Add account', icon: 'Plus', tip: 'Alt + N', onTap: () => edit()),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (list.isEmpty)
              const Empty(t: 'No bank accounts yet', s: 'Add SBI, BOI, an OD account or PhonePe — they appear wherever money is received or paid.')
            else
              CardGrid(
                cols: 3,
                minW: 260,
                equal: true,
                children: [
                  for (final b in list)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: C.card,
                        border: Border.all(color: C.bd),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Tile(
                                b['kind'] == 'UPI' ? 'Smartphone' : 'Landmark',
                                c: b['kind'] == 'OD'
                                    ? 'amber'
                                    : b['kind'] == 'UPI'
                                    ? 'green'
                                    : 'blue',
                                icon: 15,
                                box: 34,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(fmtBankName(b['name']), style: ts(w: FontWeight.w700)),
                                    const SizedBox(height: 2),
                                    toneTag(
                                      str(BANK_KINDS.firstWhere((k) => k[0] == b['kind'], orElse: () => [b['kind'], str(b['kind'])])[1]),
                                      b['kind'] == 'OD'
                                          ? 'warn'
                                          : b['kind'] == 'UPI'
                                          ? 'ok'
                                          : 'info',
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            [
                              if (truthy(b['accountNo'])) 'A/c ${b['accountNo']}',
                              if (truthy(b['ifsc'])) 'IFSC ${b['ifsc']}',
                              if (truthy(b['branch'])) str(b['branch']),
                              if (truthy(b['holder'])) str(b['holder']),
                              if (truthy(b['upiId'])) str(b['upiId']),
                              if (b['kind'] == 'OD' && n0(b['odLimit']) > 0) 'Limit ${money(n0(b['odLimit']))}',
                            ].join(' · ').ifEmpty('No account details added'),
                            style: ts(size: 12, color: C.mu),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            children: [
                              Btn('Edit', icon: 'Pencil', sm: true, onTap: () => edit(b)),
                              Btn.bad('Remove', icon: 'Trash', sm: true, onTap: () => del(b)),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            const SizedBox(height: 8),
            Text(
              'An OD account shows a minus balance when the overdraft is used. Opening balances go in Payments › Opening Balance.',
              style: ts(size: Z.fsXs, color: C.mu),
            ),
          ],
        ),
      ),
    );
  }
}

class Godowns extends StatefulWidget {
  const Godowns({super.key});
  @override
  State<Godowns> createState() => _GodownsState();
}

class _GodownsState extends State<Godowns> with Refetch {
  M get db => store.db!;
  late List<M> list = godowns(db);
  String n = '';
  int reload = 0;
  String dupE(String name, [dynamic id]) => name.trim().isNotEmpty && list.any((g) => g['id'] != id && str(g['name']).toLowerCase() == name.trim().toLowerCase()) ? 'This godown already exists' : '';

  Future<void> _done(String msg) async {
    setState(() => reload++);
    await store.up();
    notify(msg);
  }

  Future<void> add() async {
    final name = n.trim();
    if (name.isEmpty) return notify('Enter the godown name');
    if (dupE(name).isNotEmpty) return notify(dupE(name));
    try {
      await Api.godowns.create({'name': name});
      setState(() => n = '');
      await _done('Saved godown $name');
    } catch (e) {
      notify(_err(e, 'Could not add godown'));
    }
  }

  Future<void> rename(M g) async {
    final v = await askPrompt('Godown name', title: 'Rename godown · ${g['name']}', defaultValue: str(g['name']), okText: 'Save');
    if (v == null) return;
    final name = v.trim();
    if (name.isEmpty) return notify('Enter the godown name');
    if (dupE(name, g['id']).isNotEmpty) return notify(dupE(name, g['id']));
    try {
      await Api.godowns.update(str(g['id']), {'name': name});
      await _done('Saved godown $name');
    } catch (e) {
      notify(_err(e, 'Could not update godown'));
    }
  }

  Future<void> del(M g) async {
    if (!await askConfirm('Remove godown ${g['name']}?')) return;
    try {
      await Api.godowns.remove(str(g['id']));
      await _done('Removed godown ${g['name']}');
    } catch (e) {
      notify(_err(e, 'Godown has stock entries and cannot be deleted'));
    }
  }

  @override
  Widget build(BuildContext context) {
    want('gd', '$reload', () async {
      final g = await Api.godowns.list();
      if (g is List) setS(() => list = maps(g));
    });
    final phone = isPhone(context);
    // round 65: the Settings › Godowns hang. "Products in stock" scanned every purchase and challan line once for every
    // product and every godown (stockQty), on each build and on each key press in the name box. Now one pass of the
    // stock index (the same figures), counted once per build.
    final inStock = <String, int>{};
    {
      final ix = stockIndex(db);
      for (final p in maps(db['products'])) {
        final pid = str(p['id']);
        for (final g in list) {
          final gid = str(g['id']);
          if ((ix['$pid|$gid'] ?? 0) > 0) inStock[gid] = (inStock[gid] ?? 0) + 1;
        }
      }
    }
    return AppCard(
      title: 'Godowns (${list.length})',
      ic: 'Package',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.end,
            children: [
              SizedBox(
                width: phone ? double.infinity : 320,
                child: Fld(l: 'New godown name', e: dupE(n), v: n, c: (v) => setState(() => n = v), ph: 'e.g. Urla godown'),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Btn.primary('Add godown', icon: 'Plus', onTap: add),
              ),
            ],
          ),
          Tbl(
            h: const ['S No', 'Godown', 'Products in stock', ''],
            rows: [
              for (var i = 0; i < list.length; i++)
                [
                  sno(i),
                  Text(str(list[i]['name']), style: ts(w: FontWeight.w700)),
                  '${inStock[str(list[i]['id'])] ?? 0}',
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Btn('Rename', icon: 'Pencil', sm: true, onTap: () => rename(list[i])),
                      const SizedBox(width: 6),
                      i > 0 ? Btn.bad('Remove', icon: 'Trash', sm: true, onTap: () => del(list[i])) : const Tag('Default'),
                    ],
                  ),
                ],
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Purchases choose the godown goods arrive in; challan lines choose the godown goods leave from. Move stock with Transfer on Products & Stocks.',
            style: ts(size: Z.fsXs, color: C.mu),
          ),
        ],
      ),
    );
  }
}


/// round 108: a button lined up with the inputs of a field row
Widget btnFldW(Widget b) => Padding(padding: const EdgeInsets.only(top: 21), child: b);

/// round 179: a WhatsApp number as the server keeps it – digits with the 91 country code ('' when it is not a number)
String waNorm(String v) {
  var d = v.replaceAll(RegExp(r'\D'), '');
  if (d.startsWith('00')) d = d.substring(2);
  if (d.length == 11 && d.startsWith('0')) d = d.substring(1);
  if (d.length == 10) return '91$d';
  return d.length >= 11 && d.length <= 15 ? d : '';
}

/// round 179: 919876543210 → +91 98765 43210 (for the list)
String waShow(String v) {
  final d = v.replaceAll(RegExp(r'\D'), '');
  if (d.length == 12 && d.startsWith('91')) return '+91 ${d.substring(2, 7)} ${d.substring(7)}';
  return d.isEmpty ? '' : '+$d';
}

/// round 180: '' when the number is fine; otherwise what is wrong (others = the list without the row being edited)
String waNumberError(String v, List<M> others) {
  if (v.trim().isEmpty) return 'Enter the WhatsApp number';
  final d = waNorm(v);
  if (d.isEmpty) return 'Enter a valid WhatsApp number (10 digits)';
  final o = others.where((u) => str(u['number']) == d).firstOrNull;
  return o != null ? 'This number is already in the list (${str(o['name'])})' : '';
}
