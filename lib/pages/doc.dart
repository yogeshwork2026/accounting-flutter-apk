// Port of the Quotation / Challan form (pages.jsx: BillChoice, Totals, QtyRate, RateHints, Doc, Convert, Quotations).
// The first thing asked is the bill type: Tax challan (pakka) or Cash challan (kachcha). It decides numbering, tax,
// ledger accounts and reports. A line is entered as { pid, gd, uu, uq, rm, rv, gst } and stored in the product's base unit.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/store.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'challans.dart' show shortMsg;
import 'details.dart';
import 'common.dart';
import 'parties.dart' show PartyForm, saveParty;
import 'print.dart';

String gdName(M db, dynamic id) => str(godowns(db).where((g) => eqId(g['id'], id)).firstOrNull?['name'] ?? id);

/// round 11 (speed): the product options are built once per book (and stock) and reused, instead of on every key press;
/// category names come from one map and the stock from the one-pass index
final List<(Object?, Object?, Object?, bool, int, List<List<dynamic>>)> _poCache = [];
List<List<dynamic>> prodOpts(M db, bool stock) {
  final pl = db['products'], cl = db['cats'], si = stock ? stockIndex(db) : null, n = asList(pl).length;
  for (final x in _poCache) {
    if (identical(x.$1, pl) && identical(x.$2, cl) && identical(x.$3, si) && x.$4 == stock && x.$5 == n) return x.$6;
  }
  final names = <String, String>{};
  String cn(dynamic id) => names.putIfAbsent(str(id), () => catName(db, id));
  final out = productsOf(db)
      .map((p) => [
            p['id'],
            p['name'],
            [cn(p['cid']), p['unit'], if (stock) () { final (q, u) = pieceQty(p, si![str(p['id'])] ?? 0); return 'stock ${numStr(q)}${u != str(p['unit']) ? ' $u' : ''}'; }(), if (truthy(p['hsn'])) 'HSN ${p['hsn']}'].where(truthy).map(str).join(' · ')
          ])
      .toList();
  _poCache.insert(0, (pl, cl, si, stock, n, out));
  if (_poCache.length > 4) _poCache.removeLast();
  return out;
}

/// round 11 (speed): top category of every product, built once per book; [prodOptsIn] filters the options on it
final List<(Object?, Object?, int, Map<String, String>)> _topCache = [];
String prodTop(M db, dynamic pid) {
  final pl = db['products'], cl = db['cats'], n = asList(pl).length;
  Map<String, String>? m;
  for (final x in _topCache) {
    if (identical(x.$1, pl) && identical(x.$2, cl) && x.$3 == n) m = x.$4;
  }
  if (m == null) {
    final parent = {for (final c in catsOf(db)) str(c['id']): str(c['parent'])};
    String top(String id) => parent.containsKey(id) ? (parent[id]!.isNotEmpty && parent[id] != 'null' ? parent[id]! : id) : '';
    m = {for (final p in productsOf(db)) str(p['id']): top(str(p['cid']))};
    _topCache.insert(0, (pl, cl, n, m));
    if (_topCache.length > 2) _topCache.removeLast();
  }
  return m[str(pid)] ?? '';
}

/// round 12: the product dropdown asks the server for 5 products at a time, also inside a category (its sub-categories
/// included; backend round 13 – an older backend gives that category's own products)
String prodRemote(String cat) {
  if (cat.isEmpty) return 'products';
  final k = 'products@$cat';
  remoteSources[k] ??= (q, page) => Api.products.list({'search': q, 'page': page, 'pageSize': 5, 'category': cat});
  return k;
}

final List<(List<List<dynamic>>, String, List<List<dynamic>>)> _inCache = [];
List<List<dynamic>> prodOptsIn(M db, bool stock, String cat) {
  final all = prodOpts(db, stock);
  if (cat.isEmpty) return all;
  for (final x in _inCache) {
    if (identical(x.$1, all) && x.$2 == cat) return x.$3;
  }
  final out = all.where((o) => prodTop(db, o[0]) == cat).toList();
  _inCache.insert(0, (all, cat, out));
  if (_inCache.length > 6) _inCache.removeLast();
  return out;
}

List<List<dynamic>> partyOpts(M db, [String? type]) => partiesOf(db)
    .where((p) => type == 'Supplier' ? p['type'] == 'Supplier' : p['type'] != 'Supplier')
    .map((p) => [p['id'], p['name'], [p['code'], p['mobile'], p['group'], p['loc']].where(truthy).map(str).join(' · ')])
    .toList();

M blankLine(M db) => {'pid': '', 'gd': myGd(db), 'uu': '', 'uq': '', 'rm': 'u', 'rv': '', 'gst': ''};

double _fac(M p, dynamic uu) => n0((unitsOf(p).where((u) => u[0] == uu).firstOrNull ?? const [null, 1])[1]).toDouble().ifZero(1);

extension on double {
  double ifZero(double o) => this == 0 ? o : this;
}

/// changing the unit or the "rate per" keeps the same quantity and price, shown in the new unit
M relLine(M db, M l, String k, String v) {
  if (!truthy(l['pid']) || (k != 'uu' && k != 'rm')) return {...l, k: v};
  final p = prod(db, l['pid']), cur = lineVals(p, l), n = {...l, k: v}, f = _fac(p, n['uu']);
  return {
    ...n,
    'uq': str(l['uq']).isEmpty ? '' : numRaw(r4(n0(cur['qty']) / f)),
    'rv': str(l['rv']).isEmpty ? '' : numRaw(r4(n['rm'] == 's' && sqPer(p) != 0 ? n0(cur['rate']) / sqPer(p) : n0(cur['rate']) * f)),
  };
}

/// Tax Challan / Cash Challan picker
class BillChoice extends StatelessWidget {
  final String v;
  final void Function(String) c;
  const BillChoice({super.key, required this.v, required this.c});
  Widget _opt(String k, String title, String sub, String ic) {
    final on = v == k;
    final bd = on ? (k == 'GST' ? C.info : C.warn) : C.bdIn;
    final bg = on ? (k == 'GST' ? C.infoBg : C.warnBg) : C.card;
    return Hover(
      builder: (h) => GestureDetector(
        onTap: () => c(k),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: bg, border: Border.all(color: h && !on ? C.acIc : bd, width: 1.5), borderRadius: BorderRadius.circular(10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [Ic(ic, size: 15, color: C.tx), const SizedBox(width: 6), Text(title, style: ts(w: FontWeight.w600))]),
              const SizedBox(height: 2),
              Text(sub, style: ts(size: Z.fsXs, color: C.mu)),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: 'Bill type', style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2)),
                TextSpan(text: ' *', style: ts(size: Z.fsSm, color: C.bad)),
              ]))),
          LayoutBuilder(builder: (ctx, cons) {
            final a = _opt('GST', 'Tax Challan', 'GST added on rates · shows in GST reports', 'FileText');
            final b = _opt('CASH', 'Cash Challan', 'No tax · tracked separately', 'Banknote');
            if (cons.maxWidth < 520) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 8), b]);
            return Row(children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]);
          }),
        ]),
      );
}

Widget docTotals(Calc k, String bill, bool inter, [bool inc = false]) => Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Totals([
          // round 11: say how the rates were typed
          if (bill == 'GST') ['Rates', inc ? 'Inclusive of GST' : 'Exclusive of GST'],
          // round 16: the delivery charge is part of the taxable value (GST is worked out on it too)
          if (k.dlv > 0) ...[
            ['Products', money(r2(k.taxable - k.dlv))],
            ['Delivery charge', money(k.dlv)],
          ],
          [bill == 'GST' ? 'Taxable value' : 'Sub total', money(k.taxable)],
          if (bill == 'GST' && !inter) ...[
            ['CGST', money(k.cgst)],
            ['SGST', money(k.sgst)]
          ],
          if (bill == 'GST' && inter) ['IGST', money(k.igst)],
          ['Total', money(k.total), true],
        ]),
      ),
    );

/// round 11: Inclusive / Exclusive GST choice of a Tax challan (default Inclusive). The GST % of each line comes from
/// the product (Products & Stock), so there is no GST % field on the line any more.
/// round 10: [lockInc] – a new challan is always Inclusive; the Exclusive choice is shown greyed out
Widget gstIncChoice(bool inc, void Function(bool) c, {bool lockInc = false}) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('GST on rates', style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2)),
        Seg(v: inc ? 'inc' : 'exc', c: (v) => c(v == 'inc'), off: lockInc ? const {'exc'} : const {}, offTip: 'Challans and sales are entered with GST-inclusive rates', o: const [
          ['inc', 'Inclusive GST', 'CheckCircle'],
          ['exc', 'Exclusive GST', 'Plus'],
        ]),
        Text(inc ? 'The rate you type already has GST in it. The total is qty × rate.' : 'GST is added on top of the rate you type.', style: ts(size: Z.fsXs, color: C.mu)),
      ]),
    );

/// round 11: the line's GST % shown read-only (it is taken from the product)
Widget gstInfo(M l, {bool inc = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('GST', style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2), maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 5),
        Container(
          height: Z.hIn,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.bd)),
          child: FittedBox(child: Text('${numStr(n0(l['gst']))}% ${inc ? 'incl.' : 'extra'}', style: ts(w: FontWeight.w600, color: C.tx2))),
        ),
      ]),
    );

/// unit / qty / rate / GST fields of one line
/// round 5: a "Rate per" choice (per unit or per sq.ft) shows when the product has sq.ft per unit; [row] lays Qty, Rate and GST % out on one line (phone sheet)
List<Widget> qtyRate(M db, M l, void Function(String k, String v) set, {required bool gst, double? room, Widget? rateHint, bool row = false, Widget? tail, bool inc = false, bool rateOptional = false}) {
  final p = prod(db, l['pid']), us = unitsOf(p), sq = sqPer(p), v = truthy(l['pid']) ? lineVals(p, l) : {'qty': 0}, f = _fac(p, l['uu']);
  // round 8: sq.ft product with a piece size – quantity in pieces, rate per sq.ft, amount = pieces × sq.ft per piece × rate
  final pcs = truthy(l['pid']) && sqPcs(p), af = n0(p['af']).toDouble(), pcN = str(p['alt']);
  final qh = pcs
      ? [if (str(l['uq']).isNotEmpty) '= ${numStr(v['qty'])} sq.ft' else '1 $pcN = ${numStr(af)} sq.ft', if (room != null) 'available ${numStr(r2(room / af))} $pcN'].join(' · ')
      // round 11: no sq.ft for a product kept in pieces (only an older line priced per sq.ft still shows it)
      : [if (f != 1) '${numStr(v['qty'])} ${p['unit']}', if (sq != 0 && !isSqUnit(p['unit']) && l['rm'] == 's' && str(l['uq']).isNotEmpty) '${numStr(r2(n0(v['qty']) * sq))} sq.ft', if (room != null) 'available ${numStr(room)} ${p['unit']}'].join(' · ');
  final uName = str(l['uu']).ifEmpty(str(p['unit']).ifEmpty('unit'));
  final perSq = l['rm'] == 's' && sq != 0;
  final rv = n0(l['rv']);
  // round 7: a product kept in sq.ft has no "Per Sq.Ft / Per sq.ft" choice – its rate is already per sq.ft
  final sqUnit = pcs || isSqUnit(p['unit']) && isSqUnit(str(l['uu']).ifEmpty(str(p['unit'])));
  // round 10: under the rate it says what the rate is for – "per sq.ft" for a sq.ft product, "per piece" for a piece product
  final hasRv = str(l['rv']).isNotEmpty;
  final rh = !truthy(l['pid'])
      ? null
      : sqUnit || perSq
          ? ['per sq.ft', if (pcs && hasRv) '1 $pcN = ${money(r2(rv * af))}', if (!pcs && perSq && hasRv) '= ${money(r2(rv * sq * f))} per $uName'].join(' · ')
          : null; // round 11: a product kept in pieces needs no "per piece" note under the rate
  final unit = us.length > 1 && !pcs
      ? Fld(l: 'Unit', ns: true, v: l['uu'], c: (x) => set('uu', x), o: us.map((u) => [u[0], n0(u[1]) == 1 ? u[0] : '${u[0]} (${numStr(u[1])} ${p['unit']})']).toList())
      : null;
  // round 10: the "Rate per" choice is fixed at per piece (read-only); a new line always starts per piece
  // round 11: shown only for an older line priced per sq.ft; products kept in pieces have no sq.ft choice
  final per = sq != 0 && !isSqUnit(p['unit']) && perSq
      ? Fld(l: 'Rate per', ns: true, dis: true, v: perSq ? 's' : 'u', c: (x) => set('rm', x), o: [
          ['u', 'Per $uName'],
          ['s', 'Per sq.ft']
        ])
      : null;
  final qty = Fld(l: pcs ? (row ? 'Qty ($pcN)' : 'Qty ($pcN · ${numStr(af)} sq.ft)') : 'Qty${truthy(l['pid']) && us.length == 1 ? ' (${p['unit']})' : ''}', t: 'number', req: true, v: l['uq'], c: (x) => set('uq', x), hint: qh.isEmpty ? null : qh);
  final incTx = inc ? 'incl. GST' : 'excl. GST';
  final rate = Fld(l: row ? '${perSq || sqUnit ? 'Rate/sq.ft' : 'Rate'}${gst ? ' (${inc ? 'incl.' : 'excl.'})' : ''}' : gst ? 'Rate ($incTx)${perSq || sqUnit ? ' /sq.ft' : ''}' : 'Rate${perSq || sqUnit ? ' /sq.ft' : ''}', t: 'number', req: !rateOptional, v: l['rv'], c: (x) => set('rv', x), ph: rateOptional ? 'Optional' : null,
      // round 14: a challan can be saved without a rate; the admin adds it when approving
      hint: rh ?? (rateOptional && str(l['rv']).isEmpty ? 'Optional · admin adds it on approval' : null));
  // round 11: no GST % input – the product's GST % is used and shown read-only
  final g = gst ? gstInfo(l, inc: inc) : null;
  if (row) {
    return [
      if (unit != null || per != null)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (unit != null) Expanded(child: unit),
          if (unit != null && per != null) const SizedBox(width: 10),
          if (per != null) Expanded(child: per),
        ]),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 4, child: qty),
        const SizedBox(width: 8),
        Expanded(flex: 4, child: rate),
        if (g != null) ...[const SizedBox(width: 8), Expanded(flex: 3, child: g)],
        if (tail != null) ...[const SizedBox(width: 8), Expanded(flex: 4, child: tail)],
      ]),
    ];
  }
  return [
    if (unit != null) SizedBox(width: 170, child: unit),
    SizedBox(width: 150, child: qty),
    if (per != null) SizedBox(width: 140, child: per),
    SizedBox(width: 160, child: rate),
    if (g != null) SizedBox(width: 110, child: g),
  ];
}

/// clickable rates under the rate field: selling price, last rate given to this customer, last purchase rate, average cost
/// round 11: [mul] = 1 + GST% when the rates are typed including GST (the hints are rates before GST)
Widget rateHints(M db, dynamic pid, dynamic party, void Function(double r) use, {double mul = 1}) {
  final p = prod(db, pid);
  final H = <List<dynamic>>[
    ['Selling', n0(p['sell']) > 0 ? n0(p['sell']) : null],
    ['Last to this party', truthy(party) ? lastSale(db, party, pid) : null],
    ['Last purchase', lastBuy(db, pid)],
    ['Avg cost', avg(db, pid) != 0 ? avg(db, pid) : null],
  ].where((h) => h[1] != null).map((h) => [h[0], mul == 1 ? h[1] : r2(n0(h[1]) * mul)]).toList();
  if (H.isEmpty) return const SizedBox();
  return Wrap(spacing: 12, runSpacing: 2, children: [
    for (final h in H)
      Tooltip(
        message: 'Use ${money(h[1])}',
        child: InkWell(
          onTap: () => use(n0(h[1])),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '${h[0]} ', style: ts(size: Z.fsXs, color: C.acTx)),
            TextSpan(text: money(h[1]), style: ts(size: Z.fsXs, color: C.acTx, w: FontWeight.w700)),
          ])),
        ),
      ),
  ]);
}

M madeBy(M? me) => {'by': str(me?['name']), 'byId': me?['id'] ?? ''};

_DocFormState? _devForm;
final _devTick = ValueNotifier(0);

/// development only (screenshots): fill the open form's Add products sheet with [n] products, the last without a rate
void devFillSheet({int n = 3, bool exclusive = false}) {
  final h = _devForm;
  if (h == null || !h.mounted) return;
  final d = h.db, cu = partiesOf(d).where((p) => p['type'] != 'Supplier').first;
  final ps = productsOf(d).where((p) => stockQtyFast(d, p['id']) > 20).take(n).toList();
  h.devSet('GST', str(cu['id']), exclusive ? false : null);
  if (exclusive) return;
  h.editLine(null);
  Future.delayed(const Duration(milliseconds: 600), () {
    for (var k = 0; k < ps.length; k++) {
      if (k > 0) h.addRow();
      final i = h.items.length - 1;
      h.pick(i, str(ps[k]['id']));
      h.setL(i, 'uq', '${(k + 1) * 2}');
      if (k == ps.length - 1) h.setL(i, 'rv', '');
    }
    _devTick.value++;
  });
}

/// development only (round 15): add 3 products, save the sheet, then reopen it from the 2nd added line
void devReopenSheet() {
  devFillSheet();
  Future.delayed(const Duration(milliseconds: 2500), () {
    _devSheet?.done();
    Future.delayed(const Duration(milliseconds: 1200), () {
      final h = _devForm;
      if (h != null && h.mounted) h.editLine(1);
    });
  });
}

_LineSheetState? _devSheet;

/// development only (round 16): a Tax challan with two products and a delivery charge of 500 (desktop form)
void devDelivery({bool save = false}) {
  final h = _devForm;
  if (h == null || !h.mounted) return;
  final d = h.db, cu = partiesOf(d).where((p) => p['type'] != 'Supplier').first;
  final ps = productsOf(d).where((p) => stockQtyFast(d, p['id']) > 20 && n0(p['gst']) > 0).take(2).toList();
  h.devSet('GST', str(cu['id']), null);
  for (var k = 0; k < ps.length; k++) {
    if (k > 0) h.addLine();
    h.pick(k, str(ps[k]['id']));
    h.setL(k, 'uq', '2');
  }
  h.devDlv('500');
  if (save) Future.delayed(const Duration(milliseconds: 600), h.save);
}

/// development only: a Sale without challan with one product, saved through the real form
void devSaveSale() {
  final h = _devForm;
  if (h == null || !h.mounted) return;
  final d = h.db, cu = partiesOf(d).where((p) => p['type'] != 'Supplier').toList()[3];
  final p = productsOf(d).where((p) => stockQtyFast(d, p['id']) > 20).toList()[2];
  h.devSet('GST', str(cu['id']), null);
  final i = h.items.length - 1;
  h.pick(i, str(p['id']));
  h.setL(i, 'uq', '3');
  Future.delayed(const Duration(milliseconds: 500), h.save);
}

/// open the quotation / challan / sale form as a full page. Returns when it closes.
Future<void> openDoc(String kind, {M? init}) {
  final okEdit = init != null && init['status'] == 'Approved' && kind != 'quote';
  final title = kind == 'quote'
      ? 'New Quotation'
      : kind == 'sale'
          ? (init != null ? 'Edit sale ${init['no']}${okEdit ? ' (approved)' : ''}' : 'Sale without challan')
          : init != null
              ? 'Edit challan ${init['no']}${okEdit ? ' (approved)' : ''}'
              : 'New Challan';
  return openModal((ctx) => DocForm(kind: kind, init: init), title: title, page: true, wide: true);
}

/// New quotation / challan / sale without challan, or (init) editing a challan.
/// A manager's challan stays Pending until the admin approves it. The admin can edit an approved challan: its own stock
/// and receivable are left out while editing; on save its sale entries are replaced, never added twice.
class DocForm extends StatefulWidget {
  final String kind; // quote | challan | sale
  final M? init;
  const DocForm({super.key, required this.kind, this.init});
  @override
  State<DocForm> createState() => _DocFormState();
}

class _DocFormState extends State<DocForm> {
  M get db0 => store.db!;
  M? get init => widget.init;
  String get kind => widget.kind;
  bool get okEdit => init != null && init!['status'] == 'Approved' && kind != 'quote';
  bool get kc => kind != 'quote';
  // round 11 (speed): the book without this challan is made once per book version, not on every read
  M? _dbE;
  Object? _dbBase;
  M get db {
    if (!okEdit) return db0;
    if (_dbE == null || !identical(_dbBase, db0)) {
      _dbBase = db0;
      _dbE = {...db0, 'challans': challansOf(db0).where((h) => !eqId(h['id'], init!['id'])).toList()};
    }
    return _dbE!;
  }

  late String date = str(init?['date']).ifEmpty(today());
  late String driver = str(init?['driver']), vehicle = str(init?['vehicle']), paper = str(init?['paperNo']), bill = str(init?['bill']);
  late String party = str(init?['party']);
  // round 16: optional delivery charge (challan / sale; GST is added on it on a Tax challan) and a narration (sale)
  late String dlv = n0(init?['dlv']) > 0 ? numStr(n0(init!['dlv'])) : '', nar = str(init?['nar']);
  /// what the delivery charge adds to the saved challan: its amount and the GST % on it (the highest GST % of the products)
  M dlvFields(List<M> ok) => kc && n0(dlv) > 0 ? {'dlv': r2(n0(dlv)), 'dlvGst': bill == 'GST' ? dlvRateFor(ok) : 0} : {};
  bool? ov;
  late List<M> items;
  // round 11: rates typed including GST (default for a new document); an older GST challan opens as Exclusive
  late bool inc = init != null && billOf(init!) == 'GST' ? truthy(init!['inc']) : true;
  bool get incOn => bill == 'GST' && inc;
  // round 10: Exclusive GST is disabled on a new challan (an older Exclusive challan opened for editing keeps both choices)
  // round 14: Exclusive GST can be picked again on a challan (phone and desktop)
  // round 15: … and on a Sale without challan too
  bool get lockInc => false;
  /// round 14: a challan may be saved without rates – the admin is asked for them at approval
  bool get rateOptional => kind == 'challan' && init?['status'] != 'Approved';

  @override
  void initState() {
    super.initState();
    _devForm = this;
    ov = init != null ? truthy(init!['inter']) : null;
    final d = db;
    final incInit = init != null && billOf(init!) == 'GST' && truthy(init!['inc']);
    items = init != null
        ? maps(init!['items']).map((i) {
            // an inclusive challan stores the rate before GST: the rate is shown with GST again, as it was typed
            final e = <String, dynamic>{'pid': i['pid'], 'gd': gdOf(d, i), 'gst': str(i['gst'] ?? ''), ...lineEntry(prod(d, i['pid']), i, inc: incInit)};
            if (kind == 'challan' && !(n0(i['rate']) > 0)) e['rv'] = ''; // round 14: a line saved without a rate stays empty
            return e;
          }).toList()
        : [blankLine(d)];
    // round 8: older lines of a sq.ft product with a piece size are shown in pieces with the rate per sq.ft (same amount)
    items = [
      for (final l in items)
        truthy(l['pid']) && sqPcs(prod(d, l['pid'])) && (l['uu'] != prod(d, l['pid'])['alt'] || l['rm'] != 's') ? relLine(d, relLine(d, l, 'uu', str(prod(d, l['pid'])['alt'])), 'rm', 's') : l
    ];
  }

  double base(M d, M l) => truthy(l['pid']) ? n0(lineVals(prod(d, l['pid']), l)['qty']) : 0;

  /// challan: quantity can never go above the stock left in that godown (other lines of the same product and godown count too)
  double? room(M d, int i, [List<M>? list]) {
    final ls = list ?? items, l = ls[i];
    if (!truthy(l['pid'])) return null;
    var other = 0.0;
    for (var j = 0; j < ls.length; j++) {
      if (j != i && eqId(ls[j]['pid'], l['pid']) && ls[j]['gd'] == l['gd']) other += base(d, ls[j]);
    }
    return [0.0, r4(stockQtyFast(d, l['pid'], str(l['gd'])) - other)].reduce((a, b) => a > b ? a : b);
  }

  void setL(int i, String k, String v) {
    final d = db;
    final n = [for (var j = 0; j < items.length; j++) j == i ? relLine(d, items[j], k, v) : items[j]];
    if (kc && truthy(n[i]['pid']) && (k == 'uq' || k == 'gd') && base(d, n[i]) > (room(d, i, n) ?? 0)) {
      final m = room(d, i, n) ?? 0, p = prod(d, n[i]['pid']), f = _fac(p, n[i]['uu']);
      notify('Only ${numStr(m)} ${p['unit']} available${godowns(d).length > 1 ? ' in ${gdName(d, n[i]['gd'])}' : ''} for ${p['name']}');
      n[i] = {...n[i], 'uq': numRaw((m / f * 1e4).floor() / 1e4)};
    }
    setState(() => items = n);
  }

  double? rateOf(M d, dynamic pid) {
    final p = prod(d, pid);
    if (n0(p['sell']) > 0) return n0(p['sell']);
    if (kc && avg(d, pid) > 0) return r2(avg(d, pid));
    return null;
  }

  /// picking a product fills its selling price as the rate (average cost when no selling price) and the godown that has stock
  /// round 11: the product's GST % (18 when the product has none)
  String gstOfP(M p) => str(p['gst']).isEmpty ? '18' : str(p['gst']);

  /// round 11: inclusive rates – a rate worked out before GST (selling price, last rate, cost) is shown with GST
  double incMul(dynamic gst) => incOn ? 1 + n0(gst) / 100 : 1;

  void pick(int i, String pid) {
    final d = db, p = prod(d, pid), G = godownsMineFirst(d);
    final gd = kc ? str((G.where((g) => stockQtyFast(d, pid, str(g['id'])) > 0).firstOrNull ?? G[0])['id']) : str(G[0]['id']);
    final r0 = rateOf(d, pid), r = r0 == null ? null : r4(r0 * incMul(gstOfP(p)));
    setState(() => items = [
          for (var j = 0; j < items.length; j++)
            j == i
                ? {
                    ...items[j],
                    'pid': pid,
                    'gd': gd,
                    // round 8: a sq.ft product with a piece size is sold in pieces, its price per sq.ft
                    'uu': sqPcs(p) ? p['alt'] : p['unit'],
                    'rm': sqPcs(p) ? 's' : 'u',
                    'gst': gstOfP(p),
                    'rv': r != null ? numRaw(r) : items[j]['rv']
                  }
                : items[j]
        ]);
  }

  void useRate(int i, double r) => setState(() => items = [
        for (var j = 0; j < items.length; j++)
          j != i
              ? items[j]
              : sqPcs(prod(db, items[j]['pid']))
                  ? {...items[j], 'rm': 's', 'rv': numRaw(r4(r))}
                  : {...items[j], 'rm': 'u', 'rv': numRaw(r4(r * _fac(prod(db, items[j]['pid']), items[j]['uu'])))}
      ]);

  void addLine() => setState(() => items = [...items, blankLine(db)]);

  List<M> okLines(M d) => items
      .where((l) => truthy(l['pid']) && n0(l['uq']) > 0 && (rateOptional || str(l['rv']).isNotEmpty) && n0(l['rv']) >= 0)
      .map((l) => <String, dynamic>{'pid': l['pid'], if (kc) 'gd': l['gd'], 'gst': n0(l['gst']), ...lineVals(prod(d, l['pid']), l, inc: incOn)})
      .toList();

  bool interOf(M d) {
    final pObj = partyById(d, party);
    return bill == 'GST' && (ov ?? isInter(firstSettings(d), pObj));
  }

  Future<void> save() async {
    final d = db, me = ctl.me, gst = bill == 'GST', c0 = firstSettings(d) ?? {};
    if (bill.isEmpty) return notify('Select the bill type first: Tax Challan or Cash Challan');
    if (date.isEmpty) return notify('Select the date');
    if (party.isEmpty) return notify('Select the customer');
    if (phoneLayout) setState(() => items = items.where((l) => truthy(l['pid'])).toList());
    if (okEdit && challansOf(db0).any((r) => live(r) && eqId(r['ret'], init!['id']))) return notify('This challan has a sale return. Delete the return first, then edit the challan.');
    if (items.isEmpty || !items.any((l) => truthy(l['pid']))) return notify('Add at least one product');
    for (var idx = 0; idx < items.length; idx++) {
      final it = items[idx];
      if (!truthy(it['pid'])) return notify('Select product in line ${idx + 1}');
      if (!(n0(it['uq']) > 0)) return notify('Enter quantity for line ${idx + 1}');
      if ((str(it['rv']).isEmpty && !rateOptional) || !(n0(it['rv']) >= 0)) return notify('Enter rate for line ${idx + 1}');
      if (gst && (str(it['gst']).isEmpty || double.tryParse(str(it['gst'])) == null)) return notify('Line ${idx + 1}: the product has no GST %. Set it in Products & Stock');
    }
    if (gst && !truthy(c0['gst'])) return notify('Add your company GSTIN in Settings before issuing Tax challans');
    final ok = okLines(d), inter = interOf(d);
    if (kc) {
      final s = shortage(d, ok);
      if (s != null) return notify(shortMsg(d, s));
    }
    if (dlv.trim().isNotEmpty && !(double.tryParse(dlv.trim()) != null && n0(dlv) >= 0)) return notify('Enter a valid delivery amount, or leave it empty');
    final k = calc({'bill': bill, 'inter': inter, if (gst && inc) 'inc': true, 'items': ok, ...dlvFields(ok)});
    final ci = kc ? creditIssue(d, party, k.total) : '';
    if (ci.isNotEmpty) {
      if (me?['role'] != 'admin') return notify('Cannot save: $ci. Ask the admin.');
      if (!await askConfirm('${pname(d, party)}: $ci\n\nSave anyway?', title: 'Credit Limit Warning', danger: false)) return;
    }
    var no = str(init?['no']);
    final tr = {'driver': driver.trim(), 'vehicle': vehicle.trim().toUpperCase()};
    final saved = await store.save((d) {
      if (kind == 'quote') {
        (d['quotes'] as List).add({'id': uid('Q'), 'no': nextNo(quotesOf(d), 'QT-'), 'date': date, 'party': party, 'bill': bill, 'inter': inter, if (gst && inc) 'inc': true, 'items': ok, 'status': 'Open'});
        no = str((d['quotes'] as List).last['no']);
      } else if (init != null) {
        final c = challansOf(d).firstWhere((h) => eqId(h['id'], init!['id']));
        final wasOk = c['status'] == 'Approved', oldNo = c['no'], oldParty = c['party'];
        if (billOf(c) != bill || fy(str(c['date'])) != fy(date)) no = nextNo(challansOf(d), truthy(c['direct']) ? salePrefix(bill, date) : billPrefix(bill, date));
        c.addAll({'no': no, 'date': date, 'party': party, 'bill': bill, 'inter': inter, 'items': ok, ...tr, 'editedBy': str(me?['name'])});
        c.remove('inc');
        if (gst && inc) c['inc'] = true;
        c.remove('dlv');
        c.remove('dlvGst');
        c.addAll(dlvFields(ok));
        if (truthy(c['direct'])) c['nar'] = nar.trim();
        if (wasOk) {
          d['vouchers'] = vouchersOf(d).where((v) => !(v['type'] == 'Sale' && v['ref'] == oldNo && v['dr'] == 'P:$oldParty')).toList();
          for (final i in maps(c['items'])) {
            i['cost'] = r4(avg(d, i['pid']));
          }
          for (final v in saleEntries(c)) {
            (d['vouchers'] as List).add({...v, 'date': c['date']});
          }
        }
      } else {
        final c = {
          'id': uid('H'),
          'no': nextNo(challansOf(d), kind == 'sale' ? salePrefix(bill, date) : billPrefix(bill, date)),
          'date': date,
          'at': now(),
          'party': party,
          'bill': bill,
          'inter': inter,
          if (gst && inc) 'inc': true,
          'items': ok,
          'paid': 0,
          'status': 'Pending',
          ...tr,
          ...madeBy(me),
          if (kind == 'sale') ...{'direct': true, 'paperNo': paper.trim(), if (nar.trim().isNotEmpty) 'nar': nar.trim()},
          ...dlvFields(ok),
        };
        no = str(c['no']);
        (d['challans'] as List).add(c);
      }
    });
    if (!saved) return; // refused by the server: its message is shown and the form stays open
    final noRate = kind == 'challan' ? ok.where((l) => !(n0(l['rate']) > 0)).length : 0;
    notify('Saved ${kind == 'quote' ? 'quotation ' : kind == 'sale' ? 'sale ' : gst ? 'Tax challan ' : 'cash challan '}$no${okEdit ? ' – stock, sale and party balance updated' : init != null ? '' : ' – waiting for admin approval'}${noRate > 0 ? ' · rate to be added by the admin for $noRate product${noRate == 1 ? '' : 's'}' : ''}');
    if (mounted) Navigator.of(context).pop();
  }

  void newParty() => openModal(
      (ctx) => PartyForm(
          kind: 'Customer',
          save: (f) {
            String? id;
            store.up((d) => id = str(saveParty(d, f)['id']));
            Navigator.of(ctx).pop();
            setState(() => party = id ?? '');
          }),
      title: 'New Customer',
      page: true,
      wide: true);

  @override
  Widget build(BuildContext context) {
    final d = db, me = ctl.me, G = godowns(d), gst = bill == 'GST', pObj = partyById(d, party), inter = interOf(d);
    final ok = okLines(d), k = calc({'bill': bill, 'inter': inter, if (incOn) 'inc': true, 'items': ok, ...dlvFields(ok)});
    final credit = kc && party.isNotEmpty ? creditIssue(d, party) : '';
    final profit = profitOf(d, {'items': ok});
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): save,
        const SingleActivator(LogicalKeyboardKey.keyN, alt: true): addLine,
      },
      child: Focus(
        autofocus: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (okEdit) _hint('This challan is approved. Saving updates its stock, sale entries and the party balance. To change the money received on it, use Payments in the list.'),
          if (kind == 'sale') _hint('A direct sale entry – no challan is made. It waits for the admin to approve it; then stock, profit and the party balance update. It is listed under Sales.'),
          FormSec(ic: 'FileText', t: '${kind == 'quote' ? 'Quotation' : kind == 'sale' ? 'Sale' : 'Challan'} details', d: 'Bill type, date and customer', cols: 1, children: [
            BillChoice(v: bill, c: (v) => setState(() => bill = v)),
            Grid(cols: 4, children: [
              Fld(l: 'Date', t: 'date', req: true, v: date, c: (v) => setState(() => date = v), hint: kind == 'quote' ? null : 'The number follows the financial year of this date'),
              if (kind == 'sale') Fld(l: 'Paper challan no', v: paper, c: (v) => setState(() => paper = v), ph: 'Number on the hand-made challan'),
              if (kc) ...[
                Fld(l: 'Vehicle no', v: vehicle, c: (v) => setState(() => vehicle = v), ph: 'e.g. CG04 AB 1234'),
                Fld(l: 'Driver name', v: driver, c: (v) => setState(() => driver = v), ph: 'Optional'),
              ],
            ]),
            Grid(cols: 4, fullRow: gst ? null : const [0], children: [
              Pick(
                  l: 'Customer',
                  req: true,
                  v: party,
                  c: (v) => setState(() => party = v),
                  remote: 'customers',
                  o: partyOpts(d),
                  onNew: newParty,
                  e: credit.isNotEmpty ? '⚠ $credit' : null),
              if (gst)
                Fld(
                    l: 'Supply type',
                    v: inter ? 'I' : 'S',
                    c: (v) => setState(() => ov = v == 'I'),
                    o: const [
                      ['S', 'Intra-state (CGST + SGST)'],
                      ['I', 'Inter-state (IGST)']
                    ],
                    hint: pObj != null && !truthy(pObj['gst']) ? 'Party has no GSTIN – treated as local sale' : null),
            ]),
            // round 16: a narration on a Sale without challan
            if (kind == 'sale') Fld(l: 'Narration', v: nar, c: (v) => setState(() => nar = v), ph: 'e.g. Sold at the counter, delivered by own tempo', noCheck: true),
          ]),
          FormSec(
            ic: 'Package',
            t: 'Products',
            d: '${ok.length} line${ok.length == 1 ? '' : 's'}${phoneLayout ? '' : ' · Alt + N adds a line'}',
            cols: 1,
            action: Btn('Add product', icon: 'Plus', tip: 'Alt + N', onTap: phoneLayout ? () => editLine(null) : addLine),
            children: [
              if (gst) gstIncChoice(inc, (v) => setState(() => inc = v), lockInc: lockInc),
              if (phoneLayout) ...[
                for (var i = 0; i < items.length; i++)
                  if (truthy(items[i]['pid'])) _phoneLine(d, i, gst),
                if (!items.any((l) => truthy(l['pid'])))
                  Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Text('No products yet. Tap "Add product" to pick products.', textAlign: TextAlign.center, style: ts(size: Z.fsSm, color: C.mu))),
              ] else
                for (var i = 0; i < items.length; i++) _line(d, i, G, gst),
              const SizedBox(height: 6),
              if (kc) _delivery(ok, gst),
              docTotals(k, bill, inter, incOn),
              if (me?['role'] == 'admin' && ok.isNotEmpty)
                Align(
                    alignment: Alignment.centerRight,
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: 'Profit on this ${kind == 'quote' ? 'quotation' : 'sale'} (at average cost): ', style: ts(size: Z.fsXs, color: C.mu)),
                      TextSpan(text: money(profit), style: ts(size: Z.fsXs, w: FontWeight.w700, color: profit < 0 ? C.bad : C.ok)),
                    ]))),
            ],
          ),
          FormFoot(
            note: Text.rich(TextSpan(style: ts(color: C.mu), children: [
              const TextSpan(text: 'Total '),
              TextSpan(text: money(k.total), style: ts(w: FontWeight.w700, color: C.tx)),
              const TextSpan(text: ' · Ctrl S saves · Esc / Back closes'),
            ])),
            children: [
              Btn('Cancel', onTap: () => Navigator.of(context).pop()),
              Btn.primary(init != null ? 'Save changes' : 'Save ${kind == 'quote' ? 'quotation' : kind == 'sale' ? 'sale' : 'challan'}', icon: 'Save', onTap: save),
            ],
          ),
        ]),
      ),
    );
  }

  /// round 16: the optional Delivery amount, with the GST that is added on it on a Tax challan
  Widget _delivery(List<M> ok, bool gst) {
    final a = n0(dlv), g = dlvRateFor(ok);
    final hint = a > 0
        ? gst
            ? '${money(a)} + ${numStr(g)}% GST ${money(r2(a * g / 100))} = ${money(r2(a * (1 + g / 100)))} · GST at the highest rate of the products'
            : 'Added to the challan total'
        : gst
            ? 'Optional · GST is added on it (at the highest GST % of the products)'
            : 'Optional · added to the challan total';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Align(
        alignment: phoneLayout ? Alignment.centerLeft : Alignment.centerRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: phoneLayout ? double.infinity : 340),
          child: Fld(l: 'Delivery amount (₹)', t: 'number', v: dlv, c: (v) => setState(() => dlv = v), ph: '0.00', hint: hint, noCheck: true),
        ),
      ),
    );
  }

  Widget _hint(String s) => Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(s, style: ts(size: Z.fsXs, color: C.mu)));

  double lineAmt(M d, M it, bool gst) {
    final v = truthy(it['pid']) ? lineVals(prod(d, it['pid']), it, inc: gst && inc) : {'qty': 0, 'rate': 0};
    return n0(v['qty']) * n0(v['rate']) * (1 + (gst ? n0(it['gst']) / 100 : 0));
  }

  /// round 5 (phone): add / edit a product line in a bottom sheet
  /// round 14: the (+) next to the product adds more rows, each with its own Qty and Rate.
  /// round 15: the sheet always shows every product already added, so they can be changed there (not added again);
  /// with none yet it opens with one empty row. [at] = the added line that was tapped (highlighted). Cancel undoes
  /// every change made in the sheet.
  Future<void> editLine(int? at) async {
    final backup = [for (final l in items) {...l}];
    final tapped = at != null && at < items.length ? items[at] : null;
    final filled = items.where((l) => truthy(l['pid'])).toList();
    setState(() => items = filled.isEmpty ? [blankLine(db)] : filled);
    final focus = tapped == null ? null : items.indexOf(tapped);
    final ok = await openModal<bool>((ctx) => _LineSheet(host: this, focus: focus == null || focus < 0 ? null : focus), title: filled.isEmpty ? 'Add products' : 'Products (${filled.length})');
    if (!mounted) return;
    setState(() => items = ok == true ? items.where((l) => truthy(l['pid'])).toList() : backup);
  }

  void devDlv(String v) => setState(() => dlv = v);
  void devSet(String b, String p, bool? incl) => setState(() {
        bill = b;
        party = p;
        if (incl != null) inc = incl;
      });

  /// round 14: one more empty product row (the (+) in the Add products sheet)
  void addRow() => setState(() => items = [...items, blankLine(db)]);
  void removeRow(int i) => setState(() => items = [...items]..removeAt(i));

  /// round 5 (phone): an added line – product, its category, qty × rate and amount, with a trash icon
  Widget _phoneLine(M d, int i, bool gst) {
    final it = items[i], p = prod(d, it['pid']), v = lineVals(p, it), sq = sqPer(p), perSq = it['rm'] == 's' && sq != 0;
    final uName = str(it['uu']).ifEmpty(str(p['unit']));
    final rateTxt = str(it['rv']).isEmpty ? 'rate to be added' : perSq ? '${money(n0(it['rv']))}/sq.ft' : '${money(n0(it['rv']))}/$uName';
    final sqTxt = sq != 0 && (sqPcs(p) || (!isSqUnit(p['unit']) && perSq)) ? ' · ${numStr(r2(n0(v['qty']) * sq))} sq.ft' : '';
    return InkWell(
      key: ValueKey('pl$i'),
      onTap: () => editLine(i),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.bd))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(str(p['name']), style: ts(w: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 1),
              Text(catName(d, p['cid']).ifEmpty('—'), style: ts(size: Z.fsXs, color: C.mu)),
              const SizedBox(height: 4),
              Text('${numStr(n0(it['uq']))} $uName × $rateTxt${gst ? (inc ? ' incl. ${numStr(n0(it['gst']))}% GST' : ' + ${numStr(n0(it['gst']))}% GST') : ''}$sqTxt', style: ts(size: Z.fsXs, color: C.tx2)),
            ]),
          ),
          const SizedBox(width: 8),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(money(lineAmt(d, it, gst)), style: ts(w: FontWeight.w700)),
            const SizedBox(height: 2),
            IconButton(
                tooltip: 'Remove line',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => items = [...items]..removeAt(i)),
                icon: Ic('Trash', size: 17, color: C.bad)),
          ]),
        ]),
      ),
    );
  }

  Widget _line(M d, int i, List<M> G, bool gst) {
    final it = items[i];
    final amt = lineAmt(d, it, gst);
    return Container(
      key: ValueKey('line$i'),
      padding: const EdgeInsets.only(bottom: 10),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.bd, style: BorderStyle.solid))),
      child: LayoutBuilder(builder: (ctx, cons) {
        final pw = cons.maxWidth < 600 ? cons.maxWidth : (cons.maxWidth * .42).clamp(360.0, 560.0);
        return Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.start, children: [
          SizedBox(
              width: pw,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // round 10 (desktop, as on the phone): a Category dropdown narrows the Product list
                () {
                  final cat = it['cat'] != null ? str(it['cat']) : (truthy(it['pid']) ? prodTop(d, it['pid']) : '');
                  final tops = catsOf(d).where((c) => !truthy(c['parent'])).toList();
                  return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(
                        width: (pw * .4).clamp(110.0, 170.0),
                        child: Fld(l: 'Category', ns: true, remote: 'categories', v: cat, c: (v) => setState(() => items = [for (var j = 0; j < items.length; j++) j == i ? {...items[j], 'cat': v} : items[j]]), o: [
                          ['', 'All categories'],
                          ...tops.map((c) => [c['id'], str(c['name'])])
                        ])),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Pick(
                            l: 'Product',
                            req: true,
                            remote: prodRemote(cat),
                            v: str(it['pid']),
                            c: (v) => pick(i, v),
                            o: prodOptsIn(d, kc, cat))),
                  ]);
                }(),
                if (truthy(it['pid'])) rateHints(d, it['pid'], party, (r) => useRate(i, r), mul: incMul(it['gst'])),
              ])),
          if (kc && G.length > 1 && truthy(it['pid']))
            SizedBox(
                width: 190,
                child: Fld(l: 'Godown', ns: true, v: it['gd'], c: (v) => setL(i, 'gd', v), o: G.map((g) => [g['id'], '${g['name']} · ${() { final (q, u) = pieceQty(prod(d, it['pid']), stockQtyFast(d, it['pid'], str(g['id']))); return '${numStr(q)} $u'; }()}']).toList())),
          ...qtyRate(d, it, (k, v) => setL(i, k, v), gst: gst, room: kc ? room(d, i) : null, inc: incOn, rateOptional: rateOptional),
          SizedBox(
              width: 110,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Amount', style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2)),
                  const SizedBox(height: 5),
                  SizedBox(height: Z.hIn, child: Align(alignment: Alignment.centerLeft, child: Text(money(amt), style: ts(w: FontWeight.w600)))),
                ]),
              )),
          if (items.length > 1)
            Padding(
                padding: const EdgeInsets.only(top: 26),
                child: Btn.bad('', icon: 'Trash', tip: 'Remove line', onTap: () => setState(() => items = [...items]..removeAt(i)))),
        ]);
      }),
    );
  }
}

/// round 5 (phone): the "Add product" bottom sheet – product, Qty | Rate | GST on one line, rate per unit or sq.ft, amount
/// round 14: no Category dropdown; a (+) next to the product adds another product row, each with its own Qty and Rate
/// (Rate optional on a challan).
/// round 15: cleaner cards (number, product, amount, remove), a small (+) beside the last product, and every product
/// already added is shown so it can be changed; picking a product that is already in the list points to that row.
class _LineSheet extends StatefulWidget {
  final _DocFormState host;
  final int? focus;
  const _LineSheet({required this.host, this.focus});
  @override
  State<_LineSheet> createState() => _LineSheetState();
}

class _LineSheetState extends State<_LineSheet> {
  _DocFormState get h => widget.host;
  List<int> get rows => [for (var k = 0; k < h.items.length; k++) k];
  final keys = <int, GlobalKey>{};
  int? hi; // the highlighted row (tapped line, or the row a duplicate pick points to)

  void _tick() => setState(() {});
  @override
  void initState() {
    super.initState();
    _devTick.addListener(_tick);
    _devSheet = this;
    if (widget.focus != null) _show(widget.focus!);
  }

  @override
  void dispose() {
    _devTick.removeListener(_tick);
    super.dispose();
  }

  void _do(void Function() f) {
    f();
    setState(() {});
  }

  /// highlight a row and scroll it into view
  void _show(int i) {
    setState(() => hi = i);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = keys[i]?.currentContext;
      if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 250), alignment: .1);
    });
  }

  void _add() {
    final last = h.items.isEmpty ? null : h.items.last;
    if (last != null && !truthy(last['pid'])) {
      _show(h.items.length - 1);
      return notify('Select the product in row ${h.items.length} first');
    }
    h.addRow();
    _show(h.items.length - 1);
  }

  void _pick(int i, String v) {
    final dup = h.items.indexWhere((l) => !identical(l, h.items[i]) && v.isNotEmpty && str(l['pid']) == v);
    if (dup >= 0) {
      notify('${str(prod(h.db, v)['name'])} is already in the list (product ${dup + 1}) – change its Qty or Rate there');
      return _show(dup);
    }
    _do(() => h.pick(i, v));
  }

  void done() {
    final rs = rows;
    // an extra row left completely empty is simply not added
    final filled = rs.where((k) => truthy(h.items[k]['pid']) || str(h.items[k]['uq']).isNotEmpty || str(h.items[k]['rv']).isNotEmpty).toList();
    if (filled.isEmpty) return notify('Select the product');
    for (final k in filled) {
      final it = h.items[k], at = rs.length > 1 ? ' (product ${k + 1})' : '';
      void bad(String m) {
        notify('$m$at');
        _show(k);
      }

      if (!truthy(it['pid'])) return bad('Select the product');
      if (!(n0(it['uq']) > 0)) return bad('Enter the quantity');
      if ((str(it['rv']).isEmpty && !h.rateOptional) || !(n0(it['rv']) >= 0)) return bad('Enter the rate');
      if (h.bill == 'GST' && (str(it['gst']).isEmpty || double.tryParse(str(it['gst'])) == null)) return bad('This product has no GST %. Set it in Products & Stock');
    }
    Navigator.of(context).pop(true);
  }

  Widget _amtBox(double amt) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Amount', style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2)),
          const SizedBox(height: 5),
          Container(
            height: Z.hIn,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.bd)),
            child: FittedBox(child: Text(money(amt), style: ts(w: FontWeight.w700))),
          ),
        ]),
      );

  /// the small round (+) beside the product
  Widget _plus() => Tooltip(
        message: 'Add another product',
        child: Material(
          color: C.acSoft,
          shape: CircleBorder(side: BorderSide(color: C.ac.withValues(alpha: .45))),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: _add,
            child: SizedBox(width: 30, height: 30, child: Center(child: Ic('Plus', size: 16, color: C.acIc))),
          ),
        ),
      );

  Widget _row(M d, int i, bool last, bool many) {
    final it = h.items[i], gst = h.bill == 'GST', G = godowns(d), has = truthy(it['pid']);
    final amt = h.lineAmt(d, it, gst), on = hi == i;
    return AnimatedContainer(
      key: keys.putIfAbsent(i, () => GlobalKey()),
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: BoxDecoration(
        color: on ? C.acSoft : C.card,
        border: Border.all(color: on ? C.ac : C.bd, width: on ? 1.5 : 1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        // header: number · amount · remove
        Row(children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: has ? C.ac : C.mutedBg, shape: BoxShape.circle),
            child: Text('${i + 1}', style: ts(size: 11, w: FontWeight.w700, color: has ? Colors.white : C.mu)),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(has ? 'Product ${i + 1}' : 'New product', style: ts(size: Z.fsXs, w: FontWeight.w700, color: C.mu))),
          if (has) Text(money(amt), style: ts(w: FontWeight.w700)),
          if (many) ...[
            const SizedBox(width: 4),
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => _do(() {
                h.removeRow(i);
                keys.clear();
                hi = null;
              }),
              child: Padding(padding: const EdgeInsets.all(5), child: Tooltip(message: 'Remove this product', child: Ic('Trash', size: 15, color: C.bad))),
            ),
          ],
        ]),
        const SizedBox(height: 4),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: Pick(l: 'Product', req: true, remote: prodRemote(''), v: str(it['pid']), c: (v) => _pick(i, v), o: prodOptsIn(d, h.kc, ''))),
          if (last) ...[
            const SizedBox(width: 6),
            Padding(padding: EdgeInsets.only(bottom: ((Z.hIn - 30) / 2).clamp(0, 20) + 4), child: _plus()),
          ],
        ]),
        if (has) rateHints(d, it['pid'], h.party, (r) => _do(() => h.useRate(i, r)), mul: h.incMul(it['gst'])),
        if (has && h.kc && G.length > 1)
          Fld(l: 'Godown', ns: true, v: it['gd'], c: (v) => _do(() => h.setL(i, 'gd', v)), o: G.map((g) => [g['id'], '${g['name']} · ${() { final (q, u) = pieceQty(prod(d, it['pid']), stockQtyFast(d, it['pid'], str(g['id']))); return '${numStr(q)} $u'; }()}']).toList()),
        if (has) ...qtyRate(d, it, (k, v) => _do(() => h.setL(i, k, v)), gst: gst, room: h.kc ? h.room(d, i) : null, row: true, tail: gst ? null : _amtBox(amt), inc: h.incOn, rateOptional: h.rateOptional),
        if (has && gst)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('incl. ${numStr(n0(it['gst']))}% GST${h.incOn ? ' (included in the rate)' : ' (added on the rate)'}', style: ts(size: Z.fsXs, color: C.mu)),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (h.items.isEmpty) return const SizedBox.shrink();
    final d = h.db, rs = rows, many = rs.length > 1, gst = h.bill == 'GST';
    final n = rs.where((k) => truthy(h.items[k]['pid'])).length;
    final tot = rs.fold<double>(0, (a, k) => a + (truthy(h.items[k]['pid']) ? h.lineAmt(d, h.items[k], gst) : 0));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text('Tap + beside the product to add another.${h.rateOptional ? ' Rate is optional – the admin adds it when approving.' : ''}', style: ts(size: Z.fsXs, color: C.mu)),
      ),
      for (var k = 0; k < rs.length; k++) _row(d, rs[k], k == rs.length - 1, many),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(color: C.mutedBg, borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          Expanded(child: Text('$n product${n == 1 ? '' : 's'}', style: ts(size: Z.fsSm, color: C.tx2, w: FontWeight.w600))),
          Text(money(tot), style: ts(size: 16, w: FontWeight.w700)),
        ]),
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: Btn('Cancel', onTap: () => Navigator.of(context).pop(false))),
        const SizedBox(width: 10),
        Expanded(child: Btn.primary(n > 1 ? 'Save $n products' : 'Save', icon: 'Check', onTap: done)),
      ]),
    ]);
  }
}

/// Make a challan from a quotation
class ConvertForm extends StatefulWidget {
  final M q;
  const ConvertForm({super.key, required this.q});
  @override
  State<ConvertForm> createState() => _ConvertFormState();
}

class _ConvertFormState extends State<ConvertForm> {
  M get db => store.db!;
  M get q => widget.q;
  late String bill = str(q['bill']);
  bool? ov;
  String date = today();

  bool get inter {
    final party = partyById(db, q['party']);
    return bill == 'GST' && (ov ?? (q['bill'] == 'GST' && q['inter'] != null ? truthy(q['inter']) : isInter(firstSettings(db), party)));
  }

  Future<void> go() async {
    final me = ctl.me, co = firstSettings(db) ?? {};
    final inc = bill == 'GST' && truthy(q['inc']);
    final k = calc({'bill': bill, 'inter': inter, if (inc) 'inc': true, 'items': q['items']});
    if (bill.isEmpty) return notify('Select the bill type');
    if (bill == 'GST' && !truthy(co['gst'])) return notify('Add your company GSTIN in Settings before issuing Tax challans');
    // each line is taken from the first godown that has enough stock
    final G = godownsMineFirst(db);
    final items = maps(q['items'])
        .map((i) => <String, dynamic>{
              ...i,
              'gst': i['gst'] ?? prod(db, i['pid'])['gst'] ?? 18,
              'gd': str((G.where((g) => stockQtyFast(db, i['pid'], str(g['id'])) >= n0(i['qty'])).firstOrNull ?? G[0])['id']),
            })
        .toList();
    final s = shortage(db, items);
    if (s != null) return notify(shortMsg(db, s));
    final ci = creditIssue(db, q['party'], k.total);
    if (ci.isNotEmpty) {
      if (me?['role'] != 'admin') return notify('Cannot save: $ci. Ask the admin.');
      if (!await askConfirm('${pname(db, q['party'])}: $ci\n\nSave anyway?', title: 'Credit Limit Warning', danger: false)) return;
    }
    if (date.isEmpty) return notify('Select the date');
    final it = inter;
    store.up((d) {
      final c = {
        'id': uid('H'),
        'no': nextNo(challansOf(d), billPrefix(bill, date)),
        'date': date,
        'at': now(),
        'party': q['party'],
        'bill': bill,
        'inter': it,
        if (inc) 'inc': true,
        'items': items,
        'paid': 0,
        'status': 'Pending',
        'from': q['no'],
        ...madeBy(me),
      };
      (d['challans'] as List).add(c);
      final z = quotesOf(d).where((z) => eqId(z['id'], q['id'])).firstOrNull;
      if (z != null) z['status'] = 'Converted';
    });
    notify('Saved challan from ${q['no']} – waiting for admin approval');
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final inc = bill == 'GST' && truthy(q['inc']);
    final k = calc({'bill': bill, 'inter': inter, if (inc) 'inc': true, 'items': q['items']});
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      BillChoice(v: bill, c: (v) => setState(() => bill = v)),
      Fld(l: 'Challan date', t: 'date', req: true, v: date, c: (v) => setState(() => date = v)),
      if (bill == 'GST')
        Fld(
            l: 'Supply type',
            v: inter ? 'I' : 'S',
            c: (v) => setState(() => ov = v == 'I'),
            o: const [
              ['S', 'Intra-state (CGST + SGST)'],
              ['I', 'Inter-state (IGST)']
            ]),
      const SizedBox(height: 8),
      docTotals(k, bill, inter, inc),
      Align(alignment: Alignment.centerLeft, child: Btn.primary('Create challan', icon: 'Receipt', onTap: go)),
    ]);
  }
}

String itemsText(M db, M c) => maps(c['items']).map((i) => '${prod(db, i['pid'])['name']} ×${qtyText(prod(db, i['pid']), i)}').join(', ');

/// Quotations page: list from /api/quotations (paginated); print, make challan, delete, new
class QuotationsPage extends StatefulWidget {
  final PageArgs a;
  const QuotationsPage(this.a, {super.key});
  @override
  State<QuotationsPage> createState() => _QuotationsPageState();
}

class _QuotationsPageState extends State<QuotationsPage> with Refetch {
  int page = 1, reload = 0;
  bool busy = true /* skeleton until the first load */;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1};

  void _refetch() async {
    await DataLayer.whenSaved();
    setS(() => reload++);
    ctl.fetchAlerts();
  }

  Future<void> _del(M q) async {
    if (!await askConfirm('Delete quotation ${q['no']}?')) return;
    try {
      if (truthy(q['id'])) await Api.quotations.remove(str(q['id']));
      store.up((d) => d['quotes'] = quotesOf(d).where((x) => !eqId(x['id'], q['id'])).toList());
      _refetch();
      notify('Deleted quotation ${q['no']}');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not delete quotation');
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = store.db!, me = ctl.me;
    page = keepPage(page);
    final key = jsonOf([page, reload]);
    want('list', key, () async {
      setS(() => busy = true);
      try {
        final d = await Api.quotations.list({'page': page, 'pageSize': 10});
        if (still('list', key)) setS(() => data = more(data, listOf(d)));
      } finally {
        if (still('list', key)) setS(() => busy = false);
      }
    });
    M inMem(M q) => quotesOf(db).where((x) => eqId(x['id'], q['id'])).firstOrNull ?? q;
    final rows = maps(data['rows']);
    final pg = n0(data['page']).toInt().clamp(1, 1 << 30);
    return AppCard(
      title: 'Quotations',
      action: canCreate(me, db, 'quote')
          ? Btn.primary('New quotation', icon: 'Plus', onTap: () async {
              await openDoc('quote');
              _refetch();
            })
          : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Tbl(
          loading: busy,
          empty: 'No quotations',
          h: const ['S No', 'No', 'Date', 'Party', 'Bill', 'Items', 'Total', 'Status', ''],
          rows: [
            for (var i = 0; i < rows.length; i++)
              () {
                final q = rows[i];
                return [
                  sno(i, pg, 10),
                  Text(str(q['no']), style: ts(w: FontWeight.w600)),
                  str(q['date']),
                  Who(str(q['partyName']).ifEmpty(pname(db, q['party']))),
                  billTag(str(q['bill'])),
                  cut(itemsText(db, q), 160),
                  money(q['total'] ?? total(q)),
                  statusTag(str(q['status'])),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    detailBtn('quote', inMem(q)), // round 14
                    const SizedBox(width: 6),
                    Btn('Print', icon: 'Printer', sm: true, onTap: () => openPrint(inMem(q), 'quote')),
                    if (!isGodown(me) && q['status'] == 'Open')
                      Padding(padding: const EdgeInsets.only(left: 6), child: Btn.primary('Make challan', icon: 'ArrowRight', sm: true, onTap: () async {
                        final r = await openModal<bool>((ctx) => ConvertForm(q: inMem(q)), title: 'Make challan from ${q['no']}', maxWidth: 560);
                        if (r == true) _refetch();
                      })),
                    if (!isGodown(me)) Padding(padding: const EdgeInsets.only(left: 6), child: Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => _del(q))),
                  ]),
                ];
              }(),
          ],
        ),
        Pager(page: pg, pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p), noLen: true),
      ]),
    );
  }
}
