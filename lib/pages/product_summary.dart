// Round 163: Product Summary – one product's overview (stock, prices, details and its sales figures), month-wise sales
// and purchases with the rate of each month, the customers who bought it and the suppliers it was bought from (each
// once with the total qty → their challans / purchase invoices of this product). Newest first, more rows as you
// scroll; the From / To dates filter every tab.
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../app/ctl.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'details.dart' show openChallanNo, openDetail;
import 'party_summary.dart' show Paged, openPartySummary;
import 'stock.dart' show productMenu;
import 'product_ledger.dart' show openProductLedger;

/// opens the Product Summary page of product [id] ([name] for the title when the app does not have the product yet)
Future<void> openProductSummary(dynamic id, {String? name, M? row}) {
  final db = store.db;
  final n = (name ?? '').trim().isNotEmpty ? name!.trim() : (db == null ? '' : str(prod(db, id)['name']));
  return openModal(
    (ctx) => ProductSummary(id: id, name: n, row: row),
    title: n.isEmpty ? 'Product Summary' : 'Product Summary: $n',
    maxWidth: 1000,
    page: true,
  );
}

const _tabs = [
  ['sum', 'Summary'],
  ['customers', 'Customers'],
  ['suppliers', 'Suppliers'],
];

class ProductSummary extends StatefulWidget {
  final dynamic id;
  final String name;
  /// round 164: the product as the list showed it (its stock / cost), for the ⋮ menu
  final M? row;
  const ProductSummary({super.key, required this.id, this.name = '', this.row});
  @override
  State<ProductSummary> createState() => ProductSummaryState();
}

class ProductSummaryState extends State<ProductSummary> with Refetch, StepBack {
  // round 164: the tab, the dates and the customer / supplier picked are back steps (phone Back, Esc)
  @override
  M stepSnap() => {'tab': tab, 'f': {...f}, 'c': party['customers'], 's': party['suppliers']};
  @override
  void stepRestore(M s) {
    tab = str(s['tab']);
    f = Map<String, dynamic>.from(asMap(s['f']));
    party['customers'] = s['c'] == null ? null : asMap(s['c']);
    party['suppliers'] = s['s'] == null ? null : asMap(s['s']);
  }

  int _v = 0; // a save from the ⋮ menu loads the summary again

  M f = {'from': '', 'to': ''};
  String tab = 'sum';
  // Overview open, Sales and Purchases closed at first; a tap on a heading opens / closes it
  final Map<String, bool> open = {'ov': true, 'sales': false, 'buys': false};
  M sum = {};
  bool busy = true;
  String err = '';
  // the customer / supplier picked on each tab (then its challans / purchase invoices are shown)
  final Map<String, M?> party = {'customers': null, 'suppliers': null};
  final Map<String, Paged> lists = {'customers': Paged(), 'suppliers': Paged()};
  static const _per = 20;

  String get pid => str(widget.id);
  M get params => {'pid': pid, if (truthy(f['from'])) 'from': f['from'], if (truthy(f['to'])) 'to': f['to']};
  String _level(String side) => party[side] != null ? 'docs' : 'parties';
  String _listKey(String side) => [side, _level(side), str(party[side]?['id']), f['from'], f['to']].join('|');

  Future<void> _load(String side, int page) async {
    final l = lists[side]!, key = _listKey(side);
    if (l.busy && l.key == key && page > 1) return;
    // round 178: the same list loaded again after an edit or a save elsewhere: its rows stay on screen and every page
    // shown comes again in one go (the list keeps its length and scroll place; only changed rows change)
    final again = page <= 1 && l.key == key && l.rows.isNotEmpty && l.page >= 1;
    if (page <= 1 && !again) {
      l.key = key;
      l.rows = [];
      l.page = 0;
      l.pages = 1;
      l.total = 0;
      l.extra = {};
    }
    setS(() => l.busy = true);
    try {
      final k = await pageKeeping(again ? {'rows': l.rows, 'page': l.page} : const {}, again ? l.page : page, _per, (p, s) => Api.api('/reports/product-summary/items', params: {
        ...params,
        'side': side,
        'level': _level(side),
        if (party[side] != null) 'party': party[side]!['id'],
        'page': p,
        'pageSize': s,
      }), grows: true);
      final r = asMap(k.d);
      if (l.key != key) return; // the filter or the level changed meanwhile
      setS(() {
        l.rows = [...(page <= 1 || k.all ? const <M>[] : l.rows), ...maps(r['rows'])];
        l.page = n0(r['page']).toInt();
        l.pages = n0(r['pages']).toInt();
        l.total = n0(r['total']).toInt();
        l.extra = r;
      });
    } catch (e) {
      if (l.key == key && page <= 1) notify(e is ApiError ? e.message : 'Could not load the list');
    } finally {
      if (l.key == key) setS(() => l.busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    want('sum', 'sum|$pid|${f['from']}|${f['to']}|$_v', () async {
      setS(() {
        busy = true;
        err = '';
      });
      try {
        final r = asMap(await Api.api('/reports/product-summary', params: params));
        setS(() => sum = r);
      } catch (e) {
        setS(() => err = e is ApiError ? e.message : 'Could not load the summary');
      } finally {
        setS(() => busy = false);
      }
    });
    if (tab != 'sum') want('list-$tab', _listKey(tab), () => _load(tab, 1));
    final p = _prod;
    final phone = isPhone(context);
    return stepScope(Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // the product's name at the top, its code and category under it
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(10)),
                alignment: Alignment.center,
                child: Ic('Package', size: 18, color: C.acIc),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // round 164: the name only – the code, category … are in the Overview (each detail once)
                    Text(str(p['name']).ifEmpty(widget.name).ifEmpty('Product'), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: 16, w: FontWeight.w700)),
                  ],
                ),
              ),
            ],
          ),
        ),
        FilterBar(
          v: f,
          c: (v) => stepTo(() => f = {'from': str(v['from']), 'to': str(v['to'])}),
          compactDates: true,
          defaults: const {'from': '', 'to': ''},
          // round 165: the Product Ledger (every stock movement) beside the dates, and in the ⋮ menu
          children: [IconBtn('BookMarked', key: const ValueKey('psLedger'), tip: 'Product Ledger', box: Z.hIn, border: true, onTap: () => openProductLedger(widget.id, name: str(_prod['name']).ifEmpty(widget.name))), _menu()],
        ),
        TabsBar(v: tab, c: (t) => stepTo(() => tab = t), o: _tabs),
        SizedBox(height: phone ? 8 : 12),
        if (tab == 'sum') _summary() else _side(tab),
      ],
    ));
  }

  /// round 164: ⋮ beside the dates – Edit, Adjust Stock, Price, Share Stock, Delete
  Widget _menu() {
    final row = {...?widget.row, 'id': widget.id, 'name': str(_prod['name']).ifEmpty(widget.name)};
    // round 167: the stock / cost as the server has them NOW (the summary is loaded again after each save) – the row the
    // list opened this page with is old after an edit, and Edit must open with the saved values
    if (sum['overview'] is Map && str(f['to']).isEmpty) {
      final o = asMap(sum['overview']);
      if (o['stock'] != null) row['stock'] = o['stock'];
      if (o['avgCost'] != null) row['avgCost'] = o['avgCost'];
    }
    final items = [
      Btn('Product Ledger', icon: 'BookMarked', onTap: () => openProductLedger(widget.id, name: str(row['name']))),
      ...productMenu(
      row,
      changed: () => setS(() => _v++),
      deleted: () {
        if (mounted) Navigator.of(context).maybePop();
      },
    ),
    ];
    return Tooltip(
      message: 'More',
      child: Material(
        color: C.card,
        borderRadius: BorderRadius.circular(10),
        child: PopupMenuButton<int>(
          key: const ValueKey('psMore'),
          tooltip: '',
          position: PopupMenuPosition.under,
          constraints: const BoxConstraints(minWidth: 200),
          onSelected: (i) => items[i].onTap?.call(),
          itemBuilder: (_) => [
            for (var i = 0; i < items.length; i++)
              PopupMenuItem<int>(
                value: i,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Ic(items[i].icon ?? 'Circle', size: 16, color: items[i].label == 'Delete' ? C.bad : C.tx2),
                    const SizedBox(width: 10),
                    Text(items[i].label ?? '', style: ts(color: items[i].label == 'Delete' ? C.bad : null)),
                  ],
                ),
              ),
          ],
          child: Container(
            width: Z.hIn,
            height: Z.hIn,
            alignment: Alignment.center,
            decoration: BoxDecoration(border: Border.all(color: C.bdIn), borderRadius: BorderRadius.circular(10)),
            child: Ic('MoreVertical', size: 18, color: C.tx2),
          ),
        ),
      ),
    );
  }

  /// the product as the server sent it, else as the app has it
  M get _prod {
    final s = asMap(sum['product']);
    if (s.isNotEmpty) return s;
    final db = store.db;
    final p = db == null ? const <String, dynamic>{} : prod(db, widget.id);
    if (db == null || p.isEmpty) return {'name': widget.name};
    return {...p, 'cat': catName(db, p['cid'])};
  }

  String get _unit => str(_prod['unit']);
  String _q(dynamic qty) => '${numStr(qty)}${_unit.isEmpty ? '' : ' ${_unit.toLowerCase()}'}';

  // ───────── Summary ─────────
  Widget _rows(List<List<String>> rows) => Column(
    children: [
      for (var i = 0; i < rows.length; i++)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(border: i == rows.length - 1 ? null : Border(bottom: BorderSide(color: C.bdCard))),
          child: Row(
            children: [
              Expanded(child: Text(rows[i][0], style: ts(color: C.tx2))),
              const SizedBox(width: 10),
              Flexible(child: Text(rows[i][1], textAlign: TextAlign.right, style: ts(w: FontWeight.w700))),
            ],
          ),
        ),
    ],
  );

  Widget _summary() {
    if (busy && sum.isEmpty) return const Loader();
    if (err.isNotEmpty && sum.isEmpty) return Empty(t: 'Could not load', s: err);
    final o = asMap(sum['overview']), p = _prod, u = _unit;
    String d(dynamic x) => truthy(x) ? fmtD(x) : '–';
    String m(dynamic x) => n0(x) > 0 ? money(x) : '–';
    final st = n0(o['stock']), cp = n0(o['avgCost']);
    // round 164: one plain list, line by line – every detail once (the name is the page's heading)
    final lines = <List<String>>[
      ['Product Code', str(p['code']).ifEmpty('–')],
      ['Category', str(p['cat']).ifEmpty('–')],
      ['Unit', u.ifEmpty('–')],
      ['HSN', str(p['hsn']).ifEmpty('–')],
      ['GST', '${numStr(n0(p['gst'] ?? 18))}%'],
      ['In Stock', _q(st)],
      // round 165: the selling price as saved (it includes GST), and without the GST
      ['Selling Price (SP) incl. GST', m(p['sell'])],
      ['Selling Price (SP) excl. GST', n0(p['sell']) > 0 ? money(r2(n0(p['sell']) / (1 + n0(p['gst'] ?? 18) / 100))) : '–'],
      ['Cost Price (CP)', m(cp)],
      ['Stock Value', money(r2(st * cp))],
      if (n0(p['obQty']) > 0) ['Opening Stock', '${_q(p['obQty'])} @ ${money(p['obRate'])}'],
      ['Total Net Sales', money(o['netSales'])],
      ['Total Sale Qty', _q(o['salesQty'])],
      if (n0(o['returnQty']) > 0) ['Sale Returns', '${_q(o['returnQty'])} · ${money(o['returnAmt'])}'],
      ['No of Invoices', numStr(o['invoices'])],
      ['Last Sale Date', d(o['lastSale'])],
      ['Last Rate', m(o['lastRate'])],
      ['Min Rate', m(o['minRate'])],
      ['Max Rate', m(o['maxRate'])],
      ['Total Purchases', money(o['purchaseAmt'])],
      ['Total Purchase Qty', _q(o['purchaseQty'])],
      ['Last Purchase Date', d(o['lastPurchase'])],
      ['Last Purchase Rate', m(o['lastPurchaseRate'])],
    ];
    final overview = _section('ov', 'Overview', 'Info', null, _rows(lines));
    Widget months(String k, String title, String ic, List<M> l, bool sales) => _section(
      k,
      title,
      ic,
      money(l.fold<double>(0, (a, x) => a + n0(x['amount']))),
      l.isEmpty
          ? Padding(padding: const EdgeInsets.all(14), child: Text(sales ? 'No sales in these dates.' : 'No purchases in these dates.', style: ts(color: C.mu)))
          : Column(
              children: [
                for (final x in l.reversed)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.bdCard))),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(str(x['label']), style: ts(w: FontWeight.w600)),
                              Text(
                                '${_q(x['qty'])} · Rate ${money(x['rate'])}${_unit.isEmpty ? '' : '/${_unit.toLowerCase()}'} · ${numStr(x['count'])} ${sales ? 'invoice' : 'purchase'}${n0(x['count']) == 1 ? '' : 's'}',
                                style: ts(size: Z.fsSm, color: C.mu),
                              ),
                            ],
                          ),
                        ),
                        Text(money(x['amount']), style: ts(w: FontWeight.w700)),
                      ],
                    ),
                  ),
              ],
            ),
    );
    final sales = months('sales', 'Sales', 'IndianRupee', maps(sum['salesMonths']), true);
    final buys = months('buys', 'Purchase', 'ShoppingCart', maps(sum['purchaseMonths']), false);
    return LayoutBuilder(
      builder: (ctx, bc) {
        if (bc.maxWidth < 760) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [overview, const SizedBox(height: 12), sales, const SizedBox(height: 12), buys]);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            overview,
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: sales), const SizedBox(width: 12), Expanded(child: buys)]),
          ],
        );
      },
    );
  }

  /// a card whose heading (with its total on the same line) opens and closes it
  Widget _section(String k, String title, String ic, String? total, Widget child) {
    final on = open[k] ?? false;
    return Container(
      decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(14), boxShadow: C.sh),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: ValueKey('prs-$k'),
            mouseCursor: kClick,
            onTap: () => setState(() => open[k] = !on),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(8)),
                    alignment: Alignment.center,
                    child: Ic(ic, size: 14, color: C.acIc),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: Z.fs + 1.5, w: FontWeight.w600))),
                  if (total != null) ...[const SizedBox(width: 8), Text(total, style: ts(size: Z.fs + 1, w: FontWeight.w800, color: C.acTx))],
                  const SizedBox(width: 6),
                  Ic(on ? 'ChevronUp' : 'ChevronDown', size: 16, color: C.mu),
                ],
              ),
            ),
          ),
          if (on) ...[Container(height: 1, color: C.bdCard), child],
        ],
      ),
    );
  }

  // ───────── Customers / Suppliers ─────────
  Widget _side(String side) {
    final l = lists[side]!, level = _level(side), cust = side == 'customers', who = party[side];
    final ex = l.extra;
    final head = level == 'docs'
        ? Row(
            children: [
              IconBtn('ArrowLeft', tip: 'Back', onTap: () => stepTo(() => party[side] = null)),
              const SizedBox(width: 8),
              Expanded(child: Text(str(who?['name']), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w700))),
              if (truthy(who?['id']))
                Btn('Party Summary', icon: 'PieChart', sm: true, onTap: () => openPartySummary(who!['id'], name: str(who['name']))),
            ],
          )
        : null;
    final info = level == 'docs'
        ? '${l.total} ${cust ? 'challan' : 'purchase invoice'}${l.total == 1 ? '' : 's'} · Total qty ${_q(ex['qty'])}'
        : '${l.total} ${cust ? 'customer' : 'supplier'}${l.total == 1 ? '' : 's'} · Total qty ${_q(ex['qty'])}';
    Widget body;
    if (l.busy && l.rows.isEmpty) {
      body = const Loader();
    } else if (l.rows.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(child: Text(cust ? 'No customer bought this product in these dates.' : 'This product was not purchased in these dates.', style: ts(color: C.mu))),
      );
    } else {
      final u = _unit.isEmpty ? '' : '/${_unit.toLowerCase()}';
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final r in l.rows)
            level == 'docs'
                ? _tile(
                    ic: cust ? 'Receipt' : 'ShoppingCart',
                    title: [str(r['no']).ifEmpty('–'), if (str(r['billNo']).isNotEmpty) '· Bill ${str(r['billNo'])}', if (str(r['kind']) == 'return') '· Return'].join(' '),
                    sub: '${cust ? 'Sold' : 'Purchased'}: ${fmtD(r['date'])} · Rate ${money(r['rate'])}$u',
                    right: _q(r['qty']),
                    rightSub: 'Qty',
                    tag: str(r['bill']),
                    onTap: () => _openDoc(r),
                  )
                : _tile(
                    ic: cust ? 'Users' : 'Truck',
                    title: str(r['name']),
                    sub: [if (truthy(r['date'])) 'Last ${cust ? 'sold' : 'purchased'}: ${fmtD(r['date'])}', if (n0(r['rate']) > 0) 'Rate: ${money(r['rate'])}$u'].join(' · '),
                    right: _q(r['qty']),
                    rightSub: 'Total Qty',
                    onTap: () => stepTo(() => party[side] = {'id': r['id'], 'name': r['name']}),
                  ),
          MoreOnScroll(page: l.page, pages: l.pages, total: l.total, onPage: (pg) => _load(side, pg)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?head,
        if (l.total > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(info, style: ts(size: Z.fsSm, color: C.tx2, w: FontWeight.w600)),
          ),
        const SizedBox(height: 10),
        body,
      ],
    );
  }

  Widget _tile({required String ic, required String title, required String sub, required String right, required String rightSub, String tag = '', VoidCallback? onTap}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: C.bdCard)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        mouseCursor: kClick,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(9)),
                alignment: Alignment.center,
                child: Ic(ic, size: 16, color: C.acIc),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w700))),
                        if (tag.isNotEmpty) ...[const SizedBox(width: 6), billTag(tag)],
                      ],
                    ),
                    if (sub.isNotEmpty) ...[const SizedBox(height: 2), Text(sub, style: ts(size: Z.fsSm, color: C.mu))],
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(right, style: ts(w: FontWeight.w700)),
                  Text(rightSub, style: ts(size: 10.5, color: C.mu)),
                ],
              ),
              const SizedBox(width: 4),
              Ic('ChevronRight', size: 16, color: C.mu),
            ],
          ),
        ),
      ),
    ),
  );

  void _openDoc(M r) {
    if (str(r['kind']) == 'purchase') {
      openDetail('purchase', {'key': r['key'] ?? r['id'], 'no': r['no'], 'sup': r['sup']});
    } else {
      openChallanNo(r['no'], id: r['id'], party: party['customers']?['id']);
    }
  }
}
