// Port of more.jsx: Challan Report (daily / weekly / monthly), Opening Balance (Cash & Bank), Debtors & Creditors, GST Summary.
import 'dart:typed_data';

import 'package:flutter/material.dart';
import '../core/paper.dart' show Paper;

import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../app/ctl.dart';
import 'common.dart';
import 'parties.dart' show openPartyLedger, partyLedgerPdf, openPartyEdit;
import 'party_summary.dart' show openPartySummary;
import 'details.dart';
import 'print.dart';
import 'share_statement.dart'; // round 133
import '../ui/desk_keys.dart' show innerBack; // round 153

String _coName(M db) => str(firstSettings(db)?['name']).ifEmpty('Accounting');

Widget _chev(bool open, String label, {Widget? extra}) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Ic(open ? 'ChevronDown' : 'ChevronRight', size: 14, color: C.mu),
    const SizedBox(width: 4),
    Text(label, style: ts(w: FontWeight.w700)),
    if (extra != null) ...[const SizedBox(width: 6), extra],
  ],
);

// ───────────────────────── Challan report ─────────────────────────
const _PER = [
  ['day', 'Daily', 'Calendar'],
  ['week', 'Weekly', 'Calendar'],
  ['month', 'Monthly', 'Calendar'],
];
const _ST = [
  ['', 'All'],
  ['unpaid', 'With due'],
  ['paid', 'Fully received'],
];

class ChallanReportPage extends StatefulWidget {
  final PageArgs a;
  const ChallanReportPage(this.a, {super.key});
  @override
  State<ChallanReportPage> createState() => _ChallanReportPageState();
}

class _ChallanReportPageState extends State<ChallanReportPage> with Refetch {
  M get db => store.db!;
  M? get nav => widget.a.nav;
  late M fl = {'from': nav?['from'] ?? range('month')[0], 'to': nav?['to'] ?? range('month')[1], 'party': str(nav?['party'])};
  String per = 'day', bf = 'ALL', st = '';
  final Set<String> openK = {};
  M data = {'count': 0, 'groups': []};

  @override
  Widget build(BuildContext context) {
    final key = jsonOf([fl, per, bf, st]);
    want('rep', key, () async {
      final x = await Api.report('challan-report', {'from': str(fl['from']), 'to': str(fl['to']), 'party': str(fl['party']), 'bill': bf == 'ALL' ? '' : bf, 'status': st, 'period': per});
      if (still('rep', key) && x is Map) setS(() => data = Map<String, dynamic>.from(x));
    });
    final G = maps(data['groups']);
    final listCount = n0(data['count']).toInt();
    double T(String k) => sum(G, (g) => n0(g[k]));
    final perL = _PER.firstWhere((p) => p[0] == per)[1];
    final period = truthy(fl['from']) || truthy(fl['to']) ? '${fmtD(fl['from'])} to ${fmtD(fl['to'] ?? '')}' : 'All dates';
    final custs = maps(db['parties']).where((p) => p['type'] != 'Supplier').toList();
    final allOpen = G.isNotEmpty && G.every((g) => openK.contains(str(g['k'])));
    final unit = per == 'day'
        ? 'days'
        : per == 'week'
        ? 'weeks'
        : 'months';

    void exp() => csv(
      'challan-report-$per-${str(fl['from']).ifEmpty('all')}-${str(fl['to']).ifEmpty('all')}',
      ['Period', 'Challan', 'Date', 'Customer', 'Bill', 'Status', 'Qty', 'Taxable', 'GST', 'Total', 'Received', 'Due'],
      [
        for (final g in G) ...[
          for (final c in maps(g['cs'])) [g['l'], c['no'], c['date'], c['party'], BILLS[c['bill']] ?? c['bill'], c['status'], c['qty'], c['taxable'], c['tax'], c['total'], c['paid'], c['due']],
          ['${g['l']} total', '${g['n']} challans', '', '', '', '', g['qty'], r2(n0(g['taxable'])), r2(n0(g['tax'])), r2(n0(g['tot'])), r2(n0(g['paid'])), r2(n0(g['due']))],
        ],
      ],
    );
    void pdf() => openTablePdf(
      'challan-report-$per',
      [_coName(db), 'Challan report · $perL', 'Period: $period'],
      [
        'S No',
        per == 'day'
            ? 'Date'
            : per == 'week'
            ? 'Week'
            : 'Month',
        'Challans',
        'GST / STP',
        'Qty',
        'Taxable',
        'GST',
        'Total',
        'Received',
        'Due',
      ],
      [
        for (var i = 0; i < G.length; i++)
          [
            '${i + 1}',
            str(G[i]['l']),
            '${G[i]['n']}',
            '${G[i]['gst']} / ${n0(G[i]['n']).toInt() - n0(G[i]['gst']).toInt()}',
            '${r2(n0(G[i]['qty']))}',
            money(G[i]['taxable']),
            money(G[i]['tax']),
            money(G[i]['tot']),
            money(G[i]['paid']),
            money(G[i]['due']),
          ],
      ],
      foot: [
        '',
        'Total',
        '$listCount',
        '${T('gst').toInt()} / ${listCount - T('gst').toInt()}',
        '${r2(T('qty'))}',
        money(T('taxable')),
        money(T('tax')),
        money(T('tot')),
        money(T('paid')),
        money(T('due')),
      ],
      right: {2, 3, 4, 5, 6, 7, 8, 9},
    );

    // one flat list of table rows: a group row, then its challans when open
    final rows = <List<dynamic>>[];
    final taps = <VoidCallback?>[];
    for (var gi = 0; gi < G.length; gi++) {
      final g = G[gi], k = str(g['k']), open = openK.contains(k);
      rows.add([
        sno(gi),
        _chev(open, str(g['l'])),
        '${g['n']}',
        '${g['gst']} / ${n0(g['n']).toInt() - n0(g['gst']).toInt()}',
        '${r2(n0(g['qty']))}',
        money(g['taxable']),
        money(g['tax']),
        Text(money(g['tot']), style: ts(w: FontWeight.w700)),
        Text(money(g['paid']), style: ts(color: C.ok)),
        Text(money(g['due']), style: ts(color: n0(g['due']) > 0.005 ? C.bad : C.tx)),
      ]);
      taps.add(() => setState(() => open ? openK.remove(k) : openK.add(k)));
      if (open) {
        for (final c in maps(g['cs'])) {
          rows.add([
            '',
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                LinkBtn(str(c['no']), onTap: () => openChallanNo(c['no'], id: c['id'])), // round 21: open the Challan Details page
                Text(' · ${fmtD(c['date'])} · ${c['party']}', style: ts(color: C.mu, size: 12)),
              ],
            ),
            statusTag(str(c['status'])),
            billTag(str(c['bill'])),
            '${c['qty']}',
            money(c['taxable']),
            money(c['tax']),
            money(c['total']),
            money(c['paid']),
            money(c['due']),
          ]);
          taps.add(() => openChallanNo(c['no'], id: c['id']));
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilterBar(v: fl, c: (v) => setState(() => fl = v), parties: custs),
        ...() {
          final perSeg = Seg(v: per, c: (v) => setState(() => per = v), o: _PER);
          final billSeg = Seg(
            v: bf,
            c: (v) => setState(() => bf = v),
            o: billOpts(const [
              ['ALL', 'All bills'],
              ['GST', 'Tax challan'],
              ['CASH', 'STP challan'],
            ], bf),
          );
          // round 40: the status box is as high as the search bar (no label above it)
          final status = Combo(width: 190, ns: true, v: st, c: (v) => setState(() => st = v), o: _ST);
          final expand = Btn(
            allOpen ? 'Collapse all' : 'Expand all',
            icon: allOpen ? 'ChevronDown' : 'ChevronRight',
            onTap: () => setState(() {
              if (allOpen) {
                openK.clear();
              } else {
                openK.addAll(G.map((g) => str(g['k'])));
              }
            }),
          );
          // round 65 (desktop app): two clean rows – the period / dates / party bar above, and here Daily · Weekly ·
          // Monthly, All / Tax / Cash, status, Expand all, then Export PDF and Print at the right
          if (deskUi(context)) {
            return <Widget>[
              Row(children: [
                Expanded(
                  child: HScroll(
                    thin: true,
                    child: Row(children: [perSeg, const SizedBox(width: 10), billSeg, const SizedBox(width: 10), status, const SizedBox(width: 10), expand]),
                  ),
                ),
                const SizedBox(width: 8),
                Btn('Export PDF', icon: 'Download', onTap: exp),
                const SizedBox(width: 8),
                Btn.primary('Print', icon: 'Printer', onTap: pdf),
              ]),
            ];
          }
          return <Widget>[
            // round 40: Export PDF and Print sit in the Daily / Weekly / Monthly row
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Expanded(child: HScroll(thin: true, child: perSeg)),
                  const SizedBox(width: 8),
                  sqBtn('Download', 'Export PDF', exp),
                  const SizedBox(width: 8),
                  sqBtn('Printer', 'Print', pdf, primary: true),
                ],
              ),
            ),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [HScroll(thin: true, child: billSeg), status, expand],
            ),
          ];
        }(),
        const SizedBox(height: 12),
        // round 40: the cards in one row that scrolls sideways
        StatStrip([
          Stat(ic: 'Receipt', k: 'Challans', v: '$listCount', sub: '${G.length} $unit', on: () => reportChallans('Challans · $period', [for (final g in G) ...maps(g['cs'])])),
          Stat(ic: 'Package', k: 'Quantity sold', v: '${r2(T('qty'))}', sub: 'All units', on: () => reportChallans('Challans · $period', [for (final g in G) ...maps(g['cs'])])),
          Stat(ic: 'IndianRupee', k: 'Billed (incl. tax)', v: money(T('tot')), sub: 'Received ${money(T('paid'))}', on: () => reportChallans('Challans · $period', [for (final g in G) ...maps(g['cs'])])),
          Stat(ic: 'Clock', k: 'Due', v: money(T('due')), tone: T('due') > 0 ? 'bad' : null, sub: 'On these challans', on: () => reportChallans('Challans with dues · $period', [for (final g in G) ...maps(g['cs']).where((c) => n0(c['due']) > 0.005)])),
        ]),
        const SizedBox(height: 14),
        AppCard(
          title: '$perL summary',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('${_coName(db)} · Period: $period', style: ts(size: 12, color: C.mu)),
              const SizedBox(height: 8),
              Tbl(
                empty: 'No challans in this period',
                h: [
                  'S No',
                  per == 'day'
                      ? 'Date'
                      : per == 'week'
                      ? 'Week'
                      : 'Month',
                  'Challans',
                  'GST / STP',
                  'Qty',
                  'Taxable',
                  'GST',
                  'Total',
                  'Received',
                  'Due',
                ],
                rows: rows,
                onRow: (i) => taps[i]?.call(),
                foot: G.isEmpty
                    ? null
                    : [
                        '',
                        'Total',
                        '$listCount',
                        '${T('gst').toInt()} / ${listCount - T('gst').toInt()}',
                        '${r2(T('qty'))}',
                        money(T('taxable')),
                        money(T('tax')),
                        money(T('tot')),
                        money(T('paid')),
                        money(T('due')),
                      ],
              ),
              const SizedBox(height: 6),
              Text(
                'Tap a row to see its challans; tap a challan number to open it. Cancelled challans are not counted.',
                style: ts(size: Z.fsXs, color: C.mu),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// round 38: a report card opens its challans, each one tappable to its Challan Details
Future<void> reportChallans(String title, List<M> cs) => openListPage(
  title,
  sub: '${cs.length} challan${cs.length == 1 ? '' : 's'} · tap one to open it',
  h: const ['No', 'Date', 'Customer', 'Bill', 'Qty', 'Total', 'Received', 'Due'],
  rows: [
    for (final c in cs) [str(c['no']), fmtD(c['date']), str(c['party']), billTag(str(c['bill'])), '${c['qty']}', money(c['total']), money(c['paid']), money(c['due'])],
  ],
  taps: [for (final c in cs) () => openChallanNo(c['no'], id: c['id'])],
  foot: ['', '', '', '', 'Total', money(sum(cs, (c) => n0(c['total']))), money(sum(cs, (c) => n0(c['paid']))), money(sum(cs, (c) => n0(c['due'])))],
  empty: 'No challans',
);

// ───────────────────────── Opening balance (Cash & Bank) ─────────────────────────
class OpeningBalancePage extends StatefulWidget {
  final PageArgs a;
  const OpeningBalancePage(this.a, {super.key});
  @override
  State<OpeningBalancePage> createState() => _OpeningBalancePageState();
}

class _OpeningBalancePageState extends State<OpeningBalancePage> with Refetch {
  M get db => store.db!;
  late String date = str(firstSettings(db)?['obDate']).ifEmpty(today());
  String acct = 'Cash', amt = '', side = 'Dr';
  M? apiData;
  int reload = 0;

  List<List<dynamic>> get accts => [
    ['Cash', 'STP'],
    ...banks(db).map((b) => [str(b['id']), accOpt(db, b['id'])]),
  ];
  static const _sides = [
    ['Dr', 'Dr – Money in hand / account'],
    ['Cr', 'Cr – Overdraft used'],
  ];

  void changeAcct(String a) => setState(() {
    acct = a;
    amt = '';
    side = banks(db).where((b) => b['id'] == a).firstOrNull?['kind'] == 'OD' ? 'Cr' : 'Dr';
  });

  Future<void> _after() async {
    await store.up();
    setState(() => reload++);
  }

  Future<void> saveBalance() async {
    final v = double.tryParse(amt) ?? 0;
    if (amt.isEmpty || v <= 0) return notify('Enter a valid positive amount');
    final chosen = acct == 'Cash' ? 'Dr' : side;
    final obD = date.ifEmpty(str(firstSettings(db)?['obDate']).ifEmpty(today()));
    final name = str(accts.firstWhere((x) => x[0] == acct, orElse: () => [acct, acct])[1]);
    await store.upSlice((d) {
      firstSettings(d)?['obDate'] = obD;
      addOb(d, acct, v, chosen, obD);
    });
    setState(() => amt = '');
    notify('Saved opening balance for $name');
    await _after();
  }

  Future<void> del(M r) async {
    if (!await askConfirm('Are you sure you want to delete the opening balance of ${money(r['amt'])} for ${r['name']}?', title: 'Confirm Delete', okText: 'Delete balance')) return;
    await store.upSlice((d) => removeObEntry(d, str(r['id'])));
    notify('Deleted opening balance for ${r['name']}');
    await _after();
  }

  void edit(M r) {
    var e = {'amt': str(r['amt']), 'side': str(r['side']).ifEmpty('Dr')};
    openModal(
      (ctx) => StatefulBuilder(
        builder: (ctx, ss) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Fld(l: 'Account', v: r['name'], c: (_) {}, dis: true),
            Fld(l: 'Opening amount (₹)', t: 'number', v: e['amt'], c: (v) => ss(() => e['amt'] = v), ph: '0.00'),
            Fld(l: 'Balance type', ns: true, v: e['side'], c: (v) => ss(() => e['side'] = v), o: _sides, dis: r['acct'] == 'Cash'),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Btn('Cancel', onTap: () => Navigator.of(ctx).pop()),
                const SizedBox(width: 10),
                Btn.primary(
                  'Save changes',
                  icon: 'Save',
                  onTap: () async {
                    final v = double.tryParse(e['amt']!) ?? 0;
                    if (v <= 0) return notify('Enter a valid positive amount');
                    final chosen = r['acct'] == 'Cash' ? 'Dr' : e['side']!;
                    final obD = date.ifEmpty(today());
                    Navigator.of(ctx).pop();
                    await store.upSlice((d) {
                      final s = firstSettings(d);
                      if (s != null && !truthy(s['obDate'])) s['obDate'] = obD;
                      updateObEntry(d, str(r['id']), str(r['acct']), v, chosen, obD);
                    });
                    notify('Updated opening balance for ${r['name']}');
                    await _after();
                  },
                ),
              ],
            ),
          ],
        ),
      ),
      title: 'Edit opening balance: ${r['name']}',
    );
  }

  /// round 38: the opening cards open the balances behind them; a party opens its ledger, an account its ledger page
  void obList(String t, List<M> l, String side) {
    String other(M v) => v['dr'] == 'Capital' ? str(v['cr']) : str(v['dr']);
    openListPage(
      t,
      sub: '${l.length} balance${l.length == 1 ? '' : 's'} · tap one to open its ledger',
      h: const ['Account', 'Date', 'Dr / Cr', 'Amount'],
      rows: [for (final v in l) [acc(db, other(v)), fmtD(v['date']), v['cr'] == 'Capital' ? 'Dr' : 'Cr', money(v['amt'])]],
      taps: [
        for (final v in l)
          () {
            final a = other(v);
            if (a.startsWith('P:')) {
              openPartyLedger(a.substring(2));
              return;
            }
            ctl.go('Ledger', {'acct': a});
          },
      ],
      foot: ['', '', 'Total', money(sum(l, (v) => n0(v['amt'])))],
      empty: 'No opening balances',
      closeFirst: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    want('ob', '$reload', () async {
      final res = await Api.report('opening-balances', {'pageSize': 100});
      if (res is Map) setS(() => apiData = asMap(res['summary'] ?? res));
    });
    final ops = maps(db['vouchers']).where((v) => truthy(v['ob'])).toList();
    final dr = apiData?['debitTotal'] != null ? n0(apiData!['debitTotal']) : sum(ops.where((v) => v['cr'] == 'Capital'), (v) => n0(v['amt']));
    final cr = apiData?['creditTotal'] != null ? n0(apiData!['creditTotal']) : sum(ops.where((v) => v['dr'] == 'Capital'), (v) => n0(v['amt']));
    final diff = apiData?['capitalDiff'] != null ? n0(apiData!['capitalDiff']) : dr - cr;
    M? getBank(dynamic k) => banks(db).where((b) => str(b['id']).toLowerCase() == str(k).toLowerCase()).firstOrNull;
    final fallback = maps(db['vouchers']).where((v) => (v['type'] == 'Opening' || truthy(v['ob'])) && (v['ob'] == 'Cash' || v['ob'] == 'Bank' || getBank(v['ob']) != null)).map((v) {
      final isCash = v['ob'] == 'Cash', bank = getBank(v['ob']);
      final s = v['dr'] == 'Capital' ? 'Cr' : 'Dr';
      return <String, dynamic>{
        'id': v['id'],
        'acct': v['ob'],
        'name': isCash ? 'STP' : (bank != null ? fmtBankName(bank['name'], str(bank['kind']).ifEmpty('Bank')) : str(v['ob']).ifEmpty('Bank')),
        'amt': n0(v['amt'] ?? v['amount']),
        'side': s,
        'sideText': isCash ? (s == 'Cr' ? 'Cr – STP' : 'Dr – STP') : (s == 'Cr' ? 'Cr – Overdraft used' : 'Dr – Money in account'),
        'date': v['date'],
      };
    }).toList();
    final apiRows = maps(apiData?['cashBankRows']);
    final saved = apiRows.isNotEmpty ? apiRows : fallback;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // round 5: the separate "Opening balance date" card is gone; the date is now part of the cash & bank opening balance form
        CardGrid(
          cols: 4,
          children: [
            Stat(ic: 'Scale', k: 'Opening debit total', v: money(dr), sub: 'STP, bank, receivables, stock', on: () => obList('Opening debit balances', ops.where((v) => v['cr'] == 'Capital').toList(), 'dr')),
            Stat(ic: 'Scale', k: 'Opening credit total', v: money(cr), sub: 'Payables, overdraft', on: () => obList('Opening credit balances', ops.where((v) => v['dr'] == 'Capital').toList(), 'cr')),
            Stat(ic: 'Landmark', k: 'Opening capital (difference)', v: money(diff), tone: diff < 0 ? 'bad' : 'ok', sub: 'Posted to Capital account', on: () => ctl.go('Ledger', {'acct': 'Capital'})),
            Stat(ic: 'Calendar', k: 'As on', v: fmtD(date), on: () => obList('All opening balances', ops, '')),
          ],
        ),
        const SizedBox(height: 14),
        AppCard(
          title: 'STP & bank opening balance',
          ic: 'Landmark',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Grid(
                cols: 4,
                children: [
                  Fld(l: 'Balances as on', t: 'date', v: date, c: (v) => setState(() => date = v), hint: 'Opening date for all balances'),
                  Fld(l: 'Account in', ns: true, v: acct, c: changeAcct, o: accts),
                  Fld(l: 'Opening amount (₹)', t: 'number', v: amt, c: (v) => setState(() => amt = v), ph: '0.00'),
                  Fld(l: 'Balance type', ns: true, v: side, c: (v) => setState(() => side = v), o: _sides, dis: acct == 'Cash'),
                ],
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: Btn.primary('Save balance', icon: 'Save', onTap: saveBalance),
              ),
              const SizedBox(height: 20),
              Sec('STP & bank opening balances list'),
              Tbl(
                pageRows: true, // round 66: page numbers on the desktop app
                empty: 'No opening balances saved yet. Enter amount above and tap Save balance.',
                h: const ['S No', 'Date', 'Account', 'Opening amount (₹)', 'Balance type', 'Actions'],
                rows: [
                  for (var i = 0; i < saved.length; i++)
                    [
                      sno(i),
                      fmtD(saved[i]['date']),
                      Text(str(saved[i]['name']), style: ts(w: FontWeight.w600)),
                      Text(money(saved[i]['amt']), style: ts(w: FontWeight.w700)),
                      toneTag(str(saved[i]['sideText']), saved[i]['side'] == 'Dr' ? 'ok' : 'warn'),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Btn('Edit', icon: 'Pencil', sm: true, onTap: () => edit(saved[i])),
                          const SizedBox(width: 6),
                          Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => del(saved[i])),
                        ],
                      ),
                    ],
                ],
                foot: saved.isNotEmpty ? ['', '', 'Total', money(sum(saved, (r) => n0(r['amt']))), '', ''] : null,
              ),
              const SizedBox(height: 10),
              Text(
                'Add or rename bank, OD and UPI accounts in Settings.',
                style: ts(size: Z.fsXs, color: C.mu),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── Debtors & creditors ─────────────────────────
/// round 62: the Debtors & Creditors rows of one category (group '' = all) that match the Type, City / Outer and search
/// filters (every search word, in any order). The list, the Debtors / Creditors / Both tab counts and the category tab
/// counts all come from this, so each count is the number of parties that tab shows.
List<M> dcFilter(List<M> rows, {String group = '', String type = '', String loc = '', String search = ''}) {
  final ws = search.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  return rows.where((r) {
    final p = r['p'] is Map ? asMap(r['p']) : r;
    if (group.isNotEmpty && str(p['group'] ?? p['area']).trim() != group) return false;
    if (type.isNotEmpty && str(p['type']) != type) return false;
    if (loc.isNotEmpty && str(p['loc']).ifEmpty('City') != loc) return false;
    if (ws.isNotEmpty) {
      final t = '${p['name']} ${p['company']} ${p['mobile']} ${p['code']} ${p['area']} ${p['group']}'.toLowerCase();
      if (!ws.every(t.contains)) return false;
    }
    return true;
  }).toList();
}

const _DC = {
  'recv': ['Debtors', 'Amount to receive'],
  'pay': ['Creditors', 'Amount to pay'],
  'all': ['All', 'Debtors and creditors together'],
};

class DebtorsCreditorsPage extends StatefulWidget {
  final PageArgs a;
  const DebtorsCreditorsPage(this.a, {super.key});
  @override
  State<DebtorsCreditorsPage> createState() => _DebtorsCreditorsPageState();
}

/// round 21: every category in its own row first (debtors, to receive, creditors, to pay, net); tap a category for its
/// debtors and creditors. The categories are also tabs (as on the Debtors / Creditors pages), and each category – or all
/// of them together – can be shared as a PDF.
class _DebtorsCreditorsPageState extends State<DebtorsCreditorsPage> with Refetch {
  M get db => store.db!;
  late String tab = _DC.containsKey(widget.a.nav?['tab']) ? str(widget.a.nav!['tab']) : 'all';
  late String gf = str(widget.a.nav?['group']);
  String q = '', tf = '', lf = '', _fk = '';

  /// round 155: GST Party / STP Party / Both Party – which account of each party the page, its totals, Print, Share and
  /// Share Statement use. '' = not picked (GST Party in GST mode, Both Party in GST + STP mode). GST mode always uses
  /// GST Party (it is the only tab shown there).
  late String _acct0 = _acctOk(widget.a.nav?['acct']);
  static String _acctOk(dynamic v) => const {'gst', 'stp', 'both'}.contains(str(v)) ? str(v) : '';
  String get acct => Api.gstOnly ? 'gst' : _acct0.ifEmpty('both');
  static const _ACCT = {'gst': 'GST Party', 'stp': 'STP Party', 'both': 'Both Party'};
  String get _acctName => _ACCT[acct]!;
  /// the Share Statement ledger of the open tab: GST, STP or GST + STP
  String get _ledger => acct == 'gst' ? 'GST' : acct == 'stp' ? 'STP' : 'BOTH';

  /// round 112: the period of the balances – '' from = from the beginning, '' to = up to today (also from the Outstanding
  /// cards: nav from / to)
  late String from = _ymdOk(widget.a.nav?['from']), to = _ymdOk(widget.a.nav?['to']);
  static String _ymdOk(dynamic v) => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(str(v)) ? str(v) : '';
  String get _preset => from.isEmpty && (to.isEmpty || to == today())
      ? 'today'
      : from.isEmpty && to == addDays(today(), -1)
      ? 'yesterday'
      : 'custom';
  String get _period => from.isEmpty && (to.isEmpty || to == today())
      ? 'From the beginning up to today'
      : from.isEmpty
      ? 'From the beginning up to ${fmtD(to)}'
      : '${fmtD(from)} to ${to.isEmpty ? 'today' : fmtD(to)}';
  int page = 1;
  bool busy = true /* skeleton until the first load */, busyAll = true, pdfBusy = false;

  /// 'cat' = one row per category (the default), 'list' = every party in one list
  late String vw = gf.isNotEmpty ? 'list' : 'cat';
  M data = {'summary': {}, 'rows': [], 'total': 0, 'page': 1, 'pages': 1};

  /// round 116: the summary of the last answer (totals, the categories, the tab counts) – the server works them out;
  /// the app no longer asks for every debtor and creditor at once (pageSize=100000)
  M _allSm = {};

  /// round 116: the server's group value for a category ('' = all categories, '__none__' = no category)
  static String _gq(String g) => g.isEmpty ? '' : g;
  M _params(String g, {String? side}) => {
    'tab': side ?? tab,
    if (g.isNotEmpty) 'group': _gq(g),
    if (tf.isNotEmpty) 'type': tf,
    if (lf.isNotEmpty) 'loc': lf,
    if (q.trim().isNotEmpty) 'search': q.trim(),
    'plain': 1,
    'acct': acct, // round 155
    if (from.isNotEmpty) 'from': from,
    if (to.isNotEmpty) 'to': to,
  };

  /// every row of one category ('' = all) with the page's filters, 500 at a time – only for a PDF or an export
  Future<List<M>> _allRows(String g, {String side = 'all'}) async {
    final out = <M>[];
    for (var p = 1; p <= 200; p++) {
      final r = listOf(await Api.report('debtors-creditors', {..._params(g, side: side), 'page': p, 'pageSize': 500, '_fix': 1}));
      out.addAll(maps(r['rows']));
      if (p >= n0(r['pages']).toInt()) break;
    }
    return out;
  }

  static M _p(M r) => r['p'] is Map ? asMap(r['p']) : r;

  void _export(List<M> list, double Function(M) tv) => csv(
    _DC[tab]![0].toLowerCase(),
    ['Code', 'Party', 'Type', 'Receive / pay', 'City / Outer', 'Area / category', 'Mobile', 'GST account', 'STP account', 'Total'],
    [
      for (final r in list)
        () {
          final p = _p(r);
          return [
            p['code'] ?? '',
            p['name'] ?? '',
            p['type'] ?? '',
            str(r['side']).ifEmpty(tab) == 'pay' ? 'To pay' : 'To receive',
            p['loc'] ?? 'City',
            p['group'] ?? p['area'] ?? '',
            p['mobile'] ?? '',
            r2(n0(r['g'])),
            r2(n0(r['c'])),
            r2(tv(r)),
          ];
        }(),
    ],
  );


  String get _filterNote => [_acctName, _period, if (tab == 'recv') 'Receivable only', if (tab == 'pay') 'Payable only', if (tf.isNotEmpty) tf, if (lf.isNotEmpty) lf, if (q.trim().isNotEmpty) 'Search "${q.trim()}"'].join(' · ');

  /// round 21: the Debtors & Creditors PDF of one category, or of all categories together ('')
  /// round 112: how = 'print' (printer dialog), 'download' (saved PDF) or 'share' (the phone's share sheet)
  Future<void> _out(String g, String how) async {
    if (pdfBusy) return;
    List<M> rows;
    setState(() => pdfBusy = true);
    try {
      rows = await _allRows(g, side: tab); // round 146: only the Receivable / Payable rows when that filter is on
    } catch (e) {
      return notify(e is ApiError ? e.message : 'Could not load the debtors and creditors');
    } finally {
      if (mounted) setState(() => pdfBusy = false);
    }
    final what = tab == 'recv' ? 'receivables' : tab == 'pay' ? 'payables' : 'debtors or creditors';
    if (rows.isEmpty) return notify('No $what${g.isEmpty ? '' : ' in $g'} for this period');
    final kind = tab == 'recv' ? 'Receivable' : tab == 'pay' ? 'Payable' : 'Debtors-Creditors';
    final name = '${_acctName.replaceAll(' ', '-')}-$kind-${g.isEmpty ? 'All-categories' : g}-${to.isEmpty ? dmy(today()) : dmy(to)}';
    // round 155: only the open GST Party / STP Party / Both Party tab's parties and amounts
    Future<Uint8List> build(M co, Paper pp) => debtorsCreditorsPdfBytes(co, rows, group: g, filters: _filterNote, paper: pp, side: tab, acct: acct);
    switch (how) {
      case 'print':
        return printPdfNow(name, build);
      case 'download':
        return downloadPdfNow(name, build);
      default:
        return sharePdfBytes(name, build);
    }
  }

  /// round 112: Print and Download everywhere; Share only on the phone app (it opens the system share sheet)
  List<Widget> _outBtns(String g, {bool sm = false, bool labels = true, String suffix = ''}) => [
    Btn(labels ? 'Print$suffix' : null, key: ValueKey('dcPrint-$g'), icon: 'Printer', sm: sm, tip: 'Print${g.isEmpty ? ' all categories' : ' $g'}', onTap: () => _out(g, 'print')),
    Btn(labels ? 'Download$suffix' : null, key: ValueKey('dcDownload-$g'), icon: 'Download', sm: sm, tip: 'Download the PDF${g.isEmpty ? ' of all categories' : ' of $g'}', onTap: () => _out(g, 'download')),
    if (mobileShare) Btn(labels ? 'Share$suffix' : null, key: ValueKey('dcShare-$g'), icon: 'Share2', sm: sm, tip: 'Share the PDF (WhatsApp, Gmail…)', onTap: () => _out(g, 'share')),
  ];

  /// round 127: how many filters are set (the period when it is not "Till today", Type, City / Outer) – a dot on the icon
  int get _filtersOn => (_preset == 'today' ? 0 : 1) + (tf.isEmpty ? 0 : 1) + (lf.isEmpty ? 0 : 1);

  /// round 133: the parties of the list shown (category, tab Debtors / Creditors / Both, filters) for Share Statement
  /// round 133 (update): from the ⋮ of a category on the "All categories" view – the debtors AND creditors of that category
  void _shareStatement(String g) => openShareStatement(
        title: '$_acctName – ${g.ifEmpty('No category')}',
        ledger: _ledger, // round 155: the statement of the open tab's account only
        load: () async => [
          for (final r in await _allRows(g, side: 'all'))
            () {
              final p = _p(r);
              return <String, dynamic>{'id': p['id'] ?? r['id'], 'name': p['name'], 'mobile': p['mobile'], 'group': p['group'] ?? p['area'], 'code': p['code']};
            }(),
        ],
      );

  /// round 127: the ⋮ menu of the list – Print, Download and Share (Share only on the phone app)
  Widget _outMenu(String g) {
    final all = g.isEmpty ? ' – all categories' : ' – $g';
    final items = [
      ('print', 'Printer', 'Print$all'),
      ('download', 'Download', 'Download PDF$all'),
      if (mobileShare) ('share', 'Share2', 'Share PDF$all'),
    ];
    return Tooltip(
      message: 'Print, download or share',
      child: Material(
        color: C.card,
        borderRadius: BorderRadius.circular(10),
        child: PopupMenuButton<String>(
          key: const ValueKey('dcMore'),
          tooltip: '',
          position: PopupMenuPosition.under,
          constraints: const BoxConstraints(minWidth: 240),
          onSelected: (how) => _out(g, how),
          itemBuilder: (_) => [
            // round 133 (update): Share Statement is not in this menu any more – it is on the "All categories" view
            for (final (how, ic, label) in items)
              PopupMenuItem<String>(
                key: ValueKey('dc${how[0].toUpperCase()}${how.substring(1)}-$g'),
                value: how,
                child: Row(mainAxisSize: MainAxisSize.min, children: [Ic(ic, size: 16, color: C.tx2), const SizedBox(width: 10), Flexible(child: Text(label, style: ts(), overflow: TextOverflow.ellipsis))]),
              ),
          ],
          child: Container(
            width: Z.hIn,
            height: Z.hIn,
            alignment: Alignment.center,
            decoration: BoxDecoration(border: Border.all(color: C.bdIn), borderRadius: BorderRadius.circular(10)),
            child: pdfBusy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : Ic('MoreVertical', size: 18, color: C.tx2),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fk = jsonOf([acct, tab, q, gf, tf, lf]);
    if (fk != _fk) {
      // round 22: another tab / category / filter – the old parties go, so the skeleton shows while the new ones load
      if (_fk.isNotEmpty) data = {...data, 'rows': [], 'total': 0, 'page': 1, 'pages': 1};
      _fk = fk;
      page = 1;
    }
    page = keepPage(page);
    // round 116: ONE page of debtors / creditors from the server (30 on the phone, "Show N" on the desktop) with the
    // filters, the search, the category and the tab, plus the summary for the cards, the tab counts and the category
    // rows. It used to ask for every party at once (pageSize=100000) and work it all out on the phone.
    final catView0 = vw == 'cat' && gf.isEmpty;
    final ps = listSize(30);
    final key = jsonOf([acct, from, to, tab, gf, tf, lf, q.trim(), catView0, page, ps]);
    want('dc', key, () async {
      setS(() => busyAll = true);
      try {
        // round 178: after an edit the parties already shown load again in place (the list keeps its place)
        final k = catView0
            ? Kept(listOf(await Api.report('debtors-creditors', {..._params(gf), 'groups': 1, 'page': 1, 'pageSize': 1, '_fix': 1})), true)
            : await pageKeeping(data, page, ps, (p, s) => Api.report('debtors-creditors', {..._params(gf), 'groups': 1, 'page': p, 'pageSize': s, '_fix': 1}));
        if (!still('dc', key)) return;
        final m = k.d;
        setS(() {
          _allSm = asMap(m['summary']);
          data = catView0 ? {...m, 'rows': <M>[]} : k.into(data);
        });
      } finally {
        if (still('dc', key)) setS(() => busyAll = false);
      }
    });
    busy = busyAll;
    final phone = isPhone(context);
    final list = maps(data['rows']);
    final sm = _allSm;
    final all = tab == 'all';
    // round 116: the footer totals are the whole filtered list's (from the server), not only the rows loaded
    final shownSm = asMap(sm['shown']);
    double tot(String k, [String? side]) => side != null ? n0(shownSm[side]) : n0(shownSm[k == 'total' ? 't' : k]);
    double tv(M r) => n0(r['t'] ?? r['total']);
    final rc = n0(sm['recvCount']).toInt(), pc = n0(sm['payCount']).toInt();
    final pg = n0(data['page']).toInt().clamp(1, 1 << 30);

    // the categories: every category of the book (as on the Debtors / Creditors pages), with how many debtors and
    // creditors each has now
    final sGroups = {for (final x in maps(sm['groups'])) str(x['group']): x};
    final groups = {for (final p in partiesOf(db)) partyGroup(p), ...sGroups.keys}.where((g) => g.isNotEmpty).toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (sGroups.containsKey('')) groups.add('');
    // round 62: counted on the parties the tabs show (search / Type / City-Outer filters applied); each party is in the
    // list once (debtor OR creditor by its net Total balance), so a count is a number of parties
    final gCount = {for (final e in sGroups.entries) e.key: n0(e.value['parties']).toInt()};
    final nParties = n0(asMap(sm['sidesAll'])['parties']).toInt();
    final catTabs = TabsBar(
      v: vw == 'cat' && gf.isEmpty ? '#cat' : gf,
      c: (v) => _go(() {
        if (v == '#cat') {
          gf = '';
          vw = 'cat';
        } else {
          gf = v;
          vw = 'list';
        }
      }),
      o: [
        // round 30: no "· 0" counts while the parties are still loading
        ['#cat', 'All categories · ${groups.where((g) => g.isNotEmpty).length}'],
        ['', busyAll ? 'All parties' : 'All parties · $nParties'],
        for (final g in groups.where((g) => g.isNotEmpty)) [g, busyAll ? g : '$g · ${gCount[g] ?? 0}'],
      ],
    );

    Widget pdfBtns(String g, {bool sm = true}) => Wrap(spacing: 6, runSpacing: 4, children: _outBtns(g, sm: sm, labels: false));

    // ── one row per category ──
    Widget catTable() {
      // round 116: one row per category from the server's summary (filters applied): (name, debtors, to receive,
      // creditors, to pay)
      final rowsC = [
        for (final g in groups)
          () {
            final x = asMap(sGroups[g]);
            return (g, n0(x['recv']).toInt(), n0(x['recvTotal']), n0(x['pay']).toInt(), n0(x['payTotal']));
          }(),
      ].where((x) => tab == 'recv' ? x.$2 > 0 : tab == 'pay' ? x.$4 > 0 : x.$2 > 0 || x.$4 > 0 || (tf.isEmpty && lf.isEmpty && q.isEmpty)).toList();
      // round 146: Receivable / Payable – only that side's columns; a click on an amount opens that side's parties
      final rOnly = tab == 'recv', pOnly = tab == 'pay';
      void openSide(String g, String side) => _go(() {
            gf = g;
            vw = 'list';
            tab = side;
            page = 1;
          });
      Widget amt(String g, String side, double v, Color col) => Hover(
            key: ValueKey('dcAmt-$side-$g'),
            onTap: () => openSide(g, side),
            builder: (h) => Text(
              money(v),
              style: ts(w: FontWeight.w600, color: col).copyWith(decoration: h ? TextDecoration.underline : null, decorationColor: col),
            ),
          );
      final allA = rowsC.fold<int>(0, (a, x) => a + x.$2), allB = rowsC.fold<int>(0, (a, x) => a + x.$4);
      final allAT = r2(rowsC.fold<double>(0, (a, x) => a + x.$3)), allBT = r2(rowsC.fold<double>(0, (a, x) => a + x.$5));
      String net(double n) =>
          '${money(n.abs())} ${n > 0.005
                  ? 'Dr'
                  : n < -0.005
                  ? 'Cr'
                  : ''}'
              .trim();
      return Tbl(
        loading: busyAll,
        empty: 'No debtors or creditors',
        cardKeys: rOnly ? const ['Debtors', 'To receive'] : pOnly ? const ['Creditors', 'To pay'] : const ['Debtors', 'To receive', 'Creditors', 'To pay', 'Net'],
        onRow: (i) => _go(() {
          gf = rowsC[i].$1;
          vw = 'list';
        }),
        h: rOnly
            ? const ['S No', 'Area / category', 'Debtors', 'To receive', '']
            : pOnly
            ? const ['S No', 'Area / category', 'Creditors', 'To pay', '']
            : const ['S No', 'Area / category', 'Debtors', 'To receive', 'Creditors', 'To pay', 'Net', ''],
        numCols: rOnly || pOnly ? const {2, 3} : const {2, 3, 4, 5, 6},
        // round 30: skeleton cards (not rows of ₹0.00) until every party's balance is in
        rows: [
          if (!busyAll)
          for (var i = 0; i < rowsC.length; i++)
            () {
              final (g, a, at, b, bt) = rowsC[i];
              final n = r2(at - bt);
              return [
                sno(i),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(8)),
                      alignment: Alignment.center,
                      child: Ic('Tag', size: 14, color: C.acIc),
                    ),
                    const SizedBox(width: 8),
                    Text(g.ifEmpty('No category'), style: ts(w: FontWeight.w700)),
                  ],
                ),
                if (!pOnly) ...['$a', amt(g, 'recv', at, C.ok)],
                if (!rOnly) ...['$b', amt(g, 'pay', bt, C.warn)],
                if (!rOnly && !pOnly) Text(
                  net(n),
                  style: ts(
                    w: FontWeight.w700,
                    color: n > 0.005
                        ? C.ok
                        : n < -0.005
                        ? C.warn
                        : C.tx,
                  ),
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Btn.primary(
                      'Show parties',
                      icon: 'ChevronRight',
                      sm: true,
                      onTap: () => _go(() {
                        gf = g;
                        vw = 'list';
                      }),
                    ),
                    pdfBtns(g),
                    // round 133 (update): this category's statement on WhatsApp – All Parties / Custom Parties of it
                    if (shopModOn(ctl.me, 'statement')) Btn(null, key: ValueKey('dcCatStatement-$g'), icon: 'Send', sm: true, tip: 'Share Statement', onTap: () => _shareStatement(g)), // round 140
                  ],
                ),
              ];
            }(),
        ],
        foot: busyAll || rowsC.isEmpty
            ? null
            : rOnly
            ? ['', 'All categories', '$allA', money(allAT), '']
            : pOnly
            ? ['', 'All categories', '$allB', money(allBT), '']
            : ['', 'All categories', '$allA', money(allAT), '$allB', money(allBT), net(r2(allAT - allBT)), ''],
      );
    }

    // ── the parties of the open category (or all parties) ──
    final sides = asMap(sm['sides']);
    final split = acct == 'both'; // round 155
    final amtH = acct == 'gst' ? 'GST amount' : acct == 'stp' ? 'STP amount' : 'Total';
    Widget partyTable() => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // round 62: the number of parties each tab shows (category, search and filters applied)
        // round 146: the Receivable / Payable filters (debtors = receivable, creditors = payable)
        // round 153: the three tabs share the row equally (none cut off on the phone) with the ⋮ menu at its end
        _sideBar(sides.isEmpty ? null : (n0(sides['recv']).toInt(), n0(sides['pay']).toInt(), n0(sides['all']).toInt())),
        Text(
          all ? 'Debtors (to receive) and creditors (to pay) together. Amounts to pay are shown in amber. Tap a party to open its ledger.' : '${_DC[tab]![1]}. Tap a party to open its ledger.',
          style: ts(size: Z.fsXs, color: C.mu),
        ),
        const SizedBox(height: 8),
        if (phone)
        // round 22: phone – one fixed-size card per party (name, amount, type, code, category, address); the full
        // details are on the Details page from the ⋮ menu
        ...[
          if (busy && list.isEmpty)
            for (var i = 0; i < 5; i++) _dcSkel(i)
          else if (list.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Text(
                'No ${_DC[tab]![0].toLowerCase()}${gf.isEmpty ? '' : ' in $gf'}',
                textAlign: TextAlign.center,
                style: ts(color: C.mu),
              ),
            )
          else ...[
            // round 36: drawn in blocks – the list scrolls smoothly to the last party
            LazyRows(count: list.length, item: (_, i) => _dcCard(list[i], all)),
            if (busy)
              for (var i = 0; i < 2; i++) _dcSkel(i),
          ],
        ] else
          Tbl(
            loading: busy,
            empty: 'No ${_DC[tab]![0].toLowerCase()}${gf.isEmpty ? '' : ' in $gf'}',
            // round 160: tap a debtor / creditor → its Party Summary (the ledger is one tap away there and in the ⋮ menu)
            onRow: (i) => openPartySummary(_p(list[i])['id'] ?? list[i]['id'], name: str(_p(list[i])['name'])),
            // round 155: the GST account / STP account columns only on Both Party; GST Party / STP Party show one amount
            cardKeys: split ? const ['Total', 'GST account', 'STP account', 'Area / category'] : [amtH, 'Area / category'],
            h: ['S No', 'Code', 'Party', 'Type', if (all) 'Receive / pay', 'City / Outer', 'Area / category', 'Mobile', if (split) ...['GST account', 'STP account'], amtH, ''],
            rows: [
              for (var i = 0; i < list.length; i++)
                () {
                  final r = list[i], p = _p(r);
                  final pay = r['side'] == 'pay';
                  return [
                    // round 21: rows of later pages are added under the first ones (phone); round 66: desktop S No goes on across pages
                    (scrollPaging || phoneLayout) ? '${i + 1}' : sno(i, pg, n0(data['pageSize']).toInt()),
                    str(p['code']).ifEmpty('–'),
                    partyWho(db, p['id'] ?? r['id'], str(p['name']), s: str(p['company']), row: r), // round 136: the server's due step
                    str(p['type']).ifEmpty(tab == 'recv' ? 'Customer' : 'Supplier'),
                    if (all) toneTag(pay ? 'To pay' : 'To receive', pay ? 'warn' : 'ok'),
                    str(p['loc']).ifEmpty('City'),
                    str(p['group'] ?? p['area']).ifEmpty('–'),
                    str(p['mobile']).ifEmpty('–'),
                    if (split) ...[money(r['g'] ?? 0), money(r['c'] ?? 0)],
                    Text(
                      '${all && pay ? '− ' : ''}${money(tv(r))}',
                      style: ts(w: FontWeight.w700, color: all ? (pay ? C.warn : C.ok) : C.tx),
                    ),
                    // round 48: Ledger, Share and the ⋮ menu (Details, Ledger, Print / PDF, Share); no Change category
                    // round 65 (desktop app): every action as its own icon, no ⋮ menu
                    deskUi(context)
                        ? Wrap(spacing: 4, runSpacing: 4, children: _partyActs(p['id'] ?? r['id'], partyById(db, p['id'] ?? r['id']) ?? p, pay))
                        : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Btn('Ledger', icon: 'BookMarked', sm: true, tip: 'View party ledger', onTap: () => openPartyLedger(p['id'] ?? r['id'])),
                        const SizedBox(width: 4),
                        Btn('Share', icon: 'Share2', sm: true, tip: 'Share the party details and full ledger as a PDF', onTap: () => partyLedgerPdf(p['id'] ?? r['id'], share: true)),
                        moreBtn(str(p['name']), _partyActs(p['id'] ?? r['id'], partyById(db, p['id'] ?? r['id']) ?? p, pay)),
                      ],
                    ),
                  ];
                }(),
            ],
            foot: phone
                ? null
                : all
                ? [
                    '${n0(data['total']).toInt()} rows',
                    '',
                    '',
                    '',
                    '',
                    '',
                    if (split) ...['', ''],
                    'To receive ${money(tot('t', 'recv'))}',
                    'To pay ${money(tot('t', 'pay'))}',
                    'Net ${money(r2(tot('t', 'recv') - tot('t', 'pay')))}',
                    '',
                  ]
                : ['${n0(data['total']).toInt()} parties', '', '', '', '', '', '', if (split) ...[money(tot('g')), money(tot('c'))], money(tot('t') == 0 ? tot('total') : tot('t')), ''],
          ),
        Pager(page: pg, pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p), noLen: true),
      ],
    );

    final catView = vw == 'cat' && gf.isEmpty;
    // round 155: no heading in the middle of the page ("All debtors & creditors" …) – the category tabs already say
    // what is open. On the computer, Categories and Excel (CSV) sit at the end of the category tabs' row.
    final deskActs = phone || catView
        ? null
        : Row(mainAxisSize: MainAxisSize.min, children: [
            Btn(
              'Categories',
              icon: 'ChevronLeft',
              tip: 'Back to the category rows',
              onTap: () => _go(() {
                gf = '';
                vw = 'cat';
              }),
            ),
            const SizedBox(width: 8),
            Btn('Excel (CSV)', icon: 'Table', tip: 'Export the list as a CSV file (opens in Excel)', onTap: () async {
              try {
                _export(await _allRows(gf, side: tab), tv); // round 116: every row of the list, not only the loaded ones
              } catch (e) {
                notify(e is ApiError ? e.message : 'Could not load the list');
              }
            }),
          ]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // round 127: Search · Filter · ⋮ in ONE row (phone and desktop). The period (Till today / Till yesterday / Custom
        // dates), Type and City / Outer are in the Filter sheet – a dot on the Filter icon while any of them is set; Print,
        // Download and Share are in the ⋮ menu. The search gets the rest of the row.
        Padding(
          key: const ValueKey('dcToolbar'),
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              Expanded(child: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search party / code / mobile / area')),
              // round 156 (computer): the GST Party / STP Party / Both Party tabs sit in the Search row, not a row of their own
              if (!phone) ...[const SizedBox(width: 8), _acctBar(false)],
              const SizedBox(width: 8),
              SqAct(key: const ValueKey('dcFilter'), icon: 'Filter', tip: 'Filters – period, type, City / Outer', onTap: _filters, badge: _filtersOn),
              const SizedBox(width: 8),
              _outMenu(gf),
            ],
          ),
        ),
        if (_filtersOn > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(_filterNote, key: const ValueKey('dcPeriodText'), style: ts(size: Z.fsXs, color: C.mu, w: FontWeight.w600)),
          ),
        // round 155: GST Party / STP Party / Both Party (GST mode: GST Party only) – the cards, the list, Print, Share
        // and Share Statement all follow the tab
        if (phone) _acctBar(true), // round 156: the computer has them in the Search row above
        StatStrip([
          Stat(ic: 'ArrowDownLeft', k: 'Debtors · to receive', v: sm.isEmpty ? '…' : money(sm['recvTotal'] ?? 0), tone: 'bad', sub: sm.isEmpty ? 'Loading…' : '$rc parties', loading: busyAll && sm.isEmpty, on: () => _go(() {
                tab = 'recv';
                vw = 'list';
                page = 1;
              })),
          Stat(ic: 'ArrowUpRight', k: 'Creditors · to pay', v: sm.isEmpty ? '…' : money(sm['payTotal'] ?? 0), sub: sm.isEmpty ? 'Loading…' : '$pc parties', loading: busyAll && sm.isEmpty, on: () => _go(() {
                tab = 'pay';
                vw = 'list';
                page = 1;
              })),
          Stat(ic: 'Scale', k: 'Net balance', v: sm.isEmpty ? '…' : money((n0(sm['recvTotal']) - n0(sm['payTotal'])).abs()), sub: n0(sm['recvTotal']) >= n0(sm['payTotal']) ? 'More to receive (Dr)' : 'More to pay (Cr)', loading: busyAll && sm.isEmpty, on: () => _go(() {
                tab = 'all';
                vw = 'list';
                page = 1;
              })),
          Stat(ic: 'Tag', k: 'Categories', v: '${groups.where((g) => g.isNotEmpty).length}', sub: '${n0(sm['recvCount']).toInt() + n0(sm['payCount']).toInt()} parties', loading: busyAll && sm.isEmpty, on: () => _go(() {
                gf = '';
                vw = 'cat';
              })),
        ]),
        const SizedBox(height: 14),
        AppCard(
          key: const ValueKey('dcCard'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // the categories as tabs, the same as on the Debtors and Creditors pages
              if (deskActs == null) catTabs else Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: catTabs), const SizedBox(width: 12), deskActs]),
              if (catView) ...[
                // round 146: the Receivable / Payable filter on the category rows too (Print / Download follow it)
                _sideBar(busyAll ? null : (n0(sm['recvCount']).toInt(), n0(sm['payCount']).toInt(), n0(sm['recvCount']).toInt() + n0(sm['payCount']).toInt())),
                // round 133 (update): no help text and no Share Statement button on top – Share Statement is in each category's ⋮
                catTable(),
              ] else ...[
                // round 22: no extra Categories / PDF / Share row on the phone – the "All categories" tab goes back, and PDF /
                // Share are next to the search box
                partyTable(),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ───────── round 153: the page's own back steps ─────────
  // Dashboard → Debtors & Creditors → Receivable → Payable: Back → Receivable → Back → the page as it opened → Back →
  // Dashboard. Every change of the view (tab, category, category rows / party list) is a step.
  final List<(String, String, String, String, double?)> _steps = [];
  ScrollPosition? get _pos {
    final s = Scrollable.maybeOf(context);
    return s != null && s.position.hasContentDimensions ? s.position : null;
  }

  void _go(VoidCallback f) {
    final b = (vw, gf, tab, _acct0);
    final off = _pos?.pixels; // round 164: the scroll position comes back too
    setState(f);
    if ((vw, gf, tab, _acct0) != b) {
      _steps.add((b.$1, b.$2, b.$3, b.$4, off));
      if (_steps.length > 60) _steps.removeAt(0);
      page = 1;
    }
  }

  bool _innerBack() {
    if (!mounted || _steps.isEmpty) return false;
    // round 164: only the page in front (a page kept behind for Back has its steps kept, not undone)
    if (!TickerMode.valuesOf(context).enabled) return false;
    final r = ModalRoute.of(context);
    if (r != null && !r.isCurrent) return false;
    final (v, g, t, a, off) = _steps.removeLast();
    setState(() {
      vw = v;
      gf = g;
      tab = t;
      _acct0 = a;
      page = 1;
    });
    if (off != null) {
      var tries = 0;
      void jump(Duration _) {
        if (!mounted) return;
        final p = _pos;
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

  @override
  void initState() {
    super.initState();
    // round 164: the phone's Back and Esc / Backspace undo the tabs / categories picked here one at a time again
    // (Outstanding receivable / payable open this page too), then go to the page seen before. The Back arrow in the
    // header leaves the page at once.
    innerBack.add(_innerBack);
  }

  @override
  void dispose() {
    innerBack.remove(_innerBack);
    super.dispose();
  }

  String get _sideName => tab == 'recv' ? 'Receivable' : tab == 'pay' ? 'Payable' : 'Debtors & Creditors';

  /// round 155: the GST Party / STP Party / Both Party tabs. GST mode: only GST Party. GST + STP mode: all three.
  /// Phone: the tabs share the row equally (never cut off), in a row of their own under the Search row.
  /// Round 156 – computer: a compact group in the Search row (after the Search box), as tall as the Search box.
  Widget _acctBar(bool phone) {
    final opts = [for (final k in Api.gstOnly ? const ['gst'] : const ['gst', 'stp', 'both']) k];
    Widget seg(String k) {
      final on = acct == k;
      final col = on ? (k == 'stp' ? C.warn : k == 'gst' ? C.ok : C.acTx) : C.tx2;
      final ic = k == 'gst' ? 'Receipt' : k == 'stp' ? 'Wallet' : 'Layers';
      final body = Semantics(
        button: true,
        selected: on,
        label: _ACCT[k],
        child: InkWell(
          key: ValueKey('dcAcct-$k'),
          mouseCursor: kClick,
          borderRadius: BorderRadius.circular(9),
          onTap: () => on || Api.gstOnly ? null : _go(() => _acct0 = k),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            margin: const EdgeInsets.all(3),
            padding: EdgeInsets.symmetric(horizontal: phone ? 4 : 14, vertical: phone ? 8 : 0),
            alignment: phone ? null : Alignment.center,
            decoration: BoxDecoration(
              color: on ? C.card : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: on ? Border.all(color: col.withValues(alpha: .45)) : null,
              boxShadow: on ? C.sh : null,
            ),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
              Ic(ic, size: 14, color: col),
              const SizedBox(width: 5),
              Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(_ACCT[k]!, maxLines: 1, style: ts(size: 13, w: on ? FontWeight.w700 : FontWeight.w600, color: col)))),
            ]),
          ),
        ),
      );
      return phone ? Expanded(child: body) : body;
    }

    final bar = Container(
      key: const ValueKey('dcAcctBar'),
      height: phone ? null : Z.hIn,
      decoration: BoxDecoration(color: C.mutedBg, borderRadius: BorderRadius.circular(phone ? 11 : 9), border: Border.all(color: C.bd)),
      child: Row(mainAxisSize: phone ? MainAxisSize.max : MainAxisSize.min, crossAxisAlignment: phone ? CrossAxisAlignment.center : CrossAxisAlignment.stretch, children: [for (final k in opts) seg(k)]),
    );
    return phone ? Padding(padding: const EdgeInsets.only(bottom: 10), child: bar) : bar;
  }

  /// round 153: Share Statement to every party the open tab shows (category, Receivable / Payable / Both, filters)
  void _shareShown() => openShareStatement(
        title: '$_acctName · $_sideName – ${gf.isEmpty ? 'all categories' : gf}',
        ledger: _ledger, // round 155
        load: () async => [
          for (final r in await _allRows(gf, side: tab))
            () {
              final p = _p(r);
              return <String, dynamic>{'id': p['id'] ?? r['id'], 'name': p['name'], 'mobile': p['mobile'], 'group': p['group'] ?? p['area'], 'code': p['code']};
            }(),
        ],
      );

  /// round 153: the Receivable / Payable / Both tabs – equal parts of one row (never cut off), the ⋮ menu at the end:
  /// Share Statement (WhatsApp, to the parties shown), Print, Share (phone) / Download (computer)
  Widget _sideBar((int, int, int)? n) {
    final items = [
      ('recv', 'Receivable', 'ArrowDownLeft', n?.$1),
      ('pay', 'Payable', 'ArrowUpRight', n?.$2),
      ('all', 'Both', 'Scale', n?.$3),
    ];
    Widget seg((String, String, String, int?) x) {
      final on = tab == x.$1;
      final col = on ? (x.$1 == 'pay' ? C.warn : x.$1 == 'recv' ? C.ok : C.acTx) : C.tx2;
      return Expanded(
        child: Semantics(
          button: true,
          selected: on,
          label: x.$2,
          child: InkWell(
            key: ValueKey('dcSide-${x.$1}'),
            mouseCursor: kClick,
            borderRadius: BorderRadius.circular(9),
            onTap: () => on ? null : _go(() => tab = x.$1),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              margin: const EdgeInsets.all(3),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              decoration: BoxDecoration(
                color: on ? C.card : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: on ? Border.all(color: col.withValues(alpha: .45)) : null,
                boxShadow: on ? C.sh : null,
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                  Ic(x.$3, size: 14, color: col),
                  const SizedBox(width: 4),
                  // round 155: the whole word always shows ("Receivable", never "Receiv…") – a narrow phone makes it smaller
                  Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(x.$2, maxLines: 1, style: ts(size: 13, w: on ? FontWeight.w700 : FontWeight.w600, color: col)))),
                ]),
                FittedBox(fit: BoxFit.scaleDown, child: Text(x.$4 == null ? '…' : '${x.$4} parties', maxLines: 1, style: ts(size: 11, color: on ? col : C.mu, w: FontWeight.w600))),
              ]),
            ),
          ),
        ),
      );
    }

    return Padding(
      key: const ValueKey('dcSideBar'),
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(
          child: Container(
            decoration: BoxDecoration(color: C.mutedBg, borderRadius: BorderRadius.circular(11), border: Border.all(color: C.bd)),
            child: Row(children: [for (final x in items) seg(x)]),
          ),
        ),
        const SizedBox(width: 8),
        _sideMenu(),
      ]),
    );
  }

  Widget _sideMenu() {
    final g = gf.isEmpty ? 'all categories' : gf;
    final items = [
      if (shopModOn(ctl.me, 'statement')) ('statement', 'Send', 'Share Statement (WhatsApp)'),
      ('print', 'Printer', 'Print – $_sideName, $g'),
      if (mobileShare) ('share', 'Share2', 'Share PDF – $_sideName, $g') else ('download', 'Download', 'Download PDF – $_sideName, $g'),
    ];
    return Tooltip(
      message: 'Share Statement, Print, Share',
      child: Material(
        color: C.card,
        borderRadius: BorderRadius.circular(10),
        child: PopupMenuButton<String>(
          key: const ValueKey('dcSideMore'),
          tooltip: '',
          position: PopupMenuPosition.under,
          constraints: const BoxConstraints(minWidth: 250),
          onSelected: (how) => how == 'statement' ? _shareShown() : _out(gf, how),
          itemBuilder: (_) => [
            for (final (how, ic, label) in items)
              PopupMenuItem<String>(
                key: ValueKey('dcSide-$how'),
                value: how,
                child: Row(mainAxisSize: MainAxisSize.min, children: [Ic(ic, size: 16, color: how == 'statement' ? C.ok : C.tx2), const SizedBox(width: 10), Flexible(child: Text(label, style: ts(), overflow: TextOverflow.ellipsis))]),
              ),
          ],
          child: Container(
            width: 44,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(border: Border.all(color: C.bdIn), borderRadius: BorderRadius.circular(10)),
            child: pdfBusy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : Ic('MoreVertical', size: 18, color: C.tx2),
          ),
        ),
      ),
    );
  }

  /// round 22 (phone): one debtor / creditor as a card of a fixed size – the name may take two lines, then type, code
  /// and category, then the address on one line. Tap = ledger; ⋮ = Details, Ledger, Print / PDF, Share.
  static const _cardH = 116.0;

  /// round 48: the ⋮ menu of a debtor / creditor – the same on the phone and the computer
  List<Widget> _partyActs(dynamic id, M full, bool pay) => [
    Btn('Details', icon: 'Eye', onTap: () => openDetail(pay ? 'creditor' : 'debtor', full)),
    // round 134: edit the party right here (the same Edit page as Debtors / Creditors) – for a user who may edit it
    if (ctl.me != null && can(ctl.me!, str(full['type']) == 'Supplier' || (pay && str(full['type']).isEmpty) ? 'supplier' : 'customer', 'e'))
      Btn('Edit Party', icon: 'Pencil', tip: 'Edit the party details', onTap: () => openPartyEdit(partiesOf(db).where((x) => eqId(x['id'], id)).firstOrNull ?? full, done: () { if (mounted) setState(() {}); })),
    Btn('Party Summary', icon: 'PieChart', tip: 'Sales, purchases and products of this party', onTap: () => openPartySummary(id, name: str(full['name']))), // round 160
    Btn('Party Ledger', icon: 'BookMarked', onTap: () => openPartyLedger(id)),
    Btn('Print / PDF', icon: 'Printer', tip: 'Print the party details and full ledger', onTap: () => partyLedgerPdf(id)),
    Btn('Share', icon: 'Share2', tip: 'Share the party details and full ledger as a PDF', onTap: () => partyLedgerPdf(id, share: true)),
    // round 133 (update): this party's statement on WhatsApp (GST / STP / GST + STP, period)
    partyStatementBtn({'id': id, 'name': full['name'], 'mobile': full['mobile'], 'group': full['group'] ?? full['area']}, ledger: _ledger), // round 155
  ];
  Widget _dcCard(M r, bool all) {
    final p = _p(r), id = p['id'] ?? r['id'];
    final full = partyById(db, id) ?? p;
    final pay = r['side'] == 'pay' || tab == 'pay';
    final amt = n0(r['t'] ?? r['total']);
    final addr = [full['address'], full['city'], full['state'], full['pincode']].where(truthy).map((x) => str(x).trim()).where((x) => x.isNotEmpty).toSet().join(', ');
    Widget chip(String t, {Color? fg, Color? bg}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: bg ?? C.mutedBg, borderRadius: BorderRadius.circular(6)),
      child: Text(
        t,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: ts(size: 11.5, w: FontWeight.w600, color: fg ?? C.tx2),
      ),
    );
    final kind = str(p['type']).ifEmpty(pay ? 'Supplier' : 'Customer');
    final cat = str(p['group'] ?? p['area']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        elevation: 2, // round 30: a shadow like the other cards
        shadowColor: const Color(0x40101828),
        color: C.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: C.bdCard),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(mouseCursor: kClick, 
          onTap: () => openPartySummary(id, name: str(p['name'])), // round 160: the Party Summary (was the ledger)
          child: SizedBox(
            height: _cardH,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 2, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        // round 136: orange at 30 days, red after 40, blinking after 50, "Locked" at 60 (not Personal)
                        child: dueName(db, id, str(p['name']), row: r, maxLines: 2, style: ts(size: 14.5, w: FontWeight.w700, color: C.tx, height: 1.25)),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            money(amt),
                            style: ts(size: 14.5, w: FontWeight.w700, color: pay ? C.warn : C.ok),
                          ),
                          Text(
                            pay ? 'TO PAY' : 'TO RECEIVE',
                            style: ts(size: 9.5, color: C.mu, w: FontWeight.w600, ls: .5),
                          ),
                        ],
                      ),
                      // round 48: Share (the party's details and full ledger as a PDF) in place of Change category
                      moreBtn(str(p['name']), _partyActs(id, full, pay)),
                    ],
                  ),
                  const Spacer(),
                  Row(
                    children: [
                      chip(kind, fg: kind == 'Supplier' ? C.warn : C.acTx, bg: kind == 'Supplier' ? C.warnBg : C.acSoft),
                      if (str(p['code']).isNotEmpty) ...[const SizedBox(width: 6), chip(str(p['code']))],
                      if (cat.isNotEmpty) ...[const SizedBox(width: 6), Flexible(child: chip(cat))],
                    ],
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Ic('MapPin', size: 13, color: C.mu),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          addr.ifEmpty('No address'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ts(size: 12.5, color: addr.isEmpty ? C.ph : C.mu),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// round 22: the same card as a skeleton while the parties load
  Widget _dcSkel(int i) => Container(
    height: _cardH,
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
    decoration: BoxDecoration(
      color: C.card,
      border: Border.all(color: C.bdCard),
      borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [Skel(150.0 - i % 3 * 20, h: 13), const Spacer(), const Skel(80, h: 13)]),
        const Skel(100, h: 9),
        const Spacer(),
        const Row(children: [Skel(62, h: 16), SizedBox(width: 6), Skel(44, h: 16), SizedBox(width: 6), Skel(96, h: 16)]),
        const SizedBox(height: 4),
        Skel(200.0 - i % 2 * 40, h: 10),
      ],
    ),
  );

  /// round 6 (phone): Type and City / Outer in a bottom sheet
  void _filters() {
    var t = tf, l = lf, f0 = from, t0 = to;
    // round 127: the period lives here now (was a row of its own on the page)
    String pre() => f0.isEmpty && (t0.isEmpty || t0 == today())
        ? 'today'
        : f0.isEmpty && t0 == addDays(today(), -1)
        ? 'yesterday'
        : 'custom';
    Widget lbl(String x) => Padding(
      padding: const EdgeInsets.only(bottom: 6, top: 6),
      child: Text(
        x,
        style: ts(size: Z.fsXs, color: C.mu, w: FontWeight.w600),
      ),
    );
    openModal(
      (ctx) => StatefulBuilder(
        builder: (ctx, ss) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            lbl('Period'),
            Seg(
              key: const ValueKey('dcPeriod'),
              v: pre(),
              c: (v) => ss(() {
                if (v == 'today') (f0, t0) = ('', '');
                if (v == 'yesterday') (f0, t0) = ('', addDays(today(), -1));
                if (v == 'custom' && pre() != 'custom') (f0, t0) = (f0.isEmpty ? '${today().substring(0, 8)}01' : f0, t0.isEmpty ? today() : t0);
              }),
              o: const [
                ['today', 'Till today'],
                ['yesterday', 'Till yesterday'],
                ['custom', 'Custom'],
              ],
            ),
            if (pre() == 'custom') ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: Fld(key: const ValueKey('dcFrom'), l: 'From date', t: 'date', v: f0, ph: 'Beginning', c: (v) => ss(() => f0 = _ymdOk(v)))),
                  const SizedBox(width: 10),
                  Expanded(child: Fld(key: const ValueKey('dcTo'), l: 'To date', t: 'date', v: t0.isEmpty ? today() : t0, c: (v) => ss(() => t0 = _ymdOk(v) == today() ? '' : _ymdOk(v)))),
                ],
              ),
            ],
            const SizedBox(height: 8),
            lbl('Type'),
            Seg(
              v: t,
              c: (v) => ss(() => t = v),
              o: const [
                ['', 'All'],
                ['Customer', 'Customer'],
                ['Supplier', 'Supplier'],
              ],
            ),
            const SizedBox(height: 8),
            lbl('City / Outer'),
            Seg(
              v: l,
              c: (v) => ss(() => l = v),
              o: const [
                ['', 'City + Outer'],
                ['City', 'City'],
                ['Outer', 'Outer'],
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Btn(
                    'Reset',
                    icon: 'RotateCcw',
                    onTap: () {
                      setState(() {
                        tf = '';
                        lf = '';
                        from = '';
                        to = '';
                        page = 1;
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
                        tf = t;
                        lf = l;
                        from = f0;
                        to = t0;
                        page = 1;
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
      title: 'Filters',
    );
  }
}

// ───────────────────────── GST summary ─────────────────────────
class GstSummaryPage extends StatefulWidget {
  final PageArgs a;
  const GstSummaryPage(this.a, {super.key});
  @override
  State<GstSummaryPage> createState() => _GstSummaryPageState();
}

class _GstSummaryPageState extends State<GstSummaryPage> with Refetch {
  M get db => store.db!;
  late String y = truthy(widget.a.nav?['from']) ? fy(str(widget.a.nav!['from'])) : '';
  M data = {'fy': '', 'fys': [], 'rows': []};
  final Set<String> openM = {};

  @override
  Widget build(BuildContext context) {
    want('gst', y, () async {
      final x = await Api.report('gst-monthly', {'fy': y});
      if (still('gst', y) && x is Map) {
        setS(() {
          data = Map<String, dynamic>.from(x);
          if (y.isEmpty) y = str(x['fy']);
        });
      }
    });
    final fys = asList(data['fys']).map(str).toList();
    final rows = maps(data['rows']);
    double T(String k) => r2(sum(rows, (r) => n0(r[k])));
    final net = T('out') - T('inp');
    // round 103 (desktop): CGST / SGST only – the IGST part is left out unless an older bill really has IGST
    final hideI = noIgst &&
        rows.every((r) => n0(asList(r['o']).elementAtOrNull(2)).abs() < 0.005 && n0(asList(r['i']).elementAtOrNull(2)).abs() < 0.005);
    String trio(dynamic l) => (hideI ? asList(l).take(2) : asList(l)).map(money).join(' / ');
    final trioH = hideI ? 'CGST / SGST' : 'CGST / SGST / IGST';

    final tRows = <List<dynamic>>[];
    final taps = <VoidCallback?>[];
    for (final r in rows) {
      final l = str(r['l']), open = openM.contains(l), tx = maps(r['txns']);
      tRows.add([
        _chev(open, l, extra: tx.isNotEmpty ? toneTag('${tx.length} orders', 'ok') : null),
        trio(r['o']),
        trio(r['i']),
        money(r['out']),
        money(r['inp']),
        Text(
          money(n0(r['out']) - n0(r['inp'])),
          style: ts(w: FontWeight.w700, color: n0(r['out']) - n0(r['inp']) > 0.005 ? C.bad : C.tx),
        ),
      ]);
      taps.add(() => setState(() => open ? openM.remove(l) : openM.add(l)));
    }

    Widget detailOf(M r) => Padding(
      padding: const EdgeInsets.only(top: 14),
      child: AppCard(
        title: 'Orders & invoices with GST in ${r['l']}',
        action: Text('${maps(r['txns']).length} records', style: ts(size: 12, color: C.mu)),
        child: Tbl(
          pageRows: true, // round 66: page numbers on the desktop app
          // round 21: tap a sale to open its challan, a purchase to open its invoice
          onRow: (i) {
            final t = maps(r['txns'])[i];
            if (str(t['type']).startsWith('Sale')) {
              openChallanNo(t['no'], id: t['id']);
            } else {
              openTxn({'type': t['type'], 'ref': t['no'], 'id': t['id']});
            }
          },
          empty: 'No GST orders or invoices recorded in ${r['l']}.',
          h: ['Date', 'Order / Bill No', 'Type', 'Party', 'Taxable', 'CGST', 'SGST', if (!hideI) 'IGST', 'Total GST'],
          rows: [
            for (final t in maps(r['txns']))
              [
                str(t['date']),
                Text('${t['no']}${truthy(t['billNo']) ? ' · ${t['billNo']}' : ''}', style: ts(w: FontWeight.w600)),
                toneTag(
                  str(t['type']),
                  t['type'] == 'Sale'
                      ? 'ok'
                      : t['type'] == 'Purchase'
                      ? 'info'
                      : 'warn',
                ),
                str(t['party']).ifEmpty('–'),
                money(t['taxable']),
                money(t['cgst']),
                money(t['sgst']),
                if (!hideI) money(t['igst']),
                Text(money(t['tax']), style: ts(w: FontWeight.w600)),
              ],
          ],
          foot: maps(r['txns']).isEmpty
              ? null
              : () {
                  final tx = maps(r['txns']);
                  double s(String k) => sum(tx, (x) => n0(x[k]));
                  return ['Total in ${r['l']}', '', '', '', money(s('taxable')), money(s('cgst')), money(s('sgst')), if (!hideI) money(s('igst')), money(s('tax'))];
                }(),
        ),
      ),
    );
    final detail = [for (final r in rows.where((r) => openM.contains(str(r['l'])))) detailOf(r)];
    final phone = phoneLayout;

    // round 38: the GST cards open the orders and invoices behind them
    void gstList(String title, bool Function(M t) keep) {
      final tx = [for (final r in rows) ...maps(r['txns']).where(keep)];
      openListPage(
        title,
        sub: '${tx.length} record${tx.length == 1 ? '' : 's'} · tap one to open it',
        h: const ['Date', 'Order / Bill No', 'Type', 'Party', 'Taxable', 'Total GST'],
        rows: [for (final t in tx) [fmtD(t['date']), str(t['no']), str(t['type']), str(t['party']).ifEmpty('–'), money(t['taxable']), money(t['tax'])]],
        taps: [
          for (final t in tx)
            () => str(t['type']).startsWith('Sale') ? openChallanNo(t['no'], id: t['id']) : openTxn({'type': t['type'], 'ref': t['no'], 'id': t['id']}),
        ],
        foot: ['', '', '', 'Total', money(sum(tx, (t) => n0(t['taxable']))), money(sum(tx, (t) => n0(t['tax'])))],
        empty: 'No GST records',
      );
    }

    void pdf() => openTablePdf(
      'gst-summary-$y',
      [_coName(db), 'GST summary · FY $y'],
      ['Month', 'Collected ($trioH)', 'Paid ($trioH)', 'Collected', 'Paid', 'Net payable'],
      [
        for (final r in rows) [str(r['l']), trio(r['o']), trio(r['i']), money(r['out']), money(r['inp']), money(n0(r['out']) - n0(r['inp']))],
      ],
      foot: ['Total', '–', '–', money(T('out')), money(T('inp')), money(net)],
      right: {1, 2, 3, 4, 5},
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // round 40: row 1 the year, Export PDF and Print; row 2 the cards in one row that scrolls; then the list
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: Combo(ns: true, v: y, c: (v) => setState(() => y = v), o: fys.map((f) => [f, 'FY $f']).toList(), ph: 'Financial year'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              sqBtn('Download', 'Export PDF', () => csv(
                    'gst-summary-$y',
                    ['Month', 'Output CGST', 'Output SGST', 'Output IGST', 'Input CGST', 'Input SGST', 'Input IGST', 'Collected', 'Paid', 'Net payable'],
                    [
                      for (final r in rows) [r['l'], ...asList(r['o']).map((x) => r2(n0(x))), ...asList(r['i']).map((x) => r2(n0(x))), r['out'], r['inp'], r2(n0(r['out']) - n0(r['inp']))],
                    ],
                  )),
              const SizedBox(width: 8),
              sqBtn('Printer', 'Print', pdf, primary: true),
            ],
          ),
        ),
        StatStrip([
          Stat(ic: 'IndianRupee', k: 'GST collected on sales', v: money(T('out')), sub: 'FY $y', on: () => gstList('GST collected on sales · FY $y', (t) => str(t['type']).startsWith('Sale'))),
          Stat(ic: 'Receipt', k: 'GST paid on purchases', v: money(T('inp')), sub: 'Input tax credit', on: () => gstList('GST paid on purchases · FY $y', (t) => !str(t['type']).startsWith('Sale'))),
          Stat(ic: 'Scale', k: 'Net GST payable', v: money(net), tone: net > 0 ? 'bad' : 'ok', sub: net < 0 ? 'Credit carried forward' : 'Collected − paid', on: () => gstList('All GST orders & invoices · FY $y', (t) => true)),
        ]),
        const SizedBox(height: 14),
        AppCard(
          title: 'Month-wise GST',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // round 6 (phone): a tapped month opens its orders right under it, not at the end of the page
              if (phone && rows.isNotEmpty)
                for (var i = 0; i < rows.length; i++) ...[
                  Tbl(h: ['Month', 'Collected ($trioH)', 'Paid ($trioH)', 'Collected', 'Paid', 'Net payable'], rows: [tRows[i]], onRow: (_) => taps[i]?.call()),
                  if (openM.contains(str(rows[i]['l']))) Padding(padding: const EdgeInsets.only(bottom: 14), child: detailOf(rows[i])),
                ]
              else
                Tbl(
                  h: ['Month', 'Collected ($trioH)', 'Paid ($trioH)', 'Collected', 'Paid', 'Net payable'],
                  rows: tRows,
                  onRow: (i) => taps[i]?.call(),
                  empty: 'No GST in this year',
                  foot: ['Total', '–', '–', money(T('out')), money(T('inp')), money(net)],
                ),
              const SizedBox(height: 6),
              Text(
                'Tap any month to view date-wise orders and invoices with GST. Collected = GST on approved challans. Paid = GST on accepted purchases.',
                style: ts(size: Z.fsXs, color: C.mu),
              ),
            ],
          ),
        ),
        if (!phone) ...detail,
      ],
    );
  }
}
