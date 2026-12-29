// Round 170: Today's Sales – opened from the Dashboard card after Day Book.
// Every product sold in the dates (approved challans and sales without challan), its quantity and amount, and the
// parties that bought it with their bills (tap a bill to open it). Date filters as on the Day Book: Single date,
// Date range, Month. Data comes from /api/reports/today-sales; sale returns are shown apart, not as sold.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/icons.dart' show Ic;
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'details.dart' show openChallanNo;

const _MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _p2(int n) => n.toString().padLeft(2, '0');
int _lastDay(String y, String m) => DateTime(int.parse(y), int.parse(m) + 1, 0).day;
String _fmtLong(String d) {
  final t = DateTime.tryParse(d);
  return t == null ? d : DateFormat('EEE, d MMM y').format(t);
}

/// "15 pcs · 40 sq.ft" – pieces (every unit that is not sq.ft) and sq.ft are not added together
String salesQtyText(M d) {
  final pcs = n0(d['qtyPcs']), sqf = n0(d['qtySqft']);
  return [if (pcs != 0 || sqf == 0) '${numStr(r2(pcs))} pcs', if (sqf != 0) '${numStr(r2(sqf))} sq.ft'].join(' · ');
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
  M data = {};
  final shut = <String>{}; // products whose parties are folded away (all open at first)

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final List<String> fr = mode == 'date'
        ? [one, one]
        : mode == 'range'
            ? [str(rng['from']), str(rng['to'])]
            : ['$year-$month-01', '$year-$month-${_p2(_lastDay(year, month))}'];
    final from = fr[0], to = fr[1];
    final key = jsonOf([from, to, q, mode == 'month' ? year : '']);
    want('sales', key, () async {
      setS(() => busy = true);
      try {
        final r = await Api.report('today-sales', {
          if (from.isNotEmpty) 'from': from,
          if (to.isNotEmpty) 'to': to,
          if (mode == 'month') 'year': year,
          if (q.isNotEmpty) 'search': q,
        });
        if (still('sales', key) && r is Map) setS(() => data = Map<String, dynamic>.from(r));
      } finally {
        if (still('sales', key)) setS(() => busy = false);
      }
    });
    final label = mode == 'date'
        ? (one == t0 ? 'Today · ${_fmtLong(one)}' : _fmtLong(one))
        : mode == 'range'
            ? '${str(rng['from']).ifEmpty('…')} to ${str(rng['to']).ifEmpty('…')}'
            : '${_MON[int.parse(month) - 1]} $year';
    final rows = maps(data['rows']);
    final months = {for (final m in maps(data['months'])) str(m['month']): m};
    final loading = busy && data.isEmpty;
    final rets = asMap(data['returns']);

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

    void exportX() => csv(
          'sales-${from.ifEmpty('all')}-${to.ifEmpty('all')}',
          ['Product', 'Category', 'Unit', 'Party', 'Bills', 'Qty', 'Amount'],
          [
            for (final r in rows)
              for (final p in maps(r['parties']))
                [r['name'], r['cat'], r['unit'], p['name'], maps(p['docs']).map((d) => d['no']).join(', '), p['qty'], p['amount']],
          ],
        );

    Widget product(M r) {
      final id = str(r['pid']).ifEmpty(str(r['name']));
      final folded = shut.contains(id);
      final unit = str(r['unit']);
      final ps = maps(r['parties']);
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(
            mouseCursor: kClick,
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => folded ? shut.remove(id) : shut.add(id)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(str(r['name']), style: ts(w: FontWeight.w700, size: 14)),
                    const SizedBox(height: 2),
                    Text(
                      [if (str(r['cat']).isNotEmpty) str(r['cat']), '${ps.length} ${ps.length == 1 ? 'party' : 'parties'}', '${n0(r['bills']).toInt()} ${n0(r['bills']) == 1 ? 'bill' : 'bills'}'].join(' · '),
                      style: ts(size: 12, color: C.mu),
                    ),
                  ]),
                ),
                const SizedBox(width: 8),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('${numStr(r['qty'])} $unit'.trim(), style: ts(w: FontWeight.w700, size: 14, color: C.acTx)),
                  Text(money(r['amount']), style: ts(size: 12, color: C.mu)),
                ]),
                const SizedBox(width: 4),
                Ic(folded ? 'ChevronDown' : 'ChevronUp', size: 16, color: C.mu),
              ]),
            ),
          ),
          if (!folded)
            Container(
              decoration: BoxDecoration(border: Border(top: BorderSide(color: C.bd))),
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final p in ps)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(str(p['name']), style: ts(w: FontWeight.w600)),
                          const SizedBox(height: 3),
                          Wrap(spacing: 6, runSpacing: 4, children: [
                            for (final d in maps(p['docs']))
                              InkWell(
                                mouseCursor: kClick,
                                onTap: () => openChallanNo(d['no'], id: d['id'], party: p['id']),
                                child: Tag('${str(d['no']).ifEmpty('–')}${mode == 'date' ? '' : ' · ${str(d['date'])}'}${maps(p['docs']).length > 1 ? ' · ${numStr(d['qty'])}' : ''}', icon: 'Receipt'),
                              ),
                          ]),
                        ]),
                      ),
                      const SizedBox(width: 8),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Text('${numStr(p['qty'])} $unit'.trim(), style: ts(w: FontWeight.w600)),
                        Text(money(p['amount']), style: ts(size: 12, color: C.mu)),
                      ]),
                    ]),
                  ),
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
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: filters(setState))),
              const SizedBox(width: 12),
              Btn('Export', icon: 'Download', onTap: exportX),
            ]),
          ]),
        ),
      // the phone shows the period it is on (the filters are in a sheet)
      if (phone) Padding(padding: const EdgeInsets.only(top: 2, bottom: 4), child: Text(label, style: ts(w: FontWeight.w700, size: 14))),
      const SizedBox(height: 10),
      StatStrip([
        Stat(loading: loading, ic: 'IndianRupee', k: 'Sales amount', v: money(data['amount'] ?? 0), sub: '${n0(data['bills']).toInt()} bills · incl. GST'),
        Stat(loading: loading, ic: 'Package', k: 'Quantity sold', v: salesQtyText(data), sub: '${n0(data['products']).toInt()} products'),
        Stat(loading: loading, ic: 'Users', k: 'Parties', v: '${n0(data['parties']).toInt()}', sub: 'Customers who bought'),
        if (n0(rets['count']) > 0)
          Stat(loading: loading, ic: 'RotateCcw', k: 'Sale returns', v: money(rets['amount']), sub: '${n0(rets['count']).toInt()} returns · not in the figures above'),
      ]),
      const SizedBox(height: 14),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(label, style: ts(w: FontWeight.w700, size: 14)),
            Text('${rows.length} ${rows.length == 1 ? 'product' : 'products'} · tap a product to fold its parties, a bill to open it', style: ts(color: C.mu)),
          ]),
          const SizedBox(height: 10),
          if (busy && rows.isEmpty)
            const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
          else if (rows.isEmpty)
            Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(q.isEmpty ? 'No sale in this period' : 'No sale matches "$q"', style: ts(color: C.mu))))
          else
            for (final r in rows) product(r),
        ]),
      ),
    ]);
  }
}
