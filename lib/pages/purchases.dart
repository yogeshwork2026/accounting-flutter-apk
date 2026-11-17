// Port of the Purchases page (pages.jsx: PurchaseForm, PurchaseView, Purchases).
// Lines are entered without GST (qty and total value); a GST purchase adds GST per line. The admin's own entry is accepted at once;
// other users' entries wait in "Pending approval" until the admin accepts, alters or rejects them.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/ctl.dart';
import '../core/api.dart';
import '../core/drafts.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'party_picker.dart';
import 'doc.dart' show blankLine, relLine, gdName;
import 'product_picker.dart' show pickProductsPage, pickReplacePage;
import '../ui/icons.dart';
import 'parties.dart' show PartyForm, saveParty;
import 'print.dart';
import 'details.dart';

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
        'Advance payment (${bill == 'CASH' ? 'Cash' : 'GST'} balance) · ${money(a)}',
      ],
    ...moneyAccts(db).map((m) => [m, acc(db, m)]),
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

/// breakdown under an invoice: each method paid, total paid, outstanding
M payBreakdown(M db, M v) {
  final rows = payRowsOf(v);
  final by = <String, double>{};
  for (final x in rows) {
    final k = payKind(x['m']);
    final key = k == 'advance'
        ? 'Advance adjusted'
        : k == 'cash'
        ? 'Cash paid'
        : k == 'cheque'
        ? 'Cheque paid'
        : 'Bank paid · ${acc(db, x['m'])}';
    by[key] = r2((by[key] ?? 0) + n0(x['amt']));
  }
  final paid = v['paid'] != null ? r2(n0(v['paid'])) : r2(sum(rows, (x) => n0(x['amt'])));
  return {
    'lines': by.entries.map((e) => [e.key, e.value]).toList(),
    'cash': by['Cash paid'] ?? 0,
    'bank': r2(sum(by.entries.where((e) => e.key.startsWith('Bank')), (e) => e.value)),
    'paid': paid,
    'due': r2((n0(v['total']) - paid).clamp(0, double.infinity)),
  };
}

String payLabel(M db, M v) {
  final r = payRowsOf(v);
  if (r.isEmpty) return 'Credit';
  return r.map((x) => payKind(x['m']) == 'advance' ? 'Advance' : acc(db, x['m'])).join(' + ') +
      (n0(v['bal']) > 0.005 ? ' + Credit' : '');
}

String billStatus(num tot, num bal) => bal <= 0.005
    ? 'Paid'
    : bal >= tot - 0.005
    ? 'Unpaid'
    : 'Partly paid';

Future<void> openPurchaseForm({M? init, bool forApproval = false}) => openModal(
  (ctx) => PurchaseForm(init: init, forApproval: forApproval),
  title: init != null ? 'Alter purchase invoice ${init['no']}' : 'New purchase invoice',
  page: true,
  wide: true,
);

class PurchaseForm extends StatefulWidget {
  final M? init;
  final bool forApproval;
  const PurchaseForm({super.key, this.init, this.forApproval = false});
  @override
  State<PurchaseForm> createState() => _PurchaseFormState();
}

/// development only: fill the open purchase form (screenshots)
void Function()? devFillPurchase;

class _PurchaseFormState extends State<PurchaseForm> {
  M get db => store.db!;
  M? v0;
  late M h;
  late List<M> lines;
  String _totKey = '';

  @override
  void initState() {
    super.initState();
    final init = widget.init;
    v0 = init != null ? purchaseInvoices(db).where((v) => v['key'] == (init['key'] ?? init['id'])).firstOrNull : null;
    final v = v0;
    if (v != null) {
      final r = payRowsOf(v).map((x) => <String, dynamic>{'m': x['m'], 'amt': numStr(x['amt'])}).toList();
      h = {
        'date': v['date'],
        'sup': str(v['sup']),
        'billNo': str(v['billNo']),
        'nar': str(v['nar']),
        'bill': str(v['bill']),
        'round': n0(v['round']) != 0 ? numStr(v['round']) : '',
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
          'totRate': l['amt'] != null ? numStr(l['amt']) : '',
        };
      }).toList();
    } else {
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
      _draftRestore();
    }
  }

  // ── round 36: drafts of a New purchase invoice (see the challan form): kept when the form is left without saving,
  // brought back when it opens again; removed on save or "Discard draft"
  bool get _drafts => widget.init == null;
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
    if (g['roAuto'] is bool) roAuto = g['roAuto'] as bool;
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
  /// over; "Auto round off" goes back. An invoice opened for editing keeps the round off it was saved with.
  late bool roAuto = widget.init == null;
  void set(String k, String v) =>
      setState(() => h = (k == 'sup' || k == 'bill') ? autoMode({...h, k: v}) : {...h, k: v});

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    devFillPurchase = () {
      final sup = partiesOf(db).where((p) => p['type'] == 'Supplier').firstOrNull ?? partiesOf(db).first;
      set('sup', str(sup['id']));
      final ps = productsOf(db).take(2).toList();
      setState(() => lines = [for (final p in ps) _lineFor(str(p['id']), 3)]);
      ln(0, 'totRate', '1234.56');
      if (ps.length > 1) ln(1, 'totRate', '900');
    };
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
          () {
            final l = lines[j];
            final tot = str(l['totRate']).isNotEmpty ? n0(l['totRate']) : 0;
            final calc = n0(v) > 0 && tot > 0
                ? numRaw(r4(tot / n0(v)))
                : (n0(v) > 0 && n0(l['rv']) > 0 ? str(l['rv']) : '');
            return <String, dynamic>{...l, 'uq': v, 'rv': calc.isEmpty ? str(l['rv']) : calc};
          }()
        else
          relLine(db, lines[j], k, v),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final me = ctl.me, G = godowns(db);
    final sup = str(h['sup']), bill = str(h['bill']), gstBill = bill == 'GST';
    final inter = gstBill && isInter(firstSettings(db), partyById(db, sup));
    final ok = lines.where((l) => truthy(l['pid']) && n0(l['uq']) > 0 && (n0(l['totRate']) > 0 || n0(l['rv']) > 0)).map(
      (l) {
        final q = lineVals(prod(db, l['pid']), l);
        final rate = n0(q['rate']);
        final amt = n0(l['totRate']) > 0 ? r2(n0(l['totRate'])) : r2(n0(q['qty']) * rate);
        final finalRate = n0(q['qty']) > 0 ? r4(amt / n0(q['qty'])) : rate;
        final gst = gstBill ? n0(l['gst']) : 0.0;
        return <String, dynamic>{
          'pid': l['pid'],
          ...q,
          'rate': finalRate,
          'amt': amt,
          'gst': gst,
          'tax': lineTax({'amt': amt, 'gst': gst}),
        };
      },
    ).toList();
    final gross = r2(sum(ok, (l) => n0(l['amt']))),
        tax = r2(sum(ok, (l) => n0(l['tax']))),
        round = roAuto ? roundOffOf(r2(gross + tax)) : r2(n0(h['round'])),
        tot = r2(gross + tax + round);
    final advInfo = sup.isNotEmpty ? partyAdvanceBreakdown(db, sup) : {'gst': 0, 'cash': 0, 'total': 0};
    final advAvail = n0(bill == 'CASH' ? advInfo['cash'] : advInfo['gst']);
    double canPay(dynamic m) {
      final k = payKind(m);
      return k == 'cash' || k == 'bank'
          ? r2(availToPay(db, str(m)))
          : k == 'advance'
          ? advAvail
          : double.infinity;
    }

    final methodOpts = payMethodOpts(db, advInfo, bill)
        .where((o) => sup.isNotEmpty || (o[0] != 'Credit' && !str(o[0]).startsWith('Advance')))
        .where((o) => payKind(o[0]) != 'bank' || canPay(o[0]) > 0.005)
        .map(
          (o) =>
              payKind(o[0]) == 'cash' || payKind(o[0]) == 'bank' ? [o[0], o[1], 'available ${money(canPay(o[0]))}'] : o,
        )
        .toList();
    List<M> autoFill(List<M> ps, double total) {
      var left = total;
      return ps.map((x) {
        final k = payKind(x['m']);
        if (k.isEmpty || k == 'credit') return x;
        final isAuto = x['auto'] == true || str(x['amt']).isEmpty;
        final amt = isAuto
            ? r2([left, canPay(x['m'])].reduce((a, b) => a < b ? a : b).clamp(0.0, double.infinity))
            : r2(n0(x['amt']));
        left = r2(left - amt);
        return isAuto ? <String, dynamic>{...x, 'amt': amt > 0 ? numStr(amt) : '', 'auto': true} : x;
      }).toList();
    }

    final tk = '$tot|$advAvail';
    if (tk != _totKey) {
      _totKey = tk;
      h['pays'] = autoFill(pays, tot);
    }
    var left = tot;
    final rowsCalc = pays.map((x) {
      final k = payKind(x['m']);
      final typed = str(x['amt']).isEmpty ? null : r2(n0(x['amt']));
      var amt = k.isEmpty
          ? 0.0
          : k == 'credit'
          ? (left < 0 ? 0.0 : left)
          : typed ??
                (k == 'advance' ? [left, advAvail].reduce((a, b) => a < b ? a : b) : left).clamp(0.0, double.infinity);
      amt = r2(amt);
      if (k != 'credit') left = r2(left - amt);
      return <String, dynamic>{...x, 'k': k, 'amtN': amt};
    }).toList();
    final paidRows = rowsCalc
        .where((x) => str(x['k']).isNotEmpty && x['k'] != 'credit' && n0(x['amtN']) > 0.005)
        .toList();
    final totalPaid = r2(sum(paidRows, (x) => n0(x['amtN']))),
        outstandingAmt = r2((tot - totalPaid).clamp(0, double.infinity));
    final usedM = pays.map((x) => str(x['m'])).toSet();
    final lastRow = rowsCalc.isNotEmpty ? rowsCalc.last : null;
    final canAddRow =
        outstandingAmt > 0.005 &&
        lastRow != null &&
        str(lastRow['k']).isNotEmpty &&
        lastRow['k'] != 'credit' &&
        methodOpts.any((o) => !usedM.contains(str(o[0])));
    void setPay(int i, String k, String v) => setState(() {
      final ps = [
        for (var j = 0; j < pays.length; j++) j == i ? <String, dynamic>{...pays[j], k: v, 'auto': k == 'm'} : pays[j],
      ];
      h['pays'] = k == 'm' ? autoFill(ps, tot) : ps;
    });
    void addPay() => setState(() {
      h['pays'] = [
        for (var i = 0; i < pays.length; i++)
          i == pays.length - 1 && str(pays[i]['amt']).isEmpty && payKind(pays[i]['m']) != 'credit'
              ? {...pays[i], 'amt': n0(rowsCalc[i]['amtN']) > 0 ? numStr(rowsCalc[i]['amtN']) : '', 'auto': false}
              : {...pays[i], 'auto': false},
        {'m': '', 'amt': ''},
      ];
    });
    final bd = payBreakdown(db, {
      'pays': paidRows.map((x) => {'m': x['m'], 'amt': x['amtN']}).toList(),
      'total': tot,
    });
    final bdLines = (bd['lines'] as List).cast<List>();

    Future<void> save() async {
      if (str(h['date']).isEmpty) return notify('Select the purchase date');
      if (sup.isEmpty) return notify('Select the supplier');
      if (str(h['billNo']).trim().isEmpty) return notify('Enter the supplier bill no.');
      final dupe = purchaseInvoices(db)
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
      for (var i = 0; i < rowsCalc.length; i++) {
        final r = rowsCalc[i], n = rowsCalc.length > 1 ? ' (payment ${i + 1})' : '';
        if (str(r['m']).isEmpty) return notify('Payment method is missing$n');
        if (r['k'] == 'credit') continue;
        if (n0(r['amtN']) < 0) return notify('Amount must be 0 or more$n');
        if (!(n0(r['amtN']) > 0.005) && rowsCalc.length > 1) return notify('Amount is missing$n');
        if (r['k'] == 'advance' && n0(r['amtN']) > advAvail + 0.005)
          return notify('Advance available is only ${money(advAvail)}$n');
      }
      if (rowsCalc.map((r) => r['m']).toSet().length != rowsCalc.length)
        return notify('Each payment method can be used once');
      if (totalPaid > tot + 0.005)
        return notify('Total paid (${money(totalPaid)}) is more than the invoice total ${money(tot)}');
      for (final r in paidRows) {
        if (r['k'] == 'cash' || r['k'] == 'bank') {
          final e = checkPayBalance(db, str(r['m']), r['amtN']);
          if (e.isNotEmpty) return notify(e);
        }
      }
      final ps = paidRows.map((r) => <String, dynamic>{'m': r['m'], 'amt': r['amtN']}).toList();
      final advUsed = r2(sum(ps.where((r) => payKind(r['m']) == 'advance'), (r) => n0(r['amt'])));
      final pend = v0 != null || widget.forApproval || me?['role'] != 'admin';
      var no = str(v0?['no']);
      final bn = str(h['billNo']).trim();
      final saved = await store.save((d) {
        final inv = v0 != null ? str(v0!['key']) : uid('PI');
        if (v0 == null) no = nextNo(purchasesOf(d), 'PUR-${fy(str(h['date']))}-', 'invNo');
        final keep = v0 != null ? {'src': v0!['src'], 'by': v0!['by']} : {'by': str(me?['name'])};
        d['purchases'] = purchasesOf(d)
            .where((p) => (truthy(p['inv']) ? str(p['inv']) : 'L${p['id']}') != inv)
            .toList();
        for (final l in ok) {
          (d['purchases'] as List).add({
            'id': uid('B'),
            'date': h['date'],
            ...l,
            'gd': h['gd'],
            'sup': sup,
            'inv': inv,
            'invNo': no,
            'billNo': bn,
            if (str(h['nar']).trim().isNotEmpty) 'nar': str(h['nar']).trim(), // round 16
            'mode': 'Multi',
            'pays': ps,
            'bill': bill,
            'inter': inter,
            'round': round,
            'part': 0,
            'partMode': 'Cash',
            'part2': 0,
            'partMode2': 'Cash',
            'advAmt': advUsed,
            'advAmt2': 0,
            'paidNow': totalPaid,
            ...keep,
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
      notify('Saved purchase invoice $no${pend ? ' – waiting for approval' : ''}');
      final c = sum(ps.where((r) => r['m'] == 'Cash'), (r) => n0(r['amt']));
      if (c > 0) {
        final w = cashLimitNote(db, sup, str(h['date']), c, 'pay');
        if (w.isNotEmpty) notify(w, 'info');
      }
      if (context.mounted) Navigator.of(context).pop();
    }

    void newSup() => openModal(
      (ctx) => PartyForm(
        kind: 'Supplier',
        save: (f) {
          String? id;
          store.up((d) => id = str(saveParty(d, f)['id']));
          Navigator.of(ctx).pop();
          set('sup', id ?? '');
        },
      ),
      title: 'New Supplier',
      page: true,
      wide: true,
    );

    _draftSoon();
    return CallbackShortcuts(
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
                Grid(
                  cols: G.length > 1 ? 4 : 3,
                  children: [
                    Fld(l: 'Purchase date', t: 'date', req: true, v: h['date'], c: (v) => set('date', v)),
                    // round 32: a selection page with Creditors and Debtors (type shown) instead of the dropdown
                    PartyBox(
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
                      req: true,
                      v: h['billNo'],
                      c: (v) => set('billNo', v),
                      ph: "Number on the supplier's bill",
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
                  l: 'Narration',
                  v: h['nar'],
                  c: (v) => set('nar', v),
                  ph: 'e.g. Goods for the Sharma site, transport paid by supplier',
                  noCheck: true,
                ),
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
                          o: const [
                            ['GST', 'GST bill (with tax)'],
                            ['CASH', 'Cash bill (no tax)'],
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
                ),
              ],
            ),
            FormSec(
              ic: 'Package',
              t: 'Items purchased',
              d: '${ok.length} line${ok.length == 1 ? '' : 's'} · Alt + N adds products',
              cols: 1,
              // round 32: the same product selection as a challan – tap the box to open the product page (tick several
              // products with their quantity); no dropdown, no Rate / GST % boxes (GST % comes from the product)
              children: [
                for (var i = 0; i < lines.length; i++)
                  if (truthy(lines[i]['pid']) || lines.length == 1) _line(i, gstBill),
                if (lines.any((l) => truthy(l['pid'])))
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Btn('Add product', icon: 'Plus', tip: 'Alt + N', onTap: _addMany),
                    ),
                  ),
              ],
            ),
            FormSec(
              ic: 'Wallet',
              t: 'Payment',
              d: 'One row per payment method · Credit leaves the rest payable',
              cols: 1,
              children: [
                if (sup.isNotEmpty && (n0(advInfo['gst']) > 0.005 || n0(advInfo['cash']) > 0.005))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Advance with this supplier — GST: ${money(advInfo['gst'])} · Cash: ${money(advInfo['cash'])}. A ${gstBill ? 'GST' : 'Cash'} bill is adjusted only against the ${gstBill ? 'GST' : 'Cash'} balance.',
                      style: ts(size: Z.fsXs, color: C.mu),
                    ),
                  ),
                // round 32: one compact line per payment method (no numbered box around it)
                for (var i = 0; i < rowsCalc.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Grid(
                            cols: 2,
                            children: [
                              Fld(
                                l: i > 0 ? 'Another payment method' : 'Payment method', height: Z.hPay,
                                req: true,
                                ns: true,
                                v: rowsCalc[i]['m'],
                                c: (v) => setPay(i, 'm', v),
                                o: methodOpts
                                    .where((o) => o[0] == rowsCalc[i]['m'] || !usedM.contains(str(o[0])))
                                    .toList(),
                                hint: switch (rowsCalc[i]['k']) {
                                  'cash' => 'Cash in hand: ${money(bal(db, 'Cash'))}',
                                  'bank' => 'Available: ${money(availToPay(db, str(rowsCalc[i]['m'])))}',
                                  'advance' => 'Advance available: ${money(advAvail)}',
                                  'credit' => 'Stays as outstanding payable',
                                  _ => null,
                                },
                              ),
                              str(rowsCalc[i]['k']).isEmpty
                                  ? const SizedBox() // round 32: no placeholder text (less space)
                                  : rowsCalc[i]['k'] == 'credit'
                                  ? Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 4),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Amount (₹)',
                                            style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2),
                                          ),
                                          const SizedBox(height: 10),
                                          Text(money(rowsCalc[i]['amtN']), style: ts(w: FontWeight.w600)),
                                        ],
                                      ),
                                    )
                                  : Fld(
                                      l: 'Amount (₹)',
                                      height: Z.hPay,
                                      req: true,
                                      t: 'number',
                                      v: pays[i]['amt'] ?? '',
                                      c: (v) => setPay(i, 'amt', v),
                                      ph: money(rowsCalc[i]['amtN']).replaceAll('₹', ''),
                                      hint: pays[i]['auto'] == true ? 'Filled in for you · change it if needed' : null,
                                    ),
                            ],
                          ),
                        ),
                        if (i > 0)
                          Padding(
                            padding: const EdgeInsets.only(top: 28, left: 8),
                            child: Btn.bad(
                              '',
                              icon: 'Trash',
                              tip: 'Remove this payment',
                              onTap: () => setState(() => h['pays'] = [...pays]..removeAt(i)),
                            ),
                          ),
                      ],
                    ),
                  ),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: 'Remaining amount: ',
                            style: ts(color: C.mu),
                          ),
                          TextSpan(
                            text: money(outstandingAmt),
                            style: ts(w: FontWeight.w700, color: outstandingAmt > 0.005 ? C.bad : C.ok),
                          ),
                        ],
                      ),
                    ),
                    if (canAddRow) Btn('Add another payment', icon: 'Plus', onTap: addPay),
                    if (outstandingAmt > 0.005 && sup.isNotEmpty)
                      Text('(stays as outstanding payable)', style: ts(size: Z.fsXs, color: C.mu)),
                  ],
                ),
                // round 32: no Round off box – the round off is worked out by itself (nearest rupee) and shown in the totals
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: Totals([
                      ['Gross value (without GST)', money(gross)],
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
                      for (final l in bdLines.where((l) => str(l[0]).startsWith('Advance'))) [l[0], money(l[1])],
                      // round 32: only the ways that were really used (less space)
                      if (n0(bd['cash']) > 0.005) ['Cash paid', money(bd['cash'])],
                      if (n0(bd['bank']) > 0.005) ['Bank paid', money(bd['bank'])],
                      for (final l in bdLines.where((l) => l[0] == 'Cheque paid')) [l[0], money(l[1])],
                      ['Total paid', money(totalPaid)],
                      [
                        'Remaining outstanding',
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
                Btn('Cancel', onTap: () => Navigator.of(context).pop()),
                Btn.primary(
                  v0 != null
                      ? 'Save changes'
                      : me?['role'] == 'admin' && !widget.forApproval
                      ? 'Save purchase invoice'
                      : 'Save for approval',
                  icon: 'Save',
                  onTap: save,
                ),
              ],
            ),
          ],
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
  Future<void> _addMany() async {
    final pre = <String, double>{
      for (final l in lines)
        if (truthy(l['pid'])) str(l['pid']): n0(l['uq']).toDouble(),
    };
    final got = await pickProductsPage(stock: true, pre: pre);
    if (got == null || !mounted) return;
    final want = {for (final (pid, q) in got) pid: q};
    setState(() {
      final keep = <M>[];
      for (final l in lines) {
        final pid = str(l['pid']);
        if (pid.isEmpty || !want.containsKey(pid)) continue;
        final q = want[pid]!;
        keep.add(n0(l['uq']) == q ? l : _withQty(l, numStr(q)));
      }
      for (final (pid, q) in got) {
        if (!keep.any((l) => str(l['pid']) == pid)) keep.add(_lineFor(pid, q));
      }
      lines = keep.isEmpty ? [blankLine(db)] : keep;
    });
  }

  M _withQty(M l, String v) {
    final tot = str(l['totRate']).isNotEmpty ? n0(l['totRate']) : 0;
    final calc = n0(v) > 0 && tot > 0 ? numRaw(r4(tot / n0(v))) : str(l['rv']);
    return {...l, 'uq': v, 'rv': calc};
  }

  /// tap on a picked product: change it for another (Qty and Total Rate stay)
  Future<void> _change(int i) async {
    final cur = str(lines[i]['pid']);
    if (cur.isEmpty) return _addMany();
    final added = {for (final l in lines) if (truthy(l['pid'])) str(l['pid'])}..remove(cur);
    final pid = await pickReplacePage(stock: true, current: cur, added: added);
    if (pid == null || !mounted || pid == cur) return;
    if (added.contains(pid)) return notify('${str(prod(db, pid)['name'])} is already on this purchase');
    ln(i, 'pid', pid);
  }

  Widget _line(int i, bool gstBill) {
    final l = lines[i];
    final has = truthy(l['pid']);
    final p = prod(db, l['pid']), us = unitsOf(p);
    final lv = has ? lineVals(p, l) : {'qty': 0, 'rate': 0};
    final uq = n0(l['uq']);
    final a = n0(l['totRate']) > 0 ? r2(n0(l['totRate'])) : r2(n0(lv['qty']) * n0(lv['rate']));
    final g = gstBill ? n0(l['gst']) : 0.0;
    final t = gstBill ? lineTax({'amt': a, 'gst': g}) : 0.0;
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
          Material(
            color: has ? C.card : C.acSoft,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: has ? C.bd : C.ac.withValues(alpha: .5)),
            ),
            child: InkWell(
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
          ),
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
            req: true,
            v: l['uq'],
            c: (x) => ln(i, 'uq', x),
          );
          final totF = Fld(
            l: 'Total Rate',
            t: 'number',
            req: true,
            v: str(l['totRate']).isNotEmpty ? l['totRate'] : (uq > 0 && n0(l['rv']) > 0 ? numStr(r2(uq * n0(l['rv']))) : ''),
            c: (x) => ln(i, 'totRate', x),
            ph: '0.00',
            hint: gstBill && a > 0 ? 'excl. GST · + ${money(t)} GST' : 'Total for this line',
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
            child: Btn.bad('', icon: 'Trash', tip: 'Remove line', onTap: () => setState(() => lines = lines.length > 1 ? ([...lines]..removeAt(i)) : [blankLine(db)])),
          );
          if (phone) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: box), const SizedBox(width: 8), del]),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (unitF != null) ...[Expanded(child: unitF), const SizedBox(width: 10)],
                Expanded(child: qtyF),
                const SizedBox(width: 10),
                Expanded(child: totF),
              ]),
            ]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 5, child: box),
            const SizedBox(width: 12),
            if (unitF != null) ...[Expanded(flex: 2, child: unitF), const SizedBox(width: 12)],
            Expanded(flex: 2, child: qtyF),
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

/// purchase invoice print-out (internal copy)
Future<void> openPurchaseView(M v) {
  final db = store.db!;
  final sup = partyById(db, v['sup']);
  final gst = v['bill'] == 'GST';
  final ls = maps(v['lines'] ?? v['items']);
  final pi = purchaseInvoices(db).where((i) => i['no'] == v['no']).firstOrNull;
  final full = pi ?? v;
  final b = payBreakdown(db, full);
  final bl = (b['lines'] as List).cast<List>();
  return openVoucherPrint(
    name: str(v['no']),
    title: 'PURCHASE INVOICE',
    tag: truthy(v['rej'])
        ? 'REJECTED'
        : truthy(v['pend'])
        ? 'PENDING APPROVAL'
        : 'INTERNAL COPY',
    meta: [
      ['Invoice No', str(v['no'])],
      ['Date', fmtD(v['date'])],
      if (truthy(v['billNo'])) ['Supplier bill no', str(v['billNo'])],
      ['Bill', gst ? 'GST' : 'Cash'],
      if (truthy(full['nar'])) ['Narration', str(full['nar'])],
    ],
    partyLbl: 'Supplier',
    partyLines: sup != null
        ? [
            str(sup['name']),
            str(sup['company']),
            str(sup['address']),
            if (truthy(sup['mobile'])) 'Phone: ${sup['mobile']}',
            if (truthy(sup['gst'])) 'GSTIN: ${sup['gst']}',
          ]
        : ['Cash purchase (no supplier)'],
    sideLbl: 'Payment',
    sideLines: [
      truthy(v['pend'])
          ? 'Waiting for approval'
          : '${payLabel(db, full)}${pi != null ? ' · ${billStatus(n0(pi['total']), n0(pi['bal']))}' : ''}',
      if (truthy(v['src'])) 'Source: ${v['src']}',
    ],
    head: [
      '#',
      'Product',
      'Unit',
      'Qty',
      'Rate',
      'Value',
      if (gst) ...['GST %', 'GST'],
    ],
    rows: [
      for (var n = 0; n < ls.length; n++)
        () {
          final l = ls[n], p = prod(db, l['pid'] ?? l['productId']);
          final amt = n0(l['amt'] ?? l['amount']);
          return [
            '${n + 1}',
            str(p['name']).ifEmpty('–'),
            str(p['unit']).ifEmpty('–'),
            qtyText(p, l),
            money(n0(l['qty']) != 0 ? amt / n0(l['qty']) : 0),
            money(amt),
            if (gst) ...['${numStr(n0(l['gst'] ?? l['gstRate']))}%', money(n0(l['tax']))],
          ];
        }(),
      [
        '',
        'Gross value',
        '',
        '',
        '',
        money(full['taxable']),
        if (gst) ...['GST', money(full['tax'])],
      ],
      if (n0(full['round']) != 0)
        [
          '',
          'Round off',
          '',
          '',
          '',
          money(full['round']),
          if (gst) ...['', ''],
        ],
      if (!truthy(v['pend'])) ...[
        for (final l in bl.where((l) => str(l[0]).startsWith('Advance')))
          [
            '',
            str(l[0]),
            '',
            '',
            '',
            money(l[1]),
            if (gst) ...['', ''],
          ],
        [
          '',
          'Cash paid',
          '',
          '',
          '',
          money(b['cash']),
          if (gst) ...['', ''],
        ],
        [
          '',
          'Bank paid',
          '',
          '',
          '',
          money(b['bank']),
          if (gst) ...['', ''],
        ],
        [
          '',
          'Total paid',
          '',
          '',
          '',
          money(b['paid']),
          if (gst) ...['', ''],
        ],
        [
          '',
          'Remaining outstanding',
          '',
          '',
          '',
          money(b['due']),
          if (gst) ...['', ''],
        ],
      ],
    ],
    amount: n0(full['total']),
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
  late String tab = str(nav?['tab']).ifEmpty('ok');
  int page = 1, reload = 0;
  bool busy = true /* skeleton until the first load */;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1};

  void _refetch() async {
    await DataLayer.whenSaved();
    setS(() => reload++);
    ctl.fetchAlerts();
  }

  Future<void> accept(M v) async {
    final ok = await store.save((d) => acceptPurchase(d, str(v['id'] ?? v['key']), str(ctl.me?['name'])));
    if (ok) notify('Saved – purchase ${v['no']} accepted. Stock and supplier balance updated');
    _refetch();
  }

  Future<void> reject(M v) async {
    if (!await askConfirm(
      'Reject purchase ${v['no']}? It stays on record as Rejected and does not change stock or any balance.',
      title: 'Reject purchase',
    ))
      return;
    final key = str(v['id'] ?? v['key']);
    final ok = await store.save((d) {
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
    final fk = jsonOf([tab, fl, q]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
      data = {...data, 'rows': []}; // round 7: a new filter shows the skeleton, not the old list
    }
    page = keepPage(page);
    final key = jsonOf([page, fk, reload]);
    want('list', key, () async {
      setS(() => busy = true);
      try {
        final d = await Api.purchases.list({
          'page': page,
          'pageSize': 10,
          if (tab != 'all') 'status': tab,
          if (truthy(fl['party'])) 'supplier': fl['party'],
          if (truthy(fl['from'])) 'from': fl['from'],
          if (truthy(fl['to'])) 'to': fl['to'],
          if (q.isNotEmpty) 'search': q,
        });
        if (still('list', key)) setS(() => data = more(data, listOf(d)));
      } finally {
        if (still('list', key)) setS(() => busy = false);
      }
    });
    final sups = partiesOf(db).where((p) => p['type'] == 'Supplier').toList();
    final list = maps(data['rows']);
    final tot = sum(list, (v) => n0(v['total'])),
        payable = sum(sups, (p) => (-partyBal(db, p['id'])).clamp(0, double.infinity));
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
    // round 38: the cards open the invoices behind them (same tab, dates, supplier and search as the list)
    List<M> shownAll() => all.where((v) {
          final st = truthy(v['rej']) ? 'rejected' : (truthy(v['pend']) ? 'pend' : 'ok');
          if (tab != 'all' && st != tab) return false;
          if (truthy(fl['from']) && str(v['date']).compareTo(str(fl['from'])) < 0) return false;
          if (truthy(fl['to']) && str(v['date']).compareTo(str(fl['to'])) > 0) return false;
          if (truthy(fl['party']) && !eqId(v['sup'], fl['party'])) return false;
          if (q.isNotEmpty) {
            final h = '${v['no']} ${v['billNo']} ${pname(db, v['sup'])}'.toLowerCase();
            if (!h.contains(q.toLowerCase())) return false;
          }
          return true;
        }).toList().reversed.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilterBar(
          v: fl,
          c: (v) => setState(() => fl = v),
          parties: sups,
          children: [
            Btn(
              'Export PDF',
              icon: 'Download',
              onTap: () => csv(
                'purchases',
                [
                  'Invoice',
                  'Date',
                  'Supplier',
                  'Supplier bill no',
                  'Bill',
                  'Product',
                  'Qty',
                  'Value',
                  'GST %',
                  'GST',
                  'Status',
                  'Narration',
                ],
                list
                    .expand(
                      (v) => maps(v['items'] ?? v['lines']).map(
                        (l) => [
                          v['no'],
                          v['date'],
                          str(v['supName']).ifEmpty(truthy(v['sup']) ? pname(db, v['sup']) : 'Cash purchase'),
                          v['billNo'],
                          v['bill'],
                          prod(db, l['pid'])['name'] ?? '',
                          l['qty'],
                          l['amt'],
                          l['gst'] ?? 0,
                          l['tax'] ?? 0,
                          truthy(v['rej'])
                              ? 'Rejected'
                              : truthy(v['pend'])
                              ? 'Pending'
                              : 'Accepted',
                          str(v['nar']),
                        ],
                      ),
                    )
                    .toList(),
              ),
            ),
            Btn.primary(
              'New purchase invoice',
              icon: 'Plus',
              onTap: () async {
                await openPurchaseForm();
                _refetch();
              },
            ),
          ],
        ),
        // round 32: search at the top (under the date / party filter), then the four small cards in one row, then the
        // list – no "Purchase invoices" heading
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SearchIn(
            v: q,
            c: (v) => setState(() => q = v),
            ph: 'Search invoice no / supplier / supplier bill',
            maxWidth: 1000,
          ),
        ),
        StatStrip([
            Stat(
              loading: busy && maps(data['rows']).isEmpty,
              ic: 'FileText',
              k: 'Purchase invoices',
              v: '${n0(data['total']).toInt()}',
              sub: 'In this list',
              on: () => openPurchaseList('Purchase invoices', shownAll()),
            ),
            Stat(
              loading: busy && maps(data['rows']).isEmpty,
              ic: 'ShoppingCart',
              k: 'Total purchased',
              v: money(tot),
              sub: 'GST ${money(sum(list, (v) => n0(v['tax'])))}',
              on: () => openPurchaseList('Total purchased', shownAll()),
            ),
            Stat(
              loading: busy && maps(data['rows']).isEmpty,
              ic: 'Clock',
              k: 'Waiting for approval',
              v: '$pendCount',
              tone: pendCount > 0 ? 'bad' : null,
              on: () => setState(() => tab = 'pend'),
            ),
            Stat(
              loading: busy && maps(data['rows']).isEmpty,
              ic: 'Truck',
              k: 'Payable to suppliers',
              v: money(payable),
              tone: payable > 0 ? 'bad' : null,
              sub: 'Current balance, all dates',
              on: () => openPartyList('Payable to suppliers', sups, (p) => (-partyBal(db, p['id'])).clamp(0, double.infinity).toDouble(), col: 'Payable'),
            ),
        ]),
        const SizedBox(height: 14),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TabsBar(
                v: tab,
                c: (v) => setState(() => tab = v),
                o: [
                  ['pend', 'Pending approval ($pendCount)', 'Clock'],
                  ['ok', 'Accepted ($okCount)', 'CheckCircle'],
                  ['rejected', 'Rejected ($rejCount)', 'Ban'],
                  ['all', sm['all'] != null ? 'All (${n0(sm['all']).toInt()})' : 'All', 'FileText'],
                ],
              ),
              if (tab == 'pend')
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    admin
                        ? 'Purchases entered by other users wait here. Stock, the supplier balance and reports change only after you accept one. Alter to correct it first, or reject it.'
                        : 'Your purchase entries wait here until the admin accepts or rejects them. Until then they do not change stock, balances or reports.',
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
                        sno(i, pg, 10),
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
                                  : Text('Cash purchase', style: ts(color: C.mu))),
                        str(v['billNo']).ifEmpty('–'),
                        billTag(str(v['bill'])),
                        '${ls.length}${ls.length > 1 ? ' items' : ' item'}',
                        money(n0(v['tax'])),
                        money(n0(v['total'])),
                        truthy(v['rej'])
                            ? Tag('Rejected', fg: C.bad, bg: C.badBg, border: C.badBd)
                            : isPending
                            ? statusTag('Pending')
                            : Text(payLabel(db, v), style: ts(w: FontWeight.w600)),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            Btn('View', icon: 'Printer', sm: true, onTap: () => openPurchaseView({...v, 'lines': ls})),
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
          ),
        ),
      ],
    );
  }
}

// keep gdName referenced for godown labels in views
String purchaseGodown(M db, M v) => gdName(db, v['gd']);
