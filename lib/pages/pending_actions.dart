// Round 45: Pending Actions (opened from the bottom of the Dashboard). Two tabs, each with Export:
//   Negative Stock      – products whose stock is below zero (the whole stock, or one godown)
//   Incomplete Dealers  – customers and suppliers without a company name, GST number, phone number, email,
//                         date of birth or anniversary date (round 82); round 98: the company name no longer counts
//   round 165: a missing name, valid mobile number, City / Outside, Area / Category or address (email, birthday and
//   anniversary no longer count; parties without a GST number are checked too)
//   round 169: also no GST number with URP not ticked, no Account Name, and every Personal-category Debtor
//   round 170: no Personal-category party is listed at all (Debtors and Creditors alike)
//   Incomplete Products – round 98: products without an HSN code, name, selling price; round 111: sq.ft per piece for Sq.Ft products only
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
import 'parties.dart' show openPartyEdit;
import 'stock.dart' show openProductEdit;

/// round 54: open the Edit page of one Pending Actions row – Edit product for Negative stock, Edit party for an
/// Incomplete dealer. A user without the edit right gets the details page as before.
/// round 98: Incomplete products open the Edit product page too (the same page as Negative stock).
void openPendingEdit(String tab, M r, {VoidCallback? done}) async {
  // round 120: Edit product / Edit party load what they need themselves (not the whole book)
  final db = store.db!, me = ctl.me;
  if (tab == 'products') {
    final p = productsOf(db).where((x) => eqId(x['id'], r['id'])).firstOrNull;
    if (p != null && me != null && can(me, 'product', 'e')) return openProductEdit(p, done: done);
    openDetail('product', {...?p, ...r});
    return;
  }
  if (tab == 'stock') {
    final p = productsOf(db).where((x) => eqId(x['id'], r['id'])).firstOrNull;
    if (p != null && me != null && can(me, 'product', 'e')) return openProductEdit({...p, 'stock': r['qty']}, done: done);
    openDetail('product', {...?p, ...r, 'stock': r['qty']});
  } else {
    final p = partiesOf(db).where((x) => eqId(x['id'], r['id'])).firstOrNull;
    final sup = str((p ?? r)['type']) == 'Supplier';
    if (p != null && me != null && can(me, sup ? 'supplier' : 'customer', 'e')) return openPartyEdit(p, done: done);
    openDetail(sup ? 'creditor' : 'debtor', p ?? r);
  }
}

/// round 177: the rows on screen keep their order. A row the server no longer lists goes (it is complete now), the
/// others get their new details, and a row the server lists that is not on screen yet goes at the end.
/// round 182: [keepDone] (Incomplete Dealers) – a row that is complete now stays in its place too, marked complete
/// (`_done`), so no row on screen moves after a party is updated. It leaves when the page is opened again.
List<M> keepOrder(List<M>? onScreen, List<M> fresh, {bool keepDone = false}) {
  final byId = {for (final f in fresh) str(f['id']): f};
  final seen = <String>{};
  final out = <M>[];
  for (final o in onScreen ?? const <M>[]) {
    final id = str(o['id']);
    final f = byId[id];
    if (f != null && seen.add(id)) {
      out.add(f);
    } else if (f == null && keepDone && seen.add(id)) {
      out.add({...o, 'missing': const [], '_done': true});
    }
  }
  for (final f in fresh) {
    if (seen.add(str(f['id']))) out.add(f);
  }
  return out;
}

class PendingActionsPage extends StatefulWidget {
  final PageArgs a;
  const PendingActionsPage(this.a, {super.key});
  @override
  State<PendingActionsPage> createState() => _PendingActionsPageState();
}

class _PendingActionsPageState extends State<PendingActionsPage> with Refetch {
  late String tab = const ['dealers', 'products'].contains(str(widget.a.nav?['tab'])) ? str(widget.a.nav?['tab']) : 'stock';
  String q = '';
  bool busy = true;
  M counts = {};
  final Map<String, List<M>> lists = {};

  // round 113: the search text of each row is made once per list (it was made again for every row on every key press
  // and every rebuild), and the filtered list is kept until the list or the search changes
  final Map<String, List<String>> _hay = {};
  Object? _lastIn;
  String _lastQ = '';
  List<M> _lastOut = const [];
  List<M> get rows {
    final l = lists[tab] ?? const <M>[];
    final s = q.trim().toLowerCase();
    if (s.isEmpty) return l;
    if (identical(_lastIn, l) && _lastQ == s) return _lastOut;
    final hay = _hay[tab] != null && _hay[tab]!.length == l.length && identical(_lastIn, l)
        ? _hay[tab]!
        : (_hay[tab] = [
            for (final r in l)
              [r['name'], r['code'], r['company'], r['mobile'], r['category'], r['area'], r['hsn']].map((x) => str(x).toLowerCase()).join('\u0001'),
          ]);
    _lastIn = l;
    _lastQ = s;
    return _lastOut = [
      for (var i = 0; i < l.length; i++)
        if (hay[i].contains(s)) l[i],
    ];
  }

  String _qty(M r) => '${numStr(n0(r['qty']))} ${str(r['unit'])}'.trim();
  String _gd(M r) => maps(r['godowns']).map((g) => '${g['name']}: ${numStr(n0(g['qty']))}').join(', ');

  Future<void> export() async {
    final l = rows.where((r) => r['_done'] != true).toList(); // round 182: rows completed since the page opened are left out
    if (tab == 'products') {
      await csv(
        'incomplete-products',
        ['Code', 'Product', 'Category', 'HSN code', 'Selling price', 'Unit', 'Sq.ft per piece (Sq.Ft only)', 'Missing'],
        [
          for (final r in l)
            [
              str(r['code']),
              str(r['name']),
              str(r['category']),
              str(r['hsn']),
              r['sell'] == null ? '' : n0(r['sell']),
              str(r['unit']),
              isSqUnit(r['unit']) && n0(r['af']) > 0 ? n0(r['af']) : '',
              asList(r['missing']).map(str).join(', '),
            ],
        ],
      );
    } else if (tab == 'stock') {
      await csv(
        'negative-stock',
        ['Code', 'Product', 'Category', 'Stock', 'Unit', 'Godowns below zero'],
        [
          for (final r in l) [str(r['code']), str(r['name']), str(r['category']), n0(r['qty']), str(r['unit']), _gd(r)],
        ],
      );
    } else {
      await csv(
        'incomplete-dealers',
        ['Code', 'Name', 'Type', 'Mobile', 'City / Outside', 'Area / Category', 'Address', 'GST number', 'Account Name', 'Missing'], // round 165; round 169: + GST, Account Name
        [
          for (final r in l)
            [
              str(r['code']),
              str(r['name']),
              str(r['type']),
              str(r['mobile']),
              str(r['loc']),
              str(r['area']),
              str(r['address']),
              str(r['gst']).ifEmpty(truthy(r['urp']) ? 'URP' : ''),
              str(r['account']),
              asList(r['missing']).map(str).join(', '),
            ],
        ],
      );
    }
  }

  int reload = 0;

  static String _key(String t) => t == 'stock'
      ? 'negativeStock'
      : t == 'products'
      ? 'incompleteProducts'
      : 'incompleteDealers';

  // round 54: a tap opens the Edit product / Edit party page straight away (the details page only without edit rights)
  // round 148: after a save only that entry leaves the list (when it is complete now) – the list is not loaded again
  // from the top, so it does not jump and stays where it was; the whole list is fresh when the page is opened again
  void _open(M r) {
    final t = tab;
    openPendingEdit(t, r, done: () => _afterSave(t, r));
  }

  Future<void> _afterSave(String t, M r) async {
    try {
      final x = await Api.report('pending-actions', {'tab': t});
      if (x is! Map || !mounted) return;
      setS(() {
        counts = asMap(x['counts']);
        lists[t] = keepOrder(lists[t], maps(x[_key(t)]), keepDone: t == 'dealers');
        _hay.remove(t);
        _lastIn = null;
      });
    } catch (_) {
      // offline: take the saved entry off; it comes back on the next visit if it is still incomplete
      // round 182: Incomplete Dealers – the row stays in its place (the list does not move); it is checked on the next visit
      if (t != 'dealers') setS(() => lists[t] = [for (final o in lists[t] ?? const <M>[]) if (!eqId(o['id'], r['id'])) o]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final key = '$tab|$reload';
    want('pa', key, () async {
      // round 177: the book changes after every save (a dealer updated on its Edit page), and that reloaded the whole
      // list here: it went back to the server's order (most missing first) and the spinner replaced it, so the list
      // jumped. A list already on screen now keeps its order and its scroll position: only the rows that changed get
      // their new details, a row that is complete now goes, a new incomplete row is added at the end. The server's order
      // is used when the page is opened (or the tab is first shown).
      final t = tab, had = lists[t] != null;
      if (!had) setS(() => busy = true);
      try {
        final r = await Api.report('pending-actions', {'tab': t});
        if (r is Map) {
          setS(() {
            counts = asMap(r['counts']);
            lists[t] = had ? keepOrder(lists[t], maps(r[_key(t)]), keepDone: t == 'dealers') : maps(r[_key(t)]);
            _hay.remove(t);
            _lastIn = null;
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
        if (counts.isEmpty || counts.containsKey('incompleteProducts')) ['products', 'Incomplete Products (${n0(counts['incompleteProducts']).toInt()})'],
      ],
    );
    final note = tab == 'stock'
        ? 'Products whose stock has gone below zero. Check the challans and purchases of these products, or adjust the stock.'
        : tab == 'products'
        ? 'Products with a missing HSN code, product name, selling price, or (Sq.Ft products only) sq.ft per piece. Tap one to open it and fill in the details.'
        : 'Customers and suppliers with a missing name, valid mobile number, City / Outside, Area / Category, address, GST number (URP not ticked) or Account Name (Personal-category parties are not listed). Tap one to open it and fill in the details.'; // round 165; round 169; round 170
    final loading = busy && lists[tab] == null;
    String sellTx(M r) => r['sell'] == null || n0(r['sell']) <= 0 ? '–' : money(r['sell']);
    // round 111: the sq.ft column is only for Sq.Ft products (their sq.ft per piece); Pcs products show –
    String sqTx(M r) => isSqUnit(r['unit']) ? (n0(r['af']) > 0 ? numStr(n0(r['af'])) : '–') : '–';
    // round 113: the grid is only made on the desktop (on a phone it was built for every row and never shown)
    Widget table() => tab == 'products'
        ? Tbl(
            pageRows: true,
            loading: loading,
            empty: 'Every product has all details filled in',
            onRow: (i) => _open(l[i]),
            h: const ['Code', 'Product', 'Category', 'HSN code', 'Selling price', 'Unit', 'Sq.ft per piece (Sq.Ft only)', 'Missing'],
            rows: [
              for (final r in l)
                [
                  str(r['code']).ifEmpty('–'),
                  str(r['name']).ifEmpty('–'),
                  str(r['category']).ifEmpty('–'),
                  str(r['hsn']).ifEmpty('–'),
                  sellTx(r),
                  str(r['unit']).ifEmpty('–'),
                  sqTx(r),
                  Text(
                    r['_done'] == true ? 'Complete – nothing missing now' : asList(r['missing']).map(str).join(', '), // round 182
                    style: ts(size: 12.5, color: r['_done'] == true ? C.ok : C.bad, w: FontWeight.w600),
                  ),
                ],
            ],
          )
        : tab == 'stock'
        ? Tbl(
            pageRows: true, // round 66: page numbers on the desktop app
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
                  Text(
                    _qty(r),
                    style: ts(w: FontWeight.w700, color: C.bad),
                  ),
                  _gd(r).ifEmpty('–'),
                ],
            ],
          )
        : Tbl(
            pageRows: true, // round 66: page numbers on the desktop app
            loading: loading,
            empty: 'Every dealer has all details filled in',
            onRow: (i) => _open(l[i]),
            h: const ['Code', 'Name', 'Type', 'Mobile', 'City / Outside', 'Area / Category', 'Address', 'Missing'], // round 165
            rows: [
              for (final r in l)
                [
                  str(r['code']).ifEmpty('–'),
                  str(r['name']).ifEmpty('(no name)'),
                  str(r['type']),
                  str(r['mobile']).ifEmpty('–'),
                  str(r['loc']).ifEmpty('–'),
                  str(r['area']).ifEmpty('–'),
                  str(r['address']).ifEmpty('–'),
                  Text(
                    r['_done'] == true ? 'Complete – nothing missing now' : asList(r['missing']).map(str).join(', '), // round 182
                    style: ts(size: 12.5, color: r['_done'] == true ? C.ok : C.bad, w: FontWeight.w600),
                  ),
                ],
            ],
          );
    if (phone) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          phoneSearchRow(
            search: SearchIn(v: q, c: (v) => setState(() => q = v), ph: tab == 'dealers' ? 'Search dealer' : 'Search product'),
            buttons: [sqBtn('Download', 'Export', export)],
          ),
          HScroll(thin: true, child: tabs),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(note, style: ts(size: 12, color: C.mu)),
          ),
          if (loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (!loading && l.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text(
                  tab == 'stock'
                      ? 'No product has negative stock'
                      : tab == 'products'
                      ? 'Every product is complete'
                      : 'Every dealer is complete',
                  style: ts(color: C.mu),
                ),
              ),
            ),
          // round 113 (speed): hundreds of incomplete products were all drawn at once and the app hung while scrolling –
          // now the first 30 are drawn and the next ones as you scroll (GrowList)
          GrowList(
            key: ValueKey('pa-$tab-$q-$reload'),
            keep: true, // round 182: after a party is updated the rows already drawn stay (the list no longer jumps back to 30)
            count: l.length,
            item: (_, i) {
              final r = l[i];
              return InkWell(
                mouseCursor: kClick,
                onTap: () => _open(r),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: C.card,
                    border: Border.all(color: C.bdCard),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: tab == 'products'
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(str(r['name']).ifEmpty('(no name)'), style: ts(w: FontWeight.w700)),
                            Text(
                              [
                                str(r['code']),
                                str(r['category']),
                                if (str(r['hsn']).isNotEmpty) 'HSN ${r['hsn']}',
                                if (sellTx(r) != '–') sellTx(r),
                              ].where((x) => x.isNotEmpty).join(' · ').ifEmpty('No details'),
                              style: ts(size: 11.5, color: C.mu),
                            ),
                            Text(
                              'Missing: ${asList(r['missing']).map(str).join(', ')}',
                              style: ts(size: 12, color: C.bad, w: FontWeight.w600),
                            ),
                          ],
                        )
                      : tab == 'stock'
                      ? Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(str(r['name']), style: ts(w: FontWeight.w700)),
                                  Text([str(r['code']), str(r['category']), _gd(r)].where((x) => x.isNotEmpty).join(' · '), style: ts(size: 11.5, color: C.mu)),
                                ],
                              ),
                            ),
                            Text(
                              _qty(r),
                              style: ts(w: FontWeight.w700, color: C.bad),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${str(r['name'])} · ${str(r['type'])}', style: ts(w: FontWeight.w700)),
                            Text([str(r['mobile'])].where((x) => x.isNotEmpty).join(' · ').ifEmpty('No details'), style: ts(size: 11.5, color: C.mu)),
                            Text(
                              r['_done'] == true ? 'Complete – nothing missing now' : 'Missing: ${asList(r['missing']).map(str).join(', ')}', // round 182
                              style: ts(size: 12, color: r['_done'] == true ? C.ok : C.bad, w: FontWeight.w600),
                            ),
                          ],
                        ),
                ),
              );
            },
          ),
        ],
      );
    }
    return AppCard(
      title: 'Pending Actions',
      ic: 'AlertTriangle',
      action: Btn('Export', icon: 'Download', tip: 'Export this tab as a PDF', onTap: export),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              tabs,
              SizedBox(
                width: 280,
                child: SearchIn(v: q, c: (v) => setState(() => q = v), ph: tab == 'dealers' ? 'Search dealer' : 'Search product'),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(note, style: ts(size: 12.5, color: C.mu)),
          ),
          table(),
        ],
      ),
    );
  }
}
