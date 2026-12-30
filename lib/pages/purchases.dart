// Port of the Purchases page (pages.jsx: PurchaseForm, PurchaseView, Purchases).
// Lines are entered without GST (qty and total value); a GST purchase adds GST per line. The admin's own entry is accepted at once;
// other users' entries wait in "Pending approval" until the admin accepts, alters or rejects them.
import 'dart:async';
import 'dart:math' as math;
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/ctl.dart';
import '../core/insert_vch.dart';
import '../core/api.dart';
import '../core/drafts.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'party_picker.dart';
import 'entry_tabs.dart' show PendingRequests;
import 'doc.dart' show blankLine, relLine, gdName, docSingles, DueStopNote;
import 'product_picker.dart' show pickProductsPage, pickReplacePage;
import '../ui/icons.dart';
import 'parties.dart' show PartyForm, saveParty;
import 'list_tools.dart';
import 'print.dart';
import 'details.dart';
import 'stock.dart' show ProductForm; // round 159: Create new product
import 'bilty.dart' show BiltyPick, BiltyBox; // round 159: Bilty photo

String payKind(dynamic m) {
  final s = str(m);
  if (s.isEmpty) return '';
  if (s == 'Credit') return 'credit';
  if (s.startsWith('Advance')) return 'advance';
  if (s == 'Cash') return 'cash';
  if (s == 'Cheque') return 'cheque';
  return 'bank';
}

List<List<dynamic>> payMethodOpts(M db, M advInfo, String bill) {
  final a = n0(bill == 'CASH' ? advInfo['cash'] : advInfo['gst']);
  return [
    if (a > 0.005)
      [
        'Advance_${bill == 'CASH' ? 'CASH' : 'GST'}',
        'Advance payment (${bill == 'CASH' ? 'STP' : 'GST'} balance) · ${money(a)}',
      ],
    ...moneyAccts(db).map((m) => [m, accOpt(db, m)]),
    ['Credit', 'Credit (pay supplier later)'],
  ];
}

/// an invoice's payments as rows, for old invoices too
List<M> payRowsOf(M? v) {
  if (v == null) return [];
  final pays = maps(v['pays']);
  if (pays.isNotEmpty) return pays.map((x) => <String, dynamic>{'m': x['m'], 'amt': r2(n0(x['amt']))}).toList();
  final out = <M>[];
  void add(dynamic m, dynamic amt) {
    final a = r2(n0(amt));
    if (truthy(m) && m != 'Credit' && a > 0.005) out.add({'m': m, 'amt': a});
  }

  final mode = str(v['mode']);
  if (mode == 'Split') {
    add(str(v['partMode']).ifEmpty('Cash'), v['part']);
    add(v['partMode2'], v['part2']);
  } else if (mode == 'Credit') {
    add(str(v['partMode']).ifEmpty('Cash'), v['part']);
  } else if (mode.startsWith('Advance')) {
    add(mode == 'Advance' ? 'Advance_${str(v['bill']).ifEmpty('GST')}' : mode, v['advAmt']);
    if (str(v['partMode']).startsWith('Advance')) {
      add(v['partMode'], n0(v['advAmt2']) != 0 ? v['advAmt2'] : v['part']);
      add(v['partMode2'], v['part2']);
    } else {
      add(v['partMode'], v['part']);
    }
  } else if (mode.isNotEmpty) {
    add(mode, v['total']);
  }
  return out;
}

/// round 44: what was really paid on an invoice, from the books: its Payment entries (Dr supplier, ref = invoice no)
/// by account, plus any advance adjusted on it. The payment rows typed on the old purchase form ("pays") are only a
/// plan – an old invoice could show "Bank paid" there while nothing was ever paid, so they are not shown any more.
int _invDv = -1;
Map<String, M> _invByNo = {};
M _real(M db, M v) {
  if (v['paid'] != null && v['bal'] != null) return v;
  if (_invDv != store.dataVersion || _invByNo.isEmpty) {
    _invDv = store.dataVersion;
    _invByNo = {for (final x in purchaseInvoices(db)) str(x['no']): x};
  }
  final b = _invByNo[str(v['no'])];
  return b == null ? v : {...v, 'paid': b['paid'], 'bal': b['bal']};
}

/// breakdown under an invoice: each account paid from, total paid, outstanding
M payBreakdown(M db, M v0) {
  final v = _real(db, v0);
  final by = <String, double>{};
  final sup = str(v['sup']), no = str(v['no']);
  if (sup.isNotEmpty && no.isNotEmpty) {
    for (final x in vouchersOf(db)) {
      if (x['type'] != 'Payment' || str(x['ref']) != no || str(x['dr']) != 'P:$sup') continue;
      final k = payKind(x['cr']);
      final key = k == 'cash' ? 'STP paid' : k == 'cheque' ? 'Cheque paid' : 'Bank paid · ${acc(db, x['cr'])}';
      by[key] = r2((by[key] ?? 0) + n0(x['amt']));
    }
  }
  final entries = r2(sum(by.values, (x) => x));
  final paid = v['paid'] != null ? r2(n0(v['paid'])) : entries;
  if (paid - entries > 0.005) {
    // with a supplier: paid from the supplier's advance; a counter purchase (no supplier) is paid at once from its account
    final m = str(v['mode']), from = m.isEmpty || m == 'Credit' || m == 'Split' || m == 'Multi' ? 'Cash' : m;
    by[sup.isEmpty ? (payKind(from) == 'bank' ? 'Bank paid · ${acc(db, from)}' : '${acc(db, from)} paid') : 'Advance adjusted'] = r2(paid - entries);
  }
  return {
    'lines': by.entries.map((e) => [e.key, e.value]).toList(),
    'cash': by['STP paid'] ?? 0,
    'bank': r2(sum(by.entries.where((e) => e.key.startsWith('Bank')), (e) => e.value)),
    'paid': paid,
    'due': r2((n0(v['total']) - paid).clamp(0, double.infinity)),
  };
}

/// round 44: "Credit" until something is really paid; then the accounts it was paid from (+ Credit while a balance is left)
String payLabel(M db, M v0) {
  final v = _real(db, v0);
  final b = payBreakdown(db, v);
  final lines = (b['lines'] as List).cast<List>();
  if (lines.isEmpty || n0(b['paid']) <= 0.005) return 'Credit';
  final names = lines.map((l) => str(l[0]).replaceFirst('Bank paid · ', '').replaceFirst(' paid', '').replaceFirst(' adjusted', '')).toSet();
  return names.join(' + ') + (n0(b['due']) > 0.005 ? ' + Credit' : '');
}

String billStatus(num tot, num bal) => bal <= 0.005
    ? 'Paid'
    : bal >= tot - 0.005
    ? 'Unpaid'
    : 'Partly paid';

/// round 72: [over] – a Manager's waiting edit of this purchase (the Pending tab's Edit): the form opens with the
/// requested values over the saved purchase
Future<void> openPurchaseForm({M? init, bool forApproval = false, M? over, String? title}) async {
  // round 119: the supplier's rows (its invoices, entries) and the invoice itself – not the whole book
  if (!await needPurchase(init)) return;
  await _openPurchaseForm(init: init, forApproval: forApproval, over: over, title: title);
}

/// round 119: load what a purchase invoice works on – the invoice's own lines and its supplier's rows
Future<bool> needPurchase(M? v) async {
  if (v == null) return true;
  final key = str(v['key'] ?? v['id'] ?? v['inv']);
  if (!await store.need(parties: [if (truthy(v['sup'])) v['sup']], ids: [if (key.isNotEmpty) key])) return false;
  final sup = str(purchaseInvoices(store.db!).where((x) => x['key'] == key).firstOrNull?['sup']);
  return sup.isEmpty || await store.need(parties: [sup]);
}

Future<void> _openPurchaseForm({M? init, bool forApproval = false, M? over, String? title}) => openModal(
  (ctx) => PurchaseForm(init: init, forApproval: forApproval, over: over),
  title: title ?? (init != null ? 'Alter purchase invoice ${init['no']}' : 'New purchase invoice'),
  page: true,
  wide: true,
);

/// round 72: a saved purchase with a waiting edit's values (the PUT body: supplierId, billNo, date, bill, items …)
M purchaseWithRequest(M v, M o) {
  final items = maps(o['items'] ?? o['lines']);
  return {
    ...v,
    for (final k in const ['date', 'billNo', 'nar', 'bill', 'inc', 'dlv', 'dlvGst', 'disc', 'discPct', 'stp', 'mode', 'frt', 'claim']) if (o.containsKey(k)) k: o[k], // round 159: + frt, claim
    if (truthy(o['supplierId'] ?? o['sup'])) 'sup': o['supplierId'] ?? o['sup'],
    if (o.containsKey('roundOff') || o.containsKey('round')) 'round': o['roundOff'] ?? o['round'],
    if (items.isNotEmpty) 'lines': [for (final l in items) {...l, 'pid': l['pid'] ?? l['productId'], 'amt': l['amt'] ?? l['amount'], 'gst': l['gst'] ?? l['gstRate'] ?? 0}],
  };
}

class PurchaseForm extends StatefulWidget {
  final M? init;
  final bool forApproval;
  final M? over; // round 72
  const PurchaseForm({super.key, this.init, this.forApproval = false, this.over});
  @override
  State<PurchaseForm> createState() => _PurchaseFormState();
}

/// development only: fill the open purchase form (screenshots)
/// round 55: the share taken off the products by a saved purchase's claim discount (its lines are saved after it)
double _savedDiscF(M v) {
  final pct = n0(v['discPct']), amt = n0(v['disc']);
  // round 159: a Claim was added to the products (the share is below 0: the lines are saved after it, higher)
  final claim = truthy(v['claim']);
  if (pct > 0) return claim ? -pct / 100 : math.min(0.999999, pct / 100);
  if (!(amt > 0)) return 0;
  final g = truthy(v['inc']) && v['bill'] == 'GST';
  final after = sum(maps(v['lines']), (l) => g ? n0(l['amt']) + n0(l['tax']) : n0(l['amt']));
  if (claim) return after - amt > 0 ? -amt / (after - amt) : 0;
  return after + amt > 0 ? math.min(0.999999, amt / (after + amt)) : 0;
}

void Function([bool? inc])? devFillPurchase;
void Function(String)? devPurchaseFreight; // round 53
void Function(M)? devPurchaseSet; // round 55

class _PurchaseFormState extends State<PurchaseForm> with NeedParty {
  final _ek = GlobalKey<EntryKeysState>(); // round 103 (desktop): the keyboard layer of this form
  M get db => store.db!;
  M? v0;
  late M h;
  late List<M> lines;
  // round 159: the bilty photo picked on this form (sent once the purchase is saved)
  final bilty = BiltyPick(base: '/purchases');

  @override
  void initState() {
    super.initState();
    final init = widget.init;
    v0 = init != null ? purchaseInvoices(db).where((v) => v['key'] == (init['key'] ?? init['id'])).firstOrNull : null;
    final o = widget.over;
    final v = v0 == null || o == null ? v0 : purchaseWithRequest(v0!, o);
    if (v != null) {
      final r = payRowsOf(v).map((x) => <String, dynamic>{'m': x['m'], 'amt': numStr(x['amt'])}).toList();
      h = {
        'date': v['date'],
        'sup': str(v['sup']),
        'billNo': str(v['billNo']),
        'nar': str(v['nar']),
        'bill': str(v['bill']),
        'inc': truthy(v['inc']), // round 50
        'round': n0(v['round']) != 0 ? numStr(v['round']) : '',
        // round 53: Other expenses; round 159: the Freight amount apart (dlv holds both, frt is the Freight's part)
        'dlv': r2(n0(v['dlv']) - n0(v['frt'])) > 0 ? numStr(r2(n0(v['dlv']) - n0(v['frt']))) : '',
        'frt': n0(v['frt']) > 0 ? numStr(n0(v['frt'])) : '',
        'claim': truthy(v['claim']), // round 159: Claim (added) or Discount (taken off)
        // round 55: claim discount and cash for party
        'disc': n0(v['discPct']) > 0 ? numStr(n0(v['discPct'])) : (n0(v['disc']) > 0 ? numStr(n0(v['disc'])) : ''),
        'discMode': n0(v['discPct']) > 0 ? '%' : '₹',
        'stp': n0(v['stp']) > 0 ? numStr(n0(v['stp'])) : '',
        'gd': gdOf(db, maps(v['lines']).first),
        'pays': r.isNotEmpty
            ? (n0(v['bal']) > 0.005 || v['mode'] == 'Credit'
                  ? [
                      ...r,
                      {'m': 'Credit', 'amt': ''},
                    ]
                  : r)
            : [
                {'m': 'Credit', 'amt': ''},
              ],
      };
      lines = maps(v['lines']).map((l) {
        final p = prod(db, l['pid']);
        final base = lineEntry(p, {...l, 'rate': n0(l['qty']) != 0 ? n0(l['amt']) / n0(l['qty']) : 0});
        return <String, dynamic>{
          'pid': l['pid'],
          'gst': str(l['gst'] ?? 0),
          ...base,
          // round 50: an Inclusive purchase shows the total it was typed with (value + GST)
          // round 55: the lines are saved after the claim discount – the total typed is shown before it
          'totRate': l['amt'] != null ? numStr(r2((truthy(v['inc']) && v['bill'] == 'GST' ? r2(n0(l['amt']) + n0(l['tax'])) : n0(l['amt'])) / (1 - _savedDiscF(v)))) : '',
        };
      }).toList();
    } else {
      h = {
        'date': _ins ?? today(), // round 139: Alt + I in a ledger – the picked entry's date
        'sup': _ins != null && partyById(db, _insParty) != null ? _insParty : '',
        'billNo': '',
        'nar': '',
        'bill': 'GST',
        // round 50: Exclusive GST unless Inclusive is picked. Round 104 (desktop app): Inclusive GST by default, like a
        // challan – → (Right arrow) on the choice switches to Exclusive
        'inc': desktopApp,
        'round': '',
        'dlv': '', // round 53: Other expenses
        'frt': '', // round 159: Freight amount
        'claim': false, // round 159: Discount (taken off) by default; Claim adds
        'disc': '', // round 55: claim discount
        'discMode': '₹',
        'stp': '', // round 55: cash for party
        'gd': myGd(db),
        'pays': <M>[
          {'m': '', 'amt': ''},
        ],
      };
      lines = [blankLine(db)];
      _draftRestore();
    }
  }

  // ── round 36: drafts of a New purchase invoice (see the challan form): kept when the form is left without saving,
  // brought back when it opens again; removed on save or "Discard draft"
  /// round 148: GST + STP mode, a new purchase – the cursor starts on the Bill type
  bool get _billFirst => desktopApp && !Api.gstOnly && v0 == null;
  bool get _drafts => widget.init == null && _ins == null; // round 139: an inserted entry keeps the other draft
  // round 139: Alt + I in a ledger (Insert Voucher)
  final String? _ins = InsertVch.take();
  late final String _insParty = _ins == null ? '' : InsertVch.takeParty();
  String get _dUser => str(ctl.me?['id'] ?? ctl.me?['username']);
  static const _dKind = 'purchase';
  bool _saved = false;
  String _draftAgo = '', _draftLast = '';
  Timer? _draftT;

  bool get _hasContent =>
      str(h['sup']).isNotEmpty || str(h['billNo']).trim().isNotEmpty || str(h['nar']).trim().isNotEmpty || lines.any((l) => truthy(l['pid'])) || pays.any((p) => str(p['amt']).trim().isNotEmpty);

  M _draftData() => {'h': h, 'lines': lines, 'roAuto': roAuto};

  String _dj(Object o) {
    try {
      return jsonEncode(o);
    } catch (_) {
      return '';
    }
  }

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

  void _draftSoon() {
    if (!_drafts || _saved) return;
    _draftT?.cancel();
    _draftT = Timer(const Duration(milliseconds: 900), _draftWrite);
  }

  void _draftRestore() {
    final g = _drafts ? Drafts.load(_dUser, _dKind) : null;
    if (g == null || g['h'] is! Map) return;
    final gh = Map<String, dynamic>.from(g['h'] as Map);
    if (str(gh['sup']).isNotEmpty && partyById(db, gh['sup']) == null) gh['sup'] = '';
    if (godowns(db).every((x) => !eqId(x['id'], gh['gd']))) gh['gd'] = myGd(db);
    h = {...h, ...gh, 'pays': maps(gh['pays']).isEmpty ? h['pays'] : [for (final p in maps(gh['pays'])) {...p}]};
    final ls = [
      for (final l in maps(g['lines']))
        if (!truthy(l['pid']) || prod(db, l['pid']).isNotEmpty) {...l},
    ];
    lines = ls.isEmpty ? [blankLine(db)] : ls;
    _draftAgo = Drafts.ago(g['_at']);
    _draftLast = _dj(_draftData());
  }

  void _draftDiscard() {
    Drafts.clear(_dUser, _dKind);
    setState(() {
      h = {
        'date': today(),
        'sup': '',
        'billNo': '',
        'nar': '',
        'bill': 'GST',
        'round': '',
        'gd': myGd(db),
        'pays': <M>[
          {'m': '', 'amt': ''},
        ],
      };
      lines = [blankLine(db)];
      roAuto = true;
      _draftAgo = _draftLast = '';
    });
    notify('Draft discarded');
  }

  @override
  void dispose() {
    _draftWrite(); // leaving without saving keeps the draft
    super.dispose();
  }

  List<M> get pays => maps(h['pays']);

  M autoMode(M nh) {
    final sup = str(nh['sup']), bill = str(nh['bill']);
    final ai = sup.isNotEmpty ? partyAdvanceBreakdown(db, sup) : {'gst': 0, 'cash': 0};
    final a = n0(bill == 'GST' ? ai['gst'] : ai['cash']);
    var ps = maps(nh['pays']).where((x) => !str(x['m']).startsWith('Advance') || x['m'] == 'Advance_$bill').toList();
    if (sup.isEmpty) ps = ps.where((x) => x['m'] != 'Credit' && !str(x['m']).startsWith('Advance')).toList();
    if (v0 == null && a > 0.005 && !ps.any((x) => str(x['m']).startsWith('Advance'))) {
      ps = [
        {'m': 'Advance_$bill', 'amt': ''},
        ...ps.where((x) => str(x['amt']).isNotEmpty || ps.length > 1),
      ];
    }
    if (ps.isEmpty)
      ps = [
        {'m': '', 'amt': ''},
      ];
    return {...nh, 'pays': ps};
  }

  /// round 27: the round off is worked out by itself (to the nearest rupee, as on challans). Typing in the box takes
  /// over; "Auto round off" goes back.
  /// round 75: there is no Round off box any more (round 32), so the round off is ALWAYS worked out again – on Add, Edit
  /// and Approve – and what the totals show is exactly what is saved (an edit kept the old round off before)
  late bool roAuto = true;
  void set(String k, String v) =>
      setState(() => h = (k == 'sup' || k == 'bill') ? autoMode({...h, k: v}) : {...h, k: v});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    devFillPurchase = ([bool? inc]) {
      if (inc != null) setState(() => h = {...h, 'inc': inc});
      final sup = partiesOf(db).where((p) => p['type'] == 'Supplier').firstOrNull ?? partiesOf(db).first;
      set('sup', str(sup['id']));
      final ps = productsOf(db).take(2).toList();
      setState(() => lines = [for (final p in ps) _lineFor(str(p['id']), 3)]);
      ln(0, 'totRate', '1234.56');
      if (ps.length > 1) ln(1, 'totRate', '900');
    };
    devPurchaseFreight = (v) => setState(() => h = {...h, 'dlv': v});
    devPurchaseSet = (m) => setState(() => h = {...h, ...m});
  }

  void ln(int i, String k, String v) => setState(
    () => lines = [
      for (var j = 0; j < lines.length; j++)
        if (j != i)
          lines[j]
        else if (k == 'pid')
          {...lines[j], 'pid': v, 'uu': prod(db, v)['unit'], 'rm': 'u', 'gst': str(prod(db, v)['gst'] ?? 18)}
        else if (k == 'totRate')
          {
            ...lines[j],
            'totRate': v,
            'rv': n0(lines[j]['uq']) > 0 && n0(v) > 0 ? numRaw(r4(n0(v) / n0(lines[j]['uq']))) : '',
          }
        else if (k == 'uq')
          _withQty(lines[j], v)
        else if (k == 'rv')
          // round 44: a new per rate → Total rate = Qty × Per rate
          {
            ...lines[j],
            'rv': v,
            'totRate': n0(lines[j]['uq']) > 0 && n0(v) > 0 ? numRaw(r2(n0(lines[j]['uq']) * n0(v))) : (str(v).trim().isEmpty ? '' : lines[j]['totRate']),
          }
        else
          relLine(db, lines[j], k, v),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final me = ctl.me, G = godowns(db);
    final sup = str(h['sup']), bill = str(h['bill']), gstBill = bill == 'GST', inc = h['inc'] == true;
    needParty([sup]); // round 119: the supplier's invoices and entries
    final inter = gstBill && !noIgst && isInter(firstSettings(db), partyById(db, sup)); // round 103: desktop CGST + SGST only
    final okL = lines.where((l) => truthy(l['pid']) && n0(l['uq']) > 0 && (n0(l['totRate']) > 0 || n0(l['rv']) > 0)).toList();
    double typedOf(M l) {
      final q = lineVals(prod(db, l['pid']), l);
      return n0(l['totRate']) > 0 ? r2(n0(l['totRate'])) : r2(n0(q['qty']) * n0(q['rate']));
    }

    // round 55: Claim discount (as on a challan) – a ₹ amount or a % off the products (not the other expenses), on the rates as
    // typed; every product line comes down by the same share, so its value and its GST come down together
    // round 159: Claim / Discount tabs, as on a challan – a Claim is added to the products (no upper limit but 999%)
    final claim = h['claim'] == true;
    final discBase0 = r2(sum(okL, typedOf)), discV = n0(h['disc']), discPctOn = h['discMode'] == '%';
    final discErr0 = str(h['disc']).trim().isEmpty
        ? ''
        : double.tryParse(str(h['disc']).trim()) == null || discV < 0
        ? 'Enter a valid ${claim ? 'claim' : 'discount'}, or leave it empty'
        : claim && discPctOn && discV > 999
        ? 'Claim cannot be more than 999%'
        : !claim && discPctOn && discV > 100
        ? 'Discount cannot be more than 100%'
        : !claim && !discPctOn && discV > discBase0 + 0.005
        ? 'Discount cannot be more than the products total ${money(discBase0)}'
        : '';
    final discF1 = discErr0.isNotEmpty || discV <= 0
        ? 0.0
        : discPctOn
        ? discV / 100
        : (discBase0 > 0 ? (claim ? discV / discBase0 : math.min(1.0, discV / discBase0)) : 0.0);
    final discF0 = claim ? -discF1 : discF1;
    final discAmt0 = r2(discBase0 * discF1); // the amount taken off (Discount) or added (Claim)
    final ok = okL.map(
      (l) {
        final q = lineVals(prod(db, l['pid']), l);
        final rate = n0(q['rate']);
        final typed = r2(typedOf(l) * (1 - discF0));
        final gst = gstBill ? n0(l['gst']) : 0.0;
        // round 50: Inclusive GST – the typed total has the GST inside it; Exclusive – GST is added on it
        final m = purchaseLineMath(typed, gst, gstBill && inc);
        final amt = m.amt;
        final finalRate = n0(q['qty']) > 0 ? r4(amt / n0(q['qty'])) : rate;
        return <String, dynamic>{
          'pid': l['pid'],
          ...q,
          'rate': finalRate,
          'amt': amt,
          'gst': gst,
          'tax': m.tax,
        };
      },
    ).toList();
    // round 53: Freight amount (as on a challan) – part of the taxable value; on a GST bill GST is added on it at the
    // highest GST % of the products
    final hasProd = lines.any((l) => truthy(l['pid']));
    // round 159: the Freight amount (as on a challan) and the Other expenses are both part of the taxable value with
    // the same GST; they are saved together in dlv, and frt says how much of it is the Freight
    final othA = hasProd ? r2(math.max(0, n0(h['dlv']))) : 0.0, frtA = hasProd ? r2(math.max(0, n0(h['frt']))) : 0.0;
    final dlvA = r2(othA + frtA), dlvG = gstBill ? dlvRateFor(ok) : 0.0;
    final dlvTax = r2(dlvA * dlvG / 100);
    final gross = r2(sum(ok, (l) => n0(l['amt']))),
        tax = r2(sum(ok, (l) => n0(l['tax'])) + dlvTax),
        round = roAuto ? roundOffOf(r2(gross + dlvA + tax)) : r2(n0(h['round'])),
        tot = r2(gross + dlvA + tax + round);
    // round 42: no payment while making a purchase – every purchase is on credit and is paid later on the Payment page
    final paidSoFar = v0 != null ? r2(n0(v0!['paid'])) : 0.0;
    final outstandingAmt = r2(math.max(0, tot - paidSoFar));

    // round 103 (desktop): one save only, however many times Save / Ctrl + S / Enter is pressed
    late final Future<void> Function() save;
    Future<void> saveNow() async {
      if (str(h['date']).isEmpty) return notify('Select the purchase date');
      if (sup.isEmpty) return notify('Select the supplier');
      // round 119: the repeat bill no. check and the entries work on the supplier's rows
      if (!store.hasParty(sup)) {
        await store.need(parties: [sup]);
        return;
      }
      // round 50: the supplier bill no. is optional (Add, Approve and Edit); a bill no. typed is still checked for a repeat
      final dupe = str(h['billNo']).trim().isEmpty ? null : purchaseInvoices(db)
          .where(
            (p) =>
                p['key'] != v0?['key'] &&
                eqId(p['sup'], sup) &&
                str(p['billNo']).trim().toLowerCase() == str(h['billNo']).trim().toLowerCase(),
          )
          .firstOrNull;
      if (dupe != null)
        return notify(
          'Supplier bill no. ${str(h['billNo']).trim()} is already entered as ${dupe['no']}. Check the bill number.',
        );
      // round 131: a supplier with a bill unpaid for 60 days is locked – no new purchase (the admin is only warned)
      final lock = v0 == null ? dueStop(db, sup) : '';
      if (lock.isNotEmpty) {
        if (!isAdmin(ctl.me)) {
          await openModal((ctx) => DueStopNote(msg: lock, party: sup, hint: 'What you can do: pay the supplier first (Payments › Payment), or ask the admin – the admin can make this purchase.'), title: 'Purchase not allowed', maxWidth: 520);
          return;
        }
        if (!await askConfirm('$lock\n\nYou are the admin. Make this purchase anyway?', title: 'Account locked · ${dueAge(db, sup)} days', okText: 'Make purchase', danger: false)) return;
      }
      if (bill.isEmpty) return notify('Select the bill type');
      if (lines.isEmpty || !lines.any((l) => truthy(l['pid']))) return notify('Add at least one product');
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        if (!truthy(l['pid'])) continue; // round 32: an empty "Select products" box is left out
        if (!(n0(l['uq']) > 0)) return notify('Enter quantity for line ${i + 1}');
        if (!(n0(l['totRate']) > 0) && !(n0(l['rv']) > 0)) return notify('Enter total rate for line ${i + 1}');
        if (gstBill && double.tryParse(str(l['gst'])) == null) return notify('Enter GST % for line ${i + 1}');
      }
      if (round.abs() >= 100) return notify('Round off should be less than ₹100');
      if (discErr0.isNotEmpty) return notify(discErr0);
      final cfpT = str(h['stp']).trim();
      if (cfpT.isNotEmpty && !(double.tryParse(cfpT) != null && n0(cfpT) >= 0)) return notify('Enter a valid cash amount for the party, or leave it empty');
      final dlvT = str(h['dlv']).trim();
      if (dlvT.isNotEmpty && !(double.tryParse(dlvT) != null && n0(dlvT) >= 0)) return notify('Enter a valid other expenses amount, or leave it empty');
      final frtT = str(h['frt']).trim(); // round 159
      if (frtT.isNotEmpty && !(double.tryParse(frtT) != null && n0(frtT) >= 0)) return notify('Enter a valid freight amount, or leave it empty');
      final admin = me?['role'] == 'admin';
      final bn = str(h['billNo']).trim();
      // the purchase on credit: no payment rows, nothing paid now (the Payment page pays it later)
      M lineRec(M l) => {
        'date': h['date'],
        ...l,
        'gd': h['gd'],
        'sup': sup,
        'billNo': bn,
        if (str(h['nar']).trim().isNotEmpty) 'nar': str(h['nar']).trim(),
        'mode': 'Credit',
        'bill': bill,
        'inter': inter,
        'inc': gstBill && inc, // round 50
        'stp': r2(math.max(0, n0(h['stp']))), // round 55: cash for party (not part of the bill)
        'disc': discPctOn || discF0 == 0 ? 0 : r2(discV), // round 55: claim discount
        'discPct': discPctOn && discF0 > 0 ? r2(discV) : 0,
        'round': round,
        'dlv': dlvA, // round 53
        'dlvGst': dlvG,
        if (frtA > 0) 'frt': frtA, // round 159: the Freight's part of dlv
        if (claim && discF1 > 0) 'claim': true, // round 159
        'part': 0,
        'partMode': 'Cash',
        'part2': 0,
        'partMode2': 'Cash',
        'advAmt': 0,
        'advAmt2': 0,
        'paidNow': 0,
      };
      if (v0 != null) {
        // round 42: an edit goes to the server in one call; the server takes out the invoice's old entries and posts the
        // new ones (an accepted invoice edited by the admin stays accepted; anyone else's edit waits for approval again).
        // Money already paid against it stays paid. Then the book is loaded once.
        final keepPend = truthy(v0!['pend']) || widget.forApproval || !admin;
        final body = {
          'id': str(v0!['key']),
          'no': str(v0!['no']),
          'date': h['date'],
          'sup': sup,
          'supplierId': sup,
          'billNo': bn,
          'bill': bill,
          'inter': inter,
          'inc': gstBill && inc, // round 50
          'stp': r2(math.max(0, n0(h['stp']))), // round 55: cash for party (not part of the bill)
          'disc': discPctOn || discF0 == 0 ? 0 : r2(discV), // round 55: claim discount
          'discPct': discPctOn && discF0 > 0 ? r2(discV) : 0,
          'round': round,
          'dlv': dlvA, // round 53
          'dlvGst': dlvG,
          'frt': frtA, // round 159
          'claim': claim && discF1 > 0, // round 159
          'mode': 'Credit',
          'pays': null,
          'part': 0,
          'paidNow': 0,
          'advAmt': 0,
          'nar': str(h['nar']).trim(),
          'pend': keepPend,
          'rej': false,
          'okBy': keepPend ? null : str(me?['name']),
          'src': v0!['src'],
          'by': v0!['by'],
          'items': [for (final l in ok) lineRec(l)],
        };
        try {
          await store.action(() => Api.purchases.update(str(v0!['key']), body));
        } catch (e) {
          return notify(e is ApiError ? e.message : 'Could not save the purchase');
        }
        notify('Saved purchase invoice ${v0!['no']}${keepPend ? ' – waiting for approval' : ' – stock and supplier balance updated'}');
        await _biltyAfterSave(str(v0!['key']));
        if (context.mounted) Navigator.of(context).pop();
        return;
      }
      final pend = widget.forApproval || !admin;
      var no = '', invId = '';
      final saved = await store.save(slice: true, (d) {
        final inv = uid('PI');
        invId = inv;
        no = nextNo(purchasesOf(d), 'PUR-${fy(str(h['date']))}-', 'invNo');
        for (final l in ok) {
          (d['purchases'] as List).add({
            'id': uid('B'),
            ...lineRec(l),
            'inv': inv,
            'invNo': no,
            'by': str(me?['name']),
            if (pend) 'pend': true,
          });
        }
        if (!pend) postPurchase(d, inv);
      });
      if (!saved) return; // the server's message is already on screen; the form stays open
      if (_drafts) {
        _saved = true;
        _draftT?.cancel();
        Drafts.clear(_dUser, _dKind);
      }
      notify('Saved purchase invoice $no on credit${pend ? ' – waiting for approval' : ''}. Pay it from the Payment page.');
      await _biltyAfterSave(invId);
      if (context.mounted) Navigator.of(context).pop();
    }

    save = () => saveOnce(this, saveNow);

    void newSup() => openModal(
      (ctx) => PartyForm(
        kind: 'Supplier',
        save: (f) {
          String? id;
          store.upSlice((d) => id = str(saveParty(d, f)['id'])); // round 119: a new supplier has no rows yet
          Navigator.of(ctx).pop();
          set('sup', id ?? '');
        },
      ),
      title: 'New Supplier',
      page: true,
      wide: true,
    );

    Widget billRow() =>
                Wrap(
                  spacing: 18,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text.rich(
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
                        const SizedBox(height: 5),
                        Seg(
                          v: bill,
                          c: (v) => set('bill', v),
                          // round 141: the cursor starts on the Supplier (Party ledger), not on the Bill type
                          // round 148: GST + STP mode – a new purchase starts on the Bill type (GST or STP is picked first)
                          first: _billFirst,
                          o: [
                            const ['GST', 'GST bill (with tax)'],
                            if (!Api.gstOnly || bill == 'CASH') const ['CASH', 'STP bill (no tax)'], // round 91: GST + STP view
                          ],
                        ),
                      ],
                    ),
                    if (gstBill)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          inter ? 'Supply: Inter-state · IGST' : 'Supply: Intra-state · CGST + SGST',
                          style: ts(color: C.mu),
                        ),
                      ),
                  ],
                );

    _draftSoon();
    return EntryKeys(key: _ek, onSave: save, onAdd: _addMany, child: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): save,
        const SingleActivator(LogicalKeyboardKey.keyN, alt: true): _addMany,
      },
      child: Focus(
        autofocus: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_draftAgo.isNotEmpty) DraftBar(ago: _draftAgo, onDiscard: _draftDiscard),
            if (truthy(v0?['src']))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'Imported from ${v0!['src']}. Check every line, then save; accept it from the Pending list.',
                  style: ts(size: Z.fsXs, color: C.mu),
                ),
              ),
            FormSec(
              ic: 'FileText',
              t: 'Invoice details',
              d: 'Date, supplier, supplier bill and bill type',
              cols: 1,
              children: [
                // round 103 (desktop): the Bill type comes first – the cursor starts there (↑ / ↓ switch GST / STP)
                if (desktopApp) billRow(),
                Grid(
                  cols: G.length > 1 ? 4 : 3,
                  children: [
                    Fld(l: 'Purchase date', t: 'date', minDate: Api.entryMinDate, req: true, v: h['date'], c: (v) => set('date', v)),
                    // round 32: a selection page with Creditors and Debtors (type shown) instead of the dropdown
                    PartyBox(
                      first: !_billFirst, // round 141: the Party ledger has the cursor when the form opens and its list opens
                      l: 'Supplier',
                      req: true,
                      v: sup,
                      c: (v) => set('sup', v),
                      title: 'Select supplier',
                      prefer: 'Supplier',
                      onNew: newSup,
                    ),
                    Fld(
                      l: 'Supplier bill no.',
                      v: h['billNo'],
                      c: (v) => set('billNo', v),
                      ph: "Optional · number on the supplier's bill",
                    ),
                    if (G.length > 1)
                      Fld(
                        l: 'Goods received in',
                        ns: true,
                        v: h['gd'],
                        c: (v) => set('gd', v),
                        o: G.map((g) => [g['id'], g['name']]).toList(),
                      ),
                  ],
                ),
                // round 16
                Fld(
                  l: 'Narration (optional)',
                  v: h['nar'],
                  c: (v) => set('nar', v),
                  ph: 'e.g. Goods for the Sharma site, transport paid by supplier',
                  noCheck: true,
                ),
                if (!desktopApp) billRow(),
              ],
            ),
            FormSec(
              ic: 'Package',
              t: 'Items purchased',
              d: '${ok.length} line${ok.length == 1 ? '' : 's'}${totalQtyText(db, ok).isEmpty ? '' : ' · Total qty ${totalQtyText(db, ok)}'} · Alt + N adds products',
              cols: 1,
              // round 32: the same product selection as a challan – tap the box to open the product page (tick several
              // products with their quantity); no dropdown, no Rate / GST % boxes (GST % comes from the product)
              children: [
                for (var i = 0; i < lines.length; i++)
                  if (truthy(lines[i]['pid']) || lines.length == 1) _line(i, gstBill, inc),
                // round 159: Add product + Create new product side by side, as on a challan
                if (lines.any((l) => truthy(l['pid'])) || canNewProduct) _prodBtns(),
              ],
            ),
            // round 159: Freight amount – under the products, as on a challan (the Other expenses stay as they were)
            _freightAmt(frtA, dlvG, gstBill, hasProd),
            // round 53: Other expenses
            _freight(othA, dlvG, gstBill, hasProd),
            // round 55: Claim discount (as on a challan) and Cash for party
            _claimDisc(discBase0, discAmt0, discErr0, gstBill && inc, hasProd),
            if (!Api.gstOnly) _cashForParty(sup), // round 91: GST + STP view only
            // round 159: Bilty photo – camera or gallery, on Add and Edit (the same as a challan)
            FormSec(
              ic: 'Camera',
              t: 'Bilty photo',
              d: 'Take a photo of the transport bilty or pick one from the gallery',
              cols: 1,
              children: [BiltyBox(pick: bilty, challanId: v0 != null ? str(v0!['key']) : null, hasSaved: truthy(v0?['bilty']), onChange: () => setState(() {}))],
            ),
            // round 50/51: Inclusive / Exclusive GST (as on a Tax challan) – under the products, above the Totals
            if (gstBill)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('GST on the rates', style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2)),
                    Seg(
                      v: inc ? 'inc' : 'exc',
                      c: (v) => setState(() => h = {...h, 'inc': v == 'inc'}),
                      o: const [
                        ['inc', 'Inclusive GST', 'CheckCircle'],
                        ['exc', 'Exclusive GST', 'PlusCircle'],
                      ],
                    ),
                    Text(inc ? 'Rates include GST, nothing is added' : 'GST is added on the rates', style: ts(color: C.mu)),
                  ],
                ),
              ),
            FormSec(
              ic: 'Wallet',
              t: 'Totals',
              d: 'Saved on credit · pay it later from the Payment page',
              cols: 1,
              children: [
                // round 32: no Round off box – the round off is worked out by itself (nearest rupee) and shown in the totals
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: Totals([
                      // round 44: the total quantity of the products on this purchase (admin and manager)
                      if (totalQtyText(db, ok).isNotEmpty) totalQtyRow(totalQtyText(db, ok)), // round 45: bold
                      // round 55: the claim discount (the products value below is after it)
                      if (discAmt0 > 0.004) ['${claim ? 'Claim' : 'Discount'}${gstBill && inc ? ' (on rates incl. GST)' : ''}', '${claim ? '+' : '−'} ${money(discAmt0)}'],
                      // round 53: products and other expenses; round 159: and the freight, as on a challan
                      if (dlvA > 0) ...[
                        ['Products', money(gross)],
                        if (frtA > 0) ['Freight', money(frtA)],
                        if (othA > 0) ['Other expenses', money(othA)],
                      ],
                      ['Gross value (without GST)', money(r2(gross + dlvA))],
                      if (gstBill)
                        ...(inter
                            ? [
                                ['IGST', money(tax)],
                              ]
                            : [
                                ['CGST', money(r2(tax / 2))],
                                ['SGST', money(r2(tax - r2(tax / 2)))],
                              ]),
                      if (round != 0) ['Round off', money(round)],
                      ['Total invoice amount', money(tot), true],
                      ['Payment', 'Credit (pay later)'],
                      if (paidSoFar > 0.005) ['Paid so far', money(paidSoFar)],
                      [
                        'Outstanding',
                        Text(
                          money(outstandingAmt),
                          style: ts(w: FontWeight.w600, color: outstandingAmt > 0.005 ? C.bad : null),
                        ),
                      ],
                    ]),
                  ),
                ),
              ],
            ),
            FormFoot(
              note: Text.rich(
                TextSpan(
                  style: ts(color: C.mu),
                  children: [
                    const TextSpan(text: 'Total '),
                    TextSpan(
                      text: money(tot),
                      style: ts(w: FontWeight.w700, color: C.tx),
                    ),
                    const TextSpan(text: ' · Ctrl S saves'),
                  ],
                ),
              ),
              children: [
                EntryBtn.cancel(child: Btn('Cancel', onTap: () => Navigator.of(context).pop())),
                EntryBtn.save(child: Btn.primary(
                  v0 != null
                      ? 'Save changes'
                      : me?['role'] == 'admin' && !widget.forApproval
                      ? 'Save purchase invoice'
                      : 'Save for approval',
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

  /// round 55: Claim discount – the same box as the challan's Discount (₹ or %), off the products (not the other expenses)
  Widget _claimDisc(double base, double amt, String err, bool incOn, bool hasProd) {
    // round 159: two tabs above the one box, as on a challan – Claim (+ to the products) and Discount (− from them)
    final claim = h['claim'] == true;
    final w = claim ? 'claim' : 'discount';
    final hint = !hasProd
        ? 'Add at least one product before entering a $w'
        : err.isNotEmpty
        ? null
        : amt > 0
        ? claim
            ? 'Claim + ${money(amt)} added to products ${money(base)}${str(h['bill']) == 'GST' ? ' · GST is worked out on the amount after the claim' : ''}'
            : 'Discount ${money(amt)} on products ${money(base)}${str(h['bill']) == 'GST' ? ' · GST is worked out on the amount after discount' : ''}'
        : claim
        ? 'Optional · added to the products (not the freight / other expenses)${incOn ? ', on the rates incl. GST' : ''}'
        : 'Optional · off the products (not the freight / other expenses)${incOn ? ', on the rates incl. GST' : ''}';
    final pct = h['discMode'] == '%';
    return _greyBox(Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 4),
        child: Seg(
          v: claim ? 'claim' : 'disc',
          c: (v) => setState(() => h = {...h, 'claim': v == 'claim'}),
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
            l: '${claim ? 'Claim' : 'Discount'} ${pct ? '(%)' : '(₹)'}',
            t: 'number',
            v: hasProd ? str(h['disc']) : '',
            dis: !hasProd,
            e: err.isEmpty ? null : err,
            c: (v) => setState(() => h = {...h, 'disc': v}),
            ph: hasProd ? '0' : 'Add a product first',
            hint: hint,
            noCheck: true,
          ),
        ),
        const SizedBox(width: 8),
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Seg(
            v: pct ? '%' : '₹',
            c: (v) => setState(() => h = {...h, 'discMode': v}),
            o: const [
              ['₹', '₹'],
              ['%', '%'],
            ],
          ),
        ),
      ],
    ),
    ]));
  }

  /// round 55: Cash for party – added to the supplier's Cash balance (and ledger) when the purchase is approved; not
  /// part of the purchase bill, its total, the products or the print
  Widget _cashForParty(String sup) => _greyBox(Fld(
        l: 'STP for party (₹)',
        t: 'number',
        v: str(h['stp']),
        c: (v) => setState(() => h = {...h, 'stp': v}),
        ph: '0.00',
        hint: n0(h['stp']) > 0
            ? '${money(n0(h['stp']))} goes to ${sup.isEmpty ? 'the supplier' : pname(db, sup)}\'s STP balance on approval · the bill total does not change'
            : 'Optional · added to the supplier\'s STP balance on approval · not part of the bill',
        noCheck: true,
      ));

  Widget _greyBox(Widget child) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        decoration: BoxDecoration(color: C.mutedBg, borderRadius: BorderRadius.circular(10), border: Border.all(color: C.bd)),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(constraints: BoxConstraints(maxWidth: phoneLayout ? double.infinity : 420), child: child),
          ),
        ),
      );

  /// round 159: the Freight amount – the same box as on a challan (only after a product is added; on a GST bill GST is
  /// added on it at the highest GST % of the products). Kept apart from the Other expenses below.
  Widget _freightAmt(double a, double g, bool gst, bool hasProd) {
    final hint = a > 0
        ? gst
              ? '${money(a)} + ${numStr(g)}% GST ${money(r2(a * g / 100))} = ${money(r2(a * (1 + g / 100)))} · GST at the highest rate of the products'
              : 'Added to the purchase total'
        : gst
        ? 'Optional · GST is added on it (at the highest GST % of the products)'
        : 'Optional · added to the purchase total';
    return _greyBox(Fld(
      l: 'Freight amount (₹)',
      t: 'number',
      v: hasProd ? str(h['frt']) : '',
      dis: !hasProd,
      c: (v) => setState(() => h = {...h, 'frt': v}),
      ph: hasProd ? '0.00' : 'Add a product first',
      hint: hasProd ? hint : 'Add at least one product before entering the freight',
      noCheck: true,
    ));
  }

  /// round 159: "Create new product" next to "Add product" (users who may add products), as on a challan
  bool get canNewProduct => can(ctl.me, 'product', 'a');
  Widget _prodBtns() {
    final add = KeyTap(skipIfNone: true, onOpen: _addMany, child: Btn.primary('Add product', icon: 'Plus', tip: 'Alt + N', onTap: _addMany));
    final mk = canNewProduct ? Btn('Create new product', icon: 'Package', tip: 'Make a product that is not in the list yet', onTap: _createNewProduct) : null;
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 4),
      child: LayoutBuilder(builder: (ctx, c) {
        if (c.maxWidth >= 520) {
          return Wrap(alignment: WrapAlignment.spaceBetween, spacing: 10, runSpacing: 8, children: [add, if (mk != null) mk]);
        }
        return Row(children: [
          Expanded(flex: 2, child: add),
          if (mk != null) ...[const SizedBox(width: 10), Expanded(flex: 3, child: FittedBox(fit: BoxFit.scaleDown, child: mk))],
        ]);
      }),
    );
  }

  /// round 159: the New product page on top of this form; after saving it, the new product is added as a line
  Future<void> _createNewProduct() async {
    await openModal(
      (ctx) => ProductForm(
        done: () {},
        onSaved: (pid) {
          if (!mounted) return;
          setState(() {
            final i = lines.indexWhere((l) => !truthy(l['pid']));
            final l = _lineFor(str(pid), 1);
            if (i < 0) {
              lines = [...lines, l];
            } else {
              lines = [for (var j = 0; j < lines.length; j++) j == i ? l : lines[j]];
            }
          });
        },
      ),
      title: 'New product',
      page: true,
      wide: true,
    );
  }

  /// round 159: send / remove the bilty photo once the purchase is on the server
  Future<void> _biltyAfterSave(String id) async {
    if (!bilty.changed || id.isEmpty) return;
    final note = await bilty.apply(id);
    if (note.isEmpty) return;
    notify(note, note == 'Bilty photo saved' || note == 'Bilty photo removed' ? 'ok' : 'warn');
    if (note == 'Bilty photo saved' || note == 'Bilty photo removed') {
      store.upSlice((d) {
        for (final x in maps(d['purchases'])) {
          if (str(x['inv']) == id) x['bilty'] = note == 'Bilty photo saved' ? true : null;
        }
      });
    }
  }

  /// round 53: the optional Freight amount – the same box as on a challan (only after a product is added; on a GST
  /// bill GST is added on it at the highest GST % of the products)
  Widget _freight(double a, double g, bool gst, bool hasProd) {
    final hint = a > 0
        ? gst
              ? '${money(a)} + ${numStr(g)}% GST ${money(r2(a * g / 100))} = ${money(r2(a * (1 + g / 100)))} · GST at the highest rate of the products'
              : 'Added to the purchase total'
        : gst
        ? 'Optional · GST is added on it (at the highest GST % of the products)'
        : 'Optional · added to the purchase total';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      decoration: BoxDecoration(color: C.mutedBg, borderRadius: BorderRadius.circular(10), border: Border.all(color: C.bd)),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: phoneLayout ? double.infinity : 420),
            child: Fld(
              l: 'Other expenses (₹)',
              t: 'number',
              v: hasProd ? str(h['dlv']) : '',
              dis: !hasProd,
              c: (v) => setState(() => h = {...h, 'dlv': v}),
              ph: hasProd ? '0.00' : 'Add a product first',
              hint: hasProd ? hint : 'Add at least one product before entering other expenses',
              noCheck: true,
            ),
          ),
        ),
      ),
    );
  }

  /// round 32: a purchase line for a product picked on the selection page (unit from the product, GST % from the product)
  M _lineFor(String pid, double q) {
    final p = prod(db, pid);
    return {...blankLine(db), 'pid': pid, 'uu': p['unit'], 'rm': 'u', 'gst': str(p['gst'] ?? 18), 'uq': numStr(q)};
  }

  /// round 32: tick products (with their quantity) on the selection page, the same page as a challan
  /// round 64: the same product may be on the purchase more than once. A product on one line opens ticked (as before);
  /// a product on two or more lines is changed on the form, and ticking it on the page adds one more line of it.
  /// round 148 (desktop app): the page always ADDS – a product picked again goes on a new line (its own Qty and rate),
  /// it no longer changes the line already there (that line is changed on the form)
  Future<void> _addMany() async {
    final pre = docSingles(desktopApp ? <M>[] : lines);
    final ek = _ek.currentState, before = ek?.snap(); // round 103: the form's own keyboard layer (below this State)
    final got = await pickProductsPage(stock: true, pre: pre);
    if (got == null || !mounted) return;
    // round 102 (desktop): the cursor goes to the first new line's Qty
    if (ek != null && before != null) ek.focusNewSince(before);
    final want = {for (final (pid, q) in got) pid: q};
    setState(() {
      final keep = <M>[];
      for (final l in lines) {
        final pid = str(l['pid']);
        if (pid.isEmpty) continue;
        if (!pre.containsKey(pid)) {
          keep.add(l); // a product on several lines stays as it is
          continue;
        }
        if (!want.containsKey(pid)) continue;
        final q = want[pid]!;
        keep.add(n0(l['uq']) == q ? l : _withQty(l, numStr(q)));
      }
      for (final (pid, q) in got) {
        if (!pre.containsKey(pid)) keep.add(_lineFor(pid, q));
      }
      lines = keep.isEmpty ? [blankLine(db)] : keep;
    });
  }

  /// round 64: the same product once more, as a new line under this one (its own Qty and rate)
  void _copyLine(int i) {
    if (i >= lines.length || !truthy(lines[i]['pid'])) return;
    final l = lines[i];
    setState(() => lines = [...lines]..insert(i + 1, {...l, 'uq': '', 'totRate': ''}));
    notify('${str(prod(db, l['pid'])['name']).ifEmpty('Product')} added again – enter its Qty', 'ok');
  }

  /// round 44: a new qty → Total rate = Qty × Per rate. Only when no per rate is known yet, a total already typed stays
  /// and the per rate is worked out from it.
  M _withQty(M l, String v) {
    final q = n0(v), rv = n0(l['rv']), tot = n0(l['totRate']);
    if (q > 0 && rv > 0) return {...l, 'uq': v, 'totRate': numRaw(r2(q * rv))};
    if (q > 0 && tot > 0) return {...l, 'uq': v, 'rv': numRaw(r4(tot / q))};
    return {...l, 'uq': v};
  }

  /// tap on a picked product: change it for another (Qty and Total Rate stay)
  Future<void> _change(int i) async {
    final cur = str(lines[i]['pid']);
    if (cur.isEmpty) return _addMany();
    // round 64: any product, also one already on another line
    final pid = await pickReplacePage(stock: true, current: cur);
    if (pid == null || !mounted || pid == cur) return;
    ln(i, 'pid', pid);
  }

  Widget _line(int i, bool gstBill, [bool inc = false]) {
    final l = lines[i];
    final has = truthy(l['pid']);
    final p = prod(db, l['pid']), us = unitsOf(p);
    final lv = has ? lineVals(p, l) : {'qty': 0, 'rate': 0};
    final uq = n0(l['uq']);
    final a = n0(l['totRate']) > 0 ? r2(n0(l['totRate'])) : r2(n0(lv['qty']) * n0(lv['rate']));
    final g = gstBill ? n0(l['gst']) : 0.0;
    final m = purchaseLineMath(a, g, gstBill && inc), t = gstBill ? m.tax : 0.0;
    final box = Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: 'Product', style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2)),
            TextSpan(text: ' *', style: ts(size: Z.fsSm, color: C.bad)),
          ])),
          const SizedBox(height: 5),
          // round 103 (desktop): Enter on an empty Product box opens the product list; on a filled one it goes on
          KeyTap(
            filled: has,
            autoOpen: true, // round 104: the first time the cursor comes here the Select Product list opens by itself
            onOpen: () => _change(i),
            child: Material(
            color: has ? C.card : C.acSoft,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: has ? C.bd : C.ac.withValues(alpha: .5)),
            ),
            child: InkWell(mouseCursor: kClick, 
              borderRadius: BorderRadius.circular(8),
              onTap: () => _change(i),
              child: Container(
                constraints: BoxConstraints(minHeight: Z.hIn),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                child: Row(children: [
                  Ic(has ? 'Package' : 'Search', size: 15, color: has ? C.mu : C.acIc),
                  const SizedBox(width: 8),
                  Expanded(
                    child: has
                        ? Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                            Text(str(p['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w600)),
                            Text(
                              [str(p['code']), if (gstBill) 'GST ${numStr(g)}%'].where((x) => x.isNotEmpty).join(' · '),
                              style: ts(size: Z.fsXs, color: C.mu),
                            ),
                          ])
                        : Text('Select products', style: ts(color: C.acTx, w: FontWeight.w600)),
                  ),
                  if (has) Text('✎ Change', style: ts(size: Z.fsXs, color: C.acTx, w: FontWeight.w600)),
                ]),
              ),
            ),
          )),
        ],
      ),
    );
    return Container(
      key: ValueKey('pl$i'),
      padding: const EdgeInsets.only(bottom: 8),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.bd))),
      child: LayoutBuilder(
        builder: (ctx, cons) {
          final phone = cons.maxWidth < 600;
          if (!has) return box;
          final qtyF = Fld(
            l: 'Qty${us.length == 1 ? ' (${p['unit']})' : ''}',
            t: 'number',
            wheel: true, // round 105: mouse wheel ↑ / ↓ changes the qty
            req: true,
            v: l['uq'],
            c: (x) => ln(i, 'uq', x),
          );
          final unitName = str(l['uu']).ifEmpty(str(p['unit']));
          // round 44: Qty × Per rate and Total rate, both typed in; each one works out the other
          final perF = Fld(
            l: 'Per rate${unitName.isEmpty ? '' : ' (₹/$unitName)'}',
            t: 'number',
            req: true,
            v: l['rv'],
            c: (x) => ln(i, 'rv', x),
            ph: '0.00',
            hint: uq > 0 && n0(l['rv']) > 0 ? '${numStr(uq)} × ${money(n0(l['rv']))} = ${money(r2(uq * n0(l['rv'])))}' : 'Qty × Per rate = Total rate',
          );
          final totF = Fld(
            l: 'Total Rate',
            t: 'number',
            req: true,
            v: str(l['totRate']).isNotEmpty ? l['totRate'] : (uq > 0 && n0(l['rv']) > 0 ? numStr(r2(uq * n0(l['rv']))) : ''),
            c: (x) => ln(i, 'totRate', x),
            ph: '0.00',
            // round 50: the rate typed on top, the GST under it, and what is saved
            hint: gstBill && a > 0
                ? (inc
                    ? 'incl. ${numStr(g)}% GST ${money(t)} · value ${money(m.amt)} · saved ${money(m.total)}'
                    : '+ ${numStr(g)}% GST ${money(t)} = ${money(m.total)} saved')
                : 'Total for this line',
          );
          final unitF = us.length > 1
              ? Fld(
                  l: 'Unit',
                  ns: true,
                  v: l['uu'],
                  c: (x) => ln(i, 'uu', x),
                  o: us.map((u) => [u[0], n0(u[1]) == 1 ? u[0] : '${u[0]} (${numStr(u[1])} ${p['unit']})']).toList(),
                )
              : null;
          final del = Padding(
            padding: const EdgeInsets.only(top: 26),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Btn('', icon: 'PlusCircle', tip: 'Add this product again', onTap: () => _copyLine(i)),
              const SizedBox(width: 6),
              Btn.bad('', icon: 'Trash', tip: 'Remove line', onTap: () => setState(() => lines = lines.length > 1 ? ([...lines]..removeAt(i)) : [blankLine(db)])),
            ]),
          );
          if (phone) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: box), const SizedBox(width: 8), del]),
              if (unitF != null) unitF,
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: qtyF),
                const SizedBox(width: 10),
                Expanded(child: perF),
              ]),
              totF,
            ]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 5, child: box),
            const SizedBox(width: 12),
            if (unitF != null) ...[Expanded(flex: 2, child: unitF), const SizedBox(width: 12)],
            Expanded(flex: 2, child: qtyF),
            const SizedBox(width: 12),
            Expanded(flex: 3, child: perF),
            const SizedBox(width: 12),
            Expanded(flex: 3, child: totF),
            const SizedBox(width: 8),
            del,
          ]);
        },
      ),
    );
  }
}

/// round 102: the payments of an invoice as printed under its Total – one row per payment made (as on a challan print),
/// then Balance due. Nothing paid: Paid ₹0 and the balance. (No fixed STP Paid / Bank Paid / Total Paid rows.)
List<List<String>> purchasePayRows(M db, M v0, double total) {
  final v = _real(db, v0);
  final sup = str(v['sup']), no = str(v['no']);
  final rows = <List<String>>[];
  var entries = 0.0;
  if (sup.isNotEmpty && no.isNotEmpty) {
    for (final x in vouchersOf(db)) {
      if (x['type'] != 'Payment' || str(x['ref']) != no || str(x['dr']) != 'P:$sup') continue;
      final k = payKind(x['cr']);
      final when = str(x['date']).isEmpty ? '' : ' (${dmy(x['date'])})';
      final ref = str(x['vno']).ifEmpty(str(x['id']).startsWith('PAY') ? str(x['id']) : '');
      final label = k == 'cash'
          ? 'STP paid'
          : k == 'cheque'
          ? 'Cheque paid${truthy(x['chq']) ? ' ${x['chq']}' : ''}'
          : 'Bank paid · ${acc(db, x['cr'])}';
      rows.add(['$label${ref.isNotEmpty ? ' · $ref' : ''}$when', money(x['amt'])]);
      entries = r2(entries + n0(x['amt']));
    }
  }
  final paid = v['paid'] != null ? r2(n0(v['paid'])) : entries;
  if (paid - entries > 0.005) rows.add([sup.isEmpty ? 'Paid' : 'Advance adjusted', money(r2(paid - entries))]);
  if (rows.isEmpty) rows.add(['Paid', money(0)]);
  if (rows.length > 1) rows.add(['Total paid', money(paid)]);
  rows.add(['Balance due', money(r2((total - paid).clamp(0, double.infinity)))]);
  return rows;
}

/// purchase invoice print-out (internal copy) – round 102: in the Challan print's layout (print.dart buildPurchasePdf)
Future<void> openPurchaseView(M v) async {
  if (await Opening.run('print', () => needPurchase(v))) await openPurchasePrint(purchasePrintSpec(store.db!, v)); // round 119: the paper shows payments; round 150: loader
}

PurchasePrintSpec purchasePrintSpec(M db, M v) {
  final sup = partyById(db, v['sup']);
  final gst = v['bill'] == 'GST';
  final pi = purchaseInvoices(db).where((i) => i['no'] == v['no']).firstOrNull;
  final ls = maps(v['lines'] ?? v['items'] ?? pi?['lines']);
  final full = pi ?? v;
  // round 101: CGST + SGST (same state) or IGST (other state), as on the purchase form
  final inter = truthy(full['inter']);
  final taxable = n0(full['taxable']) != 0 || full['taxable'] != null ? n0(full['taxable']) : r2(sum(ls, (l) => n0(l['amt'] ?? l['amount'])) + n0(full['dlv']));
  final tax = gst ? (full['tax'] != null ? n0(full['tax']) : r2(sum(ls, (l) => n0(l['tax'])) + purchaseDlvTax(full))) : 0.0;
  final cg = r2(tax / 2);
  final total = full['total'] != null ? n0(full['total']) : r2(taxable + tax + n0(full['round']));
  final tq = totalQtyText(db, ls.map((l) => {...l, 'pid': l['pid'] ?? l['productId']}));
  final gdId = str(v['gd']).ifEmpty(str(full['gd'])).ifEmpty(ls.isEmpty ? '' : str(ls.first['gd']));
  final gdTxt = gdId.isEmpty ? '' : gdName(db, gdId);
  final pend = truthy(v['pend']);
  // the HSN-wise tax table (as on a Tax challan)
  final hsn = <String, List<double>>{};
  final rows = <List<String>>[];
  for (var n = 0; n < ls.length; n++) {
    final l = ls[n], p = prod(db, l['pid'] ?? l['productId']);
    final amt = n0(l['amt'] ?? l['amount']).toDouble(), t = gst ? n0(l['tax']).toDouble() : 0.0, q = n0(l['qty']);
    final h = str(l['hsn']).ifEmpty(str(p['hsn']));
    if (gst) {
      final e = hsn.putIfAbsent(h.ifEmpty('—'), () => [0, 0]);
      e[0] += amt;
      e[1] += t;
    }
    rows.add([
      '${n + 1}',
      str(p['name']).ifEmpty('–'),
      if (gst) h.ifEmpty('–'),
      qtyText(p, l),
      money(q != 0 ? amt / q : 0),
      if (gst) ...[money(amt), '${numStr(n0(l['gst'] ?? l['gstRate']))}%'],
      money(r2(amt + t)),
    ]);
  }
  // round 53: the other expenses (freight …) as one more line, with their GST on a GST bill
  // round 159: the Freight amount and the Other expenses as lines of their own (dlv holds both, frt is the Freight)
  final frtP = math.min(n0(full['dlv']), math.max(0.0, n0(full['frt']))).toDouble();
  for (final (label, a) in [('Freight', frtP), ('Other expenses', r2(n0(full['dlv']) - frtP))]) {
    if (!(a > 0)) continue;
    final dt = gst ? r2(a * n0(full['dlvGst']) / 100) : 0.0;
    rows.add(['${rows.length + 1}', label, if (gst) '', '1', money(a), if (gst) ...[money(a), '${numStr(n0(full['dlvGst']))}%'], money(r2(a + dt))]);
    if (gst) {
      final e = hsn.putIfAbsent(label, () => [0, 0]);
      e[0] += a;
      e[1] += dt;
    }
  }
  final head = ['#', 'Description', if (gst) 'HSN', 'Qty', gst ? 'Rate (excl. GST)' : 'Rate', if (gst) ...['Taxable', 'GST %'], 'Amount'];
  final right = {for (var i = 0; i < head.length; i++) if (const ['Qty', 'Taxable', 'GST %', 'Amount'].contains(head[i]) || head[i].startsWith('Rate')) i};
  final disc = n0(full['disc']), discPct = n0(full['discPct']);
  final ro = n0(full['round']);
  return PurchasePrintSpec(
    name: str(v['no']),
    title: 'PURCHASE INVOICE',
    tag: truthy(v['rej'])
        ? 'REJECTED'
        : pend
        ? 'PENDING APPROVAL'
        : 'INTERNAL COPY',
    meta: [
      ['Purchase No', str(v['no'])],
      ['Date', dmy(v['date'])],
      if (truthy(v['billNo'])) ['Supplier bill No', str(v['billNo'])],
      ['Bill', gst ? 'GST' : 'STP'],
      if (gst) ['Rates', truthy(full['inc']) ? 'Inclusive of GST' : 'Exclusive of GST'], // round 50
      ['Received in', pend ? 'Not yet (waiting for approval)' : gdTxt.ifEmpty('Received')],
      if (truthy(v['by'])) ['Made by', str(v['by'])],
      if (truthy(v['src'])) ['Source', str(v['src'])],
    ],
    note: str(full['nar']),
    partyLines: sup != null
        ? [
            str(sup['name']),
            if (str(sup['company']) != str(sup['name'])) str(sup['company']),
            str(sup['address']),
            if (truthy(sup['mobile'])) str(sup['mobile']),
            if (truthy(sup['gst'])) 'GSTIN: ${sup['gst']}',
          ]
        : ['STP purchase (no supplier)'],
    supplyLines: gst ? [inter ? 'Inter-state (IGST)' : 'Intra-state (CGST + SGST)'] : const [],
    head: head,
    rows: rows,
    right: right,
    totRows: [
      if (tq.isNotEmpty) [TOTAL_QTY, tq],
      if (disc > 0 || discPct > 0)
        truthy(full['claim'])
            ? ['Claim${discPct > 0 ? ' (${numStr(discPct)}%)' : ''}', discPct > 0 ? '+ ${numStr(discPct)}%' : '+ ${money(disc)}']
            : ['Discount${discPct > 0 ? ' (${numStr(discPct)}%)' : ''}', discPct > 0 ? '${numStr(discPct)}%' : '- ${money(disc)}'],
      [gst ? 'Taxable value' : 'Sub total', money(taxable)],
      if (gst) ...(inter ? [['IGST', money(tax)]] : [['CGST', money(cg)], ['SGST', money(r2(tax - cg))]]),
      if (ro.abs() > 0.004) ['Round off', '${ro > 0 ? '+' : '-'} ${money(ro.abs())}'],
    ],
    grand: ['Total', money(total)],
    payRows: pend ? const [] : purchasePayRows(db, full, total.toDouble()),
    hsnHead: gst ? ['HSN', 'Taxable', if (inter) 'IGST' else ...['CGST', 'SGST'], 'Total tax'] : null,
    hsnRows: [
      for (final e in hsn.entries)
        [e.key, money(e.value[0]), if (inter) money(e.value[1]) else ...[money(r2(e.value[1] / 2)), money(r2(e.value[1] - r2(e.value[1] / 2)))], money(e.value[1])],
    ],
    amount: total.toDouble(),
    sign: 'Prepared by${truthy(v['by']) ? ': ${v['by']}' : ''}',
  );
}

class PurchasesPage extends StatefulWidget {
  final PageArgs a;
  const PurchasesPage(this.a, {super.key});
  @override
  State<PurchasesPage> createState() => _PurchasesPageState();
}

class _PurchasesPageState extends State<PurchasesPage> with Refetch {
  M? get nav => widget.a.nav;
  late M fl = nav?['back'] != null
      ? {'from': str(nav?['from']), 'to': str(nav?['to']), 'party': str(nav?['party'])}
      : {'from': '', 'to': '', 'party': ''};
  String q = '', _fk = '';
  String bf = ''; // round 138: All / Tax / STP
  late String tab = str(nav?['tab']).ifEmpty('ok');
  int page = 1, reload = 0;
  bool busy = true /* skeleton until the first load */;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1};
  // round 42: the Deleted tab (kept 7 days on the server, then removed for good)
  List<M> del = [];
  bool delBusy = false;
  int delCount = -1;

  /// round 42: may this user change (act 'e') or delete (act 'd') purchases? Admin always; a manager by the
  /// Users › Permissions table (an older manager keeps the old rule: having the page is enough); godown users never.
  bool can(String act) => !isGodown(ctl.me) && canMod(ctl.me, 'purchase', act);

  Future<void> _loadDeleted() async {
    if (!can('d')) return;
    setS(() => delBusy = true);
    try {
      final r = await Api.api('/purchases/deleted');
      setS(() {
        del = maps(r is Map ? r['rows'] ?? r['data'] : r);
        delCount = del.length;
      });
    } catch (_) {
      // an older server has no Deleted tab: show it empty
    } finally {
      setS(() => delBusy = false);
    }
  }

  /// round 47: PDF / Share of every purchase that matches the filters and the tab on screen
  Future<void> _pdf({bool share = false}) async {
    final db = store.db!;
    final f = ListFilter.of(fl, q: q);
    var rows = <M>[];
    try {
      if (tab == 'deleted') {
        rows = del.where((v) => (bf.isEmpty || str(v['bill']) == bf) && f.match(date: str(v['date']), parties: [str(v['sup'])], text: '${v['no']} ${v['billNo']} ${str(v['supName']).ifEmpty(pname(db, v['sup']))}')).toList();
      } else {
        rows = await fetchAll(Api.purchases.list, {
          if (tab != 'all') 'status': tab,
          if (bf.isNotEmpty) 'bill': bf,
          if (truthy(fl['party'])) 'supplier': fl['party'],
          if (truthy(fl['from'])) 'from': fl['from'],
          if (truthy(fl['to'])) 'to': fl['to'],
          if (q.isNotEmpty) 'search': q,
        });
      }
    } catch (e) {
      return notify(e is ApiError ? e.message : 'Could not load the purchases');
    }
    final tabName = switch (tab) { 'pend' => 'Pending approval', 'ok' => 'Approved', 'rejected' => 'Rejected', 'deleted' => 'Deleted (last 7 days)', _ => 'All' };
    await listPdf(
      'Purchases',
      f.lines(db, tab: tabName),
      const ['Date', 'Invoice', 'Supplier', 'Supplier bill', 'Bill', 'Status', 'GST', 'Net total'],
      [
        for (final v in rows)
          [
            str(v['date']),
            str(v['no']),
            str(v['supName']).ifEmpty(truthy(v['sup']) ? pname(db, v['sup']) : 'STP purchase'),
            str(v['billNo']),
            str(BILLS[v['bill']] ?? v['bill']),
            tab == 'deleted' ? 'Deleted' : truthy(v['rej']) ? 'Rejected' : truthy(v['pend']) ? 'Pending' : 'Approved',
            n0(v['tax']),
            n0(v['total']),
          ],
      ],
      share: share,
    );
  }

  Future<void> edit(M v) async {
    final ls = maps(v['items'] ?? v['lines']);
    await openPurchaseForm(init: {...v, 'key': v['id'] ?? v['key'], 'lines': ls});
    _refetch();
  }

  /// round 42: delete an invoice. Its stock and supplier entries come off; money already paid to the supplier stays with
  /// the supplier (as advance). It waits in the Deleted tab for 7 days, where it can be restored.
  Future<void> remove(M v) async {
    if (!await needPurchase(v)) return; // round 119
    final db = store.db!;
    final sup = str(v['supName']).ifEmpty(truthy(v['sup']) ? pname(db, v['sup']) : 'STP purchase');
    final paid = n0(v['paid']);
    final accepted = !truthy(v['pend']) && !truthy(v['rej']);
    if (!await askConfirm(
      [
        'Delete purchase ${v['no']} of $sup (${money(n0(v['total']))})?',
        '',
        [
          if (accepted) 'Its products come out of stock and its amount comes off the supplier\'s balance.',
          if (accepted && paid > 0) 'The ${money(paid)} already paid against it stays with the supplier as advance.',
          'It stays in the Deleted tab for 7 days, where it can be restored (it comes back as Pending).',
        ].join(' '),
      ].join('\n'),
      title: 'Delete purchase',
    ))
      return;
    try {
      await store.action(() => Api.purchases.remove(str(v['id'] ?? v['key'])));
      notify('Done – ${v['no']} moved to the Deleted tab');
      delCount = -1;
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not delete purchase');
    }
    _refetch();
  }

  Future<void> restore(M v) async {
    if (!await askConfirm(
      'Restore purchase ${v['no']}? It comes back in Pending approval; accept it to take the stock in and add it to the supplier balance again.',
      title: 'Restore',
      danger: false,
    ))
      return;
    try {
      final r = await store.action(() => Api.api('/purchases/${v['id']}/restore', method: 'POST', body: const {}));
      final no = r is Map ? str(r['no']) : '';
      notify(no.isNotEmpty && no != str(v['no']) ? 'Restored as $no (number ${v['no']} was used meanwhile) – it is in Pending approval' : 'Restored – ${v['no']} is in Pending approval');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not restore purchase');
    }
    await _loadDeleted();
    _refetch();
  }

  void _refetch() async {
    await DataLayer.whenSaved();
    setS(() => reload++);
    ctl.fetchAlerts();
  }

  Future<void> accept(M v) async {
    if (!await needPurchase(v)) return; // round 119
    final db = store.db!;
    final key = str(v['id'] ?? v['key']);
    final inv = purchaseInvoices(db).where((x) => x['key'] == key || (truthy(v['no']) && x['no'] == v['no'])).firstOrNull ?? v;
    final ls = maps(inv['lines'] ?? v['items'] ?? v['lines']);
    final hasSup = truthy(inv['sup']);
    final hasMissingRate = ls.any((l) => n0(l['qty']) > 0 && n0(l['amt']) <= 0);
    M? res;
    if (hasSup || ls.isNotEmpty || hasMissingRate) {
      res = await askPurchaseApproval(inv, ls);
      if (res == null) return;
    }
    final stp = hasSup && res != null ? n0(res['stp']) : null;
    final newRates = res != null && res['rates'] is List ? (res['rates'] as List).map((x) => n0(x)).toList() : <double>[];
    final ok = await store.save(slice: true, (d) {
      if (newRates.isNotEmpty) {
        final gst = str(inv['bill']) == 'GST';
        final inc = truthy(inv['inc']);
        final rows = purchasesOf(d).where((p) => (truthy(p['inv']) ? str(p['inv']) : 'L${p['id']}') == key).toList();
        for (var i = 0; i < rows.length && i < newRates.length; i++) {
          final p = rows[i];
          final q = n0(p['qty']), r = newRates[i];
          if (q > 0 && r > 0) {
            final typed = r2(q * r);
            final g = gst ? n0(p['gst']) : 0.0;
            final m = purchaseLineMath(typed, g, gst && inc);
            p['amt'] = m.amt;
            p['tax'] = gst ? m.tax : 0.0;
          }
        }
        if (rows.isNotEmpty) {
          final dlvA = math.max(0.0, n0(rows[0]['dlv'])), dlvG = gst ? n0(rows[0]['dlvGst']) : 0.0;
          final gross = r2(sum(rows, (p) => n0(p['amt'])) + dlvA);
          final tax = r2(sum(rows, (p) => n0(p['tax'])) + r2(dlvA * dlvG / 100));
          rows[0]['round'] = roundOffOf(r2(gross + tax));
        }
      }
      acceptPurchase(d, key, str(ctl.me?['name']), stp: stp);
    });
    if (ok) notify('Saved – purchase ${v['no']} accepted. Stock and supplier balance updated');
    _refetch();
  }

  Future<void> reject(M v) async {
    if (!await askConfirm(
      'Reject purchase ${v['no']}? It stays on record as Rejected and does not change stock or any balance.',
      title: 'Reject purchase',
    ))
      return;
    if (!await needPurchase(v)) return; // round 119
    final key = str(v['id'] ?? v['key']);
    final ok = await store.save(slice: true, (d) {
      for (final p in purchasesOf(d)) {
        if ((truthy(p['inv']) ? str(p['inv']) : 'L${p['id']}') == key) {
          p['pend'] = true;
          p['rej'] = true;
          p['okBy'] = str(ctl.me?['name']);
        }
      }
    });
    if (ok) notify('Done – purchase ${v['no']} rejected', 'ok');
    _refetch();
  }

  @override
  Widget build(BuildContext context) {
    final db = store.db!, me = ctl.me, admin = me?['role'] == 'admin';
    final fk = jsonOf([tab, fl, q, bf]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
      // round 44: the old list's page count goes too – the phone's "load more" must not ask for page 2 of the new
      // tab before its page 1 has come (that answer was then dropped and the list stayed empty)
      data = {...data, 'page': 1, 'pages': 1};
      data = {...data, 'rows': []}; // round 7: a new filter shows the skeleton, not the old list
    }
    page = keepPage(page);
    final key = jsonOf([page, fk, reload]);
    if (tab == 'deleted') {
      want('del', key, _loadDeleted);
    } else if (delCount < 0 && can('d')) {
      delCount = 0;
      want('delc', key, _loadDeleted);
    }
    want('list', key, () async {
      setS(() => busy = true);
      try {
        // round 178: after an edit the purchases already shown load again in place (the list keeps its place)
        final k = await pageKeeping(data, page, 10, (p, s) => Api.purchases.list({
          'page': p,
          'pageSize': s,
          if (tab != 'all' && tab != 'deleted') 'status': tab,
          if (bf.isNotEmpty) 'bill': bf,
          if (truthy(fl['party'])) 'supplier': fl['party'],
          if (truthy(fl['from'])) 'from': fl['from'],
          if (truthy(fl['to'])) 'to': fl['to'],
          if (q.isNotEmpty) 'search': q,
        }));
        if (still('list', key)) setS(() => data = k.into(data));
      } finally {
        if (still('list', key)) setS(() => busy = false);
      }
    });
    final sups = partiesOf(db).where((p) => p['type'] == 'Supplier').toList();
    final list = maps(data['rows']);
    final tot = sum(list, (v) => n0(v['total']));
    final all = purchaseInvoices(db);
    // tab counts from the server, worked out with the same filters as the list (older servers: counted from the book)
    final sm = asMap(data['summary']);
    final rejCount = sm['rejected'] != null ? n0(sm['rejected']).toInt() : all.where((v) => truthy(v['rej'])).length;
    final pendCount = sm['pend'] != null
        ? n0(sm['pend']).toInt()
        : all.where((v) => truthy(v['pend']) && !truthy(v['rej'])).length;
    final okCount = sm['ok'] != null
        ? n0(sm['ok']).toInt()
        : all.length - all.where((v) => truthy(v['pend']) || truthy(v['rej'])).length;
    final pg = n0(data['page']).toInt().clamp(1, 1 << 30);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // round 47: row 1 Filter · period · Share · PDF; row 2 Search · New; row 3 the tabs (as on every list page)
        // round 65: two rows on the desktop app (Share · PDF, then Search · period · New purchase)
        ...listTop(
          context,
          filter: FilterBar(
            v: fl,
            c: (v) => setState(() => fl = v),
            parties: sups,
            filterFirst: true,
            extraActive: bf.isNotEmpty,
            onResetExtra: () => setState(() => bf = ''),
            lead: Seg(
            v: bf,
            c: (v) => setState(() => bf = v),
            o: billOpts(const [
              ['', 'All'],
              ['GST', 'Tax'],
              ['CASH', 'STP'],
            ], bf),
          ),
            children: [shareBtn(() => _pdf(share: true)), pdfBtn(_pdf)],
          ),
          oneRow: true, // round 138
          search: SearchIn(
            v: q,
            c: (v) => setState(() => q = v),
            ph: 'Search invoice no / supplier / supplier bill',
            maxWidth: 1000,
          ),
          newLabel: 'New purchase invoice',
          onNew: () async {
            await openPurchaseForm();
            _refetch();
          },
        ),
        TabsBar(
          v: tab,
          c: (v) => setState(() => tab = v),
          o: [
            ['pend', '${isPhone(context) ? 'Pending' : 'Pending approval'} ($pendCount)', 'Clock'],
            ['ok', 'Approved ($okCount)', 'CheckCircle'],
            ['all', sm['all'] != null ? 'All (${n0(sm['all']).toInt()})' : 'All', 'FileText'],
            ['rejected', 'Rejected ($rejCount)', 'Ban'],
            if (can('d')) ['deleted', 'Deleted (${math.max(0, delCount)})', 'Trash'],
          ],
        ),
        const SizedBox(height: 4),
        // round 46: no cards above the purchase invoices (removed on request)
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (tab == 'deleted') ..._deletedTab(db) else ...[
              // round 46: a Manager's edit of an accepted purchase waits for the admin – listed on this tab too
              if (tab == 'pend') PendingRequests(module: 'purchase', compact: true),
              if (tab == 'pend')
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    admin
                        ? 'Purchases entered by other users and by the AI Assistant wait here, whatever their bill date (the period above does not hide them). Stock, the supplier balance and reports change only after you accept one. Alter to correct it first, or reject it.'
                        : 'Your purchase entries wait here, whatever their bill date, until the admin accepts or rejects them. Until then they do not change stock, balances or reports.',
                    style: ts(size: Z.fsXs, color: C.mu),
                  ),
                ),
              Tbl(
                loading: busy,
                empty: 'No purchase invoices found',
                // round 32: tap a purchase to open its details page
                onRow: (i) => openDetail('purchase', {...list[i], 'lines': maps(list[i]['items'] ?? list[i]['lines'])}),
                h: const [
                  'S No',
                  'Invoice',
                  'Date',
                  'Supplier',
                  'Supplier bill',
                  'Bill',
                  'Items',
                  'GST',
                  'Net total',
                  'Payment',
                  '',
                ],
                rows: [
                  for (var i = 0; i < list.length; i++)
                    () {
                      final v = list[i];
                      final ls = maps(v['items'] ?? v['lines']);
                      final isPending = truthy(v['pend']) && !truthy(v['rej']);
                      return [
                        sno(i, pg, n0(data['pageSize'] ?? 10).toInt()),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: str(v['no']),
                                style: ts(w: FontWeight.w600),
                              ),
                              if (truthy(v['src']))
                                TextSpan(
                                  text: ' · ${v['src']}',
                                  style: ts(size: Z.fsXs, color: C.mu),
                                ),
                            ],
                          ),
                        ),
                        str(v['date']),
                        truthy(v['supName'])
                            ? Who(str(v['supName']))
                            : (truthy(v['sup'])
                                  ? Who(pname(db, v['sup']))
                                  : Text('STP purchase', style: ts(color: C.mu))),
                        str(v['billNo']).ifEmpty('–'),
                        billTag(str(v['bill'])),
                        '${ls.length}${ls.length > 1 ? ' items' : ' item'}',
                        money(n0(v['tax'])),
                        money(n0(v['total'])),
                        truthy(v['rej'])
                            ? Tag('Rejected', fg: C.bad, bg: C.badBg, border: C.badBd)
                            : isPending
                            ? statusTag('Pending')
                            : Text(
                                store.hasParty(v['sup']) || v['payVs'] == null ? payLabel(db, v) : payLabel({...db, 'vouchers': maps(v['payVs'])}, v), // round 119: the server sends the payments with the row
                                style: ts(w: FontWeight.w600),
                              ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            Btn('View', icon: 'Printer', sm: true, onTap: () => openPurchaseView({...v, 'lines': ls})),
                            Btn('Share', icon: 'Share2', sm: true, tip: 'Share as PDF', onTap: () => shareDoc(() => openPurchaseView({...v, 'lines': ls}))),
                            if (isPending && admin) ...[
                              Btn.primary('Accept', icon: 'Check', sm: true, onTap: () => accept(v)),
                              Btn(
                                'Alter',
                                icon: 'Pencil',
                                sm: true,
                                onTap: () async {
                                  await openPurchaseForm(init: {...v, 'key': v['id'] ?? v['key'], 'lines': ls});
                                  _refetch();
                                },
                              ),
                              Btn.bad('Reject', icon: 'Ban', sm: true, onTap: () => reject(v)),
                            ],
                            // round 42: edit any invoice that is not rejected (pending ones already have Alter for the admin)
                            if (!truthy(v['rej']) && !(isPending && admin) && can('e'))
                              Btn('', icon: 'Pencil', sm: true, tip: 'Edit purchase', onTap: () => edit(v)),
                            if (can('d')) Btn.bad('', icon: 'Trash', sm: true, tip: 'Delete purchase', onTap: () => remove(v)),
                          ],
                        ),
                      ];
                    }(),
                ],
                foot: ['', '', '', '', '', '', '', money(sum(list, (v) => n0(v['tax']))), money(tot), '', ''],
              ),
              Pager(
                page: pg,
                pages: n0(data['pages']).toInt(),
                total: n0(data['total']).toInt(),
                onPage: (p) => setState(() => page = p),
                noLen: true,
              ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

extension _DeletedTab on _PurchasesPageState {
  /// round 42: the Deleted tab – who deleted it and when (IST), days left, and Restore
  List<Widget> _deletedTab(M db) {
    final ql = q.trim().toLowerCase();
    final rows = del.where((v) {
      if (bf.isNotEmpty && str(v['bill']) != bf) return false; // round 138
      if (ql.isEmpty) return true;
      return '${v['no']} ${v['billNo']} ${str(v['supName']).ifEmpty(pname(db, v['sup']))}'.toLowerCase().contains(ql);
    }).toList();
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          'Deleted purchases stay here for 7 days, then they are removed for good. Restore brings one back in Pending approval; accepting it takes the stock in and adds it to the supplier balance again.',
          style: ts(size: Z.fsXs, color: C.mu),
        ),
      ),
      Tbl(
        pageRows: true, // round 66: page numbers on the desktop app
        loading: delBusy && del.isEmpty,
        empty: 'No deleted purchases in the last 7 days',
        h: const ['S No', 'Invoice', 'Date', 'Supplier', 'Bill', 'Deleted by', 'Net total', 'Status', ''],
        rows: [
          for (var i = 0; i < rows.length; i++)
            () {
              final v = rows[i];
              final purge = DateTime.tryParse(str(v['purgeOn']));
              final left = purge == null ? 0 : (purge.difference(DateTime.now()).inHours / 24).ceil().clamp(0, 7);
              final when = truthy(v['deletedAt']) ? '${fmtD(istYmd(v['deletedAt']))} ${istTime(v['deletedAt'])}' : '';
              return [
                '${i + 1}',
                Text(str(v['no']), style: ts(w: FontWeight.w600)),
                fmtD(str(v['date'])),
                truthy(v['supName'])
                    ? Who(str(v['supName']))
                    : (truthy(v['sup']) ? Who(pname(db, v['sup'])) : Text('STP purchase', style: ts(color: C.mu))),
                billTag(str(v['bill'])),
                Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(str(v['deletedBy']).ifEmpty('Admin'), style: ts(w: FontWeight.w600)),
                  if (when.isNotEmpty) Text(when, style: ts(size: Z.fsXs, color: C.mu)),
                ]),
                money(n0(v['total'])),
                Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text('Deleted', style: ts(w: FontWeight.w600, color: C.bad)),
                  Text(left <= 1 ? 'Removed within a day' : 'Removed in $left days', style: ts(size: Z.fsXs, color: C.mu)),
                ]),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  Btn('View', icon: 'Printer', sm: true, onTap: () => openPurchaseView({...v, 'lines': maps(v['items'] ?? v['lines'])})),
                  Btn('Share', icon: 'Share2', sm: true, tip: 'Share as PDF', onTap: () => shareDoc(() => openPurchaseView({...v, 'lines': maps(v['items'] ?? v['lines'])}))),
                  Btn.primary('Restore', icon: 'RotateCcw', sm: true, onTap: () => restore(v)),
                ]),
              ];
            }(),
        ],
        foot: ['', '', '', '', '', '', money(sum(rows, (v) => n0(v['total']))), '', ''],
      ),
    ];
  }
}

// keep gdName referenced for godown labels in views
String purchaseGodown(M db, M v) => gdName(db, v['gd']);


/// round 52/55: Approve purchase – compare product rates against DB rate, enter missing rates, and set Cash for party.
Future<double?> askPurchaseCash(M v) => askPurchaseApproval(v, const []).then((r) => r == null ? null : n0(r['stp']));

Future<M?> askPurchaseApproval(M v, List<M> ls) {
  final db = store.db!;
  final gst = str(v['bill']) == 'GST', inc = truthy(v['inc']);
  final hasSup = truthy(v['sup']);
  final ctl0 = TextEditingController(text: n0(v['stp']) > 0 ? numStr(n0(v['stp'])) : '');
  final rateCtls = [
    for (final l in ls)
      TextEditingController(
        text: n0(l['qty']) > 0 && n0(l['amt']) > 0
            ? numStr(r2((gst && inc ? n0(l['amt']) + n0(l['tax']) : n0(l['amt'])) / n0(l['qty'])))
            : '',
      ),
  ];
  final who = hasSup ? pname(db, v['sup']) : 'the supplier';
  return showDialog<M>(
    context: rootCtx,
    barrierColor: C.overlay,
    builder: (ctx) => StatefulBuilder(builder: (ctx, ss) {
      final t = ctl0.text.trim(), cash = r2(n0(t)), badCash = hasSup && t.isNotEmpty && (double.tryParse(t) == null || cash < 0);
      var gross = 0.0, tax = 0.0, missingRate = false;
      for (var i = 0; i < ls.length; i++) {
        final l = ls[i], q = n0(l['qty']), r = n0(rateCtls[i].text);
        if (q > 0 && !(r > 0)) missingRate = true;
        final g = gst ? n0(l['gst'] ?? l['gstRate']) : 0.0;
        final m = purchaseLineMath(r2(q * r), g, gst && inc);
        gross = r2(gross + m.amt);
        tax = r2(tax + (gst ? m.tax : 0.0));
      }
      final dlvA = math.max(0.0, n0(v['dlv'])), dlvG = gst ? n0(v['dlvGst']) : 0.0;
      gross = r2(gross + dlvA);
      tax = r2(tax + r2(dlvA * dlvG / 100));
      final tot = r2(gross + tax + roundOffOf(r2(gross + tax)));
      Widget row(String k, String val, {bool b = false, Color? c}) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              Expanded(child: Text(k, style: ts(color: C.mu, w: b ? FontWeight.w700 : FontWeight.w500))),
              Text(val, style: ts(w: FontWeight.w700, color: c, size: b ? 15 : null)),
            ]),
          );
      return ModalBox(
        title: 'Approve purchase ${str(v['no'])}',
        maxWidth: 560,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          if (ls.isNotEmpty) ...[
            Text('Product rates (vs DB rate)', style: ts(size: Z.fsSm, w: FontWeight.w700, color: C.tx2)),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: SingleChildScrollView(
                child: Column(children: [
                  for (var i = 0; i < ls.length; i++)
                    () {
                      final l = ls[i], pid = str(l['pid'] ?? l['productId']), p = prod(db, pid);
                      final q = n0(l['qty']), r = n0(rateCtls[i].text);
                      final dbRate = avg(db, pid) > 0 ? r2(avg(db, pid)) : r2(n0(p['obRate']));
                      final diff = r > 0 && dbRate > 0 ? r2(r - dbRate) : 0.0;
                      final cmp = !(r > 0)
                          ? 'Missing rate — enter rate'
                          : dbRate <= 0
                              ? 'No DB rate yet'
                              : diff.abs() < 0.01
                                  ? 'Same as DB (${money(dbRate)})'
                                  : diff > 0
                                      ? '+${money(diff)} vs DB (${money(dbRate)})'
                                      : '−${money(-diff)} vs DB (${money(dbRate)})';
                      final cmpCol = !(r > 0) ? C.bad : diff.abs() < 0.01 || dbRate <= 0 ? C.ok : C.warn;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: C.hd, border: Border.all(color: !(r > 0) ? C.badBd : C.bd), borderRadius: BorderRadius.circular(8)),
                        child: Row(children: [
                          Expanded(
                            flex: 3,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(str(p['name']).ifEmpty('Product'), style: ts(size: 13, w: FontWeight.w600)),
                              Text('${numStr(q)} ${str(p['unit'])} · $cmp', style: ts(size: 11.5, color: cmpCol)),
                            ]),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 115,
                            child: Fld(
                              l: 'Rate (₹)',
                              t: 'number',
                              v: rateCtls[i].text,
                              c: (x) => ss(() => rateCtls[i].text = x),
                              ph: dbRate > 0 ? numStr(dbRate) : '0.00',
                            ),
                          ),
                        ]),
                      );
                    }(),
                ]),
              ),
            ),
            const SizedBox(height: 6),
          ],
          row('Purchase bill total', money(tot), b: true),
          if (hasSup && !Api.gstOnly) ...[ // round 91: STP for party in GST + STP view only
            const SizedBox(height: 8),
            Fld(
              l: 'STP for party (₹)',
              t: 'number',
              v: ctl0.text,
              c: (x) => ss(() => ctl0.text = x),
              ph: '0',
              e: badCash ? 'Enter a valid amount, or leave it empty' : null,
              hint: 'Added to $who\'s STP balance',
            ),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: BoxDecoration(color: C.hd, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(8)),
              child: Column(children: [
                row('Purchase bill (${str(v['bill']) == 'GST' ? 'GST' : 'STP'} account)', money(tot)),
                row('STP for party (STP account)', money(badCash ? 0 : cash)),
              ]),
            ),
            const SizedBox(height: 6),
            Text('The cash amount is a separate entry in the party\'s ledger. It does not change the purchase bill or its total.', style: ts(size: 12, color: C.mu)),
          ],
          if (missingRate)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text('Enter rate (> 0) for all items to approve.', style: ts(size: 12, color: C.bad))),
          const SizedBox(height: 14),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            Btn('Cancel', onTap: () => Navigator.of(ctx).pop(null)),
            const SizedBox(width: 10),
            Btn.primary('Approve', icon: 'Check', onTap: (badCash || missingRate) ? null : () => Navigator.of(ctx).pop({'stp': cash, 'rates': [for (final c in rateCtls) r2(n0(c.text))]})),
          ]),
        ]),
      );
    }),
  );
}
