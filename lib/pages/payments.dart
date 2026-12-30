import 'dart:math' as math;
// Port of payments.jsx: Receipt (money from customers) and Payment (money to suppliers) pages, their entry forms
// (also opened from the Create menu), edit / view / delete, and cheques in hand.
import 'package:flutter/material.dart';
import '../app/ctl.dart';
import '../core/insert_vch.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'details.dart';
import 'common.dart';
import 'party_picker.dart';
import 'print.dart';
import 'entry_tabs.dart' show EntryTabs;
import 'list_tools.dart';

const ACCT = [
  ['GST', 'GST account'],
  ['CASH', 'STP account']
];

// ───────────────────────── Receipt ─────────────────────────
M rcptRow(M v, Map<String, List<M>>? al) => {
      'id': v['id'],
      'v': v,
      'date': v['date'],
      'no': str(v['ref'] ?? v['vno']).ifEmpty('–'),
      'party': str(v['cr']).length > 2 ? str(v['cr']).substring(2) : '',
      'amt': v['amt'],
      'mode': v['dr'],
      'note': v['nar'],
      'bill': v['bill'],
      // round 117: before the whole book is in, the server's own allocation (sent with the row) is shown
      'al': al?[str(v['id'])] ?? maps(v['al']),
    };

List<M> rcptRows(M db) {
  final al = allocations(db);
  final l = vouchersOf(db).where((v) => v['type'] == 'Receipt').map((v) => rcptRow(v, al)).toList();
  l.sort((a, b) {
    final c = str(b['date']).compareTo(str(a['date']));
    return c != 0 ? c : str(b['no']).compareTo(str(a['no']));
  });
  return l;
}

String _alName(M x) => x['adjOf'] != null
    ? '${str(x['what'])} (advance ${str(x['adjOf'])})'
    : truthy(x['ob'])
    ? 'Opening'
    : truthy(x['ge'])
    ? 'General entry'
    : '${str(asMap(x['c'])['no'])}${x['adj'] != null ? ' (adjusted by ${x['adj']})' : ''}';

/// round 169: a challan's whole amount (GST part + STP part) – the Total its page shows
double billTotalOf(M c) {
  final k = calc(c);
  return r2(k.total + k.stp);
}

/// round 38: an "Advance adjustment" entry (dr = cr = the party) moves no money: it only uses an advance on dues
bool isAdvAdj(M v) => v['type'] == 'Receipt' && v['dr'] == v['cr'] && str(v['dr']).startsWith('P:');

String clearedText(M r) {
  final al = maps(r['al']);
  // round 169: a challan part-paid by this receipt shows "of <its whole amount>", so the figure matches the bill it opens
  final t = al.map((x) {
    final c = x['adjOf'] == null ? asMap(x['c']) : const <String, dynamic>{};
    final whole = c.isNotEmpty ? billTotalOf(c) : 0.0;
    return '${_alName(x)} ${money(x['amt'])}${c.isNotEmpty && (whole - n0(x['amt'])).abs() > 0.005 ? ' of ${money(whole)}' : ''}';
  }).toList();
  final left = r2(n0(r['amt']) - sum(al, (x) => n0(x['amt'])));
  final memo = isAdvAdj(asMap(r['v']));
  return [...t, if (left > 0.005) memo ? 'Not used ${money(left)}' : 'Advance ${money(left)}'].join(' · ').ifEmpty('–');
}

M? _preview(M db, M v) {
  final t = deepCopy(db) as M;
  (t['vouchers'] as List).add(v);
  return rcptRows(t).where((r) => r['id'] == v['id']).firstOrNull;
}

List<List<dynamic>> rcptModes(M db, [M? advInfo]) {
  final info = advInfo ?? {'gst': 0, 'cash': 0, 'total': 0};
  final gst = n0(info['gst']), cash = n0(info['cash']), tot = n0(info['total']);
  return [
    if (gst > 0.005) ['Advance_GST', 'Advance (GST) · ${money(gst)}'],
    if (cash > 0.005 && !Api.gstOnly) ['Advance_CASH', 'Advance (STP) · ${money(cash)}'], // round 92: not in GST mode
    if (gst <= 0.005 && cash <= 0.005 && tot > 0.005) ['Advance', 'Advance · ${money(tot)}'],
    ...moneyAccts(db).map((a) => [a, accOpt(db, a)]),
    ['Cheque', 'Cheque (in hand)'],
  ];
}

List<List<dynamic>> _remModes(M db, String? exclude, M info, String chequeLabel) => [
      if (exclude == 'CASH' && n0(info['gst']) > 0.005) ['Advance_GST', 'Advance (GST) · ${money(info['gst'])}'],
      if (exclude == 'GST' && n0(info['cash']) > 0.005 && !Api.gstOnly) ['Advance_CASH', 'Advance (STP) · ${money(info['cash'])}'],
      ...moneyAccts(db).map((a) => [a, accOpt(db, a)]),
      ['Cheque', chequeLabel],
    ];

String modeText(M db, M? v) {
  if (v == null) return '–';
  if (v['dr'] == v['cr'] && str(v['dr']).startsWith('P:')) return 'Advance adjustment';
  if (v['dr'] == 'Cheque') return 'Cheque ${str(v['chq'])}${truthy(v['dep']) ? ' · deposited in ${acc(db, v['depBank'])}' : ' · in hand'}';
  final m = acc(db, v['dr']).ifEmpty('Account not set'); // round 45: an entry without an account is not shown as Cash (it is not in the Cash ledger)
  return m + (truthy(v['chq']) ? ' · chq ${v['chq']}' : '');
}

/// round 153: a party's default account for its Payments / Receipts – its Account Name (STP → the STP account)
/// round 169: a party with no Account Name gets no account picked by itself ('' – the user picks one). The GST-only
/// view has only the GST account, so it is still GST there.
String partyDefaultAcct(M db, String party) {
  if (Api.gstOnly) return 'GST';
  if (party.isEmpty) return '';
  final a = str(partyById(db, party)?['account']).toUpperCase();
  return a == 'STP' ? 'CASH' : a == 'GST' ? 'GST' : '';
}

/// round 153: the warning under the Account of a Payment / Receipt when the account picked has a ₹0.00 balance and the
/// other one has money (only to inform – the entry can still be saved). [balOf] gives each account's balance.
Widget? zeroAcctWarn(String party, String bill, double Function(String b) balOf) {
  if (party.isEmpty || Api.gstOnly || !const ['GST', 'CASH'].contains(bill)) return null;
  final me = r2(balOf(bill).abs()), other = bill == 'GST' ? 'CASH' : 'GST', ob = r2(balOf(other).abs());
  if (me > 0.005 || ob <= 0.005) return null;
  final name = (String b) => b == 'GST' ? 'GST' : 'STP';
  return Container(
    key: const ValueKey('zeroAcctWarn'),
    margin: const EdgeInsets.only(top: 6),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(color: C.warnBg, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.warn.withValues(alpha: .35))),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.only(top: 1), child: Icon(Icons.warning_amber_rounded, size: 16, color: C.warn)),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          'The selected ${name(bill)} account has a balance of ${money(0)}, while the other account (${name(other)}) has a balance of ${money(ob)}.',
          style: ts(size: 12.5, color: C.warn, w: FontWeight.w600),
        ),
      ),
    ]),
  );
}

Widget _hintT(String s, {Color? color}) => Padding(padding: const EdgeInsets.only(top: 6), child: Text(s, style: ts(size: Z.fsXs, color: color ?? C.mu)));

/// round 105: the amount a new receipt starts with – what the party still owes on the account (Tax / STP) picked;
/// empty when nothing is due
String receiptAutoAmount(M db, String party, String bill) {
  if (party.isEmpty || bill.isEmpty) return '';
  final o = r2(outstanding(db, party, bill));
  return o > 0.005 ? numStr(o) : '';
}

/// round 169: what is still due on challan [c] in account [bill] (GST / CASH = STP), after every receipt and adjustment
double challanDueOn(M db, M c, String bill) {
  final amt = billAmt(c, bill);
  if (!(amt > 0.005)) return 0;
  var paid = 0.0;
  partyAlloc(db, str(c['party']), bill).out.forEach((_, l) {
    for (final x in l) {
      if (x['c'] is Map && eqId((x['c'] as Map)['id'], c['id'])) paid += n0(x['amt']);
    }
  });
  return math.max(0, r2(amt - paid));
}

/// round 169: Challans › Approved › ⋮ › Collect Payment – the Receipt form filled with the challan, its party, the
/// account with money due and the amount still due on it. The receipt saved is linked to the challan (forCh): it clears
/// that challan first, and what is over goes to the oldest dues as usual.
Future<void> openCollectPayment(M c0) async {
  final party = str(c0['party']);
  if (party.isEmpty) return notify('This challan has no party');
  if (!await store.need(parties: [party])) return;
  final db = store.db!;
  final c = challansOf(db).where((h) => eqId(h['id'], c0['id'])).firstOrNull ?? c0;
  final own = billOf(c) == 'GST' || Api.gstOnly ? 'GST' : 'CASH';
  // the challan's own account, or its STP part when only that is still due
  final bill = challanDueOn(db, c, own) <= 0.005 && own == 'GST' && !Api.gstOnly && challanDueOn(db, c, 'CASH') > 0.005 ? 'CASH' : own;
  final due = challanDueOn(db, c, bill);
  await openModal(
    (ctx) => ReceiptForm(
      init: {
        'party': party,
        'bill': bill,
        'amt': due > 0.005 ? numStr(due) : '',
        'note': 'Received for ${str(c['no'])}',
        'forCh': str(c['id']),
        'chNo': str(c['no']),
      },
      done: () => Navigator.of(ctx).pop(),
    ),
    title: 'Collect payment · ${str(c['no'])}',
    maxWidth: 760,
  );
}

/// New receipt form: on the Receipt page and from the Create menu
class ReceiptForm extends StatefulWidget {
  final VoidCallback? done;
  final M? init; // round 46: the form filled from a request on the Pending tab (party, bill, date, amt, mode, chq, note)
  // round 169: + forCh / chNo – Collect Payment on a challan (the receipt is linked to that challan)
  final VoidCallback? saved; // round 148: called only after a save (done is also called by Cancel)
  final bool startOnSave; // round 149: a converted entry opens with the keyboard on Save (Enter saves)
  const ReceiptForm({super.key, this.done, this.init, this.saved, this.startOnSave = false});
  @override
  State<ReceiptForm> createState() => _ReceiptFormState();
}

/// round 139: Alt + I in a ledger (Insert Voucher) – a new receipt / payment on the picked entry's date, for the party of
/// that ledger (when it is a party)
M _insert(M blank) {
  final d = InsertVch.take();
  if (d == null) return blank;
  final p = InsertVch.takeParty();
  final db = store.db;
  return {...blank, 'date': d, if (p.isNotEmpty && db != null && partyById(db, p) != null) 'party': p};
}

class _ReceiptFormState extends State<ReceiptForm> with NeedParty {
  M get db => store.db!;
  static M _blank() => {'party': '', 'bill': 'GST', 'date': today(), 'amt': '', 'mode': Api.gstOnly ? '' : 'Cash', 'partMode': Api.gstOnly ? '' : 'Cash', 'chq': '', 'note': ''}; // round 92: GST mode has no STP account
  late M f = _withDefault(widget.init != null ? {..._blank(), ...widget.init!} : _insert(_blank()), widget.init);
  /// round 153: a form opened for a party (from its ledger, Alt + I …) without an account starts on the party's default
  M _withDefault(M x, M? init) {
    if (str(x['party']).isNotEmpty && (init == null || !init.containsKey('bill'))) x['bill'] = partyDefaultAcct(db, str(x['party']));
    return x;
  }
  bool sh = false;
  /// round 169: the challan this receipt is for (Collect Payment), while its party is still the one picked
  M? get _forCh {
    final id = str(f['forCh']);
    if (id.isEmpty) return null;
    final c = challansOf(db).where((h) => eqId(h['id'], id)).firstOrNull;
    return c != null && eqId(c['party'], f['party']) ? c : null;
  }
  String _autoAmt() {
    final c = _forCh;
    if (c == null) return receiptAutoAmount(db, str(f['party']), str(f['bill']));
    final d = challanDueOn(db, c, str(f['bill']));
    return d > 0.005 ? numStr(d) : '';
  }
  // round 105: the Amount follows the party's outstanding of the account picked until the user types an amount
  late bool _amtAuto = str(f['amt']).trim().isEmpty;
  void set(String k, String v) => setState(() {
        f[k] = v;
        // round 153: a party picked → its default account (Account Name). It can still be changed.
        // round 169: no Account Name → no account picked; the user picks GST or STP
        if (k == 'party' && v.isNotEmpty) f['bill'] = partyDefaultAcct(db, v);
        if (k == 'amt') _amtAuto = false;
        if ((k == 'party' || k == 'bill') && (_amtAuto || str(f['amt']).trim().isEmpty)) {
          f['amt'] = _autoAmt();
          _amtAuto = true;
        }
      });

  @override
  Widget build(BuildContext context) {
    final party = str(f['party']), bill = str(f['bill']), mode = str(f['mode']);
    // round 119: the customer's own rows (dues, advance, what the receipt clears)
    needParty([party], () {
      if (_amtAuto && str(f['party']) == party) f['amt'] = _autoAmt();
    });
    final out = party.isNotEmpty && bill.isNotEmpty ? outstanding(db, party, bill) : 0.0, ob = party.isNotEmpty && bill.isNotEmpty ? obDue(db, party, bill) : 0.0; // round 169: no account picked yet → 0
    final amtE = vAmt(f['amt'], req: sh);
    final advInfo = party.isNotEmpty ? partyAdvanceBreakdown(db, party) : {'gst': 0, 'cash': 0, 'total': 0};
    final isAdv = mode.startsWith('Advance');
    final advPool = mode == 'Advance_CASH' ? 'CASH' : (mode == 'Advance_GST' ? 'GST' : null);
    final availAdv = isAdv ? n0(advPool == 'CASH' ? advInfo['cash'] : advPool == 'GST' ? advInfo['gst'] : advInfo['total']) : 0.0;
    final a = r2(n0(f['amt']));
    final advUsed = isAdv ? (availAdv < a ? availAdv : a) : 0.0;
    final remBal = isAdv ? r2((a - advUsed) < 0 ? 0 : a - advUsed) : 0.0;
    final remMode = str(f['partMode']).ifEmpty(Api.gstOnly ? '' : 'Cash');
    String rno(List<M> extra) => nextNo([...vouchersOf(db), ...extra].where((x) => x['type'] == 'Receipt').toList(), 'RCP-', 'ref');
    M mk() => {
          ...V('Receipt', mode, 'P:$party', a, str(f['note']).trim().ifEmpty(mode == 'Cheque' ? 'Cheque received' : 'Received'), rno([]), bill),
          'date': f['date'],
          if (str(f['chq']).trim().isNotEmpty) 'chq': str(f['chq']).trim(),
          if (_forCh != null) 'forCh': str(_forCh!['id']), // round 169: linked to the challan of Collect Payment
        };
    final pv = party.isNotEmpty && a > 0 && !isAdv ? _preview(db, mk()) : null;
    final forCh = _forCh, chDue = forCh != null ? challanDueOn(db, forCh, bill) : 0.0;

    void reset() {
      setState(() {
        f = {..._blank(), 'party': party, 'bill': bill, 'date': f['date'], 'mode': mode == 'Cheque' || isAdv ? (Api.gstOnly ? '' : 'Cash') : mode}; // round 169: no challan link any more
        sh = false;
        _amtAuto = true; // round 105: the next receipt starts with what is still due
        f['amt'] = receiptAutoAmount(db, party, bill);
      });
      widget.saved?.call();
      widget.done?.call();
    }

    Future<void> saveNow() async {
      setState(() => sh = true);
      if (party.isEmpty) return notify('Select the customer');
      // round 119: the figures on the form come from the customer's rows – still loading: load, the form redraws
      if (!store.hasParty(party)) {
        await store.need(parties: [party]);
        return;
      }
      if (bill.isEmpty) return notify('Select the account');
      if (str(f['date']).isEmpty) return notify('Select the date');
      if (!(a > 0)) return notify('Enter a valid amount');
      if (mode.isEmpty) return notify('Select received in');
      if (mode == 'Cheque' && str(f['chq']).trim().isEmpty) return notify('Enter the cheque number');
      // round 63: the note / remark is optional in every module
      final note = str(f['note']).trim();
      if (isAdv) {
        final parts = advPool != null ? [{'bill': advPool, 'amt': remBal > 0.005 ? advUsed : a}] : splitAdvanceUsage(db, party, remBal > 0.005 ? advUsed : a, bill);
        final advVs = <M>[];
        for (final part in parts) {
          advVs.add({
            ...V('Receipt', 'P:$party', 'P:$party', part['amt'], remBal > 0.005 ? 'Advance adjusted (${money(part['amt'])})${note.isNotEmpty ? ' · $note' : ''}' : note.ifEmpty('Settled from Advance / Opening balance'), rno(advVs),
                str(part['bill'])),
            'date': f['date'],
          });
        }
        if (remBal > 0.005) {
          if (remMode == 'Cheque' && str(f['chq']).trim().isEmpty) return notify('Enter the cheque number');
          final remV = {
            ...V('Receipt', remMode, 'P:$party', remBal, '${note.ifEmpty('Received')} (${money(advUsed)} from advance)', rno(advVs), bill),
            'date': f['date'],
            if (str(f['chq']).trim().isNotEmpty) 'chq': str(f['chq']).trim(),
            if (_forCh != null) 'forCh': str(_forCh!['id']), // round 169
          };
          store.upSlice((d) => (d['vouchers'] as List).addAll([...advVs, remV]));
          notify('Received ${money(remBal)} in ${acc(db, remMode)} + ${money(advUsed)} from advance · ${pname(db, party)}');
        } else {
          store.upSlice((d) => (d['vouchers'] as List).addAll(advVs));
          notify('Settled ${money(a)} from advance for ${pname(db, party)}');
        }
        return reset();
      }
      final v = mk();
      store.upSlice((d) => (d['vouchers'] as List).add(v));
      notify('Received ${money(v['amt'])} from ${pname(db, party)} · ${v['ref']}${mode == 'Cheque' ? ' (cheque in hand)' : ''}');
      if (mode == 'Cash') {
        final w = cashLimitNote(db, party, str(f['date']), v['amt'], 'rec');
        if (w.isNotEmpty) notify(w, 'info');
      }
      reset();
    }

    // round 103 (desktop): one save only; Cancel (button / keyboard) closes the form, or clears it when it is on a page
    void save() => saveOnce(this, saveNow);
    void cancel() => widget.done != null ? widget.done!() : setState(() {
          f = _blank();
          sh = false;
          _amtAuto = true;
        });

    return EntryKeys(onSave: save, onCancel: cancel, startOnSave: widget.startOnSave, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      // round 169: Collect Payment – the challan this receipt is for
      if (str(f['forCh']).isNotEmpty)
        Container(
          key: const ValueKey('rcptForChallan'),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: forCh != null ? C.okBg : C.warnBg, borderRadius: BorderRadius.circular(8), border: Border.all(color: (forCh != null ? C.ok : C.warn).withValues(alpha: .35))),
          child: Text(
            forCh != null
                ? 'Challan ${str(forCh['no'])} · Amount ${money(calc(forCh).total + calc(forCh).stp)} · Due on this account ${money(chDue)}'
                : 'Another customer is picked – this receipt will not be linked to challan ${str(f['chNo'])}',
            style: ts(size: 13, w: FontWeight.w600, color: forCh != null ? C.ok : C.warn),
          ),
        ),
      Grid(cols: 3, children: [
        // round 32: a selection page with Debtors and Creditors (type shown) instead of the dropdown
        PartyBox(l: 'Customer', req: true, v: party, c: (v) => set('party', v), title: 'Select customer', prefer: 'Customer'),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Fld(
              key: const ValueKey('rcptAccount'),
              l: 'Account',
              req: true,
              ns: true,
              v: bill,
              c: (v) => set('bill', v),
              o: billOpts(ACCT, str(f['bill'])).map((x) => [x[0], x[1] + (party.isNotEmpty ? ' · due ${money(outstanding(db, party, x[0]))}' : '')]).toList(),
              hint: party.isNotEmpty ? 'Outstanding ${money(out)}${ob > 0.005 ? ' (opening ${money(ob)})' : ''} · Advance ${money(isAdv ? availAdv : advInfo['total'])}' : Api.gstOnly ? 'Tax challans' : 'Tax challans and STP challans are kept in separate accounts'),
          // round 153: the account picked has ₹0.00 and the other one has money → a warning (saving is still allowed)
          ?zeroAcctWarn(party, bill, (b) => outstanding(db, party, b)),
        ]),
        Fld(l: 'Date', t: 'date', minDate: Api.entryMinDate, req: true, v: f['date'], c: (v) => set('date', v)),
        Fld(
            l: 'Amount (₹)',
            height: Z.hPay,
            t: 'number',
            req: true,
            e: amtE,
            v: f['amt'],
            c: (v) => set('amt', v),
            hint: amtE.isEmpty && _amtAuto && party.isNotEmpty && str(f['amt']).isNotEmpty ? 'Outstanding of this account · change it if needed' : null),
        Fld(l: 'Received in', height: Z.hPay, req: true, ns: true, v: mode, c: (v) => set('mode', v), o: rcptModes(db, advInfo), hint: mode == 'Cheque' ? 'Kept in "Cheques in hand" until you deposit it in a bank' : null),
        if (isAdv && remBal > 0.005)
          Fld(l: 'Receive remaining via', req: true, ns: true, v: remMode, c: (v) => set('partMode', v), o: _remModes(db, advPool, advInfo, 'Cheque (in hand)'), hint: 'Advance pays ${money(advUsed)} · Remaining ${money(remBal)}'),
        if (mode == 'Cheque' || (isAdv && remMode == 'Cheque')) Fld(l: 'Cheque no', req: true, v: f['chq'], c: (v) => set('chq', v), ph: 'e.g. 004512'),
        Fld(l: 'Note (optional)', v: f['note'], c: (v) => set('note', v), ph: 'UPI ref, bank of cheque, remarks'),
      ]),
      if (isAdv && remBal <= 0.005 && a > 0) _hintT('✓ Full receipt of ${money(a)} covered by available advance (${money(availAdv)})', color: C.ok),
      if (pv != null) _hintT('This receipt will clear: ${clearedText(pv)}'),
      // round 5: remaining is the real outstanding of this account (after general entries, earlier receipts and advances)
      if (party.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: 'Remaining amount: ', style: ts(color: C.mu)),
            TextSpan(text: money(math.max(0, r2(out - a))), style: ts(w: FontWeight.w700, color: out - a > 0.005 ? C.bad : C.ok)),
            if (a > out + 0.005 && !isAdv) TextSpan(text: '  · ${money(r2(a - out))} will stay as advance', style: ts(size: Z.fsXs, color: C.mu)),
          ])),
        ),
      const SizedBox(height: 10),
      PinnedFoot(child: Wrap(spacing: 8, runSpacing: 8, children: [
        if (out > 0.005) Btn('Fill full outstanding', icon: 'Wand', onTap: () => set('amt', numStr(out))),
        if (desktopApp) EntryBtn.cancel(child: Btn('Cancel', onTap: cancel)),
        EntryBtn.save(child: Btn.primary('Save receipt', icon: 'Save', onTap: save)),
      ])),
    ]));
  }
}

/// Cheques received and not yet deposited
class ChequesInHand extends StatelessWidget {
  const ChequesInHand({super.key});
  @override
  Widget build(BuildContext context) {
    final db = store.db!;
    final list = vouchersOf(db).where((v) => v['type'] == 'Receipt' && v['dr'] == 'Cheque' && !truthy(v['dep'])).toList()..sort((a, b) => str(a['date']).compareTo(str(b['date'])));
    return AppCard(
      title: 'Cheques in hand (${list.length})',
      ic: 'Wallet',
      child: Tbl(
        pageRows: true, // round 66: page numbers on the desktop app
        empty: 'No cheque waiting to be deposited',
        h: const ['Received', 'Receipt', 'Customer', 'Cheque no', 'Amount', ''],
        rows: [
          for (final v in list)
            [
              fmtD(v['date']),
              str(v['ref']),
              pname(db, str(v['cr']).substring(2)),
              str(v['chq']).ifEmpty('–'),
              money(v['amt']),
              Btn.primary('Deposit', icon: 'Landmark', sm: true, onTap: () {
                if (banks(db).isEmpty) return notify('Please add a bank account first in Settings');
                openModal((ctx) => _Deposit(v: v), title: 'Deposit cheque ${str(v['chq'])}', maxWidth: 520);
              }),
            ]
        ],
        foot: ['', '', '', 'Total', money(sum(list, (v) => n0(v['amt']))), ''],
        onRow: (i) => openTxn(list[i]),
      ),
    );
  }
}

class _Deposit extends StatefulWidget {
  final M v;
  const _Deposit({required this.v});
  @override
  State<_Deposit> createState() => _DepositState();
}

class _DepositState extends State<_Deposit> {
  M get db => store.db!;
  late String bank = str(banks(db).first['id']), date = today();
  @override
  Widget build(BuildContext context) {
    final v = widget.v;
    void go() {
      if (date.isEmpty) return notify('Select the deposit date');
      if (date.compareTo(str(v['date'])) < 0) return notify('Deposit date cannot be before the receipt date');
      store.upSlice((d) {
        final c = {...V('Contra', bank, 'Cheque', v['amt'], 'Cheque ${str(v['chq'])} deposited · ${pname(d, str(v['cr']).substring(2))}', str(v['ref'])), 'date': date};
        (d['vouchers'] as List).add(c);
        final x = vouchersOf(d).where((x) => x['id'] == v['id']).firstOrNull;
        x?.addAll({'dep': c['id'], 'depBank': bank, 'depOn': date});
      });
      notify('Done – cheque ${str(v['chq'])} of ${money(v['amt'])} deposited in ${acc(db, bank)}');
      Navigator.of(context).pop();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('${pname(db, str(v['cr']).substring(2))} · ${money(v['amt'])} · received ${fmtD(v['date'])}', style: ts(color: C.mu)),
      const SizedBox(height: 8),
      Grid(cols: 2, children: [
        Fld(l: 'Deposit in', ns: true, v: bank, c: (x) => setState(() => bank = x), o: banks(db).map((b) => [b['id'], acc(db, b['id']).ifEmpty(str(b['name']))]).toList()),
        Fld(l: 'Deposit date', t: 'date', minDate: Api.entryMinDate, req: true, v: date, c: (x) => setState(() => date = x)),
      ]),
      const SizedBox(height: 8),
      Align(alignment: Alignment.centerLeft, child: Btn.primary('Save deposit', icon: 'Save', onTap: go)),
    ]);
  }
}

// round 95: Receipt and Payment open on All time (was This month)
M _flInit(M? nav) {
  return nav?['back'] != null ? {'from': str(nav?['from']), 'to': str(nav?['to']), 'party': str(nav?['party'])} : {'from': '', 'to': '', 'party': ''};
}

/// Receipt page
class CustomerPaymentsPage extends StatefulWidget {
  final PageArgs a;
  const CustomerPaymentsPage(this.a, {super.key});
  @override
  State<CustomerPaymentsPage> createState() => _CustomerPaymentsPageState();
}

class _CustomerPaymentsPageState extends State<CustomerPaymentsPage> with Refetch {
  late M fl = _flInit(widget.a.nav);
  String q = '', gf = 'ALL', _fk = '';
  int page = 1, reload = 0;
  bool busy = true /* skeleton until the first load */;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1};

  void _refetch() async {
    await DataLayer.whenSaved();
    setS(() => reload++);
  }

  Future<void> _del(M r) async {
    if (!await store.need(parties: [r['party']])) return; // round 119
    final v = asMap(r['v']);
    if (!await askConfirm('Delete receipt ${r['no']} of ${money(r['amt'])}? The challans it cleared will show as due again.${truthy(v['dep']) ? ' Its bank deposit entry is removed too.' : ''}')) return;
    try {
      if (truthy(r['id'])) await Api.vouchers.trash(str(r['id']));
      if (truthy(v['dep'])) await Api.vouchers.remove(str(v['dep']));
      store.upSlice((d) => d['vouchers'] = vouchersOf(d).where((x) => x['id'] != r['id'] && x['id'] != v['dep']).toList());
      notify('Done – receipt ${r['no']} deleted');
      _refetch();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not delete receipt');
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = store.db!;
    final fk = jsonOf([fl, gf, q]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
      // round 44: the old list's page count goes too – the phone's "load more" must not ask for page 2 of the new
      // tab before its page 1 has come (that answer was then dropped and the list stayed empty)
      data = {...data, 'page': 1, 'pages': 1};
    }
    page = keepPage(page);
    final key = jsonOf([page, fk, reload]);
    want('list', key, () async {
      setS(() => busy = true);
      try {
        // round 178: after an edit the receipts already shown load again in place (the list keeps its place)
        final k = await pageKeeping(data, page, 10, (p, s) => Api.vouchers.list({
          'type': 'Receipt',
          'page': p,
          'pageSize': s,
          if (truthy(fl['from'])) 'from': fl['from'],
          if (truthy(fl['to'])) 'to': fl['to'],
          if (truthy(fl['party'])) 'account': 'P:${fl['party']}',
          if (gf != 'ALL') 'bill': gf,
          if (q.isNotEmpty) 'search': q,
        }));
        if (still('list', key)) setS(() => data = k.into(data));
      } finally {
        if (still('list', key)) setS(() => busy = false);
      }
    });
    final al = store.full ? allocations(db) : null; // round 117: the page opens before the whole book is in
    final list = maps(data['rows']).map((v) {
      final raw = truthy(v['dr']) ? v : (vouchersOf(db).where((x) => x['id'] == v['id']).firstOrNull ?? v);
      return rcptRow(raw, al);
    }).toList();
    final custs = partiesOf(db).where((p) => p['type'] != 'Supplier').toList();
    final pg = n0(data['page']).toInt().clamp(1, 1 << 30);
    // round 47: the Pending approval / Approved / All / Deleted tabs under the search row, as on the Challans page
    final et = EntryTabs.of(context), f = ListFilter.of(fl, q: q, bill: gf);
    final other = et?.body(f);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // round 47: row 1 Filter · All / Tax / Cash · Share; row 2 Search · PDF · New; row 3 the tabs
      // round 65: two rows on the desktop app (All / Tax / Cash · Share · PDF, then Search · period · New receipt)
      ...listTop(
        context,
        filter: FilterBar(
          v: fl,
          c: (v) => setState(() => fl = v),
          parties: custs,
          extraActive: gf != 'ALL',
          onResetExtra: () => setState(() => gf = 'ALL'),
          filterFirst: true,
          lead: Seg(v: gf, c: (v) => setState(() => gf = v), o: billOpts(const [
            ['ALL', 'All'],
            ['GST', 'Tax'],
            ['CASH', 'STP'],
          ], gf)),
          children: [shareBtn(() => _pdf(share: true))],
        ),
        search: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search receipt / customer / challan / cheque no', maxWidth: 1000),
        buttons: [pdfSq(_pdf)],
        newLabel: 'New receipt',
        onNew: () async {
          {
            await openModal(
            (ctx) => ReceiptForm(done: () {
                  _refetch();
                  Navigator.of(ctx).pop();
                }),
            title: 'New receipt',
            maxWidth: 760);
          }
        },
      ),
      if (et != null) et.bar(approved: n0(data['total']).toInt(), f: f),
      if (other != null) other else ...[
      if (et != null) et.pendingOnAll(f),
      // round 46: no cards above the receipts (removed on request)
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Tbl(
            loading: busy,
            empty: 'No receipts found',
            h: const ['S No', 'Date', 'Receipt', 'Customer', 'Account', 'Cleared', 'Mode', 'Amount', ''],
            onRow: (i) => openDetail('receipt', list[i]), // round 18
            rows: [
              for (var i = 0; i < list.length; i++)
                () {
                  final r = list[i];
                  return [
                    sno(i, pg, n0(data['pageSize'] ?? 10).toInt()),
                    fmtD(r['date']),
                    Text(str(r['no']), style: ts(w: FontWeight.w600)),
                    pname(db, r['party']),
                    billTag(str(r['bill'])),
                    cut(clearedText(r), 220, color: C.mu),
                    modeText(db, asMap(r['v'])),
                    money(r['amt']),
                    Wrap(spacing: 6, runSpacing: 4, children: [
                      detailBtn('receipt', r), // round 14
                      Btn('Voucher', icon: 'Printer', sm: true, onTap: () => openRcptView(r)),
                      Btn('Share', icon: 'Share2', sm: true, tip: 'Share as PDF', onTap: () async {
                        if (await store.need(parties: [r['party']])) shareDoc(() => openRcptView(r));
                      }),
                      if (asMap(r['v'])['dr'] == 'Cheque' && !truthy(asMap(r['v'])['dep']))
                        Btn('Deposit', icon: 'Landmark', sm: true, tip: 'Deposit this cheque in a bank', onTap: () async {
                          if (!await store.need(parties: [r['party']])) return; // round 119
                          final v = vouchersOf(store.db!).where((x) => eqId(x['id'], asMap(r['v'])['id'])).firstOrNull;
                          if (v == null) return notify('Reload the page and try again');
                          if (banks(store.db!).isEmpty) return notify('Please add a bank account first in Settings');
                          await openModal((ctx) => _Deposit(v: v), title: 'Deposit cheque ${str(v['chq'])}', maxWidth: 520);
                          _refetch();
                        }),
                      if (canMod(ctl.me, 'receipt', 'e'))
                        Btn('Edit', icon: 'Pencil', sm: true, onTap: () async {
                          if (!await store.need(parties: [r['party']])) return; // round 119
                          await openModal((ctx) => _EditRcpt(r: r), title: 'Edit receipt ${r['no']}', maxWidth: 620);
                          _refetch();
                        }),
                      if (canMod(ctl.me, 'receipt', 'd')) Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => _del(r)),
                    ]),
                  ];
                }(),
            ],
            foot: ['', '', '', '', '', '', 'Total', money(sum(list, (r) => n0(r['amt']))), ''],
          ),
          Pager(page: pg, pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p), noLen: true),
        ]),
      ),
      ],
      // round 36: no "Cheques in hand" list under the receipts any more – a cheque still in hand is deposited from its
      // own row (Deposit button)
    ]);
  }

  /// round 47: PDF / Share of every receipt that matches the filters and the tab on screen
  Future<void> _pdf({bool share = false}) async {
    final db = store.db!, et = EntryTabs.of(context), f = ListFilter.of(fl, q: q, bill: gf);
    final tab = et?.tab ?? 'approved';
    var rows = <M>[];
    try {
      if (tab == 'approved' || tab == 'all') {
        final al = store.full ? allocations(db) : null; // round 119: else what the server sent with each receipt
        rows = (await fetchAll(Api.vouchers.list, {
          'type': 'Receipt',
          if (truthy(fl['from'])) 'from': fl['from'],
          if (truthy(fl['to'])) 'to': fl['to'],
          if (truthy(fl['party'])) 'account': 'P:${fl['party']}',
          if (gf != 'ALL') 'bill': gf,
          if (q.isNotEmpty) 'search': q,
        }))
            .map((v) => rcptRow(truthy(v['dr']) ? v : (vouchersOf(db).where((x) => x['id'] == v['id']).firstOrNull ?? v), al))
            .toList();
      }
    } catch (e) {
      return notify(e is ApiError ? e.message : 'Could not load the receipts');
    }
    if (et == null || tab == 'approved') {
      return listPdf('Receipts', f.lines(db, tab: 'Approved'), const ['Date', 'Receipt', 'Customer', 'Account', 'Cleared', 'Mode', 'Amount'],
          [for (final r in rows) [str(r['date']), str(r['no']), pname(db, r['party']), str(BILLS[r['bill']] ?? r['bill']), clearedText(r), modeText(db, asMap(r['v'])), n0(r['amt'])]],
          share: share);
    }
    final (h, out) = et.pdf(f, approved: [for (final r in rows) [str(r['date']), str(r['no']), pname(db, r['party']), n0(r['amt'])]]);
    await listPdf('Receipts · ${et.tabName}', f.lines(db), h, out, share: share);
  }
}

/// round 39: delete a receipt (from its details page)
Future<bool> deleteReceipt(M r) async {
  final v = asMap(r['v']).isNotEmpty ? asMap(r['v']) : r;
  if (!await askConfirm('Delete receipt ${r['no'] ?? v['ref']} of ${money(r['amt'] ?? v['amt'])}? The challans it cleared will show as due again.${truthy(v['dep']) ? ' Its bank deposit entry is removed too.' : ''}')) return false;
  try {
    final id = str(r['id'] ?? v['id']);
    if (id.isNotEmpty) await Api.vouchers.trash(id);
    if (truthy(v['dep'])) await Api.vouchers.remove(str(v['dep']));
    store.up();
    notify('Done – receipt ${r['no'] ?? v['ref']} deleted', 'ok');
    return true;
  } catch (e) {
    notify(e is ApiError ? e.message : 'Could not delete receipt');
    return false;
  }
}

/// round 148 (Tally style): F5 on an open receipt makes it a payment, F6 on an open payment makes it a receipt. The new
/// form opens with the same party, amount, date and account; only after it is saved is the old entry deleted (it goes
/// to the Deleted tab), so there is never a duplicate and the party's ledger holds just the new entry. Returns true when
/// the entry was converted.
Future<bool> convertMoneyVoucher(M v, {required bool fromReceipt}) async {
  final pAcc = fromReceipt ? str(v['cr']) : str(v['dr']);
  final party = pAcc.toUpperCase().startsWith('P:') ? pAcc.substring(2) : '';
  if (party.isEmpty) {
    notify('This entry has no party to convert');
    return false;
  }
  if (!await store.need(parties: [party])) return false;
  final db = store.db!;
  final mode = fromReceipt ? str(v['dr']) : str(v['cr']);
  final m = mode.toUpperCase().startsWith('P:') || mode.startsWith('Advance') || (moneyAccts(db).every((a) => a != mode) && mode != 'Cheque') ? '' : mode;
  final no = str(v['vno'] ?? v['ref']).ifEmpty(fromReceipt ? 'receipt' : 'payment');
  final bill = str(v['bill']).ifEmpty('GST');
  final date = str(v['date']).ifEmpty(today());
  final amt = numStr(n0(v['amt']));
  var ok = false;
  await openModal(
    (ctx) => fromReceipt
        ? PaymentForm(
            init: {
              'party': party,
              'date': date,
              'against': 'ACC',
              'bill': bill,
              'rows': [<String, dynamic>{'m': m == 'Cheque' ? '' : m, 'amt': amt}],
              'note': str(v['nar']),
            },
            saved: () => ok = true,
            startOnSave: true,
            done: () => Navigator.of(ctx).pop(),
          )
        : ReceiptForm(
            init: {'party': party, 'bill': bill, 'date': date, 'amt': amt, 'mode': m, 'note': str(v['nar'])},
            saved: () => ok = true,
            startOnSave: true,
            done: () => Navigator.of(ctx).pop(),
          ),
    title: fromReceipt ? 'Convert receipt $no to a payment (F5)' : 'Convert payment $no to a receipt (F6)',
    maxWidth: 760,
  );
  if (!ok) return false;
  try {
    final id = str(v['id']);
    if (id.isNotEmpty) await Api.vouchers.trash(id);
    if (fromReceipt && truthy(v['dep'])) await Api.vouchers.remove(str(v['dep']));
    store.up();
    notify('Done – $no converted to a ${fromReceipt ? 'payment' : 'receipt'}; the old ${fromReceipt ? 'receipt' : 'payment'} is in the Deleted tab', 'ok');
    return true;
  } catch (e) {
    notify('The new entry is saved, but the old one could not be deleted: ${e is ApiError ? e.message : e}. Please delete $no yourself.');
    return true;
  }
}

/// round 149 (Tally Alt + 2): a new receipt / payment with the same party, amount, date, account and mode as [v]; the
/// form opens with the keyboard on Save. Nothing is deleted.
Future<void> duplicateMoneyVoucher(M v, {required bool receipt}) async {
  final pAcc = receipt ? str(v['cr']) : str(v['dr']);
  final party = pAcc.toUpperCase().startsWith('P:') ? pAcc.substring(2) : '';
  if (party.isEmpty) return notify('This entry has no party');
  if (!await store.need(parties: [party])) return;
  final db = store.db!;
  final mode = receipt ? str(v['dr']) : str(v['cr']);
  final m = mode.toUpperCase().startsWith('P:') || mode.startsWith('Advance') || (moneyAccts(db).every((a) => a != mode) && mode != 'Cheque') ? '' : mode;
  final bill = str(v['bill']).ifEmpty('GST'), date = str(v['date']).ifEmpty(today()), amt = numStr(n0(v['amt']));
  await openModal(
    (ctx) => receipt
        ? ReceiptForm(init: {'party': party, 'bill': bill, 'date': date, 'amt': amt, 'mode': m, 'note': str(v['nar'])}, startOnSave: true, done: () => Navigator.of(ctx).pop())
        : PaymentForm(
            init: {'party': party, 'date': date, 'against': 'ACC', 'bill': bill, 'rows': [<String, dynamic>{'m': m, 'amt': amt}], 'note': str(v['nar'])},
            startOnSave: true,
            done: () => Navigator.of(ctx).pop(),
          ),
    title: 'Duplicate ${receipt ? 'receipt' : 'payment'} ${str(v['vno'] ?? v['ref'])}'.trim(),
    maxWidth: 760,
  );
}

/// round 39: deposit a cheque received (from the receipt's details page)
Future<void> openDeposit(M v) async {
  if (!await store.need(parties: [str(v['cr']).replaceFirst(RegExp('^P:', caseSensitive: false), '')])) return; // round 119
  if (banks(store.db!).isEmpty) return notify('Please add a bank account first in Settings');
  await openModal((ctx) => _Deposit(v: v), title: 'Deposit cheque ${str(v['chq'])}', maxWidth: 520);
}

/// round 39: delete a payment (from its details page)
Future<bool> deletePayment(M v) async {
  if (!await askConfirm('Delete payment ${v['vno']} of ${money(v['amt'])}?${v['against'] == 'INV' ? ' Invoice ${v['ref']} will show this amount as due again.' : ''}')) return false;
  try {
    if (truthy(v['id'])) await Api.vouchers.trash(str(v['id']));
    store.up();
    notify('Done – payment ${v['vno']} deleted', 'ok');
    return true;
  } catch (e) {
    notify(e is ApiError ? e.message : 'Could not delete payment');
    return false;
  }
}

/// round 39: edit a payment (from its details page)
Future<void> openEditPay(M v) async {
  if (await store.need(parties: [_payParty(v)])) await _openEditPay(v); // round 119
}

/// round 119: the supplier of a payment voucher
String _payParty(M v) => str(v['dr']).replaceFirst(RegExp('^P:', caseSensitive: false), '');

Future<void> _openEditPay(M v) => openModal((ctx) => _EditPay(v: v), title: 'Edit payment ${str(v['vno'])}'.trim(), maxWidth: 620);

/// round 38: edit a receipt (also move it to another customer) – from the Receipt page and the receipt's details
Future<void> openEditRcpt(M r, {String? movTo}) async {
  if (await store.need(parties: [r['party'], if (movTo != null) movTo])) await _openEditRcpt(r, movTo: movTo); // round 119
}

Future<void> _openEditRcpt(M r, {String? movTo}) => openModal((ctx) => _EditRcpt(r: r, movTo: movTo), title: 'Edit receipt ${r['no']}', maxWidth: 620);

class _EditRcpt extends StatefulWidget {
  final M r;
  final String? movTo; // development only: the customer picked on open (screenshots)
  const _EditRcpt({required this.r, this.movTo});
  @override
  State<_EditRcpt> createState() => _EditRcptState();
}

class _EditRcptState extends State<_EditRcpt> with NeedParty {
  M get db => store.db!;
  M get r => widget.r;
  M get v => asMap(r['v']);
  late M f = {'party': widget.movTo ?? str(r['party']), 'date': r['date'], 'bill': str(r['bill']), 'amt': numStr(r['amt']), 'mode': str(r['mode']), 'chq': str(v['chq']), 'note': str(r['note'])};
  void set(String k, String x) => setState(() => f[k] = x);
  @override
  Widget build(BuildContext context) {
    final dep = truthy(v['dep']);
    // round 38: the receipt can be moved to another customer – it comes off the old party's account and goes to the new one
    final memo = isAdvAdj(v);
    final oldP = str(r['party']), newP = str(f['party']);
    needParty([oldP, newP]); // round 119
    final moved = newP.isNotEmpty && !eqId(newP, oldP);
    Future<void> save() async {
      final a = r2(n0(f['amt']));
      if (newP.isEmpty) return notify('Select the customer');
      if (!(a > 0)) return notify('Enter a valid amount');
      if (str(f['date']).isEmpty) return notify('Select the date');
      if (f['mode'] == 'Cheque' && str(f['chq']).trim().isEmpty) return notify('Enter the cheque number');
      if (!await store.need(parties: [oldP, newP])) return; // round 119
      if (moved &&
          !await askConfirm(
              'Move ${r['no']} (${money(a)}) from ${pname(db, oldP)} to ${pname(db, newP)}?\n\n${pname(db, oldP)}\'s account goes up by ${money(a)} and ${pname(db, newP)}\'s comes down by ${money(a)}. The challans it cleared are worked out again for both.',
              title: 'Move receipt',
              danger: false)) return;
      store.upSlice((d) => d['vouchers'] = vouchersOf(d).map((z) {
            if (z['id'] == r['id']) {
              final n = <String, dynamic>{...v, 'date': f['date'], 'amt': a, 'dr': memo ? 'P:$newP' : f['mode'], 'cr': 'P:$newP', 'nar': f['note'], 'bill': f['bill']};
              if (str(f['chq']).trim().isNotEmpty) {
                n['chq'] = str(f['chq']).trim();
              } else {
                n.remove('chq');
              }
              return n;
            }
            if (dep && z['id'] == v['dep']) return {...z, 'amt': a};
            return z;
          }).toList());
      notify(moved ? 'Moved ${r['no']} from ${pname(db, oldP)} to ${pname(db, newP)}' : 'Saved changes to ${r['no']}', 'ok');
      if (context.mounted) Navigator.of(context).pop();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Totals([
        ['Customer now', pname(db, r['party'])],
        ['Cleared now', clearedText(r)],
      ]),
      Grid(cols: 2, children: [
        PartyBox(
            l: 'Customer',
            req: true,
            v: newP,
            c: (x) => set('party', x),
            title: 'Move receipt to',
            prefer: 'Customer',
            hint: moved ? 'Moves to ${pname(db, newP)} – both accounts change on save' : 'Pick another customer to move this receipt'),
        Fld(l: 'Date', t: 'date', minDate: Api.entryMinDate, req: true, v: f['date'], c: (x) => set('date', x)),
        Fld(l: 'Amount (₹)', height: Z.hPay, t: 'number', req: true, e: vAmt(f['amt'], req: true), v: f['amt'], c: (x) => set('amt', x)),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Fld(l: 'Account', ns: true, v: f['bill'], c: (x) => set('bill', x), o: billOpts(ACCT, str(f['bill']))),
          ?zeroAcctWarn(str(f['party']), str(f['bill']), (b) => outstanding(db, str(f['party']), b)), // round 153
        ]),
        if (!memo) Fld(l: 'Received in', height: Z.hPay, ns: true, dis: dep, v: f['mode'], c: (x) => set('mode', x), o: rcptModes(db), hint: dep ? 'Cheque already deposited in ${acc(db, v['depBank'])}' : null),
        if (f['mode'] == 'Cheque') Fld(l: 'Cheque no', v: f['chq'], c: (x) => set('chq', x)),
        Fld(l: 'Note (optional)', v: f['note'], c: (x) => set('note', x)),
      ]),
      _hintT('Challan balances are worked out again automatically after saving.'),
      const SizedBox(height: 10),
      PinnedFoot(child: Align(alignment: Alignment.centerLeft, child: Btn.primary(moved ? 'Move receipt' : 'Save changes', icon: moved ? 'ArrowLeftRight' : 'Save', onTap: save))),
    ]);
  }
}

/// receipt voucher (print / share as PDF)
Future<void> openRcptView(M r) async {
  if (!await store.need(parties: [r['party']])) return; // round 119
  final db = store.db!;
  final p = partyById(db, r['party']) ?? {};
  final al = maps(r['al']);
  final left = r2(n0(r['amt']) - sum(al, (a) => n0(a['amt'])));
  return openVoucherPrint(
    name: str(r['no']),
    title: 'RECEIPT VOUCHER',
    tag: str(BILLS[r['bill']] ?? r['bill']).ifEmpty('RECEIPT'),
    meta: [
      ['Receipt No', str(r['no'])],
      ['Date', fmtD(r['date'])],
      ['Mode', modeText(db, asMap(r['v']))],
      ['Account', str(BILLS[r['bill']] ?? r['bill'])],
    ],
    partyLbl: 'Received from',
    partyLines: [str(p['name']), str(p['company']), str(p['address']), str(p['mobile']), if (truthy(p['gst'])) 'GSTIN: ${p['gst']}'],
    sideLbl: 'Note / Remarks',
    sideLines: [str(r['note']).ifEmpty('–')],
    head: al.isNotEmpty || left > 0.005 ? ['Cleared', 'Date', 'Bill total', 'From this receipt', 'Balance due now'] : null,
    rows: [
      for (final a in al)
        a['adjOf'] != null
            ? ['${str(a['what'])} (advance ${str(a['adjOf'])})', '–', '–', money(a['amt']), '–']
            : truthy(a['ge'])
            ? ['General entry', '–', '–', money(a['amt']), '–']
            : truthy(a['ob'])
                ? ['Opening balance', '–', '–', money(a['amt']), money(obDue(db, r['party'], str(r['bill'])))]
                : [str(asMap(a['c'])['no']), fmtD(asMap(a['c'])['date']), money(total(asMap(a['c']))), money(a['amt']), money(due(asMap(a['c'])))],
      if (left > 0.005) ['Advance (kept on account)', '–', '–', money(left), '–'],
    ],
    amount: n0(r['amt']),
    sign: "Customer's signature",
  );
}

// ───────────────────────── Supplier payments ─────────────────────────
String supCheck(M d, M v) {
  final sup = str(v['dr']).substring(2);
  if (v['against'] == 'INV') {
    final inv = purchaseInvoices(d).where((i) => i['no'] == v['ref'] && eqId(i['sup'], sup)).firstOrNull;
    if (inv == null) return 'Purchase invoice ${v['ref']} not found for this supplier';
    if (n0(v['amt']) > n0(inv['bal']) + 0.005) return 'Amount is more than the balance ${money(inv['bal'])} on ${inv['no']}';
  }
  if (v['against'] == 'OB' && n0(v['amt']) > obDue(d, sup, str(v['bill'])) + 0.005) return 'Amount is more than the opening balance payable ${money(obDue(d, sup, str(v['bill'])))}';
  return '';
}

String supAgainst(M v) => v['against'] == 'INV'
    ? str(v['ref'])
    : v['against'] == 'OB'
        ? 'Opening balance${truthy(v['bill']) ? ' (${BILLS[v['bill']]})' : ''}'
        : 'On account';

List<List<dynamic>> payFrom(M db, [M? advInfo]) {
  final info = advInfo ?? {'gst': 0, 'cash': 0, 'total': 0};
  final gst = n0(info['gst']), cash = n0(info['cash']), tot = n0(info['total']);
  return [
    if (gst > 0.005) ['Advance_GST', 'Advance (GST) · ${money(gst)}'],
    if (cash > 0.005 && !Api.gstOnly) ['Advance_CASH', 'Advance (STP) · ${money(cash)}'], // round 92: not in GST mode
    if (gst <= 0.005 && cash <= 0.005 && tot > 0.005) ['Advance', 'Advance · ${money(tot)}'],
    ...moneyAccts(db).map((a) => [a, accOpt(db, a)]),
    ['Cheque', 'Cheques in hand'],
  ];
}

String payKindP(dynamic m) {
  final s = str(m);
  if (s.isEmpty) return '';
  if (s.startsWith('Advance')) return 'advance';
  if (s == 'Cash') return 'cash';
  if (s == 'Cheque') return 'cheque';
  return 'bank';
}

/// New payment form: on the Payment page and from the Create menu. A payment can be split over several methods.
class PaymentForm extends StatefulWidget {
  final VoidCallback? done;
  final M? init; // round 46: the form filled from a request on the Pending tab (party, date, against, bill, rows, chq, note)
  final VoidCallback? saved; // round 148: called only after a save (done is also called by Cancel)
  final bool startOnSave; // round 149: a converted entry opens with the keyboard on Save (Enter saves)
  const PaymentForm({super.key, this.done, this.init, this.saved, this.startOnSave = false});
  @override
  State<PaymentForm> createState() => _PaymentFormState();
}

class _PaymentFormState extends State<PaymentForm> with NeedParty {
  M get db => store.db!;
  static M _blank() => {
        'party': '',
        'date': today(),
        'against': 'ACC',
        'bill': 'GST',
        'rows': <M>[
          {'m': '', 'amt': ''}
        ],
        'chq': '',
        'note': ''
      };
  late M f = _withDefault(widget.init != null ? {..._blank(), ...widget.init!} : _insert(_blank()), widget.init);
  /// round 153: opened for a party without an account → the party's default account (Account Name)
  M _withDefault(M x, M? init) {
    if (str(x['party']).isNotEmpty && (init == null || !init.containsKey('bill'))) x['bill'] = partyDefaultAcct(db, str(x['party']));
    return x;
  }
  bool sh = false;
  String _lastLim = '';

  List<M> get fRows => maps(f['rows']);

  /// round 142: the form edits an entry that is already made (Approvals › Edit, a waiting request), not a new one
  bool get editing => widget.init != null;

  @override
  Widget build(BuildContext context) {
    final party = str(f['party']), against = str(f['against']);
    needParty([party]); // round 119: the supplier's invoices and entries
    final PI = purchaseInvoices(db).where((i) => !truthy(i['pend'])).toList();
    // real amounts still payable (after on-account payments, general entries and advances), not just the bill's own balance
    final sd = party.isNotEmpty ? supplierDues(db, party) : <String, dynamic>{'inv': <String, double>{}, 'ob': <String, double>{}};
    final realInv = sd['inv'] as Map<String, double>, realOb = sd['ob'] as Map<String, double>;
    final open = party.isNotEmpty
        ? (PI.where((i) => eqId(i['sup'], party) && (realInv[str(i['no'])] ?? 0) > 0.005).map((i) => {...i, 'bal': realInv[str(i['no'])]}).toList()
          ..sort((a, b) => str(a['date']).compareTo(str(b['date']))))
        : <M>[];
    double ob(String b) => party.isNotEmpty ? (realOb[b] ?? 0) : 0;
    final pi = against.startsWith('I:') ? open.where((i) => i['no'] == against.substring(2)).firstOrNull : null;
    final obB = against.startsWith('OB:') ? against.substring(3) : '';
    final double? lim = pi != null ? n0(pi['bal']) : obB.isNotEmpty ? ob(obB) : null;
    final advInfo = party.isNotEmpty ? partyAdvanceBreakdown(db, party) : {'gst': 0, 'cash': 0, 'total': 0};
    final prefBill = pi != null ? str(pi['bill']) : (obB.isNotEmpty ? obB : str(f['bill']).ifEmpty('GST'));
    double advOf(dynamic m) => n0(m == 'Advance_CASH' ? advInfo['cash'] : m == 'Advance_GST' ? advInfo['gst'] : advInfo['total']);
    double canPay(dynamic m) {
      final k = payKindP(m);
      return k == 'cash' || k == 'bank' ? r2(availToPay(db, str(m))) : k == 'advance' ? advOf(m) : double.infinity;
    }

    // a row with an empty amount takes the rest of the due (or the advance available)
    var left = lim ?? 0.0;
    final rows = fRows.map((x) {
      final k = payKindP(x['m']);
      final typed = str(x['amt']).isEmpty ? null : r2(n0(x['amt']));
      // round 105: the amount shows (filled with the due) before the method is picked too
      var amt = k.isEmpty
          ? (typed ?? 0.0)
          : typed ??
              (lim != null
                  ? (k == 'advance' ? [left, advOf(x['m'])].reduce((a, b) => a < b ? a : b) : left).clamp(0.0, double.infinity)
                  : 0.0);
      amt = r2(amt);
      left = r2(left - amt);
      return <String, dynamic>{...x, 'k': k, 'amtN': amt, 'autoE': typed == null};
    }).toList();
    final a = r2(sum(rows, (r) => n0(r['amtN'])));
    final remaining = lim != null ? r2((lim - a) < 0 ? 0 : lim - a) : null;
    final used = fRows.map((r) => str(r['m'])).toSet();
    // round 142: a method already on the entry being edited stays in its list (a bank with nothing left to pay from
    // was left out, so the box showed empty after the supplier was changed)
    final mine = {if (editing) for (final r in fRows) if (str(r['m']).isNotEmpty) str(r['m'])};
    final opts = payFrom(db, advInfo)
        .where((o) => mine.contains(str(o[0])) || !(pi != null || obB.isNotEmpty) || !str(o[0]).startsWith('Advance_') || o[0] == 'Advance_$prefBill')
        .where((o) => mine.contains(str(o[0])) || payKindP(o[0]) != 'bank' || canPay(o[0]) > 0.005)
        .map((o) => payKindP(o[0]) == 'cash' || payKindP(o[0]) == 'bank' ? [o[0], o[1], 'available ${money(canPay(o[0]))}'] : o)
        .toList();

    List<M> autoFill(List<M> rs, double? limit) {
      if (limit == null) return rs;
      var l = limit;
      return rs.map((x) {
        final isAuto = x['auto'] == true || str(x['amt']).isEmpty;
        final amt = isAuto ? r2([l, canPay(x['m'])].reduce((p, q) => p < q ? p : q).clamp(0.0, double.infinity)) : r2(n0(x['amt']));
        l = r2(l - amt);
        return isAuto ? {...x, 'amt': amt > 0 ? numStr(amt) : '', 'auto': true} : x;
      }).toList();
    }

    // re-fill automatic amounts when the bill / opening balance picked changes
    final limKey = '$lim';
    if (limKey != _lastLim) {
      _lastLim = limKey;
      final rs = autoFill(fRows, lim);
      f['rows'] = rs;
    }

    final last = rows.isNotEmpty ? rows.last : null;
    final canAdd = last != null && str(last['k']).isNotEmpty && (remaining == null || remaining > 0.005) && opts.any((o) => !used.contains(str(o[0])));
    void setRow(int i, String k, String v) => setState(() {
          // round 105: picking the method keeps an amount the user typed; a filled-in one is worked out again
          bool wasAuto(M r) => r['auto'] == true || str(r['amt']).isEmpty;
          final rs = [
            for (var j = 0; j < fRows.length; j++)
              j == i ? <String, dynamic>{...fRows[j], k: v, 'auto': k == 'm' && wasAuto(fRows[j]), if (k == 'm' && wasAuto(fRows[j])) 'amt': ''} : fRows[j]
          ];
          f['rows'] = k == 'm' ? autoFill(rs, lim) : rs;
        });
    void addRow() => setState(() {
          f['rows'] = [
            for (var i = 0; i < fRows.length; i++)
              i == fRows.length - 1 && str(fRows[i]['amt']).isEmpty ? {...fRows[i], 'amt': n0(rows[i]['amtN']) > 0 ? numStr(rows[i]['amtN']) : '', 'auto': false} : {...fRows[i], 'auto': false},
            {'m': '', 'amt': ''},
          ];
        });
    final amtE = sh && !(a > 0)
        ? 'Amount is missing'
        : lim != null && a > lim + 0.005
            ? 'Total is more than the balance ${money(lim)}'
            : '';

    Future<void> saveNow() async {
      setState(() => sh = true);
      if (party.isEmpty) return notify('Select the supplier');
      // round 119: the open invoices and dues on the form come from the supplier's rows
      if (!store.hasParty(party)) {
        await store.need(parties: [party]);
        return;
      }
      if (against.isEmpty) return notify('Select against');
      if (against == 'ACC' && str(f['bill']).isEmpty) return notify('Select the account'); // round 169: none picked by itself
      if (str(f['date']).isEmpty) return notify('Select the date');
      for (var i = 0; i < rows.length; i++) {
        final r = rows[i], n = rows.length > 1 ? ' (payment ${i + 1})' : '';
        if (str(r['m']).isEmpty) return notify('Payment method is missing$n');
        if (!(n0(r['amtN']) > 0)) return notify('Amount is missing$n');
        if (r['k'] == 'advance' && n0(r['amtN']) > advOf(r['m']) + 0.005) return notify('Advance available is only ${money(advOf(r['m']))}$n');
        if (r['k'] == 'cash' || r['k'] == 'bank') {
          final e = checkPayBalance(db, str(r['m']), r['amtN']);
          if (e.isNotEmpty) return notify('$e$n');
        }
      }
      if (amtE.isNotEmpty) return notify(amtE);
      if (rows.any((r) => r['k'] == 'cheque') && str(f['chq']).trim().isEmpty) return notify('Enter the cheque number');
      // round 63: the note / remark is optional in every module
      final ag = pi != null ? 'INV' : obB.isNotEmpty ? 'OB' : against, ref = pi != null ? str(pi['no']) : '';
      final what = pi != null
          ? 'Payment against ${pi['no']}${truthy(pi['billNo']) ? ' (bill ${pi['billNo']})' : ''}'
          : obB.isNotEmpty
              ? 'Against opening balance (${obB == 'GST' ? 'Tax' : 'STP'} account)'
              : 'Advance / on account';
      final note = str(f['note']).trim();
      final base = what + (note.isNotEmpty ? ' · $note' : '');
      final vs = <M>[];
      String vno() => nextNo([...vouchersOf(db), ...vs].where((x) => x['type'] == 'Payment').toList(), 'PAY-', 'vno');
      for (final r in rows) {
        if (r['k'] == 'advance') {
          final parts = r['m'] == 'Advance' ? splitAdvanceUsage(db, party, r['amtN'], prefBill) : [{'bill': r['m'] == 'Advance_CASH' ? 'CASH' : 'GST', 'amt': r['amtN']}];
          for (final part in parts) {
            vs.add({
              ...V('Payment', 'P:$party', 'P:$party', part['amt'], 'Advance adjusted (${money(part['amt'])})${pi != null ? ' · ${pi['no']}' : ' · $base'}', ref, str(part['bill'])),
              'date': f['date'],
              'against': ag,
              'vno': vno()
            });
          }
        } else {
          // round 52: an invoice approved with a cash part – the payment clears its GST part first, then its cash part
          // (each in its own account of the supplier)
          final parts = pi != null ? invPayParts(db, pi, r2(n0(r['amtN'])), [...vs]) : [(pi != null ? str(pi['bill']) : (obB.isNotEmpty ? obB : str(f['bill'])), r2(n0(r['amtN'])))];
          for (final (bl, amt) in parts) {
          vs.add({
            ...V('Payment', 'P:$party', r['m'], amt, base + (rows.length > 1 ? ' (${acc(db, r['m'])})' : '') + (parts.length > 1 ? ' · ${bl == 'GST' ? 'GST' : 'cash'} part' : ''), ref, bl),
            'date': f['date'],
            'against': ag,
            'vno': vno(),
            if (r['k'] == 'cheque' && str(f['chq']).trim().isNotEmpty) 'chq': str(f['chq']).trim(),
          });
          }
        }
      }
      for (final v in vs.where((v) => v['dr'] != v['cr'])) {
        final err = tryOn(db, (t) => supCheck(t, v));
        if (err.isNotEmpty) return notify(err);
      }
      store.upSlice((d) => (d['vouchers'] as List).addAll(vs));
      notify('Saved ${vs.length > 1 ? '${vs.length} payment entries' : 'payment ${vs[0]['vno']}'} of ${money(a)} to ${pname(db, party)}');
      final c = sum(rows.where((r) => r['m'] == 'Cash'), (r) => n0(r['amtN']));
      if (c > 0) {
        final w = cashLimitNote(db, party, str(f['date']), c, 'pay');
        if (w.isNotEmpty) notify(w, 'info');
      }
      setState(() {
        f = {..._blank(), 'party': party, 'date': f['date']};
        sh = false;
        _lastLim = '';
      });
      widget.saved?.call();
      widget.done?.call();
    }

    final againstOpts = [
      ['ACC', 'On account (advance)'],
      ...BILL_KEYS.where((b) => ob(b) > 0.005).map((b) => ['OB:$b', 'Opening balance – ${BILLS[b]} account · due ${money(ob(b))}']),
      ...open.map((i) => ['I:${i['no']}', '${i['no']}${truthy(i['billNo']) ? ' (bill ${i['billNo']})' : ''} · due ${money(i['bal'])}']),
    ];
    final bTot = party.isNotEmpty ? bal(db, 'P:$party') : 0.0;
    final bGst = party.isNotEmpty ? bal(db, 'P:$party', 'GST') : 0.0;
    final bCash = party.isNotEmpty ? bal(db, 'P:$party', 'CASH') : 0.0;
    String balTag(double b) => b < -0.005 ? 'payable ${money(-b)}' : b > 0.005 ? 'receivable ${money(b)}' : '₹0.00';
    final acctOpts = billOpts(ACCT).map((x) {
      if (party.isEmpty) return x;
      final b = x[0] == 'GST' ? bGst : bCash;
      return [x[0], '${x[1]} · ${balTag(b)}'];
    }).toList();
    final partyHint = party.isEmpty
        ? null
        : '${bTot > 0.005 ? 'Receivable ${money(bTot)}' : 'Payable now ${money((-bTot).clamp(0.0, double.infinity))}'} · GST ${balTag(bGst)}${Api.gstOnly ? '' : ' · STP ${balTag(bCash)}'}'; // round 92
    final totalOpenInv = r2(sum(open, (i) => n0(i['bal'])));

    // round 103 (desktop): one save only; Cancel (button / keyboard) closes the form, or clears it when it is on a page
    void save() => saveOnce(this, saveNow);
    void cancel() => widget.done != null ? widget.done!() : setState(() {
          f = _blank();
          sh = false;
        });

    return EntryKeys(onSave: save, onCancel: cancel, startOnSave: widget.startOnSave, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Grid(cols: against == 'ACC' ? 4 : 3, children: [
        PartyBox(
            l: 'Supplier',
            req: true,
            title: 'Select supplier',
            prefer: 'Supplier',
            v: party,
            c: (v) {
              final sd2 = v.isNotEmpty ? supplierDues(db, v) : <String, dynamic>{'inv': <String, double>{}, 'ob': <String, double>{}};
              final inv2 = sd2['inv'] as Map<String, double>;
              final ob2 = sd2['ob'] as Map<String, double>;
              final open2 = v.isNotEmpty
                  ? (PI.where((i) => eqId(i['sup'], v) && (inv2[str(i['no'])] ?? 0) > 0.005).toList()
                    ..sort((a, b) => str(a['date']).compareTo(str(b['date']))))
                  : <M>[];
              final defAgainst = open2.isNotEmpty
                  ? 'I:${open2.first['no']}'
                  : (ob2['GST'] ?? 0) > 0.005
                      ? 'OB:GST'
                      : (ob2['CASH'] ?? 0) > 0.005
                          ? 'OB:CASH'
                          : 'ACC';
              // round 142: editing an entry (Approvals › Edit, a waiting request) – a new supplier changes the supplier
              // only: the payment method / bank, the amount, the account, the date and the note stay as they are. The
              // Against stays too while it is valid for the new supplier (on account, or an opening balance / bill of
              // theirs); a bill of the old supplier cannot stay, so it goes to the new supplier's first one.
              final agOk = against == 'ACC' ||
                  (against.startsWith('OB:') && (ob2[against.substring(3)] ?? 0) > 0.005) ||
                  (against.startsWith('I:') && open2.any((i) => 'I:${i['no']}' == against));
              setState(() {
                // round 153: the supplier's default account (Account Name) – it can still be changed
                // round 169: no Account Name → no account picked; the user picks one
                final defBill = v.isNotEmpty ? partyDefaultAcct(db, v) : str(f['bill']);
                if (editing) {
                  f = {...f, 'party': v, 'against': agOk ? against : defAgainst, 'bill': defBill};
                } else {
                  f = {...f, 'party': v, 'against': defAgainst, 'bill': defBill, 'rows': <M>[{'m': '', 'amt': ''}]};
                  _lastLim = ''; // round 105: fill the bill's due at once
                }
              });
            },
            hint: partyHint),
        Fld(
            l: 'Against',
            req: true,
            ns: true,
            v: against,
            c: (v) => setState(() {
                  // round 142: editing an entry – the payment rows (method, bank, amount) stay as they are
                  if (editing) {
                    f = {...f, 'against': v};
                  } else {
                    f = {...f, 'against': v, 'rows': <M>[{'m': '', 'amt': ''}]};
                    _lastLim = ''; // round 105: the amount follows the bill picked
                  }
                }),
            o: againstOpts,
            hint: lim != null
                ? 'Against amount: ${money(lim)}'
                : party.isNotEmpty && open.isEmpty
                    ? 'No unpaid purchase invoices'
                    : party.isNotEmpty
                        ? '${open.length} unpaid invoice(s) · total ${money(totalOpenInv)}'
                        : 'Pick the purchase invoice this payment is for'),
        if (against == 'ACC')
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Fld(key: const ValueKey('payAccount'), l: 'Account', req: true, ns: true, v: f['bill'], c: (v) => setState(() => f['bill'] = v), o: acctOpts),
            // round 153: ₹0.00 on the account picked while the other one has a balance → a warning (saving is allowed)
            ?zeroAcctWarn(party, str(f['bill']), (b) => b == 'GST' ? bGst : bCash),
          ]),
        Fld(l: 'Date', t: 'date', minDate: Api.entryMinDate, req: true, v: f['date'], c: (v) => setState(() => f['date'] = v)),
      ]),
      const SizedBox(height: 6),
      for (var i = 0; i < rows.length; i++)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
          decoration: BoxDecoration(color: C.hd, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(10)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
                padding: const EdgeInsets.only(top: 30, right: 10),
                child: CircleAvatar(radius: 11, backgroundColor: C.acSoft, child: Text('${i + 1}', style: ts(size: 11, w: FontWeight.w700, color: C.acTx)))),
            Expanded(
              child: Grid(cols: 2, children: [
                Fld(
                    l: i > 0 ? 'Another payment method' : 'Payment method', height: Z.hPay,
                    req: true,
                    ns: true,
                    v: rows[i]['m'],
                    c: (v) => setRow(i, 'm', v),
                    o: opts.where((o) => o[0] == rows[i]['m'] || !used.contains(str(o[0]))).toList(),
                    hint: rows[i]['k'] == 'cash'
                        ? 'STP: ${money(bal(db, 'Cash'))}'
                        : rows[i]['k'] == 'bank'
                            ? 'Available: ${money(availToPay(db, str(rows[i]['m'])))}'
                            : rows[i]['k'] == 'advance'
                                ? 'Advance available: ${money(advOf(rows[i]['m']))}'
                                : null),
                Fld(
                        l: 'Amount (₹)',
                        height: Z.hPay,
                        req: true,
                        t: 'number',
                        v: fRows[i]['amt'] ?? '',
                        c: (v) => setRow(i, 'amt', v),
                        ph: n0(rows[i]['amtN']) > 0 ? numStr(rows[i]['amtN']) : '0.00',
                        hint: fRows[i]['auto'] == true && str(fRows[i]['amt']).isNotEmpty ? 'Filled in for you · change it if needed' : null,
                        e: i == rows.length - 1 ? amtE : ''),
              ]),
            ),
            if (i > 0)
              Padding(
                  padding: const EdgeInsets.only(top: 28, left: 8),
                  child: Btn.bad('', icon: 'Trash', tip: 'Remove this payment', onTap: () => setState(() => f['rows'] = [...fRows]..removeAt(i)))),
          ]),
        ),
      Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (remaining != null) Text.rich(TextSpan(children: [TextSpan(text: 'Remaining amount: ', style: ts(color: C.mu)), TextSpan(text: money(remaining), style: ts(w: FontWeight.w700, color: remaining > 0.005 ? C.bad : C.ok))])),
        if (canAdd) Btn('Add another payment', icon: 'Plus', onTap: addRow),
        if (rows.length > 1) Text('Total: ${money(a)}${remaining != null && remaining > 0.005 ? ' · still due ${money(remaining)}' : ''}', style: ts(color: C.mu)),
      ]),
      const SizedBox(height: 6),
      Grid(cols: 2, children: [
        if (rows.any((r) => r['k'] == 'cheque')) Fld(l: 'Cheque no', v: f['chq'], c: (v) => setState(() => f['chq'] = v), ph: 'If paid by cheque'),
        Fld(l: 'Note (optional)', v: f['note'], c: (v) => setState(() => f['note'] = v), ph: 'UTR no, remarks'),
      ]),
      const SizedBox(height: 10),
      PinnedFoot(child: Wrap(spacing: 8, runSpacing: 8, children: [
        if (lim != null)
          Btn('Fill full due', icon: 'Wand', onTap: () => setState(() {
                if (fRows.length == 1 && str(fRows[0]['m']).isNotEmpty) f['rows'] = [{...fRows[0], 'amt': numStr(lim), 'auto': false}];
              })),
        if (desktopApp) EntryBtn.cancel(child: Btn('Cancel', onTap: cancel)),
        EntryBtn.save(child: Btn.primary('Save payment', icon: 'Save', onTap: save)),
      ])),
    ]));
  }
}

/// Payment page
class SupplierPaymentsPage extends StatefulWidget {
  final PageArgs a;
  const SupplierPaymentsPage(this.a, {super.key});
  @override
  State<SupplierPaymentsPage> createState() => _SupplierPaymentsPageState();
}

class _SupplierPaymentsPageState extends State<SupplierPaymentsPage> with Refetch {
  late M fl = _flInit(widget.a.nav);
  String q = '', _fk = '';
  int page = 1, reload = 0;
  bool busy = true /* skeleton until the first load */;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1};

  void _refetch() async {
    await DataLayer.whenSaved();
    setS(() => reload++);
  }

  Future<void> _del(M v) async {
    if (!await store.need(parties: [_payParty(v)])) return; // round 119
    if (!await askConfirm('Delete payment ${v['vno']} of ${money(v['amt'])}?${v['against'] == 'INV' ? ' Invoice ${v['ref']} will show this amount as due again.' : ''}')) return;
    try {
      if (truthy(v['id'])) await Api.vouchers.trash(str(v['id']));
      store.upSlice((d) => d['vouchers'] = vouchersOf(d).where((x) => x['id'] != v['id']).toList());
      notify('Done – payment ${v['vno']} deleted');
      _refetch();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not delete payment');
    }
  }

  @override
  Widget build(BuildContext context) {
    final db = store.db!;
    final fk = jsonOf([fl, q]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
      // round 44: the old list's page count goes too – the phone's "load more" must not ask for page 2 of the new
      // tab before its page 1 has come (that answer was then dropped and the list stayed empty)
      data = {...data, 'page': 1, 'pages': 1};
    }
    page = keepPage(page);
    final key = jsonOf([page, fk, reload]);
    want('list', key, () async {
      setS(() => busy = true);
      try {
        // round 178: after an edit the payments already shown load again in place (the list keeps its place)
        final k = await pageKeeping(data, page, 10, (p, s) => Api.vouchers.list({
          'type': 'Payment',
          'page': p,
          'pageSize': s,
          if (truthy(fl['from'])) 'from': fl['from'],
          if (truthy(fl['to'])) 'to': fl['to'],
          if (truthy(fl['party'])) 'account': 'P:${fl['party']}',
          if (q.isNotEmpty) 'search': q,
        }));
        if (still('list', key)) setS(() => data = k.into(data));
      } finally {
        if (still('list', key)) setS(() => busy = false);
      }
    });
    final sups = partiesOf(db).where((p) => p['type'] == 'Supplier').toList();
    final PI = purchaseInvoices(db).where((i) => !truthy(i['pend'])).toList();
    final list = maps(data['rows']);
    final pg = n0(data['page']).toInt().clamp(1, 1 << 30);
    final et = EntryTabs.of(context), f = ListFilter.of(fl, q: q);
    final other = et?.body(f);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // round 47: row 1 Filter · period · Share · PDF; row 2 Search · New; row 3 the tabs
      // round 65: two rows on the desktop app
      ...listTop(
        context,
        filter: FilterBar(v: fl, c: (v) => setState(() => fl = v), parties: sups, filterFirst: true, children: [
          shareBtn(() => _pdf(share: true)),
          pdfBtn(_pdf),
        ]),
        search: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search voucher / supplier / invoice / cheque no', maxWidth: 1000),
        newLabel: 'New payment',
        onNew: () async {
          {
            await openModal(
            (ctx) => PaymentForm(done: () {
                  _refetch();
                  Navigator.of(ctx).pop();
                }),
            title: 'New payment',
            maxWidth: 760);
          }
        },
      ),
      if (et != null) et.bar(approved: n0(data['total']).toInt(), f: f),
      if (other != null) other else ...[
      if (et != null) et.pendingOnAll(f),
      // round 46: no cards above the payments (removed on request)
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Tbl(
            loading: busy,
            empty: 'No payments found',
            h: const ['S No', 'Date', 'Voucher', 'Supplier', 'Against invoice', 'Particulars', 'Mode', 'Amount', ''],
            onRow: (i) => openDetail('payment', list[i]), // round 18
            rows: [
              for (var i = 0; i < list.length; i++)
                () {
                  final v = list[i];
                  final iInv = v['against'] != 'INV'
                      ? null
                      : store.full
                      ? PI.where((z) => z['no'] == v['ref']).firstOrNull
                      : {'billNo': v['invBillNo']}; // round 117: sent by the server with the row
                  return [
                    sno(i, pg, n0(data['pageSize'] ?? 10).toInt()),
                    fmtD(v['date']),
                    Text(str(v['vno']).ifEmpty('–'), style: ts(w: FontWeight.w600)),
                    pname(db, str(v['dr']).length > 2 ? str(v['dr']).substring(2) : ''),
                    iInv != null ? Text('${v['ref']}${truthy(iInv['billNo']) ? ' · bill ${iInv['billNo']}' : ''}', style: ts(color: C.acTx)) : Text(supAgainst(v), style: ts(color: C.mu)),
                    cut(str(v['nar']).ifEmpty('–'), 220),
                    acc(db, v['cr']) + (truthy(v['chq']) ? ' · chq ${v['chq']}' : ''),
                    money(v['amt']),
                    Wrap(spacing: 6, runSpacing: 4, children: [
                      detailBtn('payment', v), // round 14
                      Btn('Voucher', icon: 'Printer', sm: true, onTap: () => openPayView(v)),
                      Btn('Share', icon: 'Share2', sm: true, tip: 'Share as PDF', onTap: () async {
                        if (await store.need(parties: [_payParty(v)])) shareDoc(() => openPayView(v));
                      }),
                      if (canMod(ctl.me, 'payment', 'e'))
                        Btn('Edit', icon: 'Pencil', sm: true, onTap: () async {
                          if (!await store.need(parties: [_payParty(v)])) return; // round 119
                          await openModal((ctx) => _EditPay(v: v), title: 'Edit payment ${str(v['vno'])}'.trim(), maxWidth: 620);
                          _refetch();
                        }),
                      if (canMod(ctl.me, 'payment', 'd')) Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => _del(v)),
                    ]),
                  ];
                }(),
            ],
            foot: ['', '', '', '', '', '', 'Total', money(sum(list, (v) => n0(v['amt']))), ''],
          ),
          Pager(page: pg, pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p), noLen: true),
        ]),
      ),
      ],
    ]);
  }

  /// round 47: PDF / Share of every payment that matches the filters and the tab on screen
  Future<void> _pdf({bool share = false}) async {
    final db = store.db!, et = EntryTabs.of(context), f = ListFilter.of(fl, q: q);
    final tab = et?.tab ?? 'approved';
    var rows = <M>[];
    try {
      if (tab == 'approved' || tab == 'all') {
        rows = await fetchAll(Api.vouchers.list, {
          'type': 'Payment',
          if (truthy(fl['from'])) 'from': fl['from'],
          if (truthy(fl['to'])) 'to': fl['to'],
          if (truthy(fl['party'])) 'account': 'P:${fl['party']}',
          if (q.isNotEmpty) 'search': q,
        });
      }
    } catch (e) {
      return notify(e is ApiError ? e.message : 'Could not load the payments');
    }
    String sup(M v) => pname(db, str(v['dr']).length > 2 ? str(v['dr']).substring(2) : '');
    if (et == null || tab == 'approved') {
      return listPdf('Supplier payments', f.lines(db, tab: 'Approved'), const ['Date', 'Voucher', 'Supplier', 'Against', 'Mode', 'Cheque no', 'Amount'],
          [for (final v in rows) [str(v['date']), str(v['vno']), sup(v), supAgainst(v), acc(db, v['cr']), str(v['chq']), n0(v['amt'])]],
          share: share);
    }
    final (h, out) = et.pdf(f, approved: [for (final v in rows) [str(v['date']), str(v['vno']), sup(v), n0(v['amt'])]]);
    await listPdf('Supplier payments · ${et.tabName}', f.lines(db), h, out, share: share);
  }
}

class _EditPay extends StatefulWidget {
  final M v;
  const _EditPay({required this.v});
  @override
  State<_EditPay> createState() => _EditPayState();
}

class _EditPayState extends State<_EditPay> {
  M get db => store.db!;
  M get v => widget.v;
  late M f = {'date': v['date'], 'amt': numStr(v['amt']), 'bill': str(v['bill']).ifEmpty('GST'), 'mode': str(v['cr']), 'chq': str(v['chq']), 'note': str(v['nar'])};
  void set(String k, String x) => setState(() => f[k] = x);
  @override
  Widget build(BuildContext context) {
    final inv = v['against'] == 'INV' ? purchaseInvoices(db).where((i) => i['no'] == v['ref']).firstOrNull : null;
    // round 48: the Account (GST / Cash) can be changed, as on Edit receipt. A payment against a purchase invoice keeps
    // the invoice's account; an opening-balance payment is checked against the opening balance of the account picked.
    final sameBill = str(f['bill']) == str(v['bill']).ifEmpty('GST');
    final double? lim = inv != null
        ? r2(n0(inv['bal']) + n0(v['amt']))
        : v['against'] == 'OB'
        ? r2(obDue(db, str(v['dr']).substring(2), str(f['bill'])) + (sameBill ? n0(v['amt']) : 0))
        : null;
    void save() {
      final a = r2(n0(f['amt']));
      if (!(a > 0)) return notify('Enter a valid amount');
      if (str(f['date']).isEmpty) return notify('Select the date');
      final nv = <String, dynamic>{...v, 'date': f['date'], 'amt': a, 'bill': inv != null ? v['bill'] : f['bill'], 'cr': f['mode'], 'nar': f['note']};
      if (str(f['chq']).trim().isNotEmpty) {
        nv['chq'] = str(f['chq']).trim();
      } else {
        nv.remove('chq');
      }
      final err = tryOn(db, (t) {
        t['vouchers'] = vouchersOf(t).where((z) => z['id'] != v['id']).toList();
        return supCheck(t, nv);
      });
      if (err.isNotEmpty) return notify(err);
      store.upSlice((d) => d['vouchers'] = vouchersOf(d).map((z) => z['id'] == v['id'] ? nv : z).toList());
      notify('Saved changes to ${v['vno']}');
      Navigator.of(context).pop();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Totals([
        ['Supplier', pname(db, str(v['dr']).substring(2))],
        ['Against', supAgainst({...v, 'bill': inv != null ? v['bill'] : f['bill']})],
        if (lim != null) ['Maximum allowed', money(lim)],
      ]),
      Grid(cols: 2, children: [
        Fld(l: 'Date', t: 'date', minDate: Api.entryMinDate, req: true, v: f['date'], c: (x) => set('date', x)),
        Fld(
            l: 'Amount (₹)',
            height: Z.hPay,
            t: 'number',
            req: true,
            e: vAmt(f['amt'], req: true).ifEmpty(lim != null && n0(f['amt']) > lim + 0.005 ? 'Cannot be more than ${money(lim)}' : ''),
            v: f['amt'],
            c: (x) => set('amt', x)),
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Fld(
              l: 'Account',
              ns: true,
              dis: inv != null,
              v: f['bill'],
              c: (x) => set('bill', x),
              o: billOpts(ACCT, str(f['bill'])),
              hint: inv != null ? 'Same as purchase invoice ${inv['no']}' : null),
          // round 153: ₹0.00 on the account picked while the other one has a balance → a warning only
          if (inv == null && str(v['dr']).startsWith('P:')) ?zeroAcctWarn(str(v['dr']).substring(2), str(f['bill']), (b) => bal(db, str(v['dr']), b)),
        ]),
        Fld(l: 'Paid from', height: Z.hPay, ns: true, v: f['mode'], c: (x) => set('mode', x), o: payFrom(db)),
        Fld(l: 'Cheque no', v: f['chq'], c: (x) => set('chq', x)),
        Fld(l: 'Note (optional)', v: f['note'], c: (x) => set('note', x)),
      ]),
      const SizedBox(height: 10),
      PinnedFoot(child: Align(alignment: Alignment.centerLeft, child: Btn.primary('Save changes', icon: 'Save', onTap: save))),
    ]);
  }
}

Future<void> openPayView(M v) async {
  if (!await store.need(parties: [_payParty(v)])) return; // round 119
  final db = store.db!;
  final p = partiesOf(db).where((z) => 'P:${z['id']}' == v['dr']).firstOrNull ?? {};
  final inv = v['against'] == 'INV' ? purchaseInvoices(db).where((i) => i['no'] == v['ref']).firstOrNull : null;
  return openVoucherPrint(
    name: str(v['vno']),
    title: 'PAYMENT VOUCHER',
    tag: 'SUPPLIER PAYMENT',
    meta: [
      ['Voucher No', str(v['vno'])],
      ['Date', fmtD(v['date'])],
      ['Paid from', acc(db, v['cr']) + (truthy(v['chq']) ? ' · cheque ${v['chq']}' : '')],
    ],
    partyLbl: 'Paid to',
    partyLines: [str(p['name']), str(p['company']), str(p['address']), if (truthy(p['gst'])) 'GSTIN: ${p['gst']}'],
    sideLbl: 'Against',
    sideLines: [supAgainst(v), str(v['nar'])],
    head: inv != null ? ['Purchase invoice', 'Supplier bill', 'Date', 'Invoice total', 'Total paid', 'Balance'] : null,
    rows: [
      if (inv != null) [str(inv['no']), str(inv['billNo']).ifEmpty('–'), fmtD(inv['date']), money(inv['total']), money(n0(inv['paid'])), money(inv['bal'])],
    ],
    amount: n0(v['amt']),
    sign: "Receiver's signature",
  );
}


