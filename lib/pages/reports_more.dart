// Port of more.jsx: Challan Report (daily / weekly / monthly), Opening Balance (Cash & Bank), Debtors & Creditors, GST Summary.
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../app/ctl.dart';
import 'common.dart';
import 'parties.dart' show openPartyLedger;
import 'print.dart';

String _coName(M db) => str(firstSettings(db)?['name']).ifEmpty('Plywood Accounts');

Widget _chev(bool open, String label, {Widget? extra}) => Row(mainAxisSize: MainAxisSize.min, children: [
      Ic(open ? 'ChevronDown' : 'ChevronRight', size: 14, color: C.mu),
      const SizedBox(width: 4),
      Text(label, style: ts(w: FontWeight.w700)),
      if (extra != null) ...[const SizedBox(width: 6), extra],
    ]);

// ───────────────────────── Challan report ─────────────────────────
const _PER = [
  ['day', 'Daily', 'Calendar'],
  ['week', 'Weekly', 'Calendar'],
  ['month', 'Monthly', 'Calendar']
];
const _ST = [
  ['', 'All'],
  ['unpaid', 'With due'],
  ['paid', 'Fully received']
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
    final unit = per == 'day' ? 'days' : per == 'week' ? 'weeks' : 'months';

    void exp() => csv('challan-report-$per-${str(fl['from']).ifEmpty('all')}-${str(fl['to']).ifEmpty('all')}', [
          'Period', 'Challan', 'Date', 'Customer', 'Bill', 'Status', 'Qty', 'Taxable', 'GST', 'Total', 'Received', 'Due'
        ], [
          for (final g in G) ...[
            for (final c in maps(g['cs'])) [g['l'], c['no'], c['date'], c['party'], BILLS[c['bill']] ?? c['bill'], c['status'], c['qty'], c['taxable'], c['tax'], c['total'], c['paid'], c['due']],
            ['${g['l']} total', '${g['n']} challans', '', '', '', '', g['qty'], r2(n0(g['taxable'])), r2(n0(g['tax'])), r2(n0(g['tot'])), r2(n0(g['paid'])), r2(n0(g['due']))],
          ]
        ]);
    void pdf() => openTablePdf('challan-report-$per', [
          _coName(db),
          'Challan report · $perL',
          'Period: $period'
        ], [
          'S No', per == 'day' ? 'Date' : per == 'week' ? 'Week' : 'Month', 'Challans', 'GST / Cash', 'Qty', 'Taxable', 'GST', 'Total', 'Received', 'Due'
        ], [
          for (var i = 0; i < G.length; i++)
            ['${i + 1}', str(G[i]['l']), '${G[i]['n']}', '${G[i]['gst']} / ${n0(G[i]['n']).toInt() - n0(G[i]['gst']).toInt()}', '${r2(n0(G[i]['qty']))}', money(G[i]['taxable']), money(G[i]['tax']), money(G[i]['tot']), money(G[i]['paid']), money(G[i]['due'])]
        ],
            foot: ['', 'Total', '$listCount', '${T('gst').toInt()} / ${listCount - T('gst').toInt()}', '${r2(T('qty'))}', money(T('taxable')), money(T('tax')), money(T('tot')), money(T('paid')), money(T('due'))],
            right: {2, 3, 4, 5, 6, 7, 8, 9});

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
            Row(mainAxisSize: MainAxisSize.min, children: [
              LinkBtn(str(c['no']), onTap: () => openPrint(maps(db['challans']).firstWhere((x) => x['id'] == c['id'], orElse: () => c), 'challan')),
              Text(' · ${fmtD(c['date'])} · ${c['party']}', style: ts(color: C.mu, size: 12)),
            ]),
            statusTag(str(c['status'])),
            billTag(str(c['bill'])),
            '${c['qty']}',
            money(c['taxable']),
            money(c['tax']),
            money(c['total']),
            money(c['paid']),
            money(c['due']),
          ]);
          taps.add(null);
        }
      }
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FilterBar(v: fl, c: (v) => setState(() => fl = v), parties: custs),
      Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: Seg(v: per, c: (v) => setState(() => per = v), o: _PER)),
        SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Seg(v: bf, c: (v) => setState(() => bf = v), o: const [
              ['ALL', 'All bills'],
              ['GST', 'Tax challan'],
              ['CASH', 'Cash challan']
            ])),
        SizedBox(width: 170, child: Fld(l: 'Status', ns: true, v: st, c: (v) => setState(() => st = v), o: _ST)),
        Btn(allOpen ? 'Collapse all' : 'Expand all',
            icon: allOpen ? 'ChevronDown' : 'ChevronRight',
            onTap: () => setState(() {
                  if (allOpen) {
                    openK.clear();
                  } else {
                    openK.addAll(G.map((g) => str(g['k'])));
                  }
                })),
        Btn('Export Excel', icon: 'Download', onTap: exp),
        Btn.primary('Print', icon: 'Printer', onTap: pdf),
      ]),
      const SizedBox(height: 12),
      CardGrid(cols: 4, children: [
        Stat(ic: 'Receipt', k: 'Challans', v: '$listCount', sub: '${G.length} $unit'),
        Stat(ic: 'Package', k: 'Quantity sold', v: '${r2(T('qty'))}', sub: 'All units'),
        Stat(ic: 'IndianRupee', k: 'Billed (incl. tax)', v: money(T('tot')), sub: 'Received ${money(T('paid'))}'),
        Stat(ic: 'Clock', k: 'Due', v: money(T('due')), tone: T('due') > 0 ? 'bad' : null, sub: 'On these challans'),
      ]),
      const SizedBox(height: 14),
      AppCard(
        title: '$perL summary',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${_coName(db)} · Period: $period', style: ts(size: 12, color: C.mu)),
          const SizedBox(height: 8),
          Tbl(
            empty: 'No challans in this period',
            h: ['S No', per == 'day' ? 'Date' : per == 'week' ? 'Week' : 'Month', 'Challans', 'GST / Cash', 'Qty', 'Taxable', 'GST', 'Total', 'Received', 'Due'],
            rows: rows,
            onRow: (i) => taps[i]?.call(),
            foot: G.isEmpty
                ? null
                : ['', 'Total', '$listCount', '${T('gst').toInt()} / ${listCount - T('gst').toInt()}', '${r2(T('qty'))}', money(T('taxable')), money(T('tax')), money(T('tot')), money(T('paid')), money(T('due'))],
          ),
          const SizedBox(height: 6),
          Text('Tap a row to see its challans; tap a challan number to open it. Cancelled challans are not counted.', style: ts(size: Z.fsXs, color: C.mu)),
        ]),
      ),
    ]);
  }
}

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
        ['Cash', 'Cash in hand'],
        ...banks(db).map((b) => [str(b['id']), fmtBankName(b['name'], str(b['kind']).ifEmpty('Bank'))])
      ];
  static const _sides = [
    ['Dr', 'Dr – Money in hand / account'],
    ['Cr', 'Cr – Overdraft used']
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
    await store.up((d) {
      firstSettings(d)?['obDate'] = obD;
      addOb(d, acct, v, chosen, obD);
    });
    setState(() => amt = '');
    notify('Saved opening balance for $name');
    await _after();
  }

  Future<void> del(M r) async {
    if (!await askConfirm('Are you sure you want to delete the opening balance of ${money(r['amt'])} for ${r['name']}?', title: 'Confirm Delete', okText: 'Delete balance')) return;
    await store.up((d) => removeObEntry(d, str(r['id'])));
    notify('Deleted opening balance for ${r['name']}');
    await _after();
  }

  void edit(M r) {
    var e = {'amt': str(r['amt']), 'side': str(r['side']).ifEmpty('Dr')};
    openModal((ctx) => StatefulBuilder(
        builder: (ctx, ss) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Fld(l: 'Account', v: r['name'], c: (_) {}, dis: true),
              Fld(l: 'Opening amount (₹)', t: 'number', v: e['amt'], c: (v) => ss(() => e['amt'] = v), ph: '0.00'),
              Fld(l: 'Balance type', ns: true, v: e['side'], c: (v) => ss(() => e['side'] = v), o: _sides, dis: r['acct'] == 'Cash'),
              const SizedBox(height: 10),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                Btn('Cancel', onTap: () => Navigator.of(ctx).pop()),
                const SizedBox(width: 10),
                Btn.primary('Save changes', icon: 'Save', onTap: () async {
                  final v = double.tryParse(e['amt']!) ?? 0;
                  if (v <= 0) return notify('Enter a valid positive amount');
                  final chosen = r['acct'] == 'Cash' ? 'Dr' : e['side']!;
                  final obD = date.ifEmpty(today());
                  Navigator.of(ctx).pop();
                  await store.up((d) {
                    final s = firstSettings(d);
                    if (s != null && !truthy(s['obDate'])) s['obDate'] = obD;
                    updateObEntry(d, str(r['id']), str(r['acct']), v, chosen, obD);
                  });
                  notify('Updated opening balance for ${r['name']}');
                  await _after();
                }),
              ]),
            ])), title: 'Edit opening balance: ${r['name']}');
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
        'name': isCash ? 'Cash in hand' : (bank != null ? fmtBankName(bank['name'], str(bank['kind']).ifEmpty('Bank')) : str(v['ob']).ifEmpty('Bank')),
        'amt': n0(v['amt'] ?? v['amount']),
        'side': s,
        'sideText': isCash ? (s == 'Cr' ? 'Cr – Cash in hand' : 'Dr – Cash in hand') : (s == 'Cr' ? 'Cr – Overdraft used' : 'Dr – Money in account'),
        'date': v['date'],
      };
    }).toList();
    final apiRows = maps(apiData?['cashBankRows']);
    final saved = apiRows.isNotEmpty ? apiRows : fallback;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // round 5: the separate "Opening balance date" card is gone; the date is now part of the cash & bank opening balance form
      CardGrid(cols: 4, children: [
        Stat(ic: 'Scale', k: 'Opening debit total', v: money(dr), sub: 'Cash, bank, receivables, stock'),
        Stat(ic: 'Scale', k: 'Opening credit total', v: money(cr), sub: 'Payables, overdraft'),
        Stat(ic: 'Landmark', k: 'Opening capital (difference)', v: money(diff), tone: diff < 0 ? 'bad' : 'ok', sub: 'Posted to Capital account'),
        Stat(ic: 'Calendar', k: 'As on', v: fmtD(date)),
      ]),
      const SizedBox(height: 14),
      AppCard(
        title: 'Cash & bank opening balance',
        ic: 'Landmark',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Grid(cols: 4, children: [
            Fld(l: 'Balances as on', t: 'date', v: date, c: (v) => setState(() => date = v), hint: 'Opening date for all balances'),
            Fld(l: 'Account in', ns: true, v: acct, c: changeAcct, o: accts),
            Fld(l: 'Opening amount (₹)', t: 'number', v: amt, c: (v) => setState(() => amt = v), ph: '0.00'),
            Fld(l: 'Balance type', ns: true, v: side, c: (v) => setState(() => side = v), o: _sides, dis: acct == 'Cash'),
          ]),
          Align(alignment: Alignment.centerLeft, child: Btn.primary('Save balance', icon: 'Save', onTap: saveBalance)),
          const SizedBox(height: 20),
          Sec('Cash & bank opening balances list'),
          Tbl(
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
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Btn('Edit', icon: 'Pencil', sm: true, onTap: () => edit(saved[i])),
                    const SizedBox(width: 6),
                    Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => del(saved[i])),
                  ]),
                ]
            ],
            foot: saved.isNotEmpty ? ['', '', 'Total', money(sum(saved, (r) => n0(r['amt']))), '', ''] : null,
          ),
          const SizedBox(height: 10),
          Text('Add or rename bank, OD and UPI accounts in Settings.', style: ts(size: Z.fsXs, color: C.mu)),
        ]),
      ),
    ]);
  }
}

// ───────────────────────── Debtors & creditors ─────────────────────────
const _DC = {
  'recv': ['Debtors', 'Amount to receive'],
  'pay': ['Creditors', 'Amount to pay'],
  'all': ['All', 'Debtors and creditors together']
};

class DebtorsCreditorsPage extends StatefulWidget {
  final PageArgs a;
  const DebtorsCreditorsPage(this.a, {super.key});
  @override
  State<DebtorsCreditorsPage> createState() => _DebtorsCreditorsPageState();
}

class _DebtorsCreditorsPageState extends State<DebtorsCreditorsPage> with Refetch {
  M get db => store.db!;
  late String tab = _DC.containsKey(widget.a.nav?['tab']) ? str(widget.a.nav!['tab']) : 'recv';
  String q = '', gf = '', tf = '', lf = '', _fk = '';
  int page = 1;
  bool busy = true /* skeleton until the first load */;
  M data = {'summary': {}, 'rows': [], 'total': 0, 'page': 1, 'pages': 1};

  void _export(List<M> list, double Function(M) tv) => csv(_DC[tab]![0].toLowerCase(), ['Code', 'Party', 'Type', 'Receive / pay', 'City / Outer', 'Area / category', 'Mobile', 'GST account', 'Cash account', 'Total'], [
        for (final r in list)
          () {
            final p = r['p'] is Map ? asMap(r['p']) : r;
            return [p['code'] ?? '', p['name'] ?? '', p['type'] ?? '', str(r['side']).ifEmpty(tab) == 'pay' ? 'To pay' : 'To receive', p['loc'] ?? 'City', p['group'] ?? p['area'] ?? '', p['mobile'] ?? '', r2(n0(r['g'])), r2(n0(r['c'])), r2(tv(r))];
          }()
      ]);

  /// round 6 (phone): Type and City / Outer in a bottom sheet
  void _filters() {
    var t = tf, l = lf;
    Widget lbl(String x) => Padding(padding: const EdgeInsets.only(bottom: 6, top: 6), child: Text(x, style: ts(size: Z.fsXs, color: C.mu, w: FontWeight.w600)));
    openModal(
        (ctx) => StatefulBuilder(
            builder: (ctx, ss) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  lbl('Type'),
                  Seg(v: t, c: (v) => ss(() => t = v), o: const [
                    ['', 'All'],
                    ['Customer', 'Customer'],
                    ['Supplier', 'Supplier']
                  ]),
                  const SizedBox(height: 8),
                  lbl('City / Outer'),
                  Seg(v: l, c: (v) => ss(() => l = v), o: const [
                    ['', 'City + Outer'],
                    ['City', 'City'],
                    ['Outer', 'Outer']
                  ]),
                  const SizedBox(height: 18),
                  Row(children: [
                    Expanded(
                        child: Btn('Reset', icon: 'RotateCcw', onTap: () {
                      setState(() {
                        tf = '';
                        lf = '';
                      });
                      Navigator.of(ctx).pop();
                    })),
                    const SizedBox(width: 10),
                    Expanded(
                        child: Btn.primary('Apply', icon: 'Check', onTap: () {
                      setState(() {
                        tf = t;
                        lf = l;
                      });
                      Navigator.of(ctx).pop();
                    })),
                  ]),
                ])),
        title: 'Filters');
  }

  @override
  Widget build(BuildContext context) {
    final fk = jsonOf([tab, q, gf, tf, lf]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
    }
    page = keepPage(page);
    final key = jsonOf([fk, page]);
    want('dc', key, () async {
      setS(() => busy = true);
      try {
        final r = await Api.report('debtors-creditors', {'tab': tab, 'search': q, 'group': gf, 'type': tf, 'loc': lf, 'page': page, 'pageSize': 10});
        if (still('dc', key)) setS(() => data = r is List ? {'summary': {}, 'rows': r, 'total': r.length, 'page': 1, 'pages': 1} : more(data, asMap(r), 10));
      } finally {
        if (still('dc', key)) setS(() => busy = false);
      }
    });
    final groups = maps(db['parties']).map((p) => str(p['group'] ?? p['area']).trim()).where((g) => g.isNotEmpty).toSet().toList()..sort();
    final list = maps(data['rows']);
    final sm = asMap(data['summary']);
    final all = tab == 'all';
    double tot(String k, [String? side]) => sum(list.where((r) => side == null || str(r['side']).ifEmpty(tab) == side), (r) => n0(r[k]));
    double tv(M r) => n0(r['t'] ?? r['total']);
    final rc = n0(sm['recvCount']).toInt(), pc = n0(sm['payCount']).toInt();
    final pg = n0(data['page']).toInt().clamp(1, 1 << 30);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      CardGrid(cols: 4, children: [
        Stat(ic: 'ArrowDownLeft', k: 'Debtors · amount to receive', v: money(sm['recvTotal'] ?? 0), tone: 'bad', sub: '$rc parties'),
        Stat(ic: 'ArrowUpRight', k: 'Creditors · amount to pay', v: money(sm['payTotal'] ?? 0), sub: '$pc parties'),
      ]),
      const SizedBox(height: 14),
      AppCard(
        title: '${_DC[tab]![0]} – ${_DC[tab]![1].toLowerCase()}',
        action: phoneLayout ? null : Btn('Export Excel',
            icon: 'Download',
            onTap: () => csv(_DC[tab]![0].toLowerCase(), ['Code', 'Party', 'Type', 'Receive / pay', 'City / Outer', 'Area / category', 'Mobile', 'GST account', 'Cash account', 'Total'], [
                  for (final r in list)
                    () {
                      final p = r['p'] is Map ? asMap(r['p']) : r;
                      return [p['code'] ?? '', p['name'] ?? '', p['type'] ?? '', str(r['side']).ifEmpty(tab) == 'pay' ? 'To pay' : 'To receive', p['loc'] ?? 'City', p['group'] ?? p['area'] ?? '', p['mobile'] ?? '', r2(n0(r['g'])), r2(n0(r['c'])), r2(tv(r))];
                    }()
                ])),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: TabsBar(v: tab, c: (v) => setState(() => tab = v), o: [
                ['recv', 'Debtors ($rc)', 'ArrowDownLeft'],
                ['pay', 'Creditors ($pc)', 'ArrowUpRight'],
                ['all', 'All (${rc + pc})', 'Scale'],
              ])),
          const SizedBox(height: 10),
          // round 6 (phone): search, a filter icon (type, city / outer in a bottom sheet) and export on one line; no area / category dropdown
          if (phoneLayout)
            phoneSearchRow(search: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search party / code / mobile / area'), buttons: [
              sqBtn('Filter', 'Filters', _filters, badge: (tf.isEmpty ? 0 : 1) + (lf.isEmpty ? 0 : 1)),
              sqBtn('Download', 'Export Excel', () => _export(list, tv)),
            ])
          else
          Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
            SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search party / code / mobile / area', maxWidth: 260),
            SizedBox(
                width: 190,
                child: Fld(l: 'Type', ns: true, v: tf, c: (v) => setState(() => tf = v), o: const [
                  ['', 'Customers & suppliers'],
                  ['Customer', 'Customer'],
                  ['Supplier', 'Supplier']
                ])),
            SizedBox(
                width: 200,
                child: Fld(l: 'Area / category', v: gf, c: (v) => setState(() => gf = v), o: [
                  ['', 'All areas / categories'],
                  ...groups.map((g) => [g, g])
                ])),
            Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Seg(v: lf, c: (v) => setState(() => lf = v), o: const [
                  ['', 'City + Outer'],
                  ['City', 'City'],
                  ['Outer', 'Outer']
                ])),
          ]),
          Text(all ? 'Debtors (to receive) and creditors (to pay) in one list. Amounts to pay are shown in amber.' : '${_DC[tab]![1]}. A party moves to the other list automatically when its balance changes side.',
              style: ts(size: Z.fsXs, color: C.mu)),
          const SizedBox(height: 8),
          Tbl(
            loading: busy,
            empty: 'No ${_DC[tab]![0].toLowerCase()}',
            h: ['S No', 'Code', 'Party', 'Type', if (all) 'Receive / pay', 'City / Outer', 'Area / category', 'Mobile', 'GST account', 'Cash account', 'Total', ''],
            rows: [
              for (var i = 0; i < list.length; i++)
                () {
                  final r = list[i], p = r['p'] is Map ? asMap(r['p']) : r;
                  final pay = r['side'] == 'pay';
                  return [
                    '${(pg - 1) * 10 + i + 1}',
                    str(p['code']).ifEmpty('–'),
                    Who(str(p['name']), s: str(p['company'])),
                    str(p['type']).ifEmpty(tab == 'recv' ? 'Customer' : 'Supplier'),
                    if (all) toneTag(pay ? 'To pay' : 'To receive', pay ? 'warn' : 'ok'),
                    str(p['loc']).ifEmpty('City'),
                    str(p['group'] ?? p['area']).ifEmpty('–'),
                    str(p['mobile']).ifEmpty('–'),
                    money(r['g'] ?? 0),
                    money(r['c'] ?? 0),
                    Text('${all && pay ? '− ' : ''}${money(tv(r))}', style: ts(w: FontWeight.w700, color: all ? (pay ? C.warn : C.ok) : C.tx)),
                    Btn('Ledger / PDF', icon: 'BookMarked', sm: true, onTap: () => openPartyLedger(p['id'] ?? r['id'])),
                  ];
                }(),
            ],
            foot: all
                ? ['${n0(data['total']).toInt()} rows', '', '', '', '', '', '', '', 'To receive ${money(tot('t', 'recv'))}', 'To pay ${money(tot('t', 'pay'))}', 'Net ${money(r2(tot('t', 'recv') - tot('t', 'pay')))}', '']
                : ['${n0(data['total']).toInt()} parties', '', '', '', '', '', '', money(tot('g')), money(tot('c')), money(tot('t') == 0 ? tot('total') : tot('t')), ''],
          ),
          Pager(page: pg, pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p), noLen: true),
        ]),
      ),
    ]);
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
    String trio(dynamic l) => asList(l).map(money).join(' / ');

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
        Text(money(n0(r['out']) - n0(r['inp'])), style: ts(w: FontWeight.w700, color: n0(r['out']) - n0(r['inp']) > 0.005 ? C.bad : C.tx)),
      ]);
      taps.add(() => setState(() => open ? openM.remove(l) : openM.add(l)));
    }

    Widget detailOf(M r) => Padding(
          padding: const EdgeInsets.only(top: 14),
          child: AppCard(
            title: 'Orders & invoices with GST in ${r['l']}',
            action: Text('${maps(r['txns']).length} records', style: ts(size: 12, color: C.mu)),
            child: Tbl(
              empty: 'No GST orders or invoices recorded in ${r['l']}.',
              h: const ['Date', 'Order / Bill No', 'Type', 'Party', 'Taxable', 'CGST', 'SGST', 'IGST', 'Total GST'],
              rows: [
                for (final t in maps(r['txns']))
                  [
                    str(t['date']),
                    Text('${t['no']}${truthy(t['billNo']) ? ' · ${t['billNo']}' : ''}', style: ts(w: FontWeight.w600)),
                    toneTag(str(t['type']), t['type'] == 'Sale' ? 'ok' : t['type'] == 'Purchase' ? 'info' : 'warn'),
                    str(t['party']).ifEmpty('–'),
                    money(t['taxable']),
                    money(t['cgst']),
                    money(t['sgst']),
                    money(t['igst']),
                    Text(money(t['tax']), style: ts(w: FontWeight.w600)),
                  ]
              ],
              foot: maps(r['txns']).isEmpty
                  ? null
                  : () {
                      final tx = maps(r['txns']);
                      double s(String k) => sum(tx, (x) => n0(x[k]));
                      return ['Total in ${r['l']}', '', '', '', money(s('taxable')), money(s('cgst')), money(s('sgst')), money(s('igst')), money(s('tax'))];
                    }(),
            ),
          ),
        );
    final detail = [for (final r in rows.where((r) => openM.contains(str(r['l'])))) detailOf(r)];
    final phone = phoneLayout;

    void pdf() => openTablePdf('gst-summary-$y', [_coName(db), 'GST summary · FY $y'], ['Month', 'Collected (CGST / SGST / IGST)', 'Paid (CGST / SGST / IGST)', 'Collected', 'Paid', 'Net payable'],
        [for (final r in rows) [str(r['l']), trio(r['o']), trio(r['i']), money(r['out']), money(r['inp']), money(n0(r['out']) - n0(r['inp']))]],
        foot: ['Total', '–', '–', money(T('out')), money(T('inp')), money(net)], right: {1, 2, 3, 4, 5});

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
        SizedBox(width: 200, child: Fld(l: 'Financial year', ns: true, v: y, c: (v) => setState(() => y = v), o: fys.map((f) => [f, 'FY $f']).toList())),
        Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Btn('Export Excel',
                icon: 'Download',
                onTap: () => csv('gst-summary-$y', ['Month', 'Output CGST', 'Output SGST', 'Output IGST', 'Input CGST', 'Input SGST', 'Input IGST', 'Collected', 'Paid', 'Net payable'],
                    [for (final r in rows) [r['l'], ...asList(r['o']).map((x) => r2(n0(x))), ...asList(r['i']).map((x) => r2(n0(x))), r['out'], r['inp'], r2(n0(r['out']) - n0(r['inp']))]]))),
        Padding(padding: const EdgeInsets.only(bottom: 12), child: Btn.primary('Print', icon: 'Printer', onTap: pdf)),
      ]),
      CardGrid(cols: 3, children: [
        Stat(ic: 'IndianRupee', k: 'GST collected on sales', v: money(T('out')), sub: 'FY $y'),
        Stat(ic: 'Receipt', k: 'GST paid on purchases', v: money(T('inp')), sub: 'Input tax credit'),
        Stat(ic: 'Scale', k: 'Net GST payable', v: money(net), tone: net > 0 ? 'bad' : 'ok', sub: net < 0 ? 'Credit carried forward' : 'Collected − paid'),
      ]),
      const SizedBox(height: 14),
      AppCard(
        title: 'Month-wise GST',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // round 6 (phone): a tapped month opens its orders right under it, not at the end of the page
          if (phone && rows.isNotEmpty)
            for (var i = 0; i < rows.length; i++) ...[
              Tbl(h: const ['Month', 'Collected (CGST / SGST / IGST)', 'Paid (CGST / SGST / IGST)', 'Collected', 'Paid', 'Net payable'], rows: [tRows[i]], onRow: (_) => taps[i]?.call()),
              if (openM.contains(str(rows[i]['l']))) Padding(padding: const EdgeInsets.only(bottom: 14), child: detailOf(rows[i])),
            ]
          else
          Tbl(
            h: const ['Month', 'Collected (CGST / SGST / IGST)', 'Paid (CGST / SGST / IGST)', 'Collected', 'Paid', 'Net payable'],
            rows: tRows,
            onRow: (i) => taps[i]?.call(),
            empty: 'No GST in this year',
            foot: ['Total', '–', '–', money(T('out')), money(T('inp')), money(net)],
          ),
          const SizedBox(height: 6),
          Text('Tap any month to view date-wise orders and invoices with GST. Collected = GST on approved challans. Paid = GST on accepted purchases.', style: ts(size: Z.fsXs, color: C.mu)),
        ]),
      ),
      if (!phone) ...detail,
    ]);
  }
}
