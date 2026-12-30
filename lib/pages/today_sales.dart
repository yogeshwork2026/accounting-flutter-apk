// Round 170: Today's Sales – opened from the Dashboard card after Day Book.
// Round 173 (redesign): Category → Products → Bills → the challan.
//   • the categories sold in the dates, each with its total qty; collapsed at first
//   • tap a category: its products with the qty sold; tap a product: the bills it was sold in (party, qty, amount);
//     tap a bill: its challan opens
//   • every list comes from the server 10 at a time and the next 10 load as you scroll down (a month used to hang the
//     page: the server sent every product with every party and bill, and the app drew all of them at once)
//   • the figures at the top (qty, products, parties, amount, bills) always cover the whole period, not only the rows
//     loaded so far
// Date filters as on the Day Book: Single date, Date range, Month. Data: /api/reports/today-sales.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../app/ctl.dart' show store;
import '../ui/icons.dart' show Ic;
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'details.dart' show openChallanNo;

const _MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _PAGE = 10; // rows per load (categories, products of a category, bills of a product)
String _p2(int n) => n.toString().padLeft(2, '0');
int _lastDay(String y, String m) => DateTime(int.parse(y), int.parse(m) + 1, 0).day;
String _fmtLong(String d) {
  final t = DateTime.tryParse(d);
  return t == null ? d : DateFormat('EEE, d MMM y').format(t);
}

String _fmtDate(String d) {
  final t = DateTime.tryParse(d);
  return t == null ? d : DateFormat('d MMM y').format(t);
}

/// "15 pcs · 40 sq.ft" – pieces (every unit that is not sq.ft) and sq.ft are not added together
String salesQtyText(M d) {
  final pcs = n0(d['qtyPcs']), sqf = n0(d['qtySqft']);
  return [if (pcs != 0 || sqf == 0) '${numStr(r2(pcs))} pcs', if (sqf != 0) '${numStr(r2(sqf))} sq.ft'].join(' · ');
}

/// one list loaded 10 at a time (rows so far, the last page loaded, how many pages / rows there are)
///
/// round 174 (categories shown twice): the "load more" at the end of a list forgets that it has already asked for the
/// next page whenever the page redraws while that page is on its way, so a scroll asked for the SAME page again. Both
/// answers were added, so a whole page of categories (or products, or challans) came round a second time. Now:
///  • only the page right after the last one loaded is asked for, and only once at a time ([want]);
///  • a page is put in its own place (rows of the earlier pages, then this page), never added twice;
///  • a row that is already in the list (same category / product / challan) is never shown again.
class _Paged {
  final String Function(M) id;
  _Paged(this.id);
  List<M> rows = [];
  int page = 0, pages = 1, total = 0;
  int? loading; // the page on its way
  bool get busy => loading != null;
  bool get more => page < pages;

  /// may [p] be asked for now? (the next page, none other on its way)
  bool want(int p) => loading == null && (p <= 1 || (p == page + 1 && p <= pages));

  void take(M r, int asked) {
    final p = n0(r['page']).toInt();
    if (p != asked) return; // the server answered another page (past the end): nothing new
    final size = n0(r['pageSize']).toInt().clamp(1, 1000);
    final keep = p <= 1 ? <M>[] : rows.take((p - 1) * size).toList();
    final seen = {for (final x in keep) id(x)};
    rows = [...keep, for (final x in maps(r['rows'])) if (seen.add(id(x))) x];
    page = p;
    pages = n0(r['pages']).toInt().clamp(1, 1 << 30);
    total = n0(r['total']).toInt();
  }
}

class TodaySalesPage extends StatefulWidget {
  final PageArgs a;
  const TodaySalesPage(this.a, {super.key});
  @override
  State<TodaySalesPage> createState() => _TodaySalesPageState();
}

class _TodaySalesPageState extends State<TodaySalesPage> with Refetch {
  M? get nav => widget.a.nav;
  final t0 = today();
  // date | range | month (as the Day Book: Single date, Date range, and a month of a year)
  late String mode = const {'date', 'range', 'month'}.contains(str(nav?['mode'])) ? str(nav?['mode']) : 'date';
  late String one = str(nav?['date']).ifEmpty(t0);
  late M rng = {'from': '${t0.substring(0, 8)}01', 'to': t0};
  late String year = t0.substring(0, 4), month = t0.substring(5, 7);
  bool _modePicked = false;
  String q = '';
  bool busy = true;
  M sum = {}; // the figures of the whole period (and the month totals in Month view)
  final cats = _Paged((x) => str(x['id']));
  final prods = <String, _Paged>{}; // category id → its products
  final bills = <String, _Paged>{}; // 'category|product' → its bills
  final openCats = <String>{}, openProds = <String>{};
  int gen = 0; // a new filter: answers to the old one are dropped
  String _from = '', _to = '';

  M _args(int page, [M? more]) => {
        if (_from.isNotEmpty) 'from': _from,
        if (_to.isNotEmpty) 'to': _to,
        if (q.isNotEmpty) 'search': q,
        'page': page,
        'pageSize': _PAGE,
        ...?more,
      };

  /// one page of a list: asked only when it is the next one and nothing else of that list is on its way
  Future<void> _load(_Paged l, int page, M extra, [void Function(M)? first]) async {
    if (!l.want(page)) return;
    final g = gen;
    setS(() => l.loading = page);
    try {
      final r = await Api.report('today-sales', _args(page, extra));
      if (g != gen || r is! Map) return;
      setS(() {
        final m = Map<String, dynamic>.from(r);
        if (page <= 1) first?.call(m);
        l.take(m, page);
      });
    } finally {
      if (g == gen) setS(() => l.loading = null);
    }
  }

  Future<void> _loadCats(int page) async {
    final g = gen;
    await _load(cats, page, {if (mode == 'month') 'year': year}, (m) => sum = m);
    if (g == gen) setS(() => busy = false);
  }

  Future<void> _loadProds(String cat, int page) =>
      _load(prods.putIfAbsent(cat, () => _Paged((x) => str(x['pid']))), page, {'level': 'products', 'cat': cat});

  Future<void> _loadBills(String cat, String pid, int page) =>
      _load(bills.putIfAbsent('$cat|$pid', () => _Paged((x) => str(x['id']))), page, {'level': 'bills', 'cat': cat, 'pid': pid});

  String _fk = '', _sk = '';

  /// the sales change number; an older server without it: any change of the book (as before round 175)
  String _salesKey() => Api.salesRev.value ?? 'dv:${store.dataVersion}';
  void _onSalesRev() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    Api.salesRev.addListener(_onSalesRev);
  }

  @override
  void dispose() {
    Api.salesRev.removeListener(_onSalesRev);
    super.dispose();
  }

  /// load again from the first 10 categories. A new filter folds everything; a sale changed keeps what is open and
  /// loads those lists again (their first 10)
  Future<void> _restart(String from, String to, {required bool keepOpen}) async {
    gen++;
    final oc = keepOpen ? {...openCats} : <String>{}, op = keepOpen ? {...openProds} : <String>{};
    setS(() {
      _from = from;
      _to = to;
      if (!keepOpen) busy = true;
      if (!keepOpen) cats.rows = [];
      cats.page = 0;
      cats.loading = null;
      prods.clear();
      bills.clear();
      openCats
        ..clear()
        ..addAll(oc);
      openProds
        ..clear()
        ..addAll(op);
    });
    await _loadCats(1);
    for (final c in oc) {
      _loadProds(c, 1);
    }
    for (final k in op) {
      final i = k.indexOf('|');
      if (i > 0) _loadBills(k.substring(0, i), k.substring(i + 1), 1);
    }
  }

  void _toggleCat(String cat) => setState(() {
        if (openCats.remove(cat)) return;
        openCats.add(cat);
        if (prods[cat] == null) _loadProds(cat, 1);
      });

  void _toggleProd(String cat, String pid) => setState(() {
        final k = '$cat|$pid';
        if (openProds.remove(k)) return;
        openProds.add(k);
        if (bills[k] == null) _loadBills(cat, pid, 1);
      });

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final List<String> fr = mode == 'date'
        ? [one, one]
        : mode == 'range'
            ? [str(rng['from']), str(rng['to'])]
            : ['$year-$month-01', '$year-$month-${_p2(_lastDay(year, month))}'];
    // round 175: the server is asked only when (1) the page opens, (2) the dates / month / search change, or (3) a SALE
    // changed (Api.salesRev – this phone's own save, or another phone's, heard live). Before, the page started again on
    // every change anywhere in the app (a receipt, a payment, the 30-second check, the book loading in the background),
    // folding everything and showing the loader again. Opening a category / product or scrolling to the next 10 asks
    // once for those rows; they are kept until (2) or (3).
    final fk = jsonOf([fr[0], fr[1], q, mode == 'month' ? year : '']);
    final sk = _salesKey();
    if (fk != _fk) {
      _fk = fk;
      _sk = sk;
      scheduleMicrotask(() => _restart(fr[0], fr[1], keepOpen: false));
    } else if (sk != _sk) {
      final was = _sk;
      _sk = sk;
      // the first sales number heard (from this page's own answer) is not a change
      if (!(was.startsWith('dv:') && !sk.startsWith('dv:'))) scheduleMicrotask(() => _restart(fr[0], fr[1], keepOpen: true));
    }
    final label = mode == 'date'
        ? (one == t0 ? 'Today · ${_fmtLong(one)}' : _fmtLong(one))
        : mode == 'range'
            ? '${str(rng['from']).ifEmpty('…')} to ${str(rng['to']).ifEmpty('…')}'
            : '${_MON[int.parse(month) - 1]} $year';
    final months = {for (final m in maps(sum['months'])) str(m['month']): m};
    final loading = busy && sum.isEmpty;
    final rets = asMap(sum['returns']);

    Widget chip(String top, String bottom, {required bool on, required bool has, required VoidCallback tap, double w = 78}) => InkWell(
          mouseCursor: kClick,
          onTap: tap,
          borderRadius: BorderRadius.circular(9),
          child: Container(
            width: w,
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
            decoration: BoxDecoration(
              color: on ? C.ac : (has ? C.acSoft : C.card),
              border: Border.all(color: on ? C.ac : C.bd),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(top, style: ts(w: FontWeight.w700, color: on ? Colors.white : C.tx)),
              Text(bottom, style: ts(size: 10.5, color: on ? Colors.white70 : (has ? C.acTx : C.mu)), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
        );

    const modes = [
      ['date', 'Single date', 'Calendar'],
      ['range', 'Date range'],
      ['month', 'Month view'],
    ];
    List<Widget> filters(void Function(void Function()) up) => [
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
            Seg(
              v: mode,
              c: (v) => up(() {
                _modePicked = v != mode;
                mode = v;
              }),
              o: modes,
            ),
            if (mode == 'date')
              phone
                  ? SizedBox(width: double.infinity, child: Fld(l: 'Date', t: 'date', v: one, c: (v) => up(() => one = v.ifEmpty(t0))))
                  : DateBox(width: 150, v: one, autoFocus: _modePicked, c: (v) => up(() => one = v.ifEmpty(t0))),
            if (mode == 'range') ...[
              phone
                  ? SizedBox(width: 150, child: Fld(l: 'From', t: 'date', v: rng['from'], c: (v) => up(() => rng = {...rng, 'from': v})))
                  : DateBox(width: 140, v: str(rng['from']), autoFocus: _modePicked, c: (v) => up(() => rng = {...rng, 'from': v})),
              phone
                  ? SizedBox(width: 150, child: Fld(l: 'To', t: 'date', v: rng['to'], c: (v) => up(() => rng = {...rng, 'to': v})))
                  : DateBox(width: 140, v: str(rng['to']), c: (v) => up(() => rng = {...rng, 'to': v})),
            ],
            if (mode == 'month')
              SizedBox(
                width: 110,
                child: Combo(
                  ns: true,
                  v: year,
                  c: (y) => up(() => year = y),
                  o: [for (var y = int.parse(t0.substring(0, 4)); y >= 2024; y--) ['$y', '$y']],
                  ph: 'Year',
                ),
              ),
            if (!phone) SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Product, party or bill no', maxWidth: 280),
          ]),
          if (mode == 'month') ...[
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (var i = 0; i < 12; i++)
                () {
                  final k = _p2(i + 1), m = months['$year-$k'], n = n0(m?['bills']).toInt();
                  return chip(_MON[i], m == null ? '…' : (n > 0 ? money(m['amount']) : 'No sale'),
                      on: month == k, has: n > 0, w: phone ? 74 : 92, tap: () => up(() => month = k));
                }(),
            ]),
          ],
        ];

    // Export: every product of the period with its category (one call; the CSV is not drawn on the page)
    Future<void> exportX() async {
      final r = await Api.report('today-sales', {if (_from.isNotEmpty) 'from': _from, if (_to.isNotEmpty) 'to': _to, if (q.isNotEmpty) 'search': q, 'level': 'export'});
      if (r is! Map) return;
      await csv(
        'sales-${_from.ifEmpty('all')}-${_to.ifEmpty('all')}',
        ['Category', 'Product', 'Unit', 'Qty', 'Bills', 'Parties', 'Amount'],
        [for (final p in maps(r['rows'])) [p['catName'], p['name'], p['unit'], p['qty'], p['bills'], p['parties'], p['amount']]],
      );
    }

    // ── the three levels ──
    Widget more(_Paged l, void Function(int) next) => l.more
        ? MoreOnScroll(page: l.page, pages: l.pages, total: l.total, onPage: next)
        : const SizedBox.shrink();

    Widget billRow(M b) => InkWell(
          key: ValueKey('tsBill-${b['id']}'),
          mouseCursor: kClick,
          onTap: () => openChallanNo(b['no'], id: b['id'], party: b['party']),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
            child: Row(children: [
              Ic('Receipt', size: 15, color: C.acTx),
              const SizedBox(width: 8),
              // round 174: Challan date, Party name and the qty of this product in that challan
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(str(b['partyName']).ifEmpty('–'), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w600)),
                  Text('${_fmtDate(str(b['date']))} · ${str(b['no']).ifEmpty('–')}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 12, color: C.mu)),
                ]),
              ),
              const SizedBox(width: 8),
              Text('${numStr(b['qty'])} ${str(b['unit'])}'.trim(), style: ts(w: FontWeight.w700, color: C.acTx)),
              const SizedBox(width: 2),
              Ic('ChevronRight', size: 15, color: C.mu),
            ]),
          ),
        );

    Widget productRow(String cat, M p) {
      final pid = str(p['pid']), k = '$cat|$pid', open = openProds.contains(k), l = bills[k];
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          key: ValueKey('tsProd-$pid'),
          mouseCursor: kClick,
          onTap: () => _toggleProd(cat, pid),
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(str(p['name']), style: ts(w: FontWeight.w600)),
                  Text('${n0(p['bills']).toInt()} ${n0(p['bills']) == 1 ? 'bill' : 'bills'} · ${money(p['amount'])}', style: ts(size: 12, color: C.mu)),
                ]),
              ),
              const SizedBox(width: 8),
              Text('${numStr(p['qty'])} ${str(p['unit'])}'.trim(), style: ts(w: FontWeight.w700, color: C.acTx)),
              const SizedBox(width: 4),
              Ic(open ? 'ChevronUp' : 'ChevronDown', size: 15, color: C.mu),
            ]),
          ),
        ),
        if (open)
          Container(
            margin: const EdgeInsets.only(left: 10, bottom: 6),
            padding: const EdgeInsets.only(left: 8),
            decoration: BoxDecoration(border: Border(left: BorderSide(color: C.ac.withValues(alpha: .35), width: 2))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (l == null || (l.busy && l.rows.isEmpty))
                const Padding(padding: EdgeInsets.all(10), child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))))
              else ...[
                for (final b in l.rows) billRow(b),
                more(l, (n) => _loadBills(cat, pid, n)),
              ],
            ]),
          ),
      ]);
    }

    Widget catRow(M c) {
      final id = str(c['id']), open = openCats.contains(id), l = prods[id];
      final n = n0(c['products']).toInt();
      return Container(
        key: ValueKey('tsCat-$id'),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(color: C.card, border: Border.all(color: open ? C.ac : C.bdCard), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(
            mouseCursor: kClick,
            borderRadius: BorderRadius.circular(12),
            onTap: () => _toggleCat(id),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(str(c['name']), style: ts(w: FontWeight.w700, size: 14)),
                    const SizedBox(height: 2),
                    Text('$n ${n == 1 ? 'product' : 'products'} · ${money(c['amount'])}', style: ts(size: 12, color: C.mu)),
                  ]),
                ),
                const SizedBox(width: 8),
                Text(salesQtyText(c), style: ts(w: FontWeight.w700, size: 14, color: C.acTx)),
                const SizedBox(width: 4),
                Ic(open ? 'ChevronUp' : 'ChevronDown', size: 16, color: C.mu),
              ]),
            ),
          ),
          if (open)
            Container(
              decoration: BoxDecoration(border: Border(top: BorderSide(color: C.bd))),
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (l == null || (l.busy && l.rows.isEmpty))
                  const Padding(padding: EdgeInsets.all(12), child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))))
                else ...[
                  for (final p in l.rows) productRow(id, p),
                  more(l, (n) => _loadProds(id, n)),
                ],
              ]),
            ),
        ]),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (phone)
        phoneSearchRow(
          search: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Product, party or bill no'),
          buttons: [
            sqBtn(
              'Filter',
              'Filters',
              () => openModal(
                (ctx) => StatefulBuilder(
                  builder: (ctx, ss) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                    ...filters((f) {
                      setState(f);
                      ss(() {});
                    }),
                    const SizedBox(height: 16),
                    Btn.primary('Done', icon: 'Check', onTap: () => Navigator.of(ctx).pop()),
                  ]),
                ),
                title: 'Sales filters',
              ),
              badge: mode != 'date' || one != t0 ? 1 : 0,
            ),
            sqBtn('Download', 'Export', exportX),
          ],
        )
      else
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: filters(setState))),
            const SizedBox(width: 12),
            Btn('Export', icon: 'Download', onTap: exportX),
          ]),
        ),
      // round 173: the date once, with the total qty sold on its right
      Padding(
        padding: const EdgeInsets.only(top: 10, bottom: 2),
        child: Row(key: const ValueKey('tsDateRow'), children: [
          Expanded(child: Text(label, style: ts(w: FontWeight.w700, size: 14))),
          const SizedBox(width: 8),
          Text(loading ? '…' : 'Qty ${salesQtyText(sum)}', key: const ValueKey('tsQty'), style: ts(w: FontWeight.w800, size: 15, color: C.acTx)),
        ]),
      ),
      const SizedBox(height: 8),
      // round 173: Products before Parties
      StatStrip([
        Stat(loading: loading, ic: 'Package', k: 'Products', v: '${n0(sum['products']).toInt()}', sub: '${n0(sum['total']).toInt()} categories'),
        Stat(loading: loading, ic: 'Users', k: 'Parties', v: '${n0(sum['parties']).toInt()}', sub: 'Customers who bought'),
        Stat(loading: loading, ic: 'IndianRupee', k: 'Sales amount', v: money(sum['amount'] ?? 0), sub: '${n0(sum['bills']).toInt()} bills · incl. GST'),
        if (n0(rets['count']) > 0)
          Stat(loading: loading, ic: 'RotateCcw', k: 'Sale returns', v: money(rets['amount']), sub: '${n0(rets['count']).toInt()} returns · not in the figures above'),
      ]),
      const SizedBox(height: 14),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${cats.total} ${cats.total == 1 ? 'category' : 'categories'} · tap a category for its products, a product for its bills, a bill to open it',
              style: ts(color: C.mu)),
          const SizedBox(height: 10),
          if (busy && cats.rows.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
          else if (cats.rows.isEmpty)
            Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(q.isEmpty ? 'No sale in this period' : 'No sale matches "$q"', style: ts(color: C.mu))))
          else ...[
            for (final c in cats.rows) catRow(c),
            if (cats.page > 0) MoreOnScroll(page: cats.page, pages: cats.pages, total: cats.total, onPage: _loadCats),
          ],
        ]),
      ),
    ]);
  }
}
