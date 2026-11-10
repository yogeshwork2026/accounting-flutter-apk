// Port of ChallanList / ApproveForm (pages.jsx): tabbed challan list (Pending approval › Approved › All) from the server,
// with approve (optionally collecting money), delete and cancel. Print, receipts, edit, return and payment edit come with
// the Challans stage (see PORT_CHECKLIST.md).
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'doc.dart' show openDoc;
import 'print.dart';

String timeOf(M c) {
  if (!truthy(c['at'])) return '';
  final d = DateTime.tryParse(str(c['at']));
  if (d == null) return '';
  final l = d.toLocal();
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  return '${pad(h, 2)}:${pad(l.minute, 2)} ${l.hour < 12 ? 'am' : 'pm'}';
}

String shortMsg(M db, M s) =>
    'Insufficient stock: ${prod(db, s['pid'])['name']}${godowns(db).length > 1 ? ' in ${godowns(db).firstWhere((g) => g['id'] == s['gd'], orElse: () => {'name': s['gd']})['name']}' : ''} (only ${numStr(n0(s['have']))} ${prod(db, s['pid'])['unit']} left)';

class ChallanList extends StatefulWidget {
  final M? nav;
  final String? defaultTab;
  final int pageSize;
  final String? from, to, party;
  final bool newBtn; // the dashboard shows New challan in its filter row instead
  const ChallanList({super.key, this.nav, this.defaultTab, this.pageSize = 10, this.from, this.to, this.party, this.newBtn = true});
  @override
  State<ChallanList> createState() => _ChallanListState();
}

class _ChallanListState extends State<ChallanList> with Refetch {
  late String tab = widget.defaultTab ?? str(widget.nav?['tab']).ifEmpty('pending');
  String q = '';
  int page = 1;
  int reload = 0;
  bool busy = true /* skeleton until the first load */;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1};
  String _fk = '';

  M? get nav => widget.nav;

  @override
  Widget build(BuildContext context) {
    final db = store.db!;
    final me = ctl.me!;
    final admin = me['role'] == 'admin', ok = canDo(me, 'approve');
    final party = widget.party ?? nav?['party'], from = widget.from ?? nav?['from'], to = widget.to ?? nav?['to'];
    final fk = jsonOf([tab, q, from, to, party, nav?['bill']]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
    }
    page = keepPage(page);
    final key = jsonOf([page, tab, q, reload, party, from, to, nav?['bill']]);
    want('list', key, () async {
      setS(() => busy = true);
      final status = tab == 'all' ? null : tab == 'pending' ? 'Pending' : tab == 'approved' ? 'Approved' : tab;
      try {
        final d = await Api.challans.list({
          'page': page,
          'pageSize': widget.pageSize,
          'status': status,
          'search': q,
          'party': party,
          'from': from,
          'to': to,
          'bill': nav?['bill'],
        });
        if (still('list', key)) setS(() => data = more(data, listOf(d)));
      } finally {
        if (still('list', key)) setS(() => busy = false);
      }
    });

    final sm = asMap(data['summary']);
    final pendingCount = sm['pending'] ?? challansOf(db).where((c) => c['status'] == 'Pending').length;
    final approvedCount = sm['approved'] ?? challansOf(db).where((c) => c['status'] == 'Approved').length;
    final allCount = sm['all'] ?? challansOf(db).length;
    final list = maps(data['rows']);
    final showPaid = tab == 'approved' || tab == 'all';

    final phone = isPhone(context);
    Future<void> newChallan() async {
      await openDoc('challan');
      _refetch();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // round 5 phone: search and the New challan button at the top
      if (phone)
        phoneSearchRow(
            search: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search number / party / vehicle', maxWidth: 1000),
            buttons: [if (widget.newBtn) sqBtn('Plus', 'New challan', newChallan, primary: true)]),
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          TabsBar(v: tab, c: (v) => setState(() => tab = v), o: [
            ['pending', 'Pending approval ($pendingCount)', 'Clock'],
            ['approved', 'Approved ($approvedCount)', 'CheckCircle'],
            ['all', 'All ($allCount)', 'Receipt'],
          ]),
          if (!phone) SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search number / party / made by / vehicle', maxWidth: 280),
        ]),
      ),
      if (widget.newBtn && !phone)
      Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Btn.primary('New challan', icon: 'Plus', onTap: () async {
            await openDoc('challan');
            _refetch();
          }),
        ),
      ),
      if (tab == 'pending' && !ok)
        Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('These challans are waiting for the admin. Stock and party balance change only after approval.', style: ts(size: Z.fsXs, color: C.mu))),
      Tbl(
        loading: busy,
        empty: 'No challans found',
        h: ['S No', 'No', 'Date & time', 'Party', 'Bill', 'Made by', 'Total', if (showPaid) ...['Received', 'Due'], if (admin) 'Profit', 'Status', ''],
        rows: [
          for (var i = 0; i < list.length; i++) _row(db, list[i], i, admin, ok, showPaid),
        ],
      ),
      Pager(page: n0(data['page']).toInt().clamp(1, 1 << 30), pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p)),
    ]);
  }

  List<dynamic> _row(M db, M c, int i, bool admin, bool ok, bool showPaid) {
    final retOf = truthy(c['ret']) ? challansOf(db).where((h) => h['id'] == c['ret']).firstOrNull : null;
    final profit = c['profit'] != null ? n0(c['profit']) : profitOf(db, c);
    return [
      sno(i, n0(data['page']).toInt().clamp(1, 1 << 30), n0(data['pageSize'] ?? widget.pageSize).toInt()),
      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text.rich(TextSpan(children: [
          TextSpan(text: str(c['no']), style: ts(w: FontWeight.w600)),
          if (truthy(c['ret'])) TextSpan(text: ' · return of ${retOf?['no'] ?? c['ret']}', style: ts(size: Z.fsXs, color: C.mu)),
          if (truthy(c['direct'])) TextSpan(text: ' · without challan${truthy(c['paperNo']) ? ' ${c['paperNo']}' : ''}', style: ts(size: Z.fsXs, color: C.mu)),
        ])),
        if (truthy(c['vehicle'])) Text('${c['vehicle']}${truthy(c['driver']) ? ' · ${c['driver']}' : ''}', style: ts(size: Z.fsXs, color: C.mu)),
      ]),
      Text.rich(TextSpan(children: [
        TextSpan(text: str(c['date'])),
        if (truthy(c['at'])) TextSpan(text: ' ${timeOf(c)}', style: ts(size: Z.fsXs, color: C.mu)),
      ])),
      Who(str(c['partyName']).ifEmpty(pname(db, c['party']))),
      stpOf(c) > 0
          ? Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              billTag(billOf(c)),
              Text('STP ${money(stpOf(c))} → Cash', style: ts(size: Z.fsXs, color: C.mu, w: FontWeight.w600)),
            ])
          : billTag(billOf(c)),
      truthy(c['by']) ? Who(str(c['by'])) : Text('–', style: ts(color: C.mu)),
      money(c['total'] ?? total(c)),
      if (showPaid) ...[truthy(c['ret']) ? '–' : money(n0(c['paid'])), truthy(c['ret']) ? '–' : money(c['due'] ?? due(c))],
      if (admin) NumCell(Text(money(profit), style: ts(color: profit < 0 ? C.bad : C.ok, w: FontWeight.w600))),
      truthy(c['ret']) ? Tag('Return', icon: 'RotateCcw', fg: C.bad, bg: C.badBg, border: C.badBd) : statusTag(str(c['status'])),
      Wrap(spacing: 6, runSpacing: 4, children: [
        Btn('Print', icon: 'Printer', sm: true, onTap: () => openPrint(challansOf(store.db!).where((h) => eqId(h['id'], c['id'])).firstOrNull ?? c, 'challan')),
        if (ok && c['status'] == 'Pending') ...[
          Btn.primary('Approve', icon: 'Check', sm: true, onTap: () => _approve(db, c)),
          Btn('Edit', icon: 'Pencil', sm: true, onTap: () => _edit(c, false)),
          Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => _del(db, c)),
        ],
        if (admin && c['status'] == 'Approved' && !truthy(c['ret'])) ...[
          Btn('Edit', icon: 'Pencil', sm: true, tip: 'Edit this approved challan', onTap: () => _edit(c, true)),
          Btn('Payments', icon: 'IndianRupee', sm: true, tip: 'Change the money received on this challan', onTap: () async {
            final h = challansOf(store.db!).where((z) => eqId(z['id'], c['id'])).firstOrNull;
            if (h == null) return;
            final r = await openModal<bool>((ctx) => ChallanPayEdit(c: h), title: 'Payments received · ${c['no']}', wide: true);
            if (r == true) _refetch();
          }),
        ],
        if (admin && live(c) && !truthy(c['ret']))
          Btn('Return', icon: 'RotateCcw', sm: true, onTap: () async {
            final h = challansOf(store.db!).where((z) => eqId(z['id'], c['id'])).firstOrNull ?? c;
            final r = await openModal<bool>((ctx) => ReturnForm(c: h), title: 'Sale return · ${c['no']}', wide: true);
            if (r == true) _refetch();
          }),
        if (admin && live(c)) truthy(c['ret']) ? Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => _del(db, c)) : Btn.bad('Cancel', icon: 'Ban', sm: true, onTap: () => _cancel(db, c)),
      ]),
    ];
  }

  Future<void> _edit(M c, bool approved) async {
    final db = store.db!;
    final h = challansOf(db).where((z) => eqId(z['id'], c['id'])).firstOrNull;
    if (h == null) return notify('Reload the page and try again');
    if (approved && challansOf(db).any((r) => live(r) && eqId(r['ret'], c['id']))) return notify('This challan has a sale return. Delete the return first, then edit the challan.');
    await openDoc('challan', init: h);
    _refetch();
  }

  void _refetch() async {
    await DataLayer.whenSaved();
    setS(() => reload++);
    ctl.fetchAlerts();
  }

  Future<void> _approve(M db, M c) async {
    final s = shortage(db, maps(c['items']));
    if (s != null) return notify('${shortMsg(db, s)}. Edit the challan or add stock first.');
    final ci = creditIssue(db, c['party'], total(c));
    if (ci.isNotEmpty && !await askConfirm('${pname(db, c['party'])}: $ci\n\nApprove anyway?', title: 'Credit Limit Warning', danger: false)) return;
    final h = challansOf(store.db!).where((x) => x['id'] == c['id']).firstOrNull;
    if (h == null) return notify('This challan is not loaded yet — please refresh the page');
    final done = await openModal<bool>((ctx) => ApproveForm(c: h), title: 'Approve challan ${c['no']}', maxWidth: 560);
    if (done == true) _refetch();
  }

  Future<void> _del(M db, M c) async {
    if (!await askConfirm('Delete ${truthy(c['ret']) ? 'sale return ' : 'pending challan '}${c['no']} of ${pname(db, c['party'])}?')) return;
    try {
      if (truthy(c['id'])) await Api.challans.remove(str(c['id']));
      store.up((d) {
        d['challans'] = maps(d['challans']).where((h) => !eqId(h['id'], c['id'])).toList();
        if (truthy(c['ret'])) d['vouchers'] = maps(d['vouchers']).where((v) => !(v['type'] == 'Sale Return' && v['ref'] == c['no'])).toList();
      });
      notify('Done – ${c['no']} deleted');
      _refetch();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not delete challan');
    }
  }

  Future<void> _cancel(M db, M c) async {
    if (challansOf(db).any((r) => live(r) && r['ret'] == c['id'])) return notify('This challan has a sale return. Delete the return first.');
    if (!await askConfirm('Cancel ${c['no']}? A reversing entry will be posted and its stock comes back.${n0(c['paid']) > 0 ? ' Money received against it stays with the party as advance.' : ''}')) return;
    store.up((d) {
      final t = maps(d['challans']).where((h) => eqId(h['id'], c['id'])).firstOrNull;
      if (t != null) {
        t['status'] = 'Cancelled';
      } else {
        (d['challans'] as List).add({...c, 'status': 'Cancelled'});
      }
      for (final v in saleEntries(c, true)) {
        (d['vouchers'] as List).add(v);
      }
    });
    notify('Done – ${c['no']} cancelled');
    _refetch();
  }
}

/// approve a pending challan; optionally collect money right away (a receipt in the challan's GST / Cash account)
class ApproveForm extends StatefulWidget {
  final M c;
  const ApproveForm({super.key, required this.c});
  @override
  State<ApproveForm> createState() => _ApproveFormState();
}

class _ApproveFormState extends State<ApproveForm> {
  late final M db = store.db!;
  late final M c = widget.c;
  late final String b = billOf(c), acct = b == 'GST' ? 'GST' : 'Cash';
  late final double tot0, left0, used0, advBefore, cashAdv;
  String how = 'keep';
  late M f;
  /// round 8: STP typed by the admin (GST challans only): that part goes to the party's Cash account
  String stpTxt = '';
  bool get canStp => b == 'GST' && ctl.me?['role'] == 'admin';
  double get stp => canStp ? r2(num0(stpTxt).toDouble().clamp(0, double.infinity)) : 0;
  double get tot => r2(tot0 - stp);
  double get used => math.min(used0, tot);
  double get left => r2(tot - used);

  @override
  void initState() {
    super.initState();
    final t = deepCopy(db) as M;
    approveChallan(t, c['id'], '');
    settle(t);
    final after = challansOf(t).where((h) => h['id'] == c['id']).firstOrNull ?? <String, dynamic>{};
    tot0 = after.isEmpty ? 0 : total(after);
    left0 = after.isEmpty ? 0 : due(after);
    used0 = r2(tot0 - left0);
    advBefore = advance(db, c['party'], b);
    cashAdv = advance(db, c['party'], 'CASH');
    f = {'amt': left > 0 ? numStr(left) : '', 'mode': 'Cash', 'chq': '', 'note': ''};
  }

  @override
  Widget build(BuildContext context) {
    final modes = [...moneyAccts(db).map((a) => [a, acc(db, a)]), ['Cheque', 'Cheque (in hand)']];
    final amt = r2(num0(f['amt']).toDouble());
    final amtE = how == 'collect' ? (!(amt > 0) ? 'Enter the amount received' : amt > left + 0.005 ? 'Cannot be more than the remaining ${money(left)}' : '') : '';
    final stpE = stpTxt.trim().isEmpty ? '' : !(num0(stpTxt) >= 0) ? 'Enter a valid amount' : stp >= tot0 - 0.005 ? 'STP must be less than the challan total ${money(tot0)}' : '';
    void go() {
      if (stpE.isNotEmpty) return notify(stpE);
      if (how == 'collect') {
        if (amtE.isNotEmpty) return notify(amtE);
        if (f['mode'] == 'Cheque' && str(f['chq']).trim().isEmpty) return notify('Enter the cheque number');
      }
      var rno = '';
      store.up((d) {
        approveChallan(d, c['id'], str(ctl.me?['name']), stp: stp);
        if (how == 'collect' && amt > 0) {
          rno = nextNo(maps(d['vouchers']).where((v) => v['type'] == 'Receipt').toList(), 'RCP-', 'ref');
          (d['vouchers'] as List).add({
            ...V('Receipt', f['mode'], 'P:${c['party']}', amt, str(f['note']).trim().ifEmpty('Received on approval of ${c['no']}'), rno, b),
            'date': today(),
            if (str(f['chq']).trim().isNotEmpty) 'chq': str(f['chq']).trim(),
          });
        }
      });
      notify('Challan ${c['no']} approved successfully${stp > 0 ? ' · STP ${money(stp)} to Cash account, GST bill ${money(tot)}' : ''}${used > 0.005 ? ' · ${money(used)} adjusted from $acct advance' : ''}${rno.isNotEmpty ? ' · received ${money(amt)} ($rno)' : ''}', 'ok');
      Navigator.of(context).pop(true);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (canStp)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Fld(
                l: 'STP amount (₹) – goes to the Cash account',
                t: 'number',
                v: stpTxt,
                e: stpE,
                c: (v) => setState(() {
                      stpTxt = v;
                      if (how == 'collect' && left > 0) f['amt'] = numStr(left);
                    }),
                ph: '0.00',
                hint: 'Leave empty for a normal GST challan'),
            if (stp > 0 && stpE.isEmpty)
              Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(color: C.infoBg, border: Border.all(color: C.infoBd), borderRadius: BorderRadius.circular(8)),
                child: Text(
                    'Challan ${money(tot0)} → GST bill ${money(tot)} (GST worked out on this amount) + Cash account ${money(stp)}.${cashAdv > 0.005 ? ' ${money(math.min(cashAdv, stp))} of the cash part is covered by the Cash advance.' : ''}',
                    style: ts(size: Z.fsXs, color: C.info, w: FontWeight.w600)),
              ),
          ]),
        ),
      Totals([
        ['${pname(db, c['party'])} · $acct account', billTag(b)],
        ['Challan total', money(tot0)],
        if (stp > 0 && stpE.isEmpty) ...[
          ['STP to Cash account', money(stp)],
          ['GST bill (after STP)', money(tot)],
        ],
        ['$acct advance / credit available', Text(money(advBefore), style: ts(w: FontWeight.w600, color: C.ok))],
        ['Adjusted from advance', money(used)],
        ['Remaining receivable', Text(money(left), style: ts(size: 14, w: FontWeight.w600, color: left > 0.005 ? C.bad : C.ok)), true],
      ]),
      const SizedBox(height: 4),
      if (left > 0.005) ...[
        Align(
            alignment: Alignment.centerLeft,
            child: Seg(v: how, c: (v) => setState(() => how = v), o: const [
              ['keep', 'Keep as outstanding'],
              ['collect', 'Collect payment now']
            ])),
        if (how == 'collect')
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(spacing: 12, runSpacing: 4, children: [
              Fld(l: 'Amount received (₹)', t: 'number', req: true, e: amtE, v: f['amt'], c: (v) => setState(() => f['amt'] = v), width: 170),
              Fld(l: 'Received in', req: true, ns: true, v: f['mode'], c: (v) => setState(() => f['mode'] = v), o: modes, hint: 'Goes to the $acct account of the party', width: 220),
              if (f['mode'] == 'Cheque') Fld(l: 'Cheque no', req: true, v: f['chq'], c: (v) => setState(() => f['chq'] = v), width: 150),
              Fld(l: 'Note', v: f['note'], c: (v) => setState(() => f['note'] = v), ph: 'UPI ref / remarks (optional)', width: 220),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
              how == 'keep'
                  ? '${money(left)} stays as outstanding receivable in the $acct account.'
                  : amt < left - 0.005 && amt > 0
                      ? '${money(r2(left - amt))} will stay outstanding.'
                      : '',
              style: ts(size: Z.fsXs, color: C.mu)),
        ),
      ] else
        Text('✓ Fully covered by the $acct advance — nothing to collect.', style: ts(size: Z.fsXs, color: C.ok)),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        Btn('Cancel', onTap: () => Navigator.of(context).pop(false)),
        const SizedBox(width: 8),
        Btn.primary('Approve${how == 'collect' && amt > 0 ? ' & receive ${money(amt)}' : ''}', icon: 'Check', onTap: go),
      ]),
    ]);
  }
}

/// sale return of an approved challan: goods back to stock, amount credited to the party's GST / Cash account
class ReturnForm extends StatefulWidget {
  final M c;
  const ReturnForm({super.key, required this.c});
  @override
  State<ReturnForm> createState() => _ReturnFormState();
}

class _ReturnFormState extends State<ReturnForm> {
  M get db => store.db!;
  M get c => widget.c;
  late final Map<int, double> done = returnedQty(db, c);
  final q = <int, String>{};
  String date = today();

  List<List<num>> get lines => q.entries.where((e) => n0(e.value) > 0).map((e) => <num>[e.key, n0(e.value)]).toList();

  @override
  Widget build(BuildContext context) {
    final its = maps(c['items']);
    final amt = calc({...c, 'items': lines.map((l) => {...its[l[0].toInt()], 'qty': l[1]}).toList()}).total;
    void save() {
      if (lines.isEmpty) return notify('Enter the quantity coming back');
      if (date.isEmpty) return notify('Select the date');
      if (date.compareTo(str(c['date'])) < 0) return notify('Return date cannot be before the challan date');
      final over = lines.where((l) => l[1] > r4(n0(its[l[0].toInt()]['qty']) - (done[l[0].toInt()] ?? 0)) + 1e-9).firstOrNull;
      if (over != null) return notify('More than sold for ${prod(db, its[over[0].toInt()]['pid'])['name']}');
      var no = '';
      final ls = lines;
      store.up((d) {
        final t = challansOf(d).where((h) => eqId(h['id'], c['id'])).firstOrNull ?? c;
        no = str(makeReturn(d, t, ls, date, str(ctl.me?['name']))['no']);
      });
      notify('Saved sale return $no of ${money(amt)} against ${c['no']}');
      Navigator.of(context).pop(true);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text("${pname(db, c['party'])} · ${BILLS[billOf(c)]} · ${c['date']}. Returned goods go back to stock; the amount is credited to the party's ${billOf(c) == 'GST' ? 'GST' : 'Cash'} account.",
          style: ts(size: Z.fsXs, color: C.mu)),
      const SizedBox(height: 10),
      Tbl(h: const ['Product', 'Sold', 'Returned before', 'Return now (base unit)', 'Rate'], rows: [
        for (var n = 0; n < its.length; n++)
          () {
            final i = its[n], p = prod(db, i['pid']), left = r4(n0(i['qty']) - (done[n] ?? 0));
            return [
              str(p['name']),
              '${numStr(i['qty'])} ${p['unit']}',
              '${numStr(done[n] ?? 0)} ${p['unit']}',
              SizedBox(width: 140, child: Fld(l: '', t: 'number', v: q[n] ?? '', ph: 'max ${numStr(left)}', c: (v) => setState(() => q[n] = v), noCheck: true)),
              money(i['rate']),
            ];
          }(),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 16, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
        SizedBox(width: 200, child: Fld(l: 'Return date', t: 'date', req: true, v: date, c: (v) => setState(() => date = v))),
        SizedBox(width: 260, child: Totals([['Credit to party', money(amt), true]])),
      ]),
      Align(alignment: Alignment.centerLeft, child: Btn.primary('Save sale return', icon: 'Save', onTap: save)),
    ]);
  }
}

/// money received on an approved challan, edited by the admin: change / remove receipts that cleared it or add new ones
class ChallanPayEdit extends StatefulWidget {
  final M c;
  const ChallanPayEdit({super.key, required this.c});
  @override
  State<ChallanPayEdit> createState() => _ChallanPayEditState();
}

class _ChallanPayEditState extends State<ChallanPayEdit> {
  M get db => store.db!;
  M get c => widget.c;
  late final String b = billOf(c), acct = b == 'GST' ? 'GST' : 'Cash';
  late List<M> rows;
  final add = <M>[];

  @override
  void initState() {
    super.initState();
    final al = allocations(db);
    final mine = vouchersOf(db).where((v) => v['type'] == 'Receipt' && v['cr'] == 'P:${c['party']}' && v['bill'] == b && (al[str(v['id'])] ?? []).any((z) => z['c'] is Map && eqId(z['c']['id'], c['id'])));
    rows = mine
        .map((v) => <String, dynamic>{
              'id': v['id'],
              'ref': v['ref'],
              'date': v['date'],
              'mode': v['dr'],
              'chq': str(v['chq']),
              'amt': numStr(v['amt']),
              'del': false,
              'lock': truthy(v['dep']),
              'other': (al[str(v['id'])] ?? [])
                  .where((z) => !(z['c'] is Map && eqId(z['c']['id'], c['id'])))
                  .map((z) => truthy(z['ob']) ? 'opening' : truthy(z['ge']) ? 'general entry' : str((z['c'] as Map?)?['no']))
                  .where((s) => s.isNotEmpty)
                  .toList(),
            })
        .toList();
  }

  void apply(M d) {
    for (final r in rows) {
      final v = vouchersOf(d).where((z) => eqId(z['id'], r['id'])).firstOrNull;
      if (v == null || truthy(r['lock'])) continue;
      if (truthy(r['del']) || !(n0(r['amt']) > 0)) {
        d['vouchers'] = vouchersOf(d).where((z) => !eqId(z['id'], r['id'])).toList();
        continue;
      }
      v['amt'] = r2(n0(r['amt']));
      v['dr'] = r['mode'];
      if (r['mode'] == 'Cheque') {
        v['chq'] = str(r['chq']).trim();
      } else {
        v.remove('chq');
      }
    }
    for (final a in add.where((a) => n0(a['amt']) > 0)) {
      final rno = nextNo(vouchersOf(d).where((v) => v['type'] == 'Receipt').toList(), 'RCP-', 'ref');
      (d['vouchers'] as List).add({
        ...V('Receipt', a['mode'], 'P:${c['party']}', r2(n0(a['amt'])), str(a['note']).trim().ifEmpty('Received for ${c['no']}'), rno, b),
        'date': str(a['date']).ifEmpty(today()),
        if (a['mode'] == 'Cheque' && str(a['chq']).trim().isNotEmpty) 'chq': str(a['chq']).trim(),
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final modes = [...moneyAccts(db).map((a) => [a, acc(db, a)]), ['Cheque', 'Cheque (in hand)']];
    final t = deepCopy(db) as M;
    apply(t);
    settle(t);
    final after = challansOf(t).where((h) => eqId(h['id'], c['id'])).firstOrNull ?? c, tot = total(c), adv = advance(t, c['party'], b);
    final bad = [
      ...rows.where((r) => !truthy(r['del']) && !truthy(r['lock'])).map((r) => r['mode'] == 'Cheque' && str(r['chq']).trim().isEmpty ? 'Enter the cheque number of ${r['ref']}' : ''),
      for (var i = 0; i < add.length; i++) n0(add[i]['amt']) > 0 && add[i]['mode'] == 'Cheque' && str(add[i]['chq']).trim().isEmpty ? 'Enter the cheque number of new payment ${i + 1}' : '',
    ].where((s) => s.isNotEmpty).firstOrNull;
    void save() {
      if (bad != null) return notify(bad);
      store.up(apply);
      notify('Payments of ${c['no']} saved · received ${money(n0(after['paid']))}, due ${money(due(after))}', 'ok');
      Navigator.of(context).pop(true);
    }

    void setR(int i, String k, dynamic v) => setState(() => rows[i] = {...rows[i], k: v});
    void setA(int i, String k, dynamic v) => setState(() => add[i] = {...add[i], k: v});
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text(
          '${pname(db, c['party'])} · $acct account · challan total ${money(tot)}. Receipts of this account clear the oldest dues first, so a change here can also move what other challans of ${pname(db, c['party'])} show as paid.',
          style: ts(size: Z.fsXs, color: C.mu)),
      const SizedBox(height: 10),
      Tbl(empty: 'No payment received on this challan yet', h: const ['Receipt', 'Date', 'Received in', 'Amount (₹)', 'Also clears', ''], rows: [
        for (var i = 0; i < rows.length; i++)
          () {
            final r = rows[i], del = truthy(r['del']), lock = truthy(r['lock']);
            return [
              Text(str(r['ref']).ifEmpty('–'), style: ts(w: FontWeight.w600, color: del ? C.mu : null).copyWith(decoration: del ? TextDecoration.lineThrough : null)),
              str(r['date']),
              lock
                  ? Text('${acc(db, r['mode'])} (deposited cheque)', style: ts(color: C.mu))
                  : Row(mainAxisSize: MainAxisSize.min, children: [
                      Select(v: str(r['mode']), c: (v) => setR(i, 'mode', v), o: modes, ns: true, width: 170),
                      if (r['mode'] == 'Cheque') ...[const SizedBox(width: 6), SizedBox(width: 110, child: Fld(l: '', v: r['chq'], ph: 'Cheque no', c: (v) => setR(i, 'chq', v), noCheck: true))],
                    ]),
              lock ? money(n0(r['amt'])) : SizedBox(width: 120, child: Fld(l: '', t: 'number', v: r['amt'], dis: del, c: (v) => setR(i, 'amt', v), noCheck: true)),
              (r['other'] as List).isEmpty ? '–' : Text((r['other'] as List).join(', '), style: ts(size: Z.fsXs, color: C.mu)),
              lock ? Text('edit on the Receipt page', style: ts(size: Z.fsXs, color: C.mu)) : Btn(del ? 'Keep' : 'Remove', icon: del ? null : 'Trash', sm: true, onTap: () => setR(i, 'del', !del)),
            ];
          }(),
      ]),
      for (var i = 0; i < add.length; i++)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.end, children: [
            SizedBox(width: 160, child: Fld(l: 'New payment ${i + 1} (₹)', t: 'number', v: add[i]['amt'], c: (v) => setA(i, 'amt', v))),
            SizedBox(width: 190, child: Fld(l: 'Received in', ns: true, v: add[i]['mode'], c: (v) => setA(i, 'mode', v), o: modes)),
            if (add[i]['mode'] == 'Cheque') SizedBox(width: 140, child: Fld(l: 'Cheque no', req: true, v: add[i]['chq'], c: (v) => setA(i, 'chq', v))),
            SizedBox(width: 170, child: Fld(l: 'Date', t: 'date', v: add[i]['date'], c: (v) => setA(i, 'date', v))),
            SizedBox(width: 200, child: Fld(l: 'Note', v: add[i]['note'], c: (v) => setA(i, 'note', v), ph: 'UPI ref / remarks')),
            Padding(padding: const EdgeInsets.only(bottom: 6), child: Btn.bad('', icon: 'Trash', tip: 'Remove', onTap: () => setState(() => add.removeAt(i)))),
          ]),
        ),
      const SizedBox(height: 8),
      Align(
          alignment: Alignment.centerLeft,
          child: Btn('Add payment', icon: 'Plus', onTap: () => setState(() => add.add({'amt': due(after) > 0 ? numStr(r2(due(after))) : '', 'mode': 'Cash', 'chq': '', 'date': today(), 'note': ''})))),
      const SizedBox(height: 12),
      Totals([
        ['Received on this challan (after saving)', money(n0(after['paid']))],
        ['Still due', Text(money(due(after)), style: ts(size: 14, w: FontWeight.w600, color: due(after) > 0.005 ? C.bad : C.ok)), true],
        if (adv > 0.005) ['$acct advance of ${pname(db, c['party'])}', Text(money(adv), style: ts(w: FontWeight.w600, color: C.ok))],
      ]),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        Btn('Cancel', onTap: () => Navigator.of(context).pop(false)),
        const SizedBox(width: 8),
        Btn.primary('Save payments', icon: 'Save', onTap: save),
      ]),
    ]);
  }
}
