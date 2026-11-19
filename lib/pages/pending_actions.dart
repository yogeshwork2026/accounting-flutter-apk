// Round 45: Pending Actions (opened from the bottom of the Dashboard). Two tabs, each with Export:
//   Negative Stock      – products whose stock is below zero (the whole stock, or one godown)
//   Incomplete Dealers  – customers and suppliers without a company name, GST number, phone number or email
// The lists come from GET /api/reports/pending-actions and are worked out from the same book as the Stock page.
import 'package:flutter/material.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'details.dart' show openDetail;

class PendingActionsPage extends StatefulWidget {
  final PageArgs a;
  const PendingActionsPage(this.a, {super.key});
  @override
  State<PendingActionsPage> createState() => _PendingActionsPageState();
}

class _PendingActionsPageState extends State<PendingActionsPage> with Refetch {
  late String tab = str(widget.a.nav?['tab']) == 'dealers' ? 'dealers' : 'stock';
  String q = '';
  bool busy = true;
  M counts = {};
  final Map<String, List<M>> lists = {};

  List<M> get rows {
    final l = lists[tab] ?? const <M>[];
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return l;
    return l.where((r) => [r['name'], r['code'], r['company'], r['mobile'], r['category'], r['area']].any((x) => str(x).toLowerCase().contains(s))).toList();
  }

  String _qty(M r) => '${numStr(n0(r['qty']))} ${str(r['unit'])}'.trim();
  String _gd(M r) => maps(r['godowns']).map((g) => '${g['name']}: ${numStr(n0(g['qty']))}').join(', ');

  Future<void> export() async {
    final l = rows;
    if (tab == 'stock') {
      await csv('negative-stock', ['Code', 'Product', 'Category', 'Stock', 'Unit', 'Godowns below zero'], [
        for (final r in l) [str(r['code']), str(r['name']), str(r['category']), n0(r['qty']), str(r['unit']), _gd(r)],
      ]);
    } else {
      await csv('incomplete-dealers', ['Code', 'Name', 'Type', 'Company', 'GST number', 'Phone', 'Email', 'Missing'], [
        for (final r in l) [str(r['code']), str(r['name']), str(r['type']), str(r['company']), str(r['gst']), str(r['mobile']), str(r['email']), asList(r['missing']).map(str).join(', ')],
      ]);
    }
  }

  void _open(M r) {
    if (tab == 'stock') {
      final p = productsOf(store.db!).where((x) => eqId(x['id'], r['id'])).firstOrNull;
      openDetail('product', {...?p, ...r, 'stock': r['qty']});
    } else {
      final p = partiesOf(store.db!).where((x) => eqId(x['id'], r['id'])).firstOrNull ?? r;
      openDetail(str(r['type']) == 'Supplier' ? 'creditor' : 'debtor', p);
    }
  }

  @override
  Widget build(BuildContext context) {
    final key = tab;
    want('pa', key, () async {
      setS(() => busy = true);
      try {
        final r = await Api.report('pending-actions', {'tab': tab});
        if (r is Map) {
          setS(() {
            counts = asMap(r['counts']);
            lists[tab] = maps(tab == 'stock' ? r['negativeStock'] : r['incompleteDealers']);
          });
        }
      } catch (e) {
        notify(e is ApiError ? e.message : 'Could not load pending actions');
      } finally {
        setS(() => busy = false);
      }
    });
    final phone = isPhone(context);
    final l = rows;
    final tabs = Seg(
      v: tab,
      c: (v) => setState(() {
        tab = v;
        q = '';
      }),
      o: [
        ['stock', 'Negative Stock (${n0(counts['negativeStock']).toInt()})'],
        ['dealers', 'Incomplete Dealers (${n0(counts['incompleteDealers']).toInt()})'],
      ],
    );
    final note = tab == 'stock'
        ? 'Products whose stock has gone below zero. Check the challans and purchases of these products, or adjust the stock.'
        : 'Customers and suppliers with a missing company name, GST number, phone number or email. Tap one to open it and fill in the details.';
    final loading = busy && lists[tab] == null;
    final table = tab == 'stock'
        ? Tbl(
            loading: loading,
            empty: 'No product has negative stock',
            onRow: (i) => _open(l[i]),
            h: const ['Code', 'Product', 'Category', 'Stock', 'Godowns below zero'],
            numCols: const {3},
            rows: [
              for (final r in l)
                [
                  str(r['code']).ifEmpty('–'),
                  str(r['name']),
                  str(r['category']).ifEmpty('–'),
                  Text(_qty(r), style: ts(w: FontWeight.w700, color: C.bad)),
                  _gd(r).ifEmpty('–'),
                ],
            ],
          )
        : Tbl(
            loading: loading,
            empty: 'Every dealer has a company name, GST number, phone number and email',
            onRow: (i) => _open(l[i]),
            h: const ['Code', 'Name', 'Type', 'Company', 'GST number', 'Phone', 'Email', 'Missing'],
            rows: [
              for (final r in l)
                [
                  str(r['code']).ifEmpty('–'),
                  str(r['name']),
                  str(r['type']),
                  str(r['company']).ifEmpty('–'),
                  str(r['gst']).ifEmpty('–'),
                  str(r['mobile']).ifEmpty('–'),
                  str(r['email']).ifEmpty('–'),
                  Text(asList(r['missing']).map(str).join(', '), style: ts(size: 12.5, color: C.bad, w: FontWeight.w600)),
                ],
            ],
          );
    if (phone) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        phoneSearchRow(
          search: SearchIn(v: q, c: (v) => setState(() => q = v), ph: tab == 'stock' ? 'Search product' : 'Search dealer'),
          buttons: [sqBtn('Download', 'Export', export)],
        ),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: tabs),
        Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(note, style: ts(size: 12, color: C.mu))),
        if (loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (!loading && l.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(tab == 'stock' ? 'No product has negative stock' : 'Every dealer is complete', style: ts(color: C.mu)))),
        for (final r in l)
          InkWell(
            onTap: () => _open(r),
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12)),
              child: tab == 'stock'
                  ? Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(str(r['name']), style: ts(w: FontWeight.w700)),
                          Text([str(r['code']), str(r['category']), _gd(r)].where((x) => x.isNotEmpty).join(' · '), style: ts(size: 11.5, color: C.mu)),
                        ]),
                      ),
                      Text(_qty(r), style: ts(w: FontWeight.w700, color: C.bad)),
                    ])
                  : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${str(r['name'])} · ${str(r['type'])}', style: ts(w: FontWeight.w700)),
                      Text([str(r['company']), str(r['mobile'])].where((x) => x.isNotEmpty).join(' · ').ifEmpty('No details'), style: ts(size: 11.5, color: C.mu)),
                      Text('Missing: ${asList(r['missing']).map(str).join(', ')}', style: ts(size: 12, color: C.bad, w: FontWeight.w600)),
                    ]),
            ),
          ),
      ]);
    }
    return AppCard(
      title: 'Pending Actions',
      ic: 'AlertTriangle',
      action: Btn('Export', icon: 'Download', tip: 'Export this tab as a PDF', onTap: export),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          tabs,
          SizedBox(width: 280, child: SearchIn(v: q, c: (v) => setState(() => q = v), ph: tab == 'stock' ? 'Search product' : 'Search dealer')),
        ]),
        Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: Text(note, style: ts(size: 12.5, color: C.mu))),
        table,
      ]),
    );
  }
}
