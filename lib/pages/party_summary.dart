// Round 160: Party Summary – one party's overview, month-wise sales and purchases, and what was sold to it / bought
// from it (categories → products → challans / purchase invoices, newest first, more rows as you scroll). The From / To
// dates filter every tab; the Party Ledger button sits beside them.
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
import 'parties.dart' show openPartyLedger;

/// opens the Party Summary page of party [id] ([name] for the title when the app does not have the party yet)
Future<void> openPartySummary(dynamic id, {String? name}) {
  final db = store.db;
  final n = (name ?? '').trim().isNotEmpty ? name!.trim() : (db == null ? '' : str(partyById(db, id)?['name']));
  return openModal(
    (ctx) => PartySummary(id: id, name: n),
    title: n.isEmpty ? 'Party Summary' : 'Party Summary: $n',
    maxWidth: 1000,
    page: true,
  );
}

const _tabs = [
  ['sum', 'Summary'],
  ['sold', 'Sold'],
  ['bought', 'Purchased'],
];

/// one paged list (categories, products or documents) that adds the next page as you scroll
class Paged {
  String key = '';
  List<M> rows = [];
  int page = 0, pages = 1, total = 0;
  bool busy = false;
  M extra = {};
}

class PartySummary extends StatefulWidget {
  final dynamic id;
  final String name;
  const PartySummary({super.key, required this.id, this.name = ''});
  @override
  State<PartySummary> createState() => PartySummaryState();
}

class PartySummaryState extends State<PartySummary> with Refetch, StepBack {
  // round 164: the tab, the dates and the category / product picked on Sold and Purchased are back steps
  @override
  M stepSnap() => {'tab': tab, 'f': {...f}, 'cs': cat['sold'], 'cb': cat['bought'], 'ps': prod['sold'], 'pb': prod['bought']};
  @override
  void stepRestore(M s) {
    M? m(dynamic x) => x == null ? null : asMap(x);
    tab = str(s['tab']);
    f = Map<String, dynamic>.from(asMap(s['f']));
    cat['sold'] = m(s['cs']);
    cat['bought'] = m(s['cb']);
    prod['sold'] = m(s['ps']);
    prod['bought'] = m(s['pb']);
  }

  M f = {'from': '', 'to': ''};
  String tab = 'sum';
  // round 162: Overview open, Sales and Purchases closed at first; a tap on a heading opens / closes it
  final Map<String, bool> open = {'ov': true, 'sales': false, 'buys': false};
  M sum = {};
  bool busy = true;
  String err = '';
  // the drill-down of each side: the category and the product picked
  final Map<String, M?> cat = {'sold': null, 'bought': null}, prod = {'sold': null, 'bought': null};
  final Map<String, Paged> lists = {'sold': Paged(), 'bought': Paged()};
  static const _per = 20;

  String get pid => str(widget.id);
  M get params => {'party': pid, if (truthy(f['from'])) 'from': f['from'], if (truthy(f['to'])) 'to': f['to']};

  String _level(String side) => prod[side] != null ? 'docs' : cat[side] != null ? 'products' : 'categories';
  String _listKey(String side) => [side, _level(side), str(cat[side]?['id']), str(prod[side]?['pid']), f['from'], f['to']].join('|');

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
      final k = await pageKeeping(again ? {'rows': l.rows, 'page': l.page} : const {}, again ? l.page : page, _per, (p, s) => Api.api('/reports/party-summary/items', params: {
        ...params,
        'side': side == 'bought' ? 'purchased' : 'sold',
        'level': _level(side),
        if (cat[side] != null) 'cat': cat[side]!['id'],
        if (prod[side] != null) 'pid': prod[side]!['pid'],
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

  void _go(String side, {M? c, M? p, bool clearCat = false, bool clearProd = false}) {
    stepTo(() {
      if (clearCat) cat[side] = null;
      if (clearProd || clearCat) prod[side] = null;
      if (c != null) cat[side] = c;
      if (p != null) prod[side] = p;
    });
  }

  @override
  Widget build(BuildContext context) {
    want('sum', 'sum|$pid|${f['from']}|${f['to']}', () async {
      setS(() {
        busy = true;
        err = '';
      });
      try {
        final r = asMap(await Api.api('/reports/party-summary', params: params));
        setS(() => sum = r);
      } catch (e) {
        setS(() => err = e is ApiError ? e.message : 'Could not load the summary');
      } finally {
        setS(() => busy = false);
      }
    });
    if (tab != 'sum') want('list-$tab', _listKey(tab), () => _load(tab, 1));
    final p = asMap(sum['party']);
    final name = str(p['name']).ifEmpty(widget.name);
    final kind = str(p['type']);
    final phone = isPhone(context);
    return stepScope(Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // the party's name with the date range and the Party Ledger button beside it
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(10)),
                alignment: Alignment.center,
                child: Ic(kind == 'Supplier' ? 'Truck' : 'Users', size: 18, color: C.acIc),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name.ifEmpty('Party'), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: 16, w: FontWeight.w700)),
                    // round 162: code and Debtor / Creditor only – no mobile number or category
                    if ([p['code'], kind].any(truthy))
                      Text(
                        [str(p['code']), kind == 'Supplier' ? 'Creditor (supplier)' : kind.isEmpty ? '' : 'Debtor (customer)'].where((x) => x.isNotEmpty).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(size: Z.fsSm, color: C.mu),
                      ),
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
          children: [Btn('Party Ledger', icon: 'BookMarked', sm: true, tip: 'Open the party ledger', onTap: () => openPartyLedger(widget.id))],
        ),
        TabsBar(v: tab, c: (t) => stepTo(() => tab = t), o: _tabs),
        SizedBox(height: phone ? 8 : 12),
        if (tab == 'sum') _summary() else _side(tab),
      ],
    ));
  }

  // ───────── Summary ─────────
  Widget _summary() {
    if (busy && sum.isEmpty) return const Loader();
    if (err.isNotEmpty && sum.isEmpty) return Empty(t: 'Could not load', s: err);
    final o = asMap(sum['overview']);
    String d(dynamic x) => truthy(x) ? fmtD(x) : '–';
    final rows = <List<String>>[
      ['Last Sales Date', d(o['lastSale'])],
      ['Last Purchase Date', d(o['lastPurchase'])],
      ['Last Receipt Date', d(o['lastReceipt'])],
      ['Last Payment Date', d(o['lastPayment'])],
      ['Number of Sales Invoices', numStr(o['sales'])],
      ['Total Sales', money(o['salesAmount'])],
      if (n0(o['returns']) > 0) ['Sale Returns', '${numStr(o['returns'])} · ${money(o['returnsAmount'])}'],
      ['Number of Purchase Invoices', numStr(o['purchases'])],
      ['Total Purchases', money(o['purchaseAmount'])],
      ['Total Received', money(o['received'])],
      ['Total Paid', money(o['paid'])],
    ];
    final overview = _section(
      'ov',
      'Overview',
      'Info',
      null,
      Column(
        children: [
          for (var i = 0; i < rows.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(border: i == rows.length - 1 ? null : Border(bottom: BorderSide(color: C.bdCard))),
              child: Row(
                children: [
                  Expanded(child: Text(rows[i][0], style: ts(color: C.tx2))),
                  const SizedBox(width: 10),
                  Text(rows[i][1], style: ts(w: FontWeight.w700)),
                ],
              ),
            ),
        ],
      ),
    );
    // round 162: no "(month-wise)" in the heading; the total on the heading line (not a line of its own under the list)
    Widget months(String k, String title, String ic, List<M> l, String what) => _section(
      k,
      title,
      ic,
      money(l.fold<double>(0, (a, m) => a + n0(m['amount']))),
      l.isEmpty
          ? Padding(padding: const EdgeInsets.all(14), child: Text('No $what in these dates.', style: ts(color: C.mu)))
          : Column(
              children: [
                for (var i = 0; i < l.length; i++)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(border: i == l.length - 1 ? null : Border(bottom: BorderSide(color: C.bdCard))),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(str(l[i]['label']), style: ts(w: FontWeight.w600)),
                              Text('${numStr(l[i]['count'])} ${what == 'sales' ? 'invoice' : 'purchase'}${n0(l[i]['count']) == 1 ? '' : 's'}', style: ts(size: Z.fsSm, color: C.mu)),
                            ],
                          ),
                        ),
                        Text(money(l[i]['amount']), style: ts(w: FontWeight.w700)),
                      ],
                    ),
                  ),
              ],
            ),
    );
    final sales = months('sales', 'Sales', 'IndianRupee', maps(sum['salesMonths']), 'sales');
    final buys = months('buys', 'Purchases', 'ShoppingCart', maps(sum['purchaseMonths']), 'purchases');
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
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Expanded(child: sales), const SizedBox(width: 12), Expanded(child: buys)],
            ),
          ],
        );
      },
    );
  }

  /// round 162: a card whose heading (with its total on the same line) opens and closes it
  Widget _section(String k, String title, String ic, String? total, Widget child) {
    final on = open[k] ?? false;
    return Container(
      decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(14), boxShadow: C.sh),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            key: ValueKey('ps-$k'),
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
                  if (total != null) ...[
                    const SizedBox(width: 8),
                    Text(total, style: ts(size: Z.fs + 1, w: FontWeight.w800, color: C.acTx)),
                  ],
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

  // ───────── Sold / Purchased ─────────
  String _q(dynamic qty, dynamic unit) => '${numStr(qty)}${str(unit).isEmpty ? '' : ' ${str(unit).toLowerCase()}'}';

  Widget _side(String side) {
    final l = lists[side]!, level = _level(side), sold = side == 'sold';
    final c = cat[side], p = prod[side];
    final verb = sold ? 'Sold' : 'Purchased';
    // where you are: All categories › Laminate › 7857 SMT (each part goes back to it)
    Widget crumb(String t, VoidCallback? on) => on == null
        ? Text(t, style: ts(w: FontWeight.w700))
        : InkWell(
            mouseCursor: kClick,
            onTap: on,
            child: Text(t, style: ts(w: FontWeight.w600, color: C.acTx)),
          );
    final sep = Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Ic('ChevronRight', size: 13, color: C.mu));
    final trail = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 4,
      children: [
        crumb('All categories', level == 'categories' ? null : () => _go(side, clearCat: true)),
        if (c != null) ...[sep, crumb(str(c['name']), level == 'products' ? null : () => _go(side, clearProd: true))],
        if (p != null) ...[sep, crumb(str(p['name']), null)],
      ],
    );
    final head = Row(
      children: [
        if (level != 'categories')
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IconBtn('ArrowLeft', tip: 'Back', onTap: () => level == 'docs' ? _go(side, clearProd: true) : _go(side, clearCat: true)),
          ),
        Expanded(child: trail),
        if (level == 'categories' && l.total > 0)
          Btn('All products', icon: 'Package', sm: true, tip: 'Every product, all categories together', onTap: () => _go(side, c: {'id': '', 'name': 'All products'})),
      ],
    );
    final ex = l.extra;
    final info = level == 'docs'
        ? '${l.total} ${sold ? 'challan' : 'purchase invoice'}${l.total == 1 ? '' : 's'} · Total qty ${_q(ex['qty'], asMap(ex['product'])['unit'])}'
        : level == 'products'
        ? '${l.total} product${l.total == 1 ? '' : 's'} · Total qty ${numStr(ex['qty'])}'
        : '${l.total} categor${l.total == 1 ? 'y' : 'ies'} · Total qty ${numStr(ex['qty'])} · ${money(ex['amt'])}';
    Widget body;
    if (l.busy && l.rows.isEmpty) {
      body = const Loader();
    } else if (l.rows.isEmpty) {
      body = Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(child: Text(sold ? 'Nothing sold to this party in these dates.' : 'Nothing purchased from this party in these dates.', style: ts(color: C.mu))),
      );
    } else {
      final unit = asMap(ex['product'])['unit'];
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final r in l.rows)
            switch (level) {
              'categories' => _tile(
                  ic: 'Layers',
                  title: str(r['name']),
                  sub: '${numStr(r['products'])} product${n0(r['products']) == 1 ? '' : 's'} · Last ${verb.toLowerCase()}: ${fmtD(r['date'])}',
                  right: _q(r['qty'], r['unit']),
                  rightSub: 'Total Qty',
                  onTap: () => _go(side, c: {'id': r['id'], 'name': r['name']}),
                ),
              'products' => _tile(
                  ic: 'Package',
                  title: [str(r['name']), if (str(r['code']).isNotEmpty) '(${str(r['code'])})'].join(' '),
                  sub: 'Last ${verb.toLowerCase()}: ${fmtD(r['date'])} · Rate ${money(r['rate'])}${str(r['unit']).isEmpty ? '' : '/${str(r['unit']).toLowerCase()}'}',
                  right: _q(r['qty'], r['unit']),
                  rightSub: 'Total Qty',
                  onTap: () => _go(side, p: {'pid': r['pid'], 'name': r['name']}),
                ),
              _ => _tile(
                  ic: sold ? 'Receipt' : 'ShoppingCart',
                  title: [str(r['no']).ifEmpty('–'), if (str(r['billNo']).isNotEmpty) '· Bill ${str(r['billNo'])}'].join(' '),
                  sub: '$verb: ${fmtD(r['date'])} · Rate ${money(r['rate'])}${str(unit).isEmpty ? '' : '/${str(unit).toLowerCase()}'}',
                  right: _q(r['qty'], unit),
                  rightSub: 'Qty',
                  tag: str(r['bill']),
                  onTap: () => _openDoc(r),
                ),
            },
          MoreOnScroll(page: l.page, pages: l.pages, total: l.total, onPage: (pg) => _load(side, pg)),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        head,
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
                    const SizedBox(height: 2),
                    Text(sub, style: ts(size: Z.fsSm, color: C.mu)),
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
      openDetail('purchase', {'key': r['key'] ?? r['id'], 'no': r['no'], 'sup': r['sup'] ?? widget.id});
    } else {
      openChallanNo(r['no'], id: r['id'], party: widget.id);
    }
  }
}
