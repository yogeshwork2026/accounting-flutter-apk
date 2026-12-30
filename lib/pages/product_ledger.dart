// Round 165: Product Ledger – the complete stock movement of one product: what came in (opening stock, purchases from
// a supplier, sale returns, stock added) and what went out (challans / sales to a customer, stock taken off), with the
// stock after each line. The Opening and Closing balance stay fixed above the list while it scrolls; All Time (default)
// or a Custom date range; newest first, more lines as you scroll.
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../app/ctl.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart' show pageKeeping;
import 'details.dart' show openChallanNo, openDetail;
import 'stock_journal.dart' show openStockJournal;

/// opens the Product Ledger of product [id]
Future<void> openProductLedger(dynamic id, {String? name}) {
  final db = store.db;
  final n = (name ?? '').trim().isNotEmpty ? name!.trim() : (db == null ? '' : str(prod(db, id)['name']));
  return openModal(
    (ctx) => ProductLedger(id: id, name: n),
    title: n.isEmpty ? 'Product Ledger' : 'Product Ledger: $n',
    maxWidth: 1000,
    page: true,
    ownScroll: true,
  );
}

class ProductLedger extends StatefulWidget {
  final dynamic id;
  final String name;
  const ProductLedger({super.key, required this.id, this.name = ''});
  @override
  State<ProductLedger> createState() => ProductLedgerState();
}

class ProductLedgerState extends State<ProductLedger> {
  String per = 'all', from = '', to = '';
  List<M> rows = [];
  M meta = {};
  int page = 0, pages = 1, total = 0;
  bool busy = false;
  String err = '', _key = '';
  static const _per = 20;

  String get _k => [widget.id, per, per == 'custom' ? from : '', per == 'custom' ? to : ''].join('|');

  @override
  void initState() {
    super.initState();
    _load(1);
    _dv = store.dataVersion;
    store.addListener(_onStore);
  }

  @override
  void dispose() {
    store.removeListener(_onStore);
    super.dispose();
  }

  /// round 178: an entry opened from the ledger and edited (or a save elsewhere) → the lines already shown load again in
  /// place: the same dates, the same lines, the same scroll place, with the new quantities and stock after each line
  int _dv = 0;
  void _onStore() {
    if (!mounted || store.dataVersion == _dv) return;
    _dv = store.dataVersion;
    if (rows.isNotEmpty && _k == _key) _load(1, again: true);
  }

  Future<void> _load(int pg, {bool again = false}) async {
    final key = _k;
    if (busy && key == _key && pg > 1) return;
    if (pg <= 1 && !again) {
      _key = key;
      rows = [];
      page = 0;
      pages = 1;
      total = 0;
    }
    setState(() {
      busy = true;
      err = '';
    });
    try {
      final k = await pageKeeping(again ? {'rows': rows, 'page': page} : const {}, again ? page : pg, _per, (p, s) => Api.api('/reports/product-ledger', params: {
        'pid': str(widget.id),
        if (per == 'custom' && from.isNotEmpty) 'from': from,
        if (per == 'custom' && to.isNotEmpty) 'to': to,
        'page': p,
        'pageSize': s,
        'order': 'asc', // round 167: oldest first, between the Opening and Closing rows
      }), grows: true, order: false); // the stock after each line follows the server's order
      final r = k.d;
      if (!mounted || key != _key) return;
      setState(() {
        rows = [...(pg <= 1 || k.all ? const <M>[] : rows), ...maps(r['rows'])];
        meta = r;
        page = n0(r['page']).toInt();
        pages = n0(r['pages']).toInt();
        total = n0(r['total']).toInt();
      });
    } catch (e) {
      if (mounted && key == _key) setState(() => err = e is ApiError ? e.message : 'Could not load the ledger');
    } finally {
      if (mounted && key == _key) setState(() => busy = false);
    }
  }

  void _set(VoidCallback f) {
    setState(f);
    if (_k != _key) _load(1);
  }

  String get _unit => str(asMap(meta['product'])['unit']).ifEmpty(str(store.db == null ? '' : prod(store.db!, widget.id)['unit']));
  String _q(dynamic v) => '${numStr(n0(v))}${_unit.isEmpty ? '' : ' ${_unit.toLowerCase()}'}';

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final name = str(asMap(meta['product'])['name']).ifEmpty(widget.name).ifEmpty('Product');
    // round 167: the Opening Balance is the first row (top) and the Closing Balance the last row (bottom) – both fixed,
    // only the entries between them scroll
    Widget bal(String k, String label, dynamic v, String sub) => Container(
          key: ValueKey('plb-$k'),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(color: C.acSoft, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              Ic(k == 'open' ? 'ArrowDownLeft' : 'ArrowUpRight', size: 17, color: C.acIc),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: ts(w: FontWeight.w700)),
                    if (sub.isNotEmpty) Text(sub, style: ts(size: 11.5, color: C.mu)),
                  ],
                ),
              ),
              Text(meta.isEmpty ? '…' : _q(v), style: ts(size: phone ? 15 : 17, w: FontWeight.w800, color: n0(v) < 0 ? C.bad : C.tx)),
            ],
          ),
        );
    String dmy(String d) => d.length >= 10 ? '${d.substring(8, 10)}/${d.substring(5, 7)}/${d.substring(0, 4)}' : '';
    final fromTxt = per == 'custom' && from.isNotEmpty ? 'as on ${dmy(from)}' : 'start';
    final toTxt = per == 'custom' && to.isNotEmpty ? 'as on ${dmy(to)}' : 'today';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // the product's name at the top
        Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(10)),
              alignment: Alignment.center,
              child: Ic('BookMarked', size: 18, color: C.acIc),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: 16, w: FontWeight.w700))),
          ],
        ),
        const SizedBox(height: 10),
        // All Time (default) or a Custom date range
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Seg(key: const ValueKey('plgPer'), v: per, c: (v) => _set(() => per = v), o: const [
              ['all', 'All Time'],
              ['custom', 'Custom'],
            ]),
            if (per == 'custom')
              Row(mainAxisSize: MainAxisSize.min, children: [
                DateBox(key: const ValueKey('plgFrom'), width: phone ? 130 : 145, v: from, clearable: true, max: to.isEmpty ? null : to, c: (v) => _set(() => from = v)),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text('to', style: ts(color: C.mu))),
                DateBox(key: const ValueKey('plgTo'), width: phone ? 130 : 145, v: to, clearable: true, min: from.isEmpty ? null : from, c: (v) => _set(() => to = v)),
              ]),
          ],
        ),
        const SizedBox(height: 10),
        if (meta.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('$total entr${total == 1 ? 'y' : 'ies'} · Received ${_q(meta['received'])} · Issued ${_q(meta['issued'])}', style: ts(size: Z.fsSm, color: C.tx2, w: FontWeight.w600)),
          ),
        bal('open', 'Opening Balance', meta['opening'], fromTxt),
        const SizedBox(height: 8),
        Expanded(child: _list()),
        const SizedBox(height: 6),
        Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewPaddingOf(context).bottom),
          child: bal('close', 'Closing Balance', meta['closing'], toTxt),
        ),
      ],
    );
  }

  Widget _list() {
    if (busy && rows.isEmpty) return const Loader();
    if (err.isNotEmpty && rows.isEmpty) return Empty(t: 'Could not load', s: err);
    if (rows.isEmpty) return Center(child: Text('No stock movement of this product in these dates.', style: ts(color: C.mu)));
    return ListView.builder(
      key: const ValueKey('plgList'),
      padding: EdgeInsets.zero,
      itemCount: rows.length + 1,
      itemBuilder: (_, i) => i == rows.length ? MoreOnScroll(page: page, pages: pages, total: total, onPage: _load) : _row(rows[i]),
    );
  }

  Widget _row(M r) {
    final inQ = n0(r['in']), outQ = n0(r['out']);
    final isIn = inQ > 0;
    final party = str(r['party']);
    final doc = r['doc'] is Map ? asMap(r['doc']) : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: C.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: C.bdCard)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: doc == null ? MouseCursor.defer : kClick,
          onTap: doc == null ? null : () => _open(doc, r),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                SizedBox(
                  width: 46,
                  child: Column(
                    children: [
                      Text(str(r['date']).length >= 10 ? str(r['date']).substring(8, 10) : '', style: ts(size: 17, w: FontWeight.w800)),
                      Text(_mon(str(r['date'])), style: ts(size: 10.5, color: C.mu, w: FontWeight.w600)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // round 167: the party is the main text, the entry type and number under it in smaller text
                      Text(party.isNotEmpty ? party : str(r['type']), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w700)),
                      Row(children: [
                        Flexible(
                          child: Text(
                            [if (party.isNotEmpty) str(r['type']), if (str(r['no']).isNotEmpty) str(r['no'])].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ts(size: Z.fsSm, color: C.tx2),
                          ),
                        ),
                        if (str(r['bill']).isNotEmpty && doc != null) ...[const SizedBox(width: 6), billTag(str(r['bill']))],
                      ]),
                      if (n0(r['rate']) > 0) Text('Rate ${money(r['rate'])}', style: ts(size: 11.5, color: C.mu)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(isIn ? '+ ${_q(inQ)}' : '− ${_q(outQ)}', style: ts(w: FontWeight.w800, color: isIn ? C.ok : C.bad)),
                    Text(isIn ? 'Received' : 'Issued', style: ts(size: 10.5, color: C.mu)),
                    Text('Stock ${_q(r['balance'])}', style: ts(size: 11.5, color: C.tx2, w: FontWeight.w600)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const _m = ['', 'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
  String _mon(String d) {
    if (d.length < 10) return '';
    final m = int.tryParse(d.substring(5, 7)) ?? 0;
    return "${m > 0 && m < 13 ? _m[m] : ''} '${d.substring(2, 4)}";
  }

  void _open(M doc, M r) {
    if (str(doc['kind']) == 'journal') {
      // round 169: a Stock Journal line – the journal itself
      Api.api('/stock-journals/${Uri.encodeComponent(str(doc['id']))}').then((j) {
        if (j is Map) openStockJournal(init: asMap(j));
      }).catchError((e) => notify(e is ApiError ? e.message : 'Could not open the stock journal', 'bad'));
      return;
    }
    if (str(doc['kind']) == 'purchase') {
      openDetail('purchase', {'key': doc['key'] ?? doc['id'], 'no': doc['no'], 'sup': doc['sup']});
    } else {
      openChallanNo(doc['no'], id: doc['id'], party: r['partyId']);
    }
  }
}
