// Port of the Quotation / Challan form (pages.jsx: BillChoice, Totals, QtyRate, RateHints, Doc, Convert, Quotations).
// The first thing asked is the bill type: Tax challan (pakka) or Cash challan (kachcha). It decides numbering, tax,
// ledger accounts and reports. A line is entered as { pid, gd, uu, uq, rm, rv, gst } and stored in the product's base unit.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/ctl.dart';
import '../core/insert_vch.dart';
import '../core/api.dart';
import '../core/drafts.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/party_rates.dart';
import '../core/store.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'details.dart';
import 'common.dart';
import 'party_picker.dart';
import 'parties.dart' show PartyForm, saveParty, openPartyLedger;
import 'print.dart';
import 'product_picker.dart';
import 'bilty.dart';
import 'stock.dart' show ProductForm;
import 'entry_tabs.dart' show EntryTabs;
import 'list_tools.dart';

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
      .map(
        (p) => [
          p['id'],
          p['name'],
          [
            cn(p['cid']),
            p['unit'],
            if (stock)
              () {
                final (q, u) = pieceQty(p, si![str(p['id'])] ?? 0);
                return 'stock ${numStr(q)}${u != str(p['unit']) ? ' $u' : ''}';
              }(),
            if (truthy(p['hsn'])) 'HSN ${p['hsn']}',
          ].where(truthy).map(str).join(' · '),
        ],
      )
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
  remoteSources[k] ??= (q, page) => Api.products.list({'search': q, 'page': page, 'pageSize': 10, '_fix': 1, 'category': cat}); // round 30: 10 per call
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
    .map(
      (p) => [
        p['id'],
        p['name'],
        [p['code'], p['mobile'], p['group'], p['loc']].where(truthy).map(str).join(' · '),
      ],
    )
    .toList();

M blankLine(M db) => {'pid': '', 'gd': myGd(db), 'uu': '', 'uq': '', 'rm': 'u', 'rv': '', 'gst': ''};

/// round 64: the products that are on exactly one line, with that line's qty (they open ticked on the selection page).
/// A product on two or more lines is left out: its lines are changed on the form, and ticking it adds one more line.
Map<String, double> docSingles(List<M> lines) {
  final n = <String, int>{}, q = <String, double>{};
  for (final l in lines) {
    final pid = str(l['pid']);
    if (pid.isEmpty) continue;
    n[pid] = (n[pid] ?? 0) + 1;
    q[pid] = n0(l['uq']).toDouble();
  }
  return {for (final e in q.entries) if (n[e.key] == 1) e.key: e.value};
}

double _fac(M p, dynamic uu) => n0((unitsOf(p).where((u) => u[0] == uu).firstOrNull ?? const [null, 1])[1]).toDouble().ifZero(1);

extension on double {
  double ifZero(double o) => this == 0 ? o : this;
}

/// changing the unit or the "rate per" keeps the same quantity and price, shown in the new unit
M relLine(M db, M l, String k, String v) {
  if (!truthy(l['pid']) || (k != 'uu' && k != 'rm')) return {...l, k: v};
  final p = prod(db, l['pid']), cur = lineVals(p, l), n = {...l, k: v}, f = _fac(p, n['uu']);
  final rv = str(l['rv']).isEmpty ? '' : numRaw(r4(n['rm'] == 's' && sqPer(p) != 0 ? n0(cur['rate']) / sqPer(p) : n0(cur['rate']) * f));
  return {
    ...n,
    'uq': str(l['uq']).isEmpty ? '' : numRaw(r4(n0(cur['qty']) / f)),
    'rv': rv,
    // round 182: a rate the form filled by itself stays "filled by itself" in the new unit, so a party rate that comes
    // later still replaces it (before, changing the unit made it look typed by hand and the party rate was skipped)
    if (l['_src'] != null && l['_rv'] == l['rv']) '_rv': rv,
  };
}

/// round 182: a rate per the product's own unit (per sq.ft for a sq.ft product) shown in the line's unit / "rate per"
String autoLineRv(M p, M l, double r) {
  if (l['rm'] == 's' && sqPer(p) != 0) return numRaw(r4(r / sqPer(p)));
  return numRaw(r4(r * _fac(p, l['uu'])));
}

/// Tax Challan / Cash Challan picker
class BillChoice extends StatelessWidget {
  final String v;
  final void Function(String) c;
  /// round 141: false – the cursor starts on the party (Challan, Sale, Quotation), not on the bill type
  final bool first;
  const BillChoice({super.key, required this.v, required this.c, this.first = true});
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
            decoration: BoxDecoration(
              color: bg,
              border: Border.all(color: h && !on ? C.acIc : bd, width: 1.5),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Ic(ic, size: 15, color: C.tx),
                    const SizedBox(width: 6),
                    Text(title, style: ts(w: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  sub,
                  style: ts(size: Z.fsXs, color: C.mu),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'Bill type',
                  style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2),
                ),
                TextSpan(
                  text: ' *',
                  style: ts(size: Z.fsSm, color: C.bad),
                ),
              ],
            ),
          ),
        ),
        // round 102: desktop entry form – ← / → or Space switch Tax / STP, Enter goes on
        // round 103: ↑ / ↓ too; the cursor starts here when there are two bill types
        KeyChoice(v: v, c: c, first: first, opts: Api.gstOnly ? const ['GST'] : const ['GST', 'CASH'], child: LayoutBuilder(
          builder: (ctx, cons) {
            final a = _opt('GST', 'Tax Challan', 'GST added on rates · shows in GST reports', 'FileText');
            // round 91: STP challans are made in the GST + STP view only
            if (Api.gstOnly) return a;
            final b = _opt('CASH', 'STP Challan', 'No tax · tracked separately', 'Banknote');
            if (cons.maxWidth < 520) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 8), b]);
            return Row(
              children: [
                Expanded(child: a),
                const SizedBox(width: 8),
                Expanded(child: b),
              ],
            );
          },
        )),
      ],
    ),
  );
}

Widget docTotals(Calc k, String bill, bool inter, [bool inc = false, String qty = '']) => Align(
  alignment: Alignment.centerRight,
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 340),
    child: Totals([
      // round 45: Total Qty (bold) first – the same place on the add / edit form, the view and the print
      if (qty.isNotEmpty) totalQtyRow(qty),
      // round 11: say how the rates were typed
      if (bill == 'GST') ['Rates', inc ? 'Inclusive of GST' : 'Exclusive of GST'],
      // round 16: the delivery charge is part of the taxable value (GST is worked out on it too)
      // round 38: the discount given on the products (the taxable value below is after it)
      if (k.disc > 0.004) ['Discount${bill == 'GST' && inc ? ' (on rates incl. GST)' : ''}', '− ${money(k.disc)}'],
      // round 69: a Claim is added to the products
      if (k.disc < -0.004) ['Claim${bill == 'GST' && inc ? ' (on rates incl. GST)' : ''}', '+ ${money(-k.disc)}'],
      if (k.dlv > 0) ...[
        ['Products', money(r2(k.taxable - k.dlv))],
        ['Freight amount', money(k.dlv)],
      ],
      [bill == 'GST' ? 'Taxable value' : 'Sub total', money(k.taxable)],
      if (bill == 'GST' && !inter) ...[
        ['CGST', money(k.cgst)],
        ['SGST', money(k.sgst)],
      ],
      if (bill == 'GST' && inter) ['IGST', money(k.igst)],
      // round 21: automatic round off (9.30 → 9, 9.60 → 10)
      if (k.ro.abs() > 0.004) ['Round off', '${k.ro > 0 ? '+' : '−'} ${money(k.ro.abs())}'],
      // round 31: a Tax challan with a cash (STP) part shows both parts and the whole challan total
      if (k.stp > 0.004 && !Api.gstOnly) ...[ // round 92: GST mode shows the GST bill only
        ['GST bill', money(k.total)],
        ['STP part', money(k.stp)],
        ['Total', money(r2(k.total + k.stp)), true],
      ] else
        ['Total', money(k.total), true],
    ]),
  ),
);

/// round 11: Inclusive / Exclusive GST choice of a Tax challan (default Inclusive). The GST % of each line comes from
/// the product (Products & Stock), so there is no GST % field on the line any more.
/// round 10: [lockInc] – a new challan is always Inclusive; the Exclusive choice is shown greyed out
Widget gstIncChoice(bool inc, void Function(bool) c, {bool lockInc = false}) => Padding(
  padding: const EdgeInsets.only(bottom: 10),
  child: Wrap(
    spacing: 10,
    runSpacing: 6,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(
        'GST on rates',
        style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2),
      ),
      Seg(
        v: inc ? 'inc' : 'exc',
        c: (v) => c(v == 'inc'),
        off: lockInc ? const {'exc'} : const {},
        offTip: 'Challans and sales are entered with GST-inclusive rates',
        o: const [
          ['inc', 'Inclusive GST', 'CheckCircle'],
          ['exc', 'Exclusive GST', 'Plus'],
        ],
      ),
      Text(
        inc ? 'The rate you type already has GST in it. The total is qty × rate.' : 'GST is added on top of the rate you type.',
        style: ts(size: Z.fsXs, color: C.mu),
      ),
    ],
  ),
);

/// round 11: the line's GST % shown read-only (it is taken from the product)
Widget gstInfo(M l, {bool inc = false}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 4),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        'GST',
        style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      const SizedBox(height: 5),
      Container(
        height: Z.hIn,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: C.bg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: C.bd),
        ),
        child: FittedBox(
          child: Text(
            '${numStr(n0(l['gst']))}% ${inc ? 'incl.' : 'extra'}',
            style: ts(w: FontWeight.w600, color: C.tx2),
          ),
        ),
      ),
    ],
  ),
);

/// unit / qty / rate / GST fields of one line
/// round 5: a "Rate per" choice (per unit or per sq.ft) shows when the product has sq.ft per unit; [row] lays Qty, Rate and GST % out on one line (phone sheet)
List<Widget> qtyRate(
  M db,
  M l,
  void Function(String k, String v) set, {
  required bool gst,
  double? room,
  Widget? rateHint,
  bool row = false,
  Widget? tail,
  bool inc = false,
  bool rateOptional = false,
}) {
  final p = prod(db, l['pid']), us = unitsOf(p), sq = sqPer(p), v = truthy(l['pid']) ? lineVals(p, l) : {'qty': 0}, f = _fac(p, l['uu']);
  // round 8: sq.ft product with a piece size – quantity in pieces, rate per sq.ft, amount = pieces × sq.ft per piece × rate
  final pcs = truthy(l['pid']) && sqPcs(p), af = n0(p['af']).toDouble(), pcN = str(p['alt']);
  final qh = pcs
      ? [if (str(l['uq']).isNotEmpty) '= ${numStr(v['qty'])} sq.ft' else '1 $pcN = ${numStr(af)} sq.ft', if (room != null) 'available ${numStr(r2(room / af))} $pcN'].join(' · ')
      // round 11: no sq.ft for a product kept in pieces (only an older line priced per sq.ft still shows it)
      : [
          if (f != 1) '${numStr(v['qty'])} ${p['unit']}',
          if (sq != 0 && !isSqUnit(p['unit']) && l['rm'] == 's' && str(l['uq']).isNotEmpty) '${numStr(r2(n0(v['qty']) * sq))} sq.ft',
          if (room != null) 'available ${numStr(room)} ${p['unit']}',
          // round 24: more than the stock is allowed – just said
          if (room != null && truthy(l['pid']) && n0(v['qty']) > room + 1e-9) 'stock will go to ${numStr(r4(room - n0(v['qty'])))}',
        ].join(' · ');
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
      ? Fld(
          l: 'Rate per',
          ns: true,
          dis: true,
          v: perSq ? 's' : 'u',
          c: (x) => set('rm', x),
          o: [
            ['u', 'Per $uName'],
            ['s', 'Per sq.ft'],
          ],
        )
      : null;
  final qty = Fld(
    l: pcs ? (row ? 'Qty ($pcN)' : 'Qty ($pcN · ${numStr(af)} sq.ft)') : 'Qty${truthy(l['pid']) && us.length == 1 ? ' (${p['unit']})' : ''}',
    t: 'number',
    wheel: true, // round 105: mouse wheel ↑ / ↓ changes the qty
    req: true,
    v: l['uq'],
    c: (x) => set('uq', x),
    hint: qh.isEmpty ? null : qh,
  );
  final incTx = inc ? 'incl. GST' : 'excl. GST';
  final rate = Fld(
    l: row
        ? '${perSq || sqUnit ? 'Rate/sq.ft' : 'Rate'}${gst ? ' (${inc ? 'incl.' : 'excl.'})' : ''}'
        : gst
        ? 'Rate ($incTx)${perSq || sqUnit ? ' /sq.ft' : ''}'
        : 'Rate${perSq || sqUnit ? ' /sq.ft' : ''}',
    t: 'number',
    req: !rateOptional,
    v: l['rv'],
    c: (x) => set('rv', x),
    ph: rateOptional ? 'Optional' : null,
    // round 14: a challan can be saved without a rate; the admin adds it when approving
    hint: rh ?? (rateOptional && str(l['rv']).isEmpty ? 'Optional · admin adds it on approval' : null),
  );
  // round 11: no GST % input – the product's GST % is used and shown read-only
  // round 22: no GST box on the product card either – only Qty and Rate; the GST % is a small note under the card
  // (phone) or under the amount (desktop)
  const Widget? g = null;
  if (row) {
    return [
      if (unit != null || per != null)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (unit != null) Expanded(child: unit),
            if (unit != null && per != null) const SizedBox(width: 10),
            if (per != null) Expanded(child: per),
          ],
        ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 4, child: qty),
          const SizedBox(width: 8),
          Expanded(flex: 4, child: rate),
          if (g != null) ...[const SizedBox(width: 8), Expanded(flex: 3, child: g)],
          if (tail != null) ...[const SizedBox(width: 8), Expanded(flex: 4, child: tail)],
        ],
      ),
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
/// round 29: [sellMul] – the product's selling price is GST-inclusive already: shown as it is on an Inclusive GST (or
/// Cash) challan, without its GST on an Exclusive GST challan (₹100 → ₹84.75 at 18%)
Widget rateHints(M db, dynamic pid, dynamic party, void Function(double r) use, {double mul = 1, double? sellMul, double? partyRate}) {
  final H = <List<dynamic>>[
    // round 156: the party's own rate (Party-Wise Product Rates) – shown as it is, like the selling price
    ['Party rate', partyRate != null && partyRate > 0 ? partyRate : null, 1.0],
    // round 31: no "Selling" / "Avg cost" labels under the product (the selling price fills the rate by itself)
    ['Last to this party', truthy(party) ? lastSale(db, party, pid) : null, mul],
    ['Last purchase', lastBuy(db, pid), mul],
  ].where((h) => h[1] != null).map((h) => [h[0], h[2] == 1 ? h[1] : r2(n0(h[1]) * (h[2] as double))]).toList();
  if (H.isEmpty) return const SizedBox();
  return Wrap(
    spacing: 12,
    runSpacing: 2,
    children: [
      for (final h in H)
        Tooltip(
          message: 'Use ${money(h[1])}',
          child: InkWell(mouseCursor: kClick, 
            onTap: () => use(n0(h[1])),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${h[0]} ',
                    style: ts(size: Z.fsXs, color: C.acTx),
                  ),
                  TextSpan(
                    text: money(h[1]),
                    style: ts(size: Z.fsXs, color: C.acTx, w: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );
}

M madeBy(M? me) => {'by': str(me?['name']), 'byId': me?['id'] ?? ''};

_DocFormState? _devForm;

/// round 156 (tests): on the open form, set the party and / or pick a product on line [i]; → the line's rate box
String? devPartyPick({String? party, String? pid, int i = 0}) {
  final h = _devForm;
  if (h == null || !h.mounted) return null;
  if (party != null) h.devSet(h.bill.isEmpty ? 'GST' : h.bill, party, null);
  if (pid != null) h.pick(i, pid);
  return i < h.items.length ? str(h.items[i]['rv']) : null;
}

/// round 156 (tests): a rate typed by hand on line [i]
void devTypeRate(int i, String v) {
  final h = _devForm;
  if (h == null || !h.mounted) return;
  h.setL(i, 'rv', v);
}

/// development only (screenshots): fill the open form with [n] products, the last without a rate
void devFillSheet({int n = 3, bool exclusive = false, String? lastRate}) {
  final h = _devForm;
  if (h == null || !h.mounted) return;
  final d = h.db, cu = partiesOf(d).where((p) => p['type'] != 'Supplier').first;
  final ps = productsOf(d).where((p) => stockQtyFast(d, p['id']) > 20).take(n).toList();
  h.devSet('GST', str(cu['id']), exclusive ? false : null);
  if (exclusive) return;
  for (var k = 0; k < ps.length; k++) {
    final i = h.items.indexWhere((l) => !truthy(l['pid']));
    if (i < 0) h.addLine();
    final at = i < 0 ? h.items.length - 1 : i;
    h.pick(at, str(ps[k]['id']));
    h.setL(at, 'uq', '${(k + 1) * 2}');
    if (k == ps.length - 1) h.setL(at, 'rv', lastRate ?? '');
  }
}

/// development only (round 17): products added, then the product selection page opened again with the (+)
/// round 22 (dev): the multi-select product page – opened, 3 products ticked (qty 2, 3, 1); [add] then presses Add
void devMultiPick({bool add = false}) {
  Future.delayed(const Duration(milliseconds: 900), () => _devForm?.addProduct());
  Future.delayed(const Duration(milliseconds: 3200), () {
    final pk = devPicker, sel = pk?.widget.sel;
    if (pk == null || sel == null) return;
    final rows = pk.rows.where((r) => n0(r['stock']) > 5).take(3).toList();
    final qs = [2.0, 3.0, 1.0];
    for (var i = 0; i < rows.length; i++) {
      pk.devSetQ(str(rows[i]['id']), qs[i]);
    }
    if (add) {
      Future.delayed(const Duration(milliseconds: 700), () {
        if (pk.mounted) Navigator.of(pk.context).pop([for (final e in sel.qty.entries) (e.key, e.value)]);
      });
    }
  });
}

/// round 36 (dev): New challan → customer and 3 products ticked → Back on the picker (no Add) → the form is left
/// without saving → opened again: the draft is back (customer, products, quantities, rates)
void devDraft36({bool reopen = true}) {
  Future.delayed(const Duration(milliseconds: 900), () {
    final h = _devForm;
    if (h == null || !h.mounted) return;
    final cu = partiesOf(h.db).where((p) => p['type'] != 'Supplier' && dueStop(h.db, p['id']).isEmpty).first;
    h.devSet('GST', str(cu['id']), true);
  });
  Future.delayed(const Duration(milliseconds: 1400), () => _devForm?.addProduct());
  Future.delayed(const Duration(milliseconds: 3800), () {
    final pk = devPicker;
    if (pk == null) return;
    final rows = pk.rows.where((r) => n0(r['stock']) > 5).take(3).toList();
    final qs = [2.0, 3.0, 1.0];
    for (var i = 0; i < rows.length; i++) {
      pk.devSetQ(str(rows[i]['id']), qs[i]);
    }
    Future.delayed(const Duration(milliseconds: 700), () {
      if (pk.mounted) Navigator.of(pk.context).maybePop(); // Back – no Done / Add
    });
  });
  if (!reopen) return;
  Future.delayed(const Duration(milliseconds: 6500), () {
    final h = _devForm;
    if (h != null && h.mounted) Navigator.of(h.context).maybePop(); // leave the form without saving
  });
  Future.delayed(const Duration(milliseconds: 8000), () => openDoc('challan'));
}

/// round 30 (dev): Tax challan picked, then the product selection page (no "Select all", bigger category box + search)
void devPick30({bool tick = false}) {
  Future.delayed(const Duration(milliseconds: 900), () {
    final h = _devForm;
    if (h == null || !h.mounted) return;
    h.devSet('GST', str(partiesOf(h.db).where((p) => p['type'] != 'Supplier').first['id']), true);
    Future.delayed(const Duration(milliseconds: 400), () => h.addProduct());
  });
  if (tick)
    Future.delayed(const Duration(milliseconds: 3400), () {
      final pk = devPicker;
      if (pk == null) return;
      for (final r in pk.rows.take(2)) pk.devSetQ(str(r['id']), 1);
    });
}

/// round 24 (dev): pick a product that has no stock (qty 2) on the selection page and add it
void devNegPick() {
  Future.delayed(const Duration(milliseconds: 900), () => _devForm?.addProduct());
  Future.delayed(const Duration(milliseconds: 3400), () {
    final pk = devPicker, sel = pk?.widget.sel;
    if (pk == null || sel == null) return;
    final r = pk.rows.where((r) => n0(r['stock']) <= 0).firstOrNull;
    if (r == null) return;
    pk.devSetQ(str(r['id']), 2);
    Future.delayed(const Duration(milliseconds: 600), () {
      if (pk.mounted) Navigator.of(pk.context).pop([for (final e in sel.qty.entries) (e.key, e.value)]);
    });
  });
}

/// round 28 (dev): the pencil on line [i] – the Change product page, the line's product shown selected; [step] 1 = it is
/// unselected, 2 = another product is selected instead
void devChangeLine({int i = 0, int step = 0}) {
  Future.delayed(const Duration(milliseconds: 1500), () => _devForm?.addProduct(i));
  if (step == 0) return;
  Future.delayed(const Duration(milliseconds: 4500), () {
    final one = devPicker?.widget.one;
    if (one == null) return;
    one.clear();
    if (step < 2) return;
    final r = devPicker!.rows.where((r) => str(r['id']) != one.current && !devPicker!.widget.added.contains(str(r['id']))).skip(1).firstOrNull;
    if (r != null) one.toggle(str(r['id']), str(r['name']));
  });
}

/// round 29 (dev): a Tax challan (Inclusive) with the product [code] (qty 1), then [then] = 'exc' / 'cash' / 'exc-inc'
void devRate29(String code, String then) {
  Future.delayed(const Duration(milliseconds: 1500), () {
    final h = _devForm;
    if (h == null || !h.mounted) return;
    final d = h.db, cu = partiesOf(d).where((p) => p['type'] != 'Supplier').first;
    final p = productsOf(d).where((p) => p['code'] == code).first;
    h.devSet('GST', str(cu['id']), true);
    h.pick(0, str(p['id']));
    h.setL(0, 'uq', '1');
  });
  Future.delayed(const Duration(milliseconds: 2500), () {
    final h = _devForm;
    if (h == null || !h.mounted) return;
    if (then.startsWith('exc')) h.devMode('GST', false);
    if (then == 'cash') h.devMode('CASH', true);
    if (then == 'exc-inc') Future.delayed(const Duration(milliseconds: 500), () => h.devMode('GST', true));
  });
}

/// round 24 (dev): open the selection page again on the form (the products already added show their quantity)
void devReopenPicker() => _devForm?.addProduct();

void devReopenSheet() {
  devFillSheet(n: 2);
  Future.delayed(const Duration(milliseconds: 1200), () => _devForm?.addProduct());
}

/// round 38 (dev): a Tax challan with two products and a 10% discount
void devDiscount38() {
  final h = _devForm;
  if (h == null || !h.mounted) return;
  final d = h.db, cu = partiesOf(d).where((p) => p['type'] != 'Supplier' && dueStop(d, p['id']).isEmpty).first;
  final ps = productsOf(d).where((p) => stockQtyFast(d, p['id']) > 20 && n0(p['gst']) > 0).take(2).toList();
  h.devSet('GST', str(cu['id']), null);
  for (var k = 0; k < ps.length; k++) {
    if (k > 0) h.addLine();
    h.pick(k, str(ps[k]['id']));
    h.setL(k, 'uq', '${k + 2}');
  }
  // ignore: invalid_use_of_protected_member
  h.setState(() {
    h.disc = '10';
    h.discMode = '%';
  });
}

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
/// round 21 (dev): pick the customer (and a narration / bill type) on the open form
void devSetParty(String id, {String nar = '', String bill = ''}) {
  final h = _devForm;
  if (h == null || !h.mounted) return;
  // ignore: invalid_use_of_protected_member
  h.setState(() {
    h.party = id;
    if (nar.isNotEmpty) h.nar = nar;
    if (bill.isNotEmpty) h.bill = bill;
  });
}

/// round 21 (dev): press Save on the open form
void devSave() {
  final h = _devForm;
  if (h != null && h.mounted) h.save();
}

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
Future<void> openDoc(String kind, {M? init}) async {
  // round 119: only the rows of the challan's (quotation's) party are loaded; another party picked on the form is
  // loaded when it is picked
  // round 150: a loader while the party's rows come; a second click meanwhile is ignored
  if (!await Opening.run(init == null ? 'form' : 'edit form', () => store.need(parties: [if (truthy(init?['party'])) init!['party']]))) return;
  final okEdit = init != null && init['status'] == 'Approved' && kind != 'quote';
  final title = kind == 'quote'
      ? (truthy(init?['id']) && quotesOf(store.db!).any((x) => eqId(x['id'], init!['id'])) ? 'Edit quotation ${init!['no']}' : 'New Quotation')
      : kind == 'sale'
      ? (init != null ? 'Edit sale ${init['no']}${okEdit ? ' (approved)' : ''}' : 'Sale without challan')
      : init != null
      ? 'Edit challan ${init['no']}${okEdit ? ' (approved)' : ''}'
      : 'New Challan';
  return openModal(
    (ctx) => DocForm(kind: kind, init: init),
    title: title,
    page: true,
    wide: true,
  );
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
  final _ek = GlobalKey<EntryKeysState>(); // round 103 (desktop): the keyboard layer of this form
  M get db0 => store.db!;
  M? get init => widget.init;
  /// round 148: GST + STP mode, a new challan / sale – the cursor starts on the Bill type (Tax or STP is picked first)
  bool get _billFirst => desktopApp && !Api.gstOnly && init == null && kind != 'quote';
  String get kind => widget.kind;
  bool get okEdit => init != null && init!['status'] == 'Approved' && kind != 'quote';
  bool get kc => kind != 'quote';
  /// round 154: the challan's own fields that a quotation has too – Narration, Bilty, Freight amount, Claim / Discount,
  /// round off and Create new product (same fields, same rules, same look as on a challan)
  bool get kx => true;
  /// round 154: the word for this form in hints and messages
  String get docWord => kind == 'quote' ? 'quotation' : kind == 'sale' ? 'sale' : 'challan';
  /// round 57: the projects used on earlier challans (suggestions for the Project box)
  List<String> get _projects => {for (final c in maps(db['challans'])) if (str(c['project']).isNotEmpty) str(c['project'])}.toList();
  // round 45: the bilty photo picked on this form (sent once the challan is saved)
  late final bilty = BiltyPick(base: kind == 'quote' ? '/quotations' : '/challans'); // round 154: a quotation's bilty too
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

  // round 139: Alt + I in a ledger (Insert Voucher) – a new challan / sale on the date of the entry picked there
  final String? _ins = InsertVch.take();
  late final String _insParty = _ins == null ? '' : InsertVch.takeParty();
  late String date = _ins ?? str(init?['date']).ifEmpty(today());
  late String driver = str(init?['driver']), vehicle = str(init?['vehicle']), project = str(init?['project']), paper = str(init?['paperNo']), bill = str(init?['bill']);
  late String party = str(init?['party']).ifEmpty(_insParty);
  // round 16: optional delivery charge (challan / sale; GST is added on it on a Tax challan) and a narration (sale)
  late String dlv = n0(init?['dlv']) > 0 ? numStr(n0(init!['dlv'])) : '', nar = str(init?['nar']);

  /// what the delivery charge adds to the saved challan: its amount and the GST % on it (the highest GST % of the products)
  M dlvFields(List<M> ok) => kx && n0(dlv) > 0 ? {'dlv': r2(n0(dlv)), 'dlvGst': bill == 'GST' ? dlvRateFor(ok) : 0} : {};

  // round 38: optional discount on the products, as a % or a ₹ amount (on the rates as typed)
  late String disc = n0(init?['discPct']) > 0
      ? numStr(n0(init!['discPct']))
      : n0(init?['disc']) > 0
      ? numStr(n0(init!['disc']))
      : '';
  late String discMode = n0(init?['discPct']) > 0 ? '%' : '₹';
  // round 69: the tab above the box – Discount (taken off, the default) or Claim (added to the total)
  late bool claim = truthy(init?['claim']);
  M discFields() => kx && n0(disc) > 0 ? {...(discMode == '%' ? {'discPct': r2(n0(disc))} : {'disc': r2(n0(disc))}), if (claim) 'claim': true} : {};

  // round 41: the GST bill amount and the Cash part of an approved Tax challan can be changed here (the admin). They
  // always add up to the challan total; the Cash part is what is stored (the challan's STP), as at approval.
  late String cashTxt = n0(init?['stp']) > 0 ? numStr(r2(n0(init!['stp']))) : '';
  String? gstTyped; // what was typed in "GST bill amount" (null: shown as total − Cash part)
  bool get splitOn => okEdit && bill == 'GST' && ctl.me?['role'] == 'admin' && !Api.gstOnly; // round 91: GST + STP view only
  double get cashPart => splitOn ? r2(n0(cashTxt)) : 0;

  /// round 21: new challans and sales are rounded to whole rupees; a challan made before round 21 keeps its exact total
  // round 75: a challan / sale is always rounded (Add and Edit) – the preview and the saved challan are the same
  // round 154: a quotation is rounded the same way (its total is the challan's total later)
  bool get roundOn => kx;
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

  // ── round 36: drafts. A new form (not an edit) left without saving keeps what was entered; opening it again brings
  // it back. Written a second after each change and when the form closes; removed on save or "Discard draft".
  bool get _drafts => init == null && _ins == null; // round 139: an inserted entry neither restores nor writes a draft
  String get _dUser => str(ctl.me?['id'] ?? ctl.me?['username']);
  String get _dKind => 'doc-$kind';
  bool _saved = false;
  String _draftAgo = '';
  Timer? _draftT;
  String _draftLast = '';

  bool get _hasContent => party.isNotEmpty || items.any((l) => truthy(l['pid'])) || nar.trim().isNotEmpty || vehicle.trim().isNotEmpty || driver.trim().isNotEmpty || dlv.trim().isNotEmpty || disc.trim().isNotEmpty;

  M _draftData() => {'date': date, 'driver': driver, 'vehicle': vehicle, 'project': project, 'paper': paper, 'bill': bill, 'party': party, 'dlv': dlv, 'disc': disc, 'discMode': discMode, 'claim': claim, 'nar': nar, 'ov': ov, 'inc': inc, 'items': items};

  void _draftWrite() {
    _draftT?.cancel();
    if (!_drafts || _saved) return;
    if (!_hasContent) {
      if (_draftLast.isNotEmpty) Drafts.clear(_dUser, _dKind);
      _draftLast = '';
      return;
    }
    final d = _draftData(), j = _dj(d);
    if (j == _draftLast) return;
    _draftLast = j;
    Drafts.save(_dUser, _dKind, d);
  }

  String _dj(Object o) {
    try {
      return jsonEncode(o);
    } catch (_) {
      return '';
    }
  }

  void _draftSoon() {
    if (!_drafts || _saved) return;
    _draftT?.cancel();
    _draftT = Timer(const Duration(milliseconds: 900), _draftWrite);
  }

  bool _draftRestore() {
    final g = _drafts ? Drafts.load(_dUser, _dKind) : null;
    if (g == null) return false;
    final d = db;
    date = str(g['date']).ifEmpty(today());
    driver = str(g['driver']);
    vehicle = str(g['vehicle']);
    project = str(g['project']);
    paper = str(g['paper']);
    bill = str(g['bill']);
    party = partyById(d, g['party']) != null ? str(g['party']) : '';
    dlv = str(g['dlv']);
    disc = str(g['disc']);
    discMode = str(g['discMode']) == '%' ? '%' : '₹';
    claim = g['claim'] == true;
    nar = str(g['nar']);
    ov = g['ov'] is bool ? g['ov'] as bool : null;
    if (g['inc'] is bool) inc = g['inc'] as bool;
    // lines of products deleted since then are left out
    final ls = [
      for (final l in maps(g['items']))
        if (!truthy(l['pid']) || prod(d, l['pid']).isNotEmpty) {...l},
    ];
    items = ls.isEmpty ? [blankLine(d)] : ls;
    _draftAgo = Drafts.ago(g['_at']);
    _draftLast = _dj(_draftData());
    return true;
  }

  void _draftDiscard() {
    Drafts.clear(_dUser, _dKind);
    final d = db;
    setState(() {
      date = today();
      driver = vehicle = project = paper = bill = party = dlv = disc = nar = '';
      ov = null;
      inc = true;
      items = [blankLine(d)];
      _draftAgo = '';
      _draftLast = '';
      _oneBill();
    });
    notify('Draft discarded');
  }

  @override
  void dispose() {
    _draftWrite(); // leaving without saving keeps the draft
    if (identical(_devForm, this)) _devForm = null;
    store.removeListener(_onStore);
    PartyRates.changed.removeListener(_onRates);
    super.dispose();
  }

  void _onRates() {
    if (mounted) setState(() {});
  }

  // round 119: the party picked on the form has its rows loaded (dues, credit limit, last rates); the form redraws
  void _onStore() {
    if (mounted) setState(() {});
  }

  String _asked = '';
  void _needParty() {
    if (party.isEmpty || store.hasParty(party) || _asked == party) return;
    _asked = party;
    store.need(parties: [party]);
  }

  @override
  void initState() {
    super.initState();
    store.addListener(_onStore);
    _devForm = this;
    if (kind == 'challan') {
      // round 156: the party-wise rates (the form redraws when they come)
      PartyRates.changed.addListener(_onRates);
      PartyRates.load(force: true);
    }
    if (_ins != null && _insParty.isNotEmpty && partyById(db, _insParty) == null) party = ''; // round 139: not a party of this form
    ov = init != null ? truthy(init!['inter']) : null;
    final d = db;
    final incInit = init != null && billOf(init!) == 'GST' && truthy(init!['inc']);
    items = init != null
        ? maps(init!['items']).map((i) {
            // an inclusive challan stores the rate before GST: the rate is shown with GST again, as it was typed
            final e = <String, dynamic>{'pid': i['pid'], 'gd': gdOf(d, i), 'gst': str(i['gst'] ?? ''), ...lineEntry(prod(d, i['pid']), i, inc: incInit)};
            // round 101: a Cash (STP) challan's line keeps the product's GST %, ready for an edit to GST
            if (billOf(init!) != 'GST' && !(n0(e['gst']) > 0) && truthy(i['pid'])) e['gst'] = gstOfP(prod(d, i['pid']));
            if (kind == 'challan' && !(n0(i['rate']) > 0)) e['rv'] = ''; // round 14: a line saved without a rate stays empty
            return e;
          }).toList()
        : [blankLine(d)];
    // round 8: older lines of a sq.ft product with a piece size are shown in pieces with the rate per sq.ft (same amount)
    items = [
      for (final l in items)
        truthy(l['pid']) && sqPcs(prod(d, l['pid'])) && (l['uu'] != prod(d, l['pid'])['alt'] || l['rm'] != 's') ? relLine(d, relLine(d, l, 'uu', str(prod(d, l['pid'])['alt'])), 'rm', 's') : l,
    ];
    if (kind == 'challan' && init != null) items = [for (final l in items) _autoOnEdit(d, l)];
    _draftRestore();
    _oneBill();
  }

  /// round 182: an existing challan opened to edit – a line whose rate is still the product's selling price (the rate
  /// the form filled by itself when the challan was made) counts as filled by itself, so the party's fixed rate
  /// replaces it. A rate that was typed by hand (anything else) stays as it is.
  M _autoOnEdit(M d, M l) {
    if (!truthy(l['pid']) || str(l['rv']).isEmpty || l['_src'] != null) return l;
    final p = prod(d, l['pid']), sell = n0(p['sell']).toDouble();
    if (!(sell > 0)) return l;
    final def = n0(autoLineRv(p, l, r2(sell)));
    if ((n0(l['rv']) - def).abs() > 0.011) return l;
    return {...l, '_rv': l['rv'], '_src': 'sell', '_srcv': sell};
  }

  /// round 103 (desktop): only one bill type (GST mode → Tax Challan) – it is picked by itself
  void _oneBill() {
    // round 148: GST mode – GST / Tax is the bill type on every device
    if (Api.gstOnly && bill.isEmpty) bill = 'GST';
  }

  double base(M d, M l) => truthy(l['pid']) ? n0(lineVals(prod(d, l['pid']), l)['qty']) : 0;

  /// challan: the stock left in that godown for this line (other lines of the same product and godown count too).
  /// round 24: only shown – the quantity may go above it, and it may be below zero
  double? room(M d, int i, [List<M>? list]) {
    final ls = list ?? items, l = ls[i];
    if (!truthy(l['pid'])) return null;
    var other = 0.0;
    for (var j = 0; j < ls.length; j++) {
      if (j != i && eqId(ls[j]['pid'], l['pid']) && ls[j]['gd'] == l['gd']) other += base(d, ls[j]);
    }
    return r4(stockQtyFast(d, l['pid'], str(l['gd'])) - other);
  }

  void setL(int i, String k, String v) {
    final d = db;
    final n = [for (var j = 0; j < items.length; j++) j == i ? relLine(d, items[j], k, v) : items[j]];
    // round 24: no stock limit any more – a challan may take more than the stock (the stock goes negative); the line
    // only says so under the Qty (see qtyRate)
    setState(() => items = n);
  }

  /// round 156: Party-Wise Product Rates – on a challan, the party's own rate of the product (else null)
  /// round 165: an Exclusive GST challan takes the party's Excluding-GST rate first, otherwise the Including-GST rate
  double? partyRateOf(dynamic pid) => kind == 'challan' && party.isNotEmpty ? PartyRates.rateOf(party, pid, inc: bill == 'GST' ? inc : null) : null;

  /// round 165: Inclusive / Exclusive picked by hand (or an existing challan opened) – the party's rates no longer pick it
  late bool _incTouched = init != null;

  double? rateOf(M d, dynamic pid) {
    final p = prod(d, pid);
    final pr = partyRateOf(pid); // round 156: the party's rate first, then the selling price
    if (pr != null && pr > 0) return pr;
    if (n0(p['sell']) > 0) return n0(p['sell']);
    if (kc && avg(d, pid) > 0) return r2(avg(d, pid));
    return null;
  }

  /// round 29/30: the selling price saved on a product is the rate shown on every challan – Inclusive GST, Exclusive
  /// GST and Cash. Round 30: Exclusive no longer takes GST out of it (₹100 stays ₹100, GST ₹18 added on top);
  /// Inclusive shows ₹100 with the GST inside it (not ₹118, fixed in round 29).
  double sellMul(dynamic gst) => 1;

  /// round 29/30: Tax ↔ Cash challan or Inclusive ↔ Exclusive GST: a rate that was filled in by itself is filled in again
  /// for the new choice (the selling price stays as it is; an average cost gets GST added on Inclusive), so the amounts
  /// and totals are right straight away. A rate typed by hand is kept as typed.
  void switchMode(String b2, bool inc2) {
    // round 101: STP (Cash) → GST: a line saved on a Cash challan may carry GST 0 % – it takes the product's GST % so
    // the GST %, the GST value and the totals are right at once (they showed 0 %)
    if (b2 == 'GST') items = [for (final l in items) gstLine(l)];
    if (bill.isEmpty || (b2 == bill && inc2 == inc)) return;
    final incl2 = b2 == 'GST' && inc2;
    items = [
      for (final l in items)
        if (!truthy(l['pid']) || l['_src'] == null || l['_rv'] != l['rv'])
          l
        else
          () {
            final g = l['gst'] ?? 18, v = n0(l['_srcv']).toDouble();
            final r = l['_src'] == 'sell' ? r2(v) : r4(v * (incl2 ? 1 + n0(g) / 100 : 1));
            final rv = autoLineRv(prod(db, l['pid']), l, r); // round 182: in the line's unit
            return {...l, 'rv': rv, '_rv': rv};
          }(),
    ];
  }

  /// round 101: a new challan for SPH 31/10/2016, Sanjay Dhannani or Gautam Budh Baap is an STP (Cash) challan by
  /// default (GST + STP view); Tax Challan can still be picked by hand for it
  bool _billPicked = false;
  void _cashDefault() {
    if (kind != 'challan' || init != null || _billPicked || Api.gstOnly) return;
    if (!Api.isCashParty(partyById(db, party))) return;
    if (bill == 'CASH') return;
    switchMode('CASH', inc);
    bill = 'CASH';
  }

  /// picking a product fills its selling price as the rate (average cost when no selling price) and the godown that has stock
  /// round 11: the product's GST % (18 when the product has none)
  String gstOfP(M p) => str(p['gst']).isEmpty ? '18' : str(p['gst']);

  /// round 101: a line's GST % for a Tax challan – its own when it has one above 0, else the product's (18 when none)
  M gstLine(M l) {
    if (!truthy(l['pid']) || n0(l['gst']) > 0) return l;
    final g = gstOfP(prod(db, l['pid']));
    return n0(g) > 0 ? {...l, 'gst': g} : l;
  }

  /// round 11: inclusive rates – a rate worked out before GST (selling price, last rate, cost) is shown with GST
  double incMul(dynamic gst) => incOn ? 1 + n0(gst) / 100 : 1;

  void pick(int i, String pid) {
    final d = db, p = prod(d, pid), G = godownsMineFirst(d);
    final gd = kc ? str((G.where((g) => stockQtyFast(d, pid, str(g['id'])) > 0).firstOrNull ?? G[0])['id']) : str(G[0]['id']);
    // round 29/30: a selling price is shown as it is (Inclusive, Exclusive and Cash); an average cost is before GST
    // (GST added on Inclusive, as before)
    final g = gstOfP(p), fromSell = n0(p['sell']) > 0 || (partyRateOf(pid) ?? 0) > 0; // round 156: a party rate is shown as it is, like the selling price
    final r0 = rateOf(d, pid), r = r0 == null ? null : (fromSell ? r2(r0 * sellMul(g)) : r4(r0 * incMul(g)));
    final rv = r != null ? numRaw(r) : null;
    setState(
      () => items = [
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
                  'rv': rv ?? items[j]['rv'],
                  // round 30: where the rate came from, to fill it again when Tax / Cash or Incl. / Excl. is switched
                  '_rv': rv,
                  '_src': rv == null ? null : (fromSell ? 'sell' : 'avg'),
                  '_srcv': r0,
                }
              : items[j],
      ],
    );
  }

  /// round 156: the party changed, or the party rates came from the server: a rate the form filled by itself (not typed)
  /// is filled again – the new party's own rate, else the selling price. Called at the start of build.
  String _rpParty = '', _rpBill = '';
  int _rpGen = -1;
  bool? _rpInc;
  /// → true when a rate was changed
  bool _syncPartyRates() {
    if (kind != 'challan') return false;
    // round 165: the GST type follows the party's rates of the products on the challan – only Excluding-GST rates →
    // Exclusive, Including or both → Inclusive – until Inclusive / Exclusive is picked by hand
    if (bill == 'GST' && !_incTouched && party.isNotEmpty) {
      final want = PartyRates.incFor(party, items.where((l) => truthy(l['pid'])).map((l) => l['pid']));
      if (want != null && want != inc) inc = want;
    }
    if (_rpParty == party && _rpGen == PartyRates.changed.value && _rpInc == inc && _rpBill == bill) return false;
    // round 182: the party rates did not load (no network when the form opened): asked again when a party is picked
    if (_rpParty != party && party.isNotEmpty && !PartyRates.loaded) PartyRates.load();
    _rpParty = party;
    _rpBill = bill;
    _rpGen = PartyRates.changed.value;
    _rpInc = inc;
    final d = db;
    var any = false;
    final n = [
      for (final l in items)
        if (!truthy(l['pid']) || l['_src'] == null || l['_rv'] != l['rv'])
          l
        else
          () {
            final p = prod(d, l['pid']), g = gstOfP(p), fromSell = n0(p['sell']) > 0 || (partyRateOf(l['pid']) ?? 0) > 0;
            final r0 = rateOf(d, l['pid']);
            if (r0 == null) return l;
            final r = fromSell ? r2(r0 * sellMul(g)) : r4(r0 * incMul(g)), rv = autoLineRv(p, l, r); // round 182: in the line's unit
            if (rv == l['rv']) return l;
            any = true;
            return {...l, 'rv': rv, '_rv': rv, '_src': fromSell ? 'sell' : 'avg', '_srcv': r0};
          }(),
    ];
    if (any) items = n;
    return any;
  }

  void useRate(int i, double r) => setState(
    () => items = [
      for (var j = 0; j < items.length; j++)
        j != i
            ? items[j]
            : sqPcs(prod(db, items[j]['pid']))
            ? {...items[j], 'rm': 's', 'rv': numRaw(r4(r))}
            : {...items[j], 'rm': 'u', 'rv': numRaw(r4(r * _fac(prod(db, items[j]['pid']), items[j]['uu'])))},
    ],
  );

  void addLine() => setState(() => items = [...items, blankLine(db)]);

  List<M> okLines(M d) => items
      .where((l) => truthy(l['pid']) && n0(l['uq']) > 0 && (rateOptional || str(l['rv']).isNotEmpty) && n0(l['rv']) >= 0)
      .map((l) => <String, dynamic>{'pid': l['pid'], if (kc) 'gd': l['gd'], 'gst': n0(l['gst']), ...lineVals(prod(d, l['pid']), l, inc: incOn)})
      .toList();

  bool interOf(M d) {
    if (noIgst) return false; // round 103 (desktop): CGST + SGST only, no IGST
    final pObj = partyById(d, party);
    return bill == 'GST' && (ov ?? isInter(firstSettings(d), pObj));
  }

  /// round 103 (desktop): saved once only, however many times Save / Ctrl + S / Enter is pressed
  Future<void> save() => saveOnce(this, _saveNow);

  Future<void> _saveNow() async {
    if (bill.isEmpty) return notify('Select the bill type first: Tax Challan or STP Challan');
    if (date.isEmpty) return notify('Select the date');
    if (party.isEmpty) return notify('Select the customer');
    // round 182: the party-wise rates are still loading (slow network): wait for them, and when they change a rate the
    // form filled by itself, show it first instead of saving the old rate
    if (kind == 'challan') {
      await PartyRates.load();
      if (!mounted) return;
      _rpGen = -1;
      if (_syncPartyRates()) {
        setState(() {});
        return notify('Party rates applied to the products – check the rates and press Save again');
      }
    }
    // round 119: the dues / credit limit / sale entries of this customer (and of the one it was before) are checked on
    // its own rows
    if (!await store.need(parties: [party, if (truthy(init?['party'])) init!['party']])) return;
    final d = db, me = ctl.me, gst = bill == 'GST', c0 = firstSettings(d) ?? {};
    if (phoneLayout) setState(() => items = items.where((l) => truthy(l['pid'])).toList());
    if (okEdit && challansOf(db0).any((r) => live(r) && eqId(r['ret'], init!['id']))) return notify('This challan has a sale return. Delete the return first, then edit the challan.');
    if (items.isEmpty || !items.any((l) => truthy(l['pid']))) return notify('Add at least one product');
    for (var idx = 0; idx < items.length; idx++) {
      final it = items[idx];
      if (!truthy(it['pid'])) return notify('Select product in line ${idx + 1}');
      if (!(n0(it['uq']) > 0)) return notify('Enter quantity for line ${idx + 1}');
      if ((str(it['rv']).isEmpty && !rateOptional) || !(n0(it['rv']) >= 0)) return notify('Enter rate for line ${idx + 1}');
      // round 59: an approved challan / a sale is approved at once, so its rate must be above 0 (same as the Approve screen)
      if (kind != 'quote' && !rateOptional && !(n0(it['rv']) > 0)) return notify('Line ${idx + 1}: rate must be more than 0 – an approved ${kind == 'sale' ? 'sale' : 'challan'} cannot have rate 0');
      if (gst && (str(it['gst']).isEmpty || double.tryParse(str(it['gst'])) == null)) return notify('Line ${idx + 1}: the product has no GST %. Set it in Products & Stock');
    }
    if (gst && !truthy(c0['gst'])) return notify('Add your company GSTIN in Settings before issuing Tax challans');
    final ok = okLines(d), inter = interOf(d);
    // round 24: no stock check – a challan / sale may take the stock below zero
    if (!hasProducts) dlv = '';
    if (dlv.trim().isNotEmpty && !(double.tryParse(dlv.trim()) != null && n0(dlv) >= 0)) return notify('Enter a valid freight amount, or leave it empty');
    if (!hasProducts) disc = '';
    final dE = discErr(ok, gst);
    if (dE.isNotEmpty) return notify(dE);
    final k = calc({'bill': bill, 'inter': inter, if (gst && inc) 'inc': true, 'items': ok, ...dlvFields(ok), ...discFields(), if (roundOn) 'ro': true});
    // round 41: GST bill + Cash part (approved Tax challan)
    if (splitOn) {
      final e = splitErr(k.total);
      if (e.isNotEmpty) return notify(e);
    }
    // round 21: 45 days of pending payment stops new challans for this customer (not Personal); only the admin may go on
    final stop = kc && init == null ? dueStop(d, party) : '';
    if (stop.isNotEmpty) {
      if (me?['role'] != 'admin') {
        await openModal(
          (ctx) => DueStopNote(msg: stop, party: party),
          title: 'Challan not allowed',
          maxWidth: 520,
        );
        return;
      }
      if (!await askConfirm('$stop\n\nYou are the admin. Make this challan anyway?', title: 'Payment pending ${dueAge(d, party)} days', okText: 'Make challan', danger: false)) return;
    }
    // round 131: the party credit limit (Cash + GST, challans waiting for approval included) stops everyone – there is
    // no way past it here; the admin raises the limit on the party. An edit counts only what it adds.
    final oldC = kc && truthy(init?['id']) ? challansOf(d).where((x) => eqId(x['id'], init!['id'])).firstOrNull : null;
    final addC = r2(k.total - (oldC != null && eqId(oldC['party'], party) && live(oldC) ? total(oldC) : 0));
    final cb = kc && !truthy(init?['ret']) && addC > 0.005 ? creditBlock(d, party, addC) : '';
    if (cb.isNotEmpty) {
      await openModal((ctx) => DueStopNote(msg: cb, party: party, hint: CREDIT_HINT), title: 'Credit limit reached', maxWidth: 520);
      return;
    }
    final ci = kc ? creditDaysIssue(d, party) : '';
    if (ci.isNotEmpty) {
      if (me?['role'] != 'admin') return notify('Cannot save: $ci. Ask the admin.');
      if (!await askConfirm('${pname(d, party)}: $ci\n\nSave anyway?', title: 'Credit Limit Warning', danger: false)) return;
    }
    var no = str(init?['no']);
    final tr = {'driver': driver.trim(), 'vehicle': vehicle.trim().toUpperCase(), if (kc) 'project': project.trim()}; // round 57: project
    String newChId = '';
    final moneyNote = okEdit ? paidNote(k.total) : ''; // round 150: what the edit does to money already received
    final saved = await store.save(slice: true, (d) {
      // round 46: Edit quotation – [init] is a saved quotation: it is changed in place (same number)
      final qOld = kind == 'quote' && truthy(init?['id']) ? quotesOf(d).where((x) => eqId(x['id'], init!['id'])).firstOrNull : null;
      if (qOld != null) {
        qOld.addAll({'date': date, 'party': party, 'bill': bill, 'inter': inter, 'items': ok});
        qOld.remove('inc');
        if (gst && inc) qOld['inc'] = true;
        // round 154: Freight, Claim / Discount, Narration and round off – the same as Edit Challan
        for (final x in const ['dlv', 'dlvGst', 'disc', 'discPct', 'claim', 'nar']) {
          qOld.remove(x);
        }
        qOld.addAll(dlvFields(ok));
        qOld.addAll(discFields());
        if (nar.trim().isNotEmpty) qOld['nar'] = nar.trim();
        qOld['ro'] = true;
        no = str(qOld['no']);
      } else if (kind == 'quote') {
        (d['quotes'] as List).add({
          'id': newChId = uid('Q'),
          'no': nextNo(quotesOf(d), 'QT-'),
          'date': date,
          'party': party,
          'bill': bill,
          'inter': inter,
          if (gst && inc) 'inc': true,
          'items': ok,
          'status': 'Open',
          // round 154: the same extra fields as a new challan
          if (nar.trim().isNotEmpty) 'nar': nar.trim(),
          'ro': true,
          ...dlvFields(ok),
          ...discFields(),
        });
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
        c.remove('disc');
        c.remove('discPct');
        c.remove('claim');
        c.addAll(discFields());
        c['nar'] = nar.trim(); // round 21: challans have a narration too
        c['ro'] = true; // round 75: Edit rounds off like Add (the preview shows it)
        // round 41: the Cash part typed here (0 = the whole challan is the GST bill); a Cash challan has none
        if (splitOn) c['stp'] = cashPart;
        if (bill != 'GST' && n0(c['stp']) > 0) c['stp'] = 0;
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
          'id': newChId = uid('H'),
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
          if (kind == 'sale') ...{'direct': true, 'paperNo': paper.trim()},
          if (nar.trim().isNotEmpty) 'nar': nar.trim(), // round 21: narration on challans and sales
          'ro': true, // round 21: automatic round off
          ...dlvFields(ok),
          ...discFields(),
        };
        no = str(c['no']);
        (d['challans'] as List).add(c);
      }
    });
    if (!saved) return; // refused by the server: its message is shown and the form stays open
    // round 45: the bilty photo goes to the shop's storage once the challan is on the server
    // round 154: a quotation's too (POST /quotations/:id/bilty)
    if (kx && bilty.changed) {
      final note = await bilty.apply(newChId.isNotEmpty ? newChId : str(init?['id']));
      if (note.isNotEmpty) notify(note, note.startsWith('The ${bilty.word} is saved') ? 'warn' : 'ok');
      if (note == 'Bilty photo saved' || note == 'Bilty photo removed') store.up();
    }
    if (_drafts) {
      _saved = true;
      _draftT?.cancel();
      Drafts.clear(_dUser, _dKind);
    }
    final noRate = kind == 'challan' ? ok.where((l) => !(n0(l['rate']) > 0)).length : 0;
    notify(
      'Saved ${kind == 'quote'
          ? 'quotation '
          : kind == 'sale'
          ? 'sale '
          : gst
          ? 'Tax challan '
          : 'STP challan '}$no${okEdit
          ? ' – stock, sale and party balance updated'
          : init != null
          ? ''
          : ' – waiting for admin approval'}${moneyNote.isNotEmpty && !moneyNote.endsWith('fully paid') ? ' · $moneyNote'.replaceAll(' on save', '') : ''}${noRate > 0 ? ' · rate to be added by the admin for $noRate product${noRate == 1 ? '' : 's'}' : ''}',
    );
    if (mounted) Navigator.of(context).pop();
  }

  void newParty() => openModal(
    (ctx) => PartyForm(
      kind: 'Customer',
      save: (f) {
        String? id;
        store.upSlice((d) => id = str(saveParty(d, f)['id'])); // round 119: a new customer has no rows yet
        Navigator.of(ctx).pop();
        setState(() => party = id ?? '');
      },
    ),
    title: 'New Customer',
    page: true,
    wide: true,
  );

  /// round 41: what is wrong with the GST bill / Cash part typed ('' = fine). The money already received on each part
  /// must still fit in it.
  String splitErr(double full) {
    final cash = cashPart;
    if (cashTxt.trim().isNotEmpty && !(double.tryParse(cashTxt.trim()) != null && n0(cashTxt) >= 0)) return 'Enter a valid STP part, or leave it empty';
    if (gstTyped != null && gstTyped!.trim().isNotEmpty && double.tryParse(gstTyped!.trim()) == null) return 'Enter a valid GST bill amount';
    if (cash > full - 0.005 && cash > 0) return 'The GST bill must be more than ₹0. The STP part can be at most ${money(r2(full - 1))}';
    // round 150: an approved and paid challan may be edited to any amount. Money already received is never
    // refused: the books work it out again on save (paid amount less than received → the rest is the party's advance;
    // more → the extra is outstanding). [paidNote] says which.
    return '';
  }

  /// round 150: on an edit of a challan that already has money received, what the new total does to it
  /// ('' = nothing received yet, or no change). Same rule as the books (settle): receipts clear dues oldest first and
  /// what is left over stays with the party as advance.
  String paidNote(double full) {
    if (init == null || !truthy(init!['id'])) return '';
    final got = r2(n0(init!['paid']) + (stpPaidOf(db0)[str(init!['id'])] ?? 0));
    if (got < 0.005) return '';
    final diff = r2(full - got);
    if (diff.abs() < 0.005) return '${money(got)} received · fully paid';
    if (diff < 0) return '${money(got)} received · new total ${money(full)} · ${money(-diff)} goes to the party\'s advance (credit) on save';
    return '${money(got)} received · new total ${money(full)} · ${money(diff)} will be outstanding from the party';
  }

  /// round 41: the two boxes – GST bill amount and Cash part – that always add up to the challan total
  Widget _split(double full) {
    final cash = cashPart, e = splitErr(full);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
      decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('GST bill and STP part', style: ts(w: FontWeight.w700)),
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 8),
          child: Text('Challan total ${money(full)} = GST bill + STP part. Change either one; the other follows. Totals, the party\'s GST and STP accounts and reports are worked out again on save.', style: ts(size: Z.fsXs, color: C.mu)),
        ),
        Grid(cols: 2, children: [
          Fld(
            l: 'GST bill amount (₹)',
            t: 'number',
            v: gstTyped ?? numStr(r2(full - cash)),
            c: (v) => setState(() {
              gstTyped = v;
              final g = double.tryParse(v.trim());
              cashTxt = v.trim().isEmpty || g == null ? '' : (r2(full - g) > 0.004 ? numStr(r2(full - g)) : '');
            }),
            hint: 'Billed with GST',
          ),
          Fld(
            l: 'STP part (₹)',
            t: 'number',
            v: cashTxt,
            c: (v) => setState(() {
              cashTxt = v;
              gstTyped = null;
            }),
            ph: '0',
            hint: 'Goes to the party\'s STP account',
          ),
        ]),
        if (e.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(e, style: ts(size: Z.fsXs, color: C.bad, w: FontWeight.w600))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    _needParty(); // round 119
    _syncPartyRates(); // round 156
    final d = db, me = ctl.me, G = godowns(d), gst = bill == 'GST', pObj = partyById(d, party), inter = interOf(d);
    final ok = okLines(d), k = calc({'bill': bill, 'inter': inter, if (incOn) 'inc': true, 'items': ok, ...dlvFields(ok), ...discFields(), if (roundOn) 'ro': true});
    final credit = kc && party.isNotEmpty ? creditBlock(d, party).ifEmpty(creditDaysIssue(d, party)) : '';
    // round 21: 30 days due → the name is red; 45 days → no new challan (the admin is only warned)
    final stop = kc && init == null && party.isNotEmpty ? dueStop(d, party) : '';
    final red = kc && party.isNotEmpty && stop.isEmpty && dueLevel(d, party).isNotEmpty ? dueNote(d, party) : ''; // round 131: from 30 days
    final profit = profitOf(d, {'bill': bill, if (incOn) 'inc': true, 'items': ok, ...discFields()});
    _draftSoon();
    return EntryKeys(key: _ek, onSave: save, onAdd: addProduct, child: CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyS, control: true): save, const SingleActivator(LogicalKeyboardKey.keyN, alt: true): addProduct},
      child: Focus(
        autofocus: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_draftAgo.isNotEmpty) DraftBar(ago: _draftAgo, onDiscard: _draftDiscard),
            if (okEdit) _hint('This challan is approved. Saving updates its stock, sale entries and the party balance. To change the money received on it, use Payments in the list.'),
            if (kind == 'sale') _hint('A direct sale entry – no challan is made. It waits for the admin to approve it; then stock, profit and the party balance update. It is listed under Sales.'),
            FormSec(
              ic: 'FileText',
              t:
                  '${kind == 'quote'
                      ? 'Quotation'
                      : kind == 'sale'
                      ? 'Sale'
                      : 'Challan'} details',
              d: 'Bill type, date and customer',
              cols: 1,
              children: [
                BillChoice(
                  first: _billFirst, // round 141: the cursor starts on the Party ledger (Customer); round 148: GST + STP mode – on the Bill type
                  v: bill,
                  c: (v) => setState(() {
                    switchMode(v, inc); // round 29: the lines are worked out again for Tax / Cash
                    bill = v;
                    _billPicked = true; // round 101: picked by hand – a party's default no longer changes it
                  }),
                ),
                Grid(
                  cols: 4,
                  children: [
                    Fld(l: 'Date', t: 'date', minDate: kind == 'quote' ? null : Api.entryMinDate, req: true, v: date, c: (v) => setState(() => date = v), hint: kind == 'quote' ? null : 'The number follows the financial year of this date'),
                    if (kind == 'sale') Fld(l: 'Paper challan no', v: paper, c: (v) => setState(() => paper = v), ph: 'Number on the hand-made challan'),
                    if (kc) ...[
                      Fld(l: 'Vehicle no', v: vehicle, c: (v) => setState(() => vehicle = v), ph: 'e.g. CG04 AB 1234'),
                      Fld(l: 'Driver name', v: driver, c: (v) => setState(() => driver = v), ph: 'Optional'),
                      Fld(l: 'Project', v: project, c: (v) => setState(() => project = v), ph: 'Optional', dl: _projects), // round 57
                    ],
                  ],
                ),
                Grid(
                  cols: 4,
                  fullRow: gst ? null : const [0],
                  children: [
                    // round 32: a selection page with Debtors and Creditors (type shown) instead of the dropdown
                    PartyBox(
                      first: !_billFirst, // round 141: the Party ledger has the cursor when the form opens and its list opens (Tally)
                      l: 'Customer',
                      req: true,
                      v: party,
                      c: (v) => setState(() {
                        party = v;
                        _cashDefault();
                      }),
                      title: 'Select customer',
                      prefer: 'Customer',
                      onNew: newParty,
                      e: credit.isNotEmpty ? '⚠ $credit' : (red.isNotEmpty ? '⚠ $red' : null),
                    ),
                    if (gst && !noIgst) // round 103: the desktop app is CGST + SGST only (no Supply type / IGST)
                      Fld(
                        l: 'Supply type',
                        v: inter ? 'I' : 'S',
                        c: (v) => setState(() => ov = v == 'I'),
                        o: const [
                          ['S', 'Intra-state (CGST + SGST)'],
                          ['I', 'Inter-state (IGST)'],
                        ],
                        hint: pObj != null && !truthy(pObj['gst']) ? 'Party has no GSTIN – treated as local sale' : null,
                      ),
                  ],
                ),
                // round 21: the 45-day stop, said plainly before anything is typed
                if (stop.isNotEmpty) DueStopBanner(msg: stop, admin: me?['role'] == 'admin'),
                // round 16: a narration on a Sale without challan; round 21: on challans too; round 154: on quotations
                if (kx)
                  Fld(
                    l: 'Narration (optional)',
                    v: nar,
                    c: (v) => setState(() => nar = v),
                    ph: kind == 'sale' ? 'e.g. Sold at the counter, delivered by own tempo' : 'e.g. Site delivery, rate as per phone talk',
                    hint: 'Optional · printed on the $docWord and shown on its details',
                    noCheck: true,
                  ),
              ],
            ),
            // round 45: Bilty photo – camera or gallery, on Add and Edit (stored on the shop's Wasabi storage)
            if (kx)
              FormSec(
                ic: 'Camera',
                t: 'Bilty photo',
                d: 'Take a photo of the transport bilty or pick one from the gallery',
                cols: 1,
                children: [BiltyBox(pick: bilty, challanId: init != null && truthy(init!['id']) ? str(init!['id']) : null, hasSaved: truthy(init?['bilty']))],
              ),
            FormSec(
              ic: 'Package',
              t: 'Products',
              d: '${ok.length} line${ok.length == 1 ? '' : 's'}${phoneLayout ? '' : ' · Alt + N adds a line'}',
              cols: 1,
              // round 18: with no products yet, the only (+) is here next to "Products"; after that it moves under the list
              // round 98: on a challan (with Create new product) both buttons are in the list itself – one above the other
              // while there is no product, side by side under the products after that
              // round 99: on a challan the buttons are always in the list, side by side (never in the header)
              action: hasProducts || _twoBtns
                  ? null
                  : Wrap(spacing: 8, runSpacing: 6, children: [
                      Btn('Add product', icon: 'Plus', tip: billOn ? 'Alt + N' : noBillMsg, onTap: billOn ? addProduct : null), // round 18: icon + text, as before
                      if (canNewProduct) _newProductBtn(),
                    ]),
              children: [
                // round 17: the added products first, then the (+), the Delivery amount, the Inclusive / Exclusive GST
                // choice and the totals
                if (phoneLayout) ...[
                  for (var i = 0, n = 0; i < items.length; i++)
                    if (truthy(items[i]['pid'])) _phoneLine(d, i, gst, ++n),
                  // round 99: no "No products yet" text on a challan (the two buttons say it); the bill-type hint stays
                  if (!items.any((l) => truthy(l['pid'])) && (!_twoBtns || !billOn))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        billOn ? 'No products yet. Tap "Add product" to select a product.' : '$noBillMsg, then add products.',
                        textAlign: TextAlign.center,
                        style: ts(size: Z.fsSm, color: C.mu),
                      ),
                    ),
                ] else
                  for (var i = 0; i < items.length; i++) _line(d, i, G, gst),
                if (_twoBtns) _prodBtns() else if (hasProducts) _addBtn(),
                if (kx || gst)
                  Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                    decoration: BoxDecoration(
                      color: C.mutedBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: C.bd),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (kx) _delivery(ok, gst),
                        if (kx) _discount(ok, gst),
                        if (gst)
                          gstIncChoice(
                            inc,
                            (v) => setState(() {
                              switchMode(bill, v); // round 29: ₹100 Inclusive ⇄ ₹84.75 Exclusive
                              inc = v;
                              _incTouched = true; // round 165
                            }),
                            lockInc: lockInc,
                          ),
                      ],
                    ),
                  ),
                // round 41: an approved Tax challan – the GST bill and the Cash part, and the totals split the same way
                if (splitOn && ok.isNotEmpty) _split(k.total),
                if (okEdit && ok.isNotEmpty && paidNote(k.total).isNotEmpty)
                  Container(
                    key: const ValueKey('paidNote'),
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(color: C.infoBg, borderRadius: BorderRadius.circular(10)),
                    child: Text(paidNote(k.total), style: ts(size: Z.fsXs, w: FontWeight.w600, color: C.info)),
                  ),
                docTotals(splitOn && cashPart > 0 && cashPart < k.total ? calc({'bill': bill, 'inter': inter, if (incOn) 'inc': true, 'items': ok, ...dlvFields(ok), ...discFields(), if (roundOn) 'ro': true, 'stp': cashPart}) : k, bill, inter, incOn, totalQtyText(db, ok)),
                if (me?['role'] == 'admin' && ok.isNotEmpty)
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'Profit on this ${kind == 'quote' ? 'quotation' : 'sale'} (at average cost): ',
                            style: ts(size: Z.fsXs, color: C.mu),
                          ),
                          TextSpan(
                            text: money(profit),
                            style: ts(size: Z.fsXs, w: FontWeight.w700, color: profit < 0 ? C.bad : C.ok),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            FormFoot(
              // round 22: Total Qty (all products' quantities added) next to the Total amount
              note: Text.rich(
                TextSpan(
                  style: ts(color: C.mu),
                  children: [
                    const TextSpan(text: 'Total Qty '),
                    TextSpan(
                      text: numStr(totalQty),
                      style: ts(w: FontWeight.w700, color: C.tx),
                    ),
                    const TextSpan(text: '   ·   Total '),
                    TextSpan(
                      text: money(k.total),
                      style: ts(w: FontWeight.w700, color: C.tx),
                    ),
                    if (!phoneLayout) const TextSpan(text: ' · Ctrl S saves · Esc / Back closes'),
                  ],
                ),
              ),
              children: [
                EntryBtn.cancel(child: Btn('Cancel', onTap: () => Navigator.of(context).pop())),
                EntryBtn.save(child: Btn.primary(
                  init != null
                      ? 'Save changes'
                      : 'Save ${kind == 'quote'
                            ? 'quotation'
                            : kind == 'sale'
                            ? 'sale'
                            : 'challan'}',
                  icon: 'Save',
                  onTap: save,
                )),
              ],
            ),
          ],
        ),
      ),
    ));
  }

  /// round 16: the optional Freight amount (called Delivery amount before round 20), with the GST that is added on it on a Tax challan
  Widget _delivery(List<M> ok, bool gst) {
    final a = n0(dlv), g = dlvRateFor(ok);
    final hint = a > 0
        ? gst
              ? '${money(a)} + ${numStr(g)}% GST ${money(r2(a * g / 100))} = ${money(r2(a * (1 + g / 100)))} · GST at the highest rate of the products'
              : 'Added to the $docWord total'
        : gst
        ? 'Optional · GST is added on it (at the highest GST % of the products)'
        : 'Optional · added to the $docWord total';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: phoneLayout ? double.infinity : 420),
          // round 18: only after at least one product is added
          child: Fld(
            l: 'Freight amount (₹)',
            t: 'number',
            v: hasProducts ? dlv : '',
            dis: !hasProducts,
            c: (v) => setState(() => dlv = v),
            ph: hasProducts ? '0.00' : 'Add a product first',
            hint: hasProducts ? hint : 'Add at least one product before entering the freight amount',
            noCheck: true,
          ),
        ),
      ),
    );
  }

  /// round 38: what is wrong with the discount typed, or ''
  String discErr(List<M> ok, bool gst) {
    if (disc.trim().isEmpty) return '';
    final v = double.tryParse(disc.trim());
    final w = claim ? 'claim' : 'discount';
    if (v == null || v < 0) return 'Enter a valid $w, or leave it empty';
    // round 69: a Claim is added to the total, so it has no upper limit
    if (claim) return '';
    if (discMode == '%' && v > 100) return 'Discount cannot be more than 100%';
    final b = discBase({'bill': bill, if (gst && incOn) 'inc': true, 'items': ok});
    if (discMode == '₹' && v > b + 0.005) return 'Discount cannot be more than the products total ${money(b)}';
    return '';
  }

  /// round 38: optional Discount on the products – % or ₹ – shown in the totals and on the printed challan
  Widget _discount(List<M> ok, bool gst) {
    final c = {'bill': bill, if (gst && incOn) 'inc': true, 'items': ok, ...discFields()};
    final b = discBase(c), a = discAmt(c), e = discErr(ok, gst);
    final hint = !hasProducts
        ? 'Add at least one product before entering a discount'
        : e.isNotEmpty
        ? null
        : a > 0
        ? 'Discount ${money(a)} on products ${money(b)}${gst ? ' · GST is worked out on the amount after discount' : ''}'
        : a < 0
        ? 'Claim + ${money(-a)} added to products ${money(b)}${gst ? ' · GST is worked out on the amount after the claim' : ''}'
        : claim
        ? 'Optional · added to the products (not the freight)${gst && incOn ? ', on the rates incl. GST' : ''}'
        : 'Optional · off the products (not the freight)${gst && incOn ? ', on the rates incl. GST' : ''}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: phoneLayout ? double.infinity : 420),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            // round 69: two tabs above the one box – Claim (+ to the total) and Discount (− from it, the default)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Seg(
                v: claim ? 'claim' : 'disc',
                c: (v) => setState(() => claim = v == 'claim'),
                o: const [
                  ['claim', 'Claim'],
                  ['disc', 'Discount'],
                ],
              ),
            ),
            Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Fld(
                  l: '${claim ? 'Claim' : 'Discount'} ${discMode == '%' ? '(%)' : '(₹)'}',
                  t: 'number',
                  v: hasProducts ? disc : '',
                  dis: !hasProducts,
                  e: e,
                  c: (v) => setState(() => disc = v),
                  ph: hasProducts ? '0' : 'Add a product first',
                  hint: hint,
                  noCheck: true,
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Seg(
                  v: discMode,
                  c: (v) => setState(() => discMode = v),
                  o: const [
                    ['₹', '₹'],
                    ['%', '%'],
                  ],
                ),
              ),
            ],
          ),
          ]),
        ),
      ),
    );
  }

  Widget _hint(String s) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      s,
      style: ts(size: Z.fsXs, color: C.mu),
    ),
  );

  double lineAmt(M d, M it, bool gst) {
    final v = truthy(it['pid']) ? lineVals(prod(d, it['pid']), it, inc: gst && inc) : {'qty': 0, 'rate': 0};
    return n0(v['qty']) * n0(v['rate']) * (1 + (gst ? n0(it['gst']) / 100 : 0));
  }

  /// round 17: the product selection page (search, 10 products at a time, more while scrolling). Tapping a product adds
  /// it as a new line and closes the page; the (+) opens it again. [at] = a line whose product is changed instead.
  /// round 64: the same product may be on the document more than once (e.g. two rates of one product): the "Change
  /// product" page offers every product, and each line keeps its own Qty and Rate.
  Future<void> addProduct([int? at]) async {
    // round 28: no products before the bill type (Tax Challan / Cash Challan) is picked
    if (bill.isEmpty) return notify(noBillMsg);
    final change = at != null && at < items.length && truthy(items[at]['pid']);
    if (!change) return _addMany();
    // round 28: the pencil / tap on a line opens "Change product" – its product shown selected; unselect it, select another
    final cur = str(items[at]['pid']);
    final pid = await pickReplacePage(stock: kc, current: cur);
    if (pid == null || !mounted) return;
    var i = at < items.length ? at : items.indexWhere((l) => !truthy(l['pid']));
    if (i < 0) {
      setState(() => items = [...items, blankLine(db)]);
      i = items.length - 1;
    }
    pick(i, pid);
    _flash(i);
  }

  /// round 22: tick several products on the selection page (each with its quantity) and add them all at once
  /// round 24: the products already on the form open ticked with their quantity; what is changed there (+ / −, typed,
  /// taken off) is changed on the form too, so the two always show the same quantity
  /// round 64: a product on two or more lines is not ticked on the page (its lines are changed on the form); ticking it
  /// there adds one more line of it
  /// round 148 (desktop app): the page always ADDS – a product picked again goes on a new line (its own Qty and rate),
  /// it no longer changes the line already there (that line is changed on the form)
  Future<void> _addMany() async {
    final pre = docSingles(desktopApp ? <M>[] : items);
    final got = await pickProductsPage(stock: kc, pre: pre);
    if (got == null || !mounted) return;
    final want = {for (final (pid, q) in got) pid: q};
    // products taken off on the selection page leave the form
    for (var i = items.length - 1; i >= 0; i--) {
      final pid = str(items[i]['pid']);
      if (pre.containsKey(pid) && !want.containsKey(pid)) removeLine(i);
    }
    var changed = 0, added = 0;
    final done = <int>[];
    for (final (pid, q) in got) {
      final at = pre.containsKey(pid) ? items.indexWhere((l) => str(l['pid']) == pid) : -1;
      if (at >= 0) {
        // already on the form: the quantity from the selection page
        if (n0(items[at]['uq']) != q) {
          setL(at, 'uq', numStr(q));
          changed++;
          done.add(at);
        }
        continue;
      }
      var i = items.indexWhere((l) => !truthy(l['pid']));
      if (i < 0) {
        setState(() => items = [...items, blankLine(db)]);
        i = items.length - 1;
      }
      pick(i, pid);
      setL(i, 'uq', numStr(q));
      added++;
      done.add(i);
    }
    final removed = pre.keys.where((p) => !want.containsKey(p)).length;
    if (done.isNotEmpty) _flash(done.first, keys: true);
    final parts = [if (added > 0) '$added added', if (changed > 0) '$changed qty updated', if (removed > 0) '$removed removed'];
    if (parts.isNotEmpty) notify('Products: ${parts.join(', ')}', 'ok');
  }

  /// highlight a line for a moment and scroll it into view
  int? hi;
  final lineKeys = <int, GlobalKey>{};
  void _flash(int i, {bool keys = false}) {
    setState(() => hi = i);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = lineKeys[i]?.currentContext;
      if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 250), alignment: .2);
      // round 102 (desktop): after products are added from the keyboard the cursor goes to the first one's Qty
      if (keys && c != null && mounted) {
        final ek = _ek.currentState; // round 103: the form's own keyboard layer (it is below this State)
        if (ek != null) Future.delayed(const Duration(milliseconds: 300), () => c.mounted ? ek.focusInside(c) : null);
      }
    });
    Future.delayed(const Duration(milliseconds: 1800), () {
      if (mounted && hi == i) setState(() => hi = null);
    });
  }

  /// round 64: the same product once more, as a new line under this one (its own Qty and Rate)
  void copyLine(int i) {
    if (i >= items.length || !truthy(items[i]['pid'])) return;
    final l = items[i];
    setState(() {
      items = [...items]..insert(i + 1, {...l, 'uq': '', 'rv': l['rv']});
      lineKeys.clear();
    });
    notify('${str(prod(db, l['pid'])['name']).ifEmpty('Product')} added again – enter its Qty', 'ok');
    _flash(i + 1);
  }

  void removeLine(int i) => setState(() {
    items = [...items]..removeAt(i);
    if (!hasProducts) dlv = ''; // round 18: no products → no delivery amount
    lineKeys.clear();
    hi = null;
  });

  void devDlv(String v) => setState(() => dlv = v);
  // round 29 (dev): switch Tax / Cash and Inclusive / Exclusive the way the buttons do
  void devMode(String b, bool incl) => setState(() {
    switchMode(b, incl);
    bill = b;
    inc = incl;
  });
  void devSet(String b, String p, bool? incl) => setState(() {
    bill = b;
    party = p;
    if (incl != null) inc = incl;
  });

  /// round 17 (phone): an added product as a card – number, product, amount and remove on top, then its Qty / Rate
  /// (and godown) right in the form
  Widget _phoneLine(M d, int i, bool gst, int n) {
    final it = items[i], G = godowns(d), p = prod(d, it['pid']);
    final amt = lineAmt(d, it, gst), on = hi == i;
    return AnimatedContainer(
      key: lineKeys.putIfAbsent(i, () => GlobalKey()),
      duration: const Duration(milliseconds: 220),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: on ? C.acSoft : C.card,
        border: Border.all(color: on ? C.ac : C.bd, width: on ? 1.5 : 1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 22,
                height: 22,
                margin: const EdgeInsets.only(top: 1),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: C.ac, shape: BoxShape.circle),
                child: Text(
                  '$n',
                  style: ts(size: 11, w: FontWeight.w700, color: Colors.white),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      str(p['name']),
                      style: ts(size: 14.5, w: FontWeight.w700),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      [str(p['code']), catName(d, p['cid'])].where((x) => x.isNotEmpty).join(' · ').ifEmpty('—'),
                      style: ts(size: Z.fsXs, color: C.mu),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(money(amt), style: ts(w: FontWeight.w700)),
              // round 28: the pencil changes this line's product (keeps the qty) without deleting the line
              InkWell(mouseCursor: kClick, 
                borderRadius: BorderRadius.circular(14),
                onTap: () => addProduct(i),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 2, 4, 4),
                  child: Tooltip(
                    message: 'Change product',
                    child: Ic('Pencil', size: 16, color: C.acIc),
                  ),
                ),
              ),
              // round 64: the same product once more (a second line, e.g. at another rate)
              InkWell(mouseCursor: kClick, 
                borderRadius: BorderRadius.circular(14),
                onTap: () => copyLine(i),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 2, 4),
                  child: Tooltip(
                    message: 'Add this product again',
                    child: Ic('PlusCircle', size: 16, color: C.acIc),
                  ),
                ),
              ),
              InkWell(mouseCursor: kClick, 
                borderRadius: BorderRadius.circular(14),
                onTap: () => removeLine(i),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 2, 4),
                  child: Tooltip(
                    message: 'Remove this product',
                    child: Ic('Trash', size: 16, color: C.bad),
                  ),
                ),
              ),
            ],
          ),
          rateHints(d, it['pid'], party, (r) => useRate(i, r), mul: incMul(it['gst']), sellMul: sellMul(it['gst']), partyRate: partyRateOf(it['pid'])),
          if (kc && G.length > 1)
            Fld(
              l: 'Godown',
              ns: true,
              v: it['gd'],
              c: (v) => setL(i, 'gd', v),
              o: G
                  .map(
                    (g) => [
                      g['id'],
                      '${g['name']} · ${() {
                        final (q, u) = pieceQty(p, stockQtyFast(d, it['pid'], str(g['id'])));
                        return '${numStr(q)} $u';
                      }()}',
                    ],
                  )
                  .toList(),
            ),
          ...qtyRate(d, it, (k, v) => setL(i, k, v), gst: gst, room: kc ? room(d, i) : null, row: true, inc: incOn, rateOptional: rateOptional),
          if (gst)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'incl. ${numStr(n0(it['gst']))}% GST${incOn ? ' (included in the rate)' : ' (added on the rate)'}',
                style: ts(size: Z.fsXs, color: C.mu),
              ),
            ),
        ],
      ),
    );
  }

  /// round 17: the product of a line – opens the product selection page (no dropdown)
  Widget _prodBtn(M d, int i) {
    final it = items[i], has = truthy(it['pid']), p = has ? prod(d, it['pid']) : const <String, dynamic>{};
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'Product',
                  style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2),
                ),
                TextSpan(
                  text: ' *',
                  style: ts(size: Z.fsSm, color: C.bad),
                ),
              ],
            ),
          ),
          const SizedBox(height: 5),
          // round 103 (desktop): the keyboard reaches the Product box – Enter opens the product list (on an empty line),
          // or goes on to the Qty when the line has its product (F2 / Space change it)
          KeyTap(
            filled: has,
            autoOpen: billOn, // round 104: the first time the cursor comes here the Select Product list opens by itself
            onOpen: !has && !billOn ? null : () => addProduct(i),
            child: Material(
            color: has ? C.card : (billOn ? C.acSoft : C.mutedBg),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: has || !billOn ? C.bd : C.ac.withValues(alpha: .5)),
            ),
            child: InkWell(mouseCursor: kClick, 
              borderRadius: BorderRadius.circular(8),
              onTap: !has && !billOn ? null : () => addProduct(i),
              child: Container(
                constraints: BoxConstraints(minHeight: Z.hIn),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                child: Row(
                  children: [
                    Ic(has ? 'Package' : 'Search', size: 15, color: has || !billOn ? C.mu : C.acIc),
                    const SizedBox(width: 8),
                    Expanded(
                      child: has
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  str(p['name']),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ts(w: FontWeight.w600),
                                ),
                                Text(
                                  [str(p['code']), catName(d, p['cid'])].where((x) => x.isNotEmpty).join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: ts(size: 11, color: C.mu),
                                ),
                              ],
                            )
                          : Text(
                              billOn ? 'Select product' : 'Select ${kind == 'challan' ? 'challan' : 'bill'} type first',
                              style: ts(color: billOn ? C.acTx : C.mu, w: FontWeight.w600),
                            ),
                    ),
                    // round 28: a pencil to change the product (the page shows it selected; unselect, select another)
                    if (has) ...[
                      Ic('Pencil', size: 14, color: C.acIc),
                      const SizedBox(width: 4),
                      Text(
                        'Change',
                        style: ts(size: Z.fsXs, color: C.acTx, w: FontWeight.w600),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          )),
        ],
      ),
    );
  }

  bool get hasProducts => items.any((l) => truthy(l['pid']));

  /// round 28: Add product stays disabled until the bill type is picked
  bool get billOn => bill.isNotEmpty;
  String get noBillMsg => kind == 'quote' ? 'Select the bill type first: Tax or STP' : 'Select the ${kind == 'challan' ? 'challan' : 'bill'} type first: Tax Challan or STP Challan';

  /// round 22: the quantities of all products on the form added together (as typed, e.g. 2 + 3 = 5)
  double get totalQty => r2(items.where((l) => truthy(l['pid'])).fold(0.0, (a, l) => a + n0(l['uq'])));

  /// round 17: the small round (+) that opens the product selection page
  Widget _plus() => Tooltip(
    message: 'Add product (Alt + N)',
    child: Material(
      color: C.acSoft,
      shape: CircleBorder(side: BorderSide(color: C.ac.withValues(alpha: .45))),
      child: InkWell(mouseCursor: kClick, 
        customBorder: const CircleBorder(),
        onTap: addProduct,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Center(child: Ic('Plus', size: 18, color: C.acIc)),
        ),
      ),
    ),
  );

  /// round 18: the (+) under the added products, in the middle
  Widget _addBtn() => Padding(
    padding: const EdgeInsets.only(top: 2, bottom: 12),
    child: Center(
      child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 6, children: [
        KeyTap(skipIfNone: true, onOpen: billOn ? addProduct : null, child: Btn('Add product', icon: 'Plus', tip: billOn ? 'Alt + N' : noBillMsg, onTap: billOn ? addProduct : null)),
        if (canNewProduct) _newProductBtn(),
      ]),
    ),
  );

  /// round 99: Add product and Create new product on Create / Edit Challan – always in one row, Add product on the
  /// left and Create new product on the right, with or without products. On a phone both fill the row (Create new
  /// product gets the wider part) and the full labels show: if a phone is too narrow the text gets a little smaller,
  /// it is never cut with "…". On a wide screen they keep their own size at the two ends of the row.
  /// (round 98 had them one above the other while the challan was empty.)
  Widget _prodBtns() {
    Widget b(String label, String icon, VoidCallback? onTap, String tip, {bool prim = false}) {
      final dis = onTap == null;
      final fg = prim ? Colors.white : C.tx;
      final w = Opacity(
        opacity: dis ? .5 : 1,
        child: Material(
          color: prim ? C.ac : C.card,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            key: ValueKey('r98-$label'),
            borderRadius: BorderRadius.circular(10),
            mouseCursor: dis ? SystemMouseCursors.forbidden : SystemMouseCursors.click,
            onTap: onTap,
            child: Container(
              height: 42,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(border: Border.all(color: prim ? C.ac : C.bdIn), borderRadius: BorderRadius.circular(10)),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Ic(icon, size: 16, color: prim ? Colors.white : C.mu),
                    const SizedBox(width: 6),
                    Text(label, key: ValueKey('r99-label-$label'), maxLines: 1, softWrap: false, style: ts(size: 13.5, w: FontWeight.w600, color: fg)),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
      return Tooltip(message: tip, child: w);
    }

    // round 103 (desktop): Enter on Add product opens the product list; Esc there (nothing added) goes on to the next input
    final add = KeyTap(skipIfNone: true, onOpen: billOn ? addProduct : null, child: b('Add product', 'Plus', billOn ? addProduct : null, billOn ? 'Alt + N' : noBillMsg, prim: true));
    final mk = canNewProduct ? b('Create new product', 'Package', billOn ? createNewProduct : null, billOn ? 'Make a product that is not in the list yet' : noBillMsg) : null;
    return Padding(
      key: const ValueKey('r99-prod-btns'),
      padding: EdgeInsets.only(top: hasProducts ? 2 : 6, bottom: 12),
      child: LayoutBuilder(builder: (ctx, c) {
        if (c.maxWidth >= 520) {
          return Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            ConstrainedBox(constraints: const BoxConstraints(minWidth: 170), child: add),
            if (mk != null) ConstrainedBox(constraints: const BoxConstraints(minWidth: 210), child: mk),
          ]);
        }
        return Row(children: [
          Expanded(flex: 2, child: add),
          if (mk != null) ...[const SizedBox(width: 10), Expanded(flex: 3, child: mk)] else const Spacer(flex: 3),
        ]);
      }),
    );
  }

  /// round 97: "Create new product" next to "Add product" on Create Challan and Edit Challan (for users who may add
  /// products). It opens the New product page on top of this form; after saving, that page closes, this same form
  /// (Create or Edit, with everything typed so far) is shown again and the new product is added as a line.
  // round 154: on a quotation too
  bool get canNewProduct => (kind == 'challan' || kind == 'quote') && can(ctl.me, 'product', 'a');
  /// round 99: Add product + Create new product side by side in the list (challan; round 154: quotation too)
  bool get _twoBtns => kind == 'challan' || kind == 'quote';
  Widget _newProductBtn() => Btn(
    'Create new product',
    icon: 'Package',
    tip: billOn ? 'Make a product that is not in the list yet' : noBillMsg,
    onTap: billOn ? createNewProduct : null,
  );
  Future<void> createNewProduct() async {
    if (bill.isEmpty) return notify(noBillMsg);
    await openModal(
      (ctx) => ProductForm(
        done: () {},
        onSaved: (pid) {
          if (!mounted) return;
          var i = items.indexWhere((l) => !truthy(l['pid']));
          if (i < 0) {
            setState(() => items = [...items, blankLine(db)]);
            i = items.length - 1;
          }
          pick(i, pid);
          if (n0(items[i]['uq']) <= 0) setL(i, 'uq', '1');
          _flash(i);
        },
      ),
      title: 'New product',
      page: true,
      wide: true,
    );
  }

  Widget _line(M d, int i, List<M> G, bool gst) {
    final it = items[i];
    final amt = lineAmt(d, it, gst);
    // round 103: a plain Container – the animated one painted a half-way border (bottom line → rounded box) that
    // Flutter cannot draw (an error in the log while a line was being highlighted)
    return Container(
      key: lineKeys.putIfAbsent(i, () => GlobalKey()),
      padding: EdgeInsets.fromLTRB(hi == i ? 8 : 0, hi == i ? 8 : 0, hi == i ? 8 : 0, 10),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: hi == i ? C.acSoft : null,
        borderRadius: hi == i ? BorderRadius.circular(10) : null,
        border: hi == i
            ? Border.all(color: C.ac)
            : Border(
                bottom: BorderSide(color: C.bd, style: BorderStyle.solid),
              ),
      ),
      child: LayoutBuilder(
        builder: (ctx, cons) {
          final pw = cons.maxWidth < 600 ? cons.maxWidth : (cons.maxWidth * .42).clamp(360.0, 560.0);
          return Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.start,
            children: [
              SizedBox(
                width: pw,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _prodBtn(d, i), // round 17: the product selection page instead of a dropdown
                    if (truthy(it['pid'])) rateHints(d, it['pid'], party, (r) => useRate(i, r), mul: incMul(it['gst']), sellMul: sellMul(it['gst']), partyRate: partyRateOf(it['pid'])),
                  ],
                ),
              ),
              if (kc && G.length > 1 && truthy(it['pid']))
                SizedBox(
                  width: 190,
                  child: Fld(
                    l: 'Godown',
                    ns: true,
                    v: it['gd'],
                    c: (v) => setL(i, 'gd', v),
                    o: G
                        .map(
                          (g) => [
                            g['id'],
                            '${g['name']} · ${() {
                              final (q, u) = pieceQty(prod(d, it['pid']), stockQtyFast(d, it['pid'], str(g['id'])));
                              return '${numStr(q)} $u';
                            }()}',
                          ],
                        )
                        .toList(),
                  ),
                ),
              ...qtyRate(d, it, (k, v) => setL(i, k, v), gst: gst, room: kc ? room(d, i) : null, inc: incOn, rateOptional: rateOptional),
              SizedBox(
                width: 110,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Amount',
                        style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2),
                      ),
                      const SizedBox(height: 5),
                      SizedBox(
                        height: Z.hIn,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(money(amt), style: ts(w: FontWeight.w600)),
                        ),
                      ),
                      if (gst && truthy(it['pid']))
                        Text(
                          'incl. ${numStr(n0(it['gst']))}% GST',
                          style: ts(size: Z.fsXs, color: C.mu),
                        ),
                    ],
                  ),
                ),
              ),
              if (truthy(it['pid']))
                Padding(
                  padding: const EdgeInsets.only(top: 26, right: 6),
                  child: Btn('', icon: 'PlusCircle', tip: 'Add this product again', onTap: () => copyLine(i)),
                ),
              if (items.length > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 26),
                  child: Btn.bad('', icon: 'Trash', tip: 'Remove line', onTap: () => removeLine(i)),
                ),
            ],
          );
        },
      ),
    );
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
    if (noIgst) return false; // round 103 (desktop): CGST + SGST only
    final party = partyById(db, q['party']);
    return bill == 'GST' && (ov ?? (q['bill'] == 'GST' && q['inter'] != null ? truthy(q['inter']) : isInter(firstSettings(db), party)));
  }

  Future<void> go() => saveOnce(this, _go); // round 103 (desktop): one save only

  /// round 154: the quotation's Freight, Claim / Discount and Narration go to the challan made from it (the Freight GST
  /// follows the bill type picked here, at the highest GST % of the lines – as on a challan)
  M extras(List<M> items) => {
        if (n0(q['dlv']) > 0) ...{'dlv': r2(n0(q['dlv'])), 'dlvGst': bill == 'GST' ? dlvRateFor(items) : 0},
        if (n0(q['discPct']) > 0) 'discPct': n0(q['discPct']) else if (n0(q['disc']) > 0) 'disc': n0(q['disc']),
        if (truthy(q['claim']) && (n0(q['disc']) > 0 || n0(q['discPct']) > 0)) 'claim': true,
        if (str(q['nar']).trim().isNotEmpty) 'nar': str(q['nar']).trim(),
      };

  Future<void> _go() async {
    final me = ctl.me, co = firstSettings(db) ?? {};
    final inc = bill == 'GST' && truthy(q['inc']);
    final k = calc({'bill': bill, 'inter': inter, if (inc) 'inc': true, 'items': q['items'], ...extras(maps(q['items'])), 'ro': true});
    if (bill.isEmpty) return notify('Select the bill type');
    if (bill == 'GST' && !truthy(co['gst'])) return notify('Add your company GSTIN in Settings before issuing Tax challans');
    // each line is taken from the first godown that has enough stock
    final G = godownsMineFirst(db);
    final items = maps(q['items'])
        .map(
          (i) => <String, dynamic>{
            ...i,
            'gst': n0(i['gst']) > 0 || bill != 'GST' ? (i['gst'] ?? prod(db, i['pid'])['gst'] ?? 18) : (str(prod(db, i['pid'])['gst']).isEmpty ? 18 : prod(db, i['pid'])['gst']), // round 101: Cash quote → Tax challan takes the product's GST %
            'gd': str((G.where((g) => stockQtyFast(db, i['pid'], str(g['id'])) >= n0(i['qty'])).firstOrNull ?? G[0])['id']),
          },
        )
        .toList();
    // round 24: no stock check on a quotation → challan either
    // round 21: 45 days of pending payment stops new challans (not Personal); only the admin may go on
    final stop = dueStop(db, q['party']);
    if (stop.isNotEmpty) {
      if (me?['role'] != 'admin') {
        await openModal(
          (ctx) => DueStopNote(msg: stop, party: str(q['party'])),
          title: 'Challan not allowed',
          maxWidth: 520,
        );
        return;
      }
      if (!await askConfirm('$stop\n\nYou are the admin. Make this challan anyway?', title: 'Payment pending ${dueAge(db, q['party'])} days', okText: 'Make challan', danger: false)) return;
    }
    // round 131: the credit limit stops everyone (quotation → challan too)
    final cb = creditBlock(db, q['party'], k.total);
    if (cb.isNotEmpty) {
      await openModal((ctx) => DueStopNote(msg: cb, party: str(q['party']), hint: CREDIT_HINT), title: 'Credit limit reached', maxWidth: 520);
      return;
    }
    final ci = creditDaysIssue(db, q['party']);
    if (ci.isNotEmpty) {
      if (me?['role'] != 'admin') return notify('Cannot save: $ci. Ask the admin.');
      if (!await askConfirm('${pname(db, q['party'])}: $ci\n\nSave anyway?', title: 'Credit Limit Warning', danger: false)) return;
    }
    if (date.isEmpty) return notify('Select the date');
    final it = inter;
    store.upSlice((d) { // round 120: on the quotation's party (loaded before the form opened)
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
        'ro': true, // round 21: automatic round off
        ...madeBy(me),
        ...extras(items), // round 154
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
    final k = calc({'bill': bill, 'inter': inter, if (inc) 'inc': true, 'items': q['items'], ...extras(maps(q['items'])), 'ro': true});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        BillChoice(v: bill, c: (v) => setState(() => bill = v)),
        Fld(l: 'Challan date', t: 'date', minDate: Api.entryMinDate, req: true, v: date, c: (v) => setState(() => date = v)),
        if (bill == 'GST' && !noIgst)
          Fld(
            l: 'Supply type',
            v: inter ? 'I' : 'S',
            c: (v) => setState(() => ov = v == 'I'),
            o: const [
              ['S', 'Intra-state (CGST + SGST)'],
              ['I', 'Inter-state (IGST)'],
            ],
          ),
        const SizedBox(height: 8),
        docTotals(k, bill, inter, inc),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn.primary('Create challan', icon: 'Receipt', onTap: go),
        ),
      ],
    );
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
  // round 47: filters (period, party), search, and the tabs under the search row, as on the other lists
  M fl = {'from': '', 'to': '', 'party': ''};
  String q = '', _fk = '';
  String bf = ''; // round 138: All / Tax / STP
  M get _params => {
        if (bf.isNotEmpty) 'bill': bf,
        if (truthy(fl['from'])) 'from': fl['from'],
        if (truthy(fl['to'])) 'to': fl['to'],
        if (truthy(fl['party'])) 'party': fl['party'],
        if (q.trim().isNotEmpty) 'search': q.trim(),
      };

  /// PDF / Share of the quotations that match the filters and the tab on screen
  Future<void> _pdf({bool share = false}) async {
    final db = store.db!, et = EntryTabs.of(context), f = ListFilter.of(fl, q: q, bill: bf);
    final tab = et?.tab ?? 'approved';
    var rows = <M>[];
    try {
      if (tab == 'approved' || tab == 'all') rows = await fetchAll(Api.quotations.list, _params);
    } catch (e) {
      return notify(e is ApiError ? e.message : 'Could not load the quotations');
    }
    String who(M x) => str(x['partyName']).ifEmpty(pname(db, x['party']));
    if (et == null || tab == 'approved') {
      return listPdf('Quotations', f.lines(db, tab: 'Approved'), const ['Date', 'No', 'Party', 'Bill', 'Items', 'Status', 'Total'],
          [for (final x in rows) [str(x['date']), str(x['no']), who(x), str(BILLS[x['bill']] ?? x['bill']), itemsText(db, x), str(x['status']), n0(x['total'] ?? total(x))]],
          share: share);
    }
    final (h, out) = et.pdf(f, approved: [for (final x in rows) [str(x['date']), str(x['no']), who(x), n0(x['total'] ?? total(x))]]);
    await listPdf('Quotations · ${et.tabName}', f.lines(db), h, out, share: share);
  }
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
      store.upSlice((d) => d['quotes'] = quotesOf(d).where((x) => !eqId(x['id'], q['id'])).toList());
      _refetch();
      notify('Deleted quotation ${q['no']}');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not delete quotation');
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = store.db!, me = ctl.me;
    final fk = jsonOf([fl, q, bf]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
      data = {...data, 'page': 1, 'pages': 1};
    }
    page = keepPage(page);
    final key = jsonOf([page, reload, fk]);
    want('list', key, () async {
      setS(() => busy = true);
      try {
        final k = await pageKeeping(data, page, 10, (p, s) => Api.quotations.list({'page': p, 'pageSize': s, ..._params})); // round 178
        if (still('list', key)) setS(() => data = k.into(data));
      } finally {
        if (still('list', key)) setS(() => busy = false);
      }
    });
    M inMem(M q) => quotesOf(store.db!).where((x) => eqId(x['id'], q['id'])).firstOrNull ?? q;
    // round 120: the quotation and its party's rows (not the whole book)
    Future<bool> needQ(M q) => store.need(parties: [if (truthy(q['party'])) q['party']], ids: [if (truthy(q['id'])) q['id']]);
    final rows = maps(data['rows']);
    final pg = n0(data['page']).toInt().clamp(1, 1 << 30);
    final et = EntryTabs.of(context), f = ListFilter.of(fl, q: q, bill: bf);
    final other = et?.body(f);
    final custs = partiesOf(db).where((p) => p['type'] != 'Supplier').toList();
    Future<void> newQuote() async {
      await openDoc('quote');
      _refetch();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // round 65: two rows on the desktop app
      ...listTop(
        context,
        oneRow: true, // round 138
        filter: FilterBar(v: fl, c: (v) => setState(() => fl = v), parties: custs, defaults: const {'from': '', 'to': '', 'party': ''}, filterFirst: true, extraActive: bf.isNotEmpty, onResetExtra: () => setState(() => bf = ''), lead: Seg(
            v: bf,
            c: (v) => setState(() => bf = v),
            o: billOpts(const [
              ['', 'All'],
              ['GST', 'Tax'],
              ['CASH', 'STP'],
            ], bf),
          ), children: [
          shareBtn(() => _pdf(share: true)),
          pdfBtn(_pdf),
        ]),
        search: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search quotation no / party', maxWidth: 1000),
        newLabel: 'New quotation',
        onNew: canCreate(me, db, 'quote') ? newQuote : null,
      ),
      if (et != null) et.bar(approved: n0(data['total']).toInt(), f: f),
      if (other != null) other else ...[
      if (et != null) et.pendingOnAll(f),
      AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Tbl(
            loading: busy,
            empty: 'No quotations',
            h: const ['S No', 'No', 'Date', 'Party', 'Bill', 'Items', 'Total', 'Status', ''],
            onRow: (i) => openDetail('quote', inMem(rows[i])), // round 18
            rows: [
              for (var i = 0; i < rows.length; i++)
                () {
                  final q = rows[i];
                  return [
                    sno(i, pg, n0(data['pageSize'] ?? 10).toInt()),
                    Text(str(q['no']), style: ts(w: FontWeight.w600)),
                    str(q['date']),
                    Who(str(q['partyName']).ifEmpty(pname(db, q['party']))),
                    billTag(str(q['bill'])),
                    cut(itemsText(db, q), 160),
                    money(q['total'] ?? total(q)),
                    statusTag(str(q['status'])),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        detailBtn('quote', inMem(q)), // round 14
                        const SizedBox(width: 6),
                        Btn('Print', icon: 'Printer', sm: true, onTap: () async {
                          if (await needQ(q)) openPrint(inMem(q), 'quote'); // round 120
                        }),
                        const SizedBox(width: 6),
                        Btn('Share', icon: 'Share2', sm: true, tip: 'Share as PDF', onTap: () async {
                          if (await needQ(q)) shareDoc(() => openPrint(inMem(q), 'quote'));
                        }),
                        // round 46: Edit a quotation that is still open (same number; a Manager's edit waits for the admin)
                        if (can(me, 'quote', 'e') && q['status'] == 'Open')
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Btn('Edit', icon: 'Pencil', sm: true, onTap: () async {
                              if (!await needQ(q)) return; // round 120
                              final m = inMem(q);
                              if (maps(m['items']).isEmpty) return notify('Reload the page and try again');
                              await openDoc('quote', init: m);
                              _refetch();
                            }),
                          ),
                        if (can(me, 'challan', 'a') && q['status'] == 'Open')
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Btn.primary(
                              'Make challan',
                              icon: 'ArrowRight',
                              sm: true,
                              onTap: () async {
                                if (!await needQ(q)) return; // round 120
                                final r = await openModal<bool>((ctx) => ConvertForm(q: inMem(q)), title: 'Make challan from ${q['no']}', maxWidth: 560);
                                if (r == true) _refetch();
                              },
                            ),
                          ),
                        if (can(me, 'quote', 'd'))
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => _del(q)),
                          ),
                      ],
                    ),
                  ];
                }(),
            ],
          ),
          Pager(page: pg, pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p), noLen: true),
        ],
      ),
    ),
      ],
    ]);
  }
}

/// round 21: the red note on the challan form when a customer's payment is pending for 45 days or more
class DueStopBanner extends StatelessWidget {
  final String msg;
  final bool admin;
  const DueStopBanner({super.key, required this.msg, required this.admin});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 4, bottom: 10),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: C.badBg,
      border: Border.all(color: C.badBd),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Ic('AlertTriangle', size: 16, color: C.bad),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                admin ? 'Payment pending for 45+ days – admin only' : 'New challan not allowed for this customer',
                style: ts(w: FontWeight.w700, color: C.bad),
              ),
              const SizedBox(height: 3),
              Text(
                admin ? '$msg You are the admin, so you can still save it.' : msg,
                style: ts(size: Z.fsSm, color: C.bad),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// round 21: the pop-up a non-admin sees on Save when the 45-day rule stops the challan
const CREDIT_HINT = 'What you can do: take a payment (Payments › Receipt), or ask the admin to raise the credit limit on the party. Then make the challan.';

class DueStopNote extends StatelessWidget {
  final String msg;
  final String party;
  final String? hint; // round 131: the credit-limit note uses the same box
  const DueStopNote({super.key, required this.msg, required this.party, this.hint});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      DueStopBanner(msg: msg, admin: false),
      Text(
        hint ?? 'What you can do: take the payment (Payments › Receipt), then make the challan. Or ask the admin – the admin can make it.',
        style: ts(size: Z.fsSm, color: C.tx2),
      ),
      const SizedBox(height: 14),
      Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Btn(
            'Open ledger',
            icon: 'BookMarked',
            onTap: () {
              Navigator.of(context).pop();
              openPartyLedger(party);
            },
          ),
          const SizedBox(width: 8),
          Btn.primary('OK', icon: 'Check', onTap: () => Navigator.of(context).pop()),
        ],
      ),
    ],
  );
}
