// Port of transfers.jsx (Transfer: Contra between your own Cash / bank / OD / UPI accounts) and generalEntry.jsx
// (General Entry: one party paid another party on your behalf; posts Dr To party / Cr From party in the GST or Cash account).
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/insert_vch.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/search.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../app/ctl.dart';
import 'common.dart';
import 'party_picker.dart' show PartyBox;
import 'details.dart';
import 'books.dart' as books show catsOf;
import 'books.dart' show addCategory;

bool _isDeposit(M v) => v['cr'] == 'Cheque' || v['dr'] == 'Cheque';
String _err(Object e, String d) => e is ApiError ? e.message : d;

// ───────────────────────── Transfer ─────────────────────────
class TransferForm extends StatefulWidget {
  final M? init;
  final VoidCallback? onSaved, onCancel;
  final String cat; // round 39: the category picked on the page
  const TransferForm({super.key, this.init, this.onSaved, this.onCancel, this.cat = ''});
  @override
  State<TransferForm> createState() => _TransferFormState();
}

class _TransferFormState extends State<TransferForm> {
  M get db => store.db!;
  M? get init => widget.init;
  late M f = init != null
      ? {'date': init!['date'], 'from': str(init!['cr']), 'to': str(init!['dr']), 'amt': str(init!['amt']), 'nar': str(init!['nar']), 'cat': str(init!['cat']) == 'Transfer' ? '' : str(init!['cat'])}
      : {'date': InsertVch.take() ?? today(), 'from': '', 'to': '', 'amt': '', 'nar': '', 'cat': widget.cat}; // round 139: Alt + I
  bool tried = false, busy = false;
  void set(String k, String v) => setState(() => f[k] = v);

  M get errs => {
        'date': str(f['date']).isEmpty ? 'Date is missing' : '',
        'from': str(f['from']).isEmpty ? 'From account is missing' : '',
        'to': str(f['to']).isEmpty
            ? 'To account is missing'
            : f['to'] == f['from']
                ? 'Pick an account different from the From account'
                : '',
        'amt': !(n0(f['amt']) > 0) ? 'Amount is missing' : '',
      };

  Future<void> save() async {
    if (busy) return;
    setState(() => tried = true);
    final first = errs.values.map(str).firstWhere((e) => e.isNotEmpty, orElse: () => '');
    if (first.isNotEmpty) return notify(first);
    // round 120: the entry being edited must be on the phone to be left out of the balance it is checked against
    if (truthy(init?['id'])) await store.need(ids: [init!['id']]);
    final dbx = init != null ? {...db, 'vouchers': maps(db['vouchers']).where((v) => v['id'] != init!['id']).toList()} : db;
    final balErr = checkPayBalance(dbx, str(f['from']), n0(f['amt']));
    if (balErr.isNotEmpty) return notify(balErr);
    final body = {'date': f['date'], 'type': 'Contra', 'dr': f['to'], 'cr': f['from'], 'amt': r2(n0(f['amt'])), 'nar': str(f['nar']).trim().ifEmpty('Transfer'), 'cat': str(f['cat']).ifEmpty('Transfer')};
    setState(() => busy = true);
    try {
      // round 46: [init] without an id is a request from the Pending tab being edited: it is saved as a new entry
      final upd = truthy(init?['id']);
      if (upd) {
        await Api.vouchers.update(str(init!['id']), body);
      } else {
        await Api.vouchers.create(body);
      }
      notify('${upd ? 'Updated' : 'Saved'} transfer of ${money(n0(f['amt']))} from ${acc(db, f['from'])} to ${acc(db, f['to'])}', 'ok');
      if (init == null) f = {'date': f['date'], 'from': '', 'to': '', 'amt': '', 'nar': '', 'cat': f['cat']};
      tried = false;
      widget.onSaved?.call();
    } catch (e) {
      notify(_err(e, 'Could not save the transfer'));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // round 91: in GST only view the STP account is not offered
    final opts = moneyAccts(db).where((a) => !(Api.gstOnly && a == 'Cash')).map((a) => [a, accOpt(db, a)]).toList();
    final fromOpts = [
      if (!Api.gstOnly) ['Cash', acc(db, 'Cash'), 'available ${money(availToPay(db, 'Cash'))}'],
      ...banksThatCanPay(db, f['amt'], init?['cr']).map((b) => [str(b['id']), acc(db, b['id']), 'available ${money(availToPay(db, str(b['id'])))}']),
    ];
    final avail = str(f['from']).isNotEmpty ? r2(availToPay(db, str(f['from'])) + (truthy(init?['id']) && init!['cr'] == f['from'] ? n0(init!['amt']) : 0)) : null;
    String e(String k) => tried ? str(errs[k]) : '';
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyS, control: true): save},
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Grid(cols: 2, children: [
          Fld(l: 'Date', t: 'date', minDate: Api.entryMinDate, req: true, v: f['date'], c: (v) => set('date', v), e: e('date')),
          Fld(l: 'Amount (₹)', t: 'number', req: true, v: f['amt'], c: (v) => set('amt', v), e: e('amt')),
          Fld(
              l: 'From account (paying)',
              req: true,
              v: f['from'],
              c: (v) => set('from', v),
              o: fromOpts,
              ph: 'Select account…',
              e: e('from'),
              hint: avail != null ? 'Available: ${money(avail)}' : null),
          Fld(l: 'To account (receiving)', req: true, v: f['to'], c: (v) => set('to', v), o: opts.where((o) => o[0] != f['from']).toList(), ph: 'Select account…', e: e('to')),
        ]),
        // round 41: no Category on a transfer (an old transfer keeps the category it was saved with)
        Fld(l: 'Note (optional)', v: f['nar'], c: (v) => set('nar', v), ph: 'e.g. STP deposited in HDFC'),
        const SizedBox(height: 8),
        PinnedFoot(child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
          if (!isPhone(context)) Text('Ctrl + S = save', style: ts(size: 12, color: C.mu)),
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (widget.onCancel != null) ...[Btn('Cancel', onTap: widget.onCancel), const SizedBox(width: 8)],
            Btn.primary(truthy(init?['id']) ? 'Update transfer' : 'Save transfer', icon: 'Save', onTap: busy ? null : save),
          ]),
        ])),
      ]),
    );
  }
}

class TransfersPage extends StatefulWidget {
  final PageArgs a;
  const TransfersPage(this.a, {super.key});
  @override
  State<TransfersPage> createState() => _TransfersPageState();
}

class _TransfersPageState extends State<TransfersPage> with Refetch {
  M? get nav => widget.a.nav;
  M get db => store.db!;
  late String tab = nav?['back'] != null || nav?['tab'] == 'list' ? 'list' : 'add';
  M fl = {'from': '', 'to': ''}; // round 95: Transfer opens on All time (was This month)
  String q = '', ac = '', _fk = '';
  int page = 1, reload = 0;
  bool busy = true /* skeleton until the first load */;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1, 'summary': {}};

  void saved() {
    setState(() => reload++);
    store.up();
  }

  Future<void> del(M v) async {
    if (!await askConfirm('Delete this transfer of ${money(v['amt'])} from ${acc(db, v['cr'])} to ${acc(db, v['dr'])}?')) return;
    try {
      await Api.vouchers.trash(str(v['id']));
      saved();
      notify('Transfer deleted', 'ok');
    } catch (e) {
      notify(_err(e, 'Could not delete the transfer'));
    }
  }

  void edit(M v) => openModal((ctx) => TransferForm(init: v, onSaved: () {
            Navigator.of(ctx).pop();
            saved();
          }, onCancel: () => Navigator.of(ctx).pop()), title: 'Edit transfer', maxWidth: 640);

  @override
  Widget build(BuildContext context) {
    final fk = jsonOf([fl, q, ac]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
      // round 44: the old list's page count goes too – the phone's "load more" must not ask for page 2 of the new
      // tab before its page 1 has come (that answer was then dropped and the list stayed empty)
      data = {...data, 'page': 1, 'pages': 1};
    }
    page = keepPage(page);
    final key = jsonOf([fk, page, reload]);
    if (tab == 'list') {
      want('list', key, () async {
        setS(() => busy = true);
        try {
          // round 178: after an edit the transfers already shown load again in place (the list keeps its place)
          final k = await pageKeeping(data, page, 10, (p, s) => Api.vouchers.list({
            'type': 'Contra',
            'page': p,
            'pageSize': s,
            if (truthy(fl['from'])) 'from': fl['from'],
            if (truthy(fl['to'])) 'to': fl['to'],
            if (q.isNotEmpty) 'search': q,
            if (ac.isNotEmpty) 'account': ac,
          }));
          if (still('list', key)) setS(() => data = k.into(data));
        } finally {
          if (still('list', key)) setS(() => busy = false);
        }
      });
    }
    final rows = maps(data['rows']);
    final sm = asMap(data['summary']);
    final tot = sm['totalAmount'] != null ? n0(sm['totalAmount']) : sum(rows, (v) => n0(v['amt']));
    final recent = maps(db['vouchers']).where((v) => v['type'] == 'Contra').toList()..sort((a, b) => str(b['date']).compareTo(str(a['date'])));
    final pg = n0(data['page']).toInt().clamp(1, 1 << 30);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(
          alignment: Alignment.centerLeft,
          child: TabsBar(v: tab, c: (v) => setState(() => tab = v), o: const [
            ['add', 'Add transfer', 'Plus'],
            ['list', 'Transfer list', 'List']
          ])),
      const SizedBox(height: 12),
      if (tab == 'add')
        CardGrid(cols: 2, minW: 340, children: [
          AppCard(title: 'New transfer', ic: 'Repeat', child: TransferForm(onSaved: saved)),
          AppCard(
            title: 'Balances',
            ic: 'Landmark',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Tbl(h: const ['Account', 'Balance', 'Can pay'], rows: moneyAccts(db).map((a) => [acc(db, a), money(bal(db, a)), money(availToPay(db, a))]).toList(), onRow: (i) => ctl.go('Ledger', {'acct': moneyAccts(db)[i]})),
              const SizedBox(height: 6),
              Text('"Can pay" includes the sanctioned limit of an OD account.', style: ts(size: Z.fsXs, color: C.mu)),
              if (recent.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('Recent transfers', style: ts(w: FontWeight.w700)),
                const SizedBox(height: 6),
                Tbl(h: const ['Date', 'From', 'To', 'Amount'], rows: recent.take(5).map((v) => [str(v['date']), acc(db, v['cr']), acc(db, v['dr']), money(v['amt'])]).toList(), onRow: (i) => openDetail('entry', recent[i])),
              ],
            ]),
          ),
        ]),
      if (tab == 'list') ...[
        FilterBar(v: fl, c: (v) => setState(() => fl = v)),
        CardGrid(cols: 3, children: [
          Stat(ic: 'Repeat', k: 'Total transferred', v: money(tot), sub: truthy(fl['from']) || truthy(fl['to']) ? 'In selected period' : 'All time', on: () => openFilteredVouchers('Transfers', 'Contra', fl, 'ALL', q, extra: {if (ac.isNotEmpty) 'account': ac})),
          Stat(ic: 'Receipt', k: 'Entries', v: '${n0(data['total']).toInt()}', on: () => openFilteredVouchers('Transfer entries', 'Contra', fl, 'ALL', q, extra: {if (ac.isNotEmpty) 'account': ac})),
          Stat(
              ic: 'Landmark',
              k: 'Accounts',
              v: '${moneyAccts(db).length}',
              sub: 'STP, bank, OD & UPI',
              on: () => openListPage('STP, bank, OD & UPI accounts',
                  sub: 'Tap an account to open its ledger',
                  h: const ['Account', 'Balance', 'Can pay'],
                  rows: moneyAccts(db).map((a) => [acc(db, a), money(bal(db, a)), money(availToPay(db, a))]).toList(),
                  taps: [for (final a in moneyAccts(db)) () => ctl.go('Ledger', {'acct': a})],
                  closeFirst: true)),
        ]),
        const SizedBox(height: 14),
        AppCard(
          title: 'Transfer register',
          action: Btn('Export PDF',
              icon: 'Download',
              onTap: () => csv('transfers-${str(fl['from']).ifEmpty('all')}-${str(fl['to']).ifEmpty('all')}', ['Date', 'From', 'To', 'Note', 'Amount'],
                  rows.map((v) => [v['date'], acc(db, v['cr']), acc(db, v['dr']), v['nar'], v['amt']]).toList())),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
              SizedBox(
                  width: isPhone(context) ? double.infinity : 220,
                  child: Fld(l: 'Account', ns: true, v: ac, c: (v) => setState(() => ac = v), o: [
                    ['', 'All accounts'],
                    ...moneyAccts(db).map((a) => [a, accOpt(db, a)])
                  ])),
              Padding(padding: const EdgeInsets.only(bottom: 4), child: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Note', maxWidth: 260)),
            ]),
            const SizedBox(height: 8),
            Tbl(
              loading: busy,
              empty: 'No transfers recorded',
              // round 38: tap a transfer (contra) to open its details
              onRow: (i) => openDetail('entry', {...rows[i], 'type': str(rows[i]['type']).ifEmpty('Contra')}),
              h: const ['S No', 'Date', 'From', 'To', 'Note', 'Amount', ''],
              rows: [
                for (var i = 0; i < rows.length; i++)
                  [
                    sno(i, pg, n0(data['pageSize'] ?? 10).toInt()),
                    str(rows[i]['date']),
                    acc(db, rows[i]['cr']),
                    acc(db, rows[i]['dr']),
                    cut(str(rows[i]['nar']).ifEmpty('–'), 240),
                    money(rows[i]['amt']),
                    _isDeposit(rows[i])
                        ? Text('Cheque deposit', style: ts(size: 12, color: C.mu))
                        : Row(mainAxisSize: MainAxisSize.min, children: [
                            if (canMod(ctl.me, 'transfer', 'e')) ...[Btn('', icon: 'Pencil', sm: true, tip: 'Edit', onTap: () => edit(rows[i])), const SizedBox(width: 6)],
                            if (canMod(ctl.me, 'transfer', 'd')) Btn.bad('', icon: 'Trash', sm: true, tip: 'Delete', onTap: () => del(rows[i])),
                          ]),
                  ]
              ],
              foot: ['', '', '${n0(data['total']).toInt()} entries', '', '', money(tot), ''],
            ),
            Pager(page: pg, pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p), noLen: true),
          ]),
        ),
      ],
    ]);
  }
}

// ───────────────────────── General Entry ─────────────────────────
const GE_MODES = ['Cash', 'Bank transfer', 'UPI', 'Cheque', 'NEFT / RTGS', 'Adjustment', 'Other'];

/// round 64: what each Mode means on a General Entry. The Mode is a record of how the parties settled between
/// themselves; a General Entry never moves the shop's own Cash or Bank, whatever the Mode.
String geModeHint(String m) => switch (m) {
      'Adjustment' => 'Book adjustment only – no money moved. Only the ledgers below change.',
      'Cash' => 'The parties settled in cash between themselves. Your STP balance does not change.',
      '' => 'How the parties settled. Your STP and Bank do not change.',
      _ => 'Paid by $m between the parties. Your STP and Bank do not change.',
    };

/// round 64: the kinds of a To line – a party, an expense category or an income category
bool geHeadKind(dynamic k) => k == 'expense' || k == 'income';

/// round 68: a From line can be an expense category ({ 'kind': 'expense', 'head': category, 'amt' }) – the amount is
/// taken out of that expense (e.g. freight you paid, now charged to the To party), so the expense goes down and profit
/// goes UP. It can go only to a To party (the server posts Dr the To party / Cr Expense).
bool geFromIsExp(M x) => str(x['kind']) == 'expense' || (str(x['from']).isEmpty && str(x['head']).isNotEmpty);

/// round 68: a From line / a To line as text: "Sharma Traders", "Freight (expense)", "Commission (income)"
String geFromText(M db, M x) => geFromIsExp(x) ? '${str(x['head']).ifEmpty('Expense')} (expense)' : pname(db, x['from']);
String geLineText(M db, M l) => geHeadKind(l['kind']) ? '${str(l['head'])} (${l['kind']})' : pname(db, l['to']);

/// round 68: how the server pairs the From lines with the To lines (transfers.service pairUp): without a From expense in
/// order; with one, the From expenses go to the To parties first, then the From parties go to what is left.
/// Each pair is (From line index, To line index, amount).
List<(int, int, double)> gePairs(List<M> froms, List<M> lines) {
  final fl = [for (final x in froms) n0(x['amt'])], ll = [for (final l in lines) n0(l['amt'])];
  final out = <(int, int, double)>[];
  void pair(List<int> F, List<int> L) {
    var a = 0, b = 0;
    while (a < F.length && b < L.length) {
      if (fl[F[a]] <= 0.005) { a++; continue; }
      if (ll[L[b]] <= 0.005) { b++; continue; }
      final t = r2(fl[F[a]] < ll[L[b]] ? fl[F[a]] : ll[L[b]]);
      if (t > 0.005) out.add((F[a], L[b], t));
      fl[F[a]] = r2(fl[F[a]] - t);
      ll[L[b]] = r2(ll[L[b]] - t);
      if (fl[F[a]] <= 0.005) a++;
      if (ll[L[b]] <= 0.005) b++;
    }
  }

  final fe = [for (var i = 0; i < froms.length; i++) if (geFromIsExp(froms[i])) i];
  final all = [for (var i = 0; i < lines.length; i++) i];
  if (fe.isNotEmpty) pair(fe, [for (final i in all) if (!geHeadKind(lines[i]['kind'])) i]);
  pair([for (var i = 0; i < froms.length; i++) if (!geFromIsExp(froms[i])) i], all);
  return out;
}

/// round 68: what an entry does to profit: From expenses and To incomes add to it, To expenses take from it
({double fromExp, double toInc, double toExp, double net}) geProfit(List<M> froms, List<M> lines) {
  final fe = r2(sum(froms.where(geFromIsExp), (x) => n0(x['amt'])));
  final ti = r2(sum(lines.where((l) => l['kind'] == 'income'), (l) => n0(l['amt'])));
  final te = r2(sum(lines.where((l) => l['kind'] == 'expense'), (l) => n0(l['amt'])));
  return (fromExp: fe, toInc: ti, toExp: te, net: r2(fe + ti - te));
}
/// round 139: Alt + I in a ledger (Insert Voucher) – the picked entry's date for a new general entry
M? _insDate() {
  final d = InsertVch.take();
  return d == null ? null : {'date': d};
}

M _geBlank() => {'date': today(), 'from': '', 'to': '', 'amt': '', 'mode': 'Cash', 'ref': '', 'nar': ''};

/// receivable / payable of every party (same figures as Debtors & Creditors): { id: { recv: {t,g,c}, pay: {t,g,c} } }
/// round 116: only the parties asked for ([ids]) – it used to ask for every party (pageSize=100000)
Future<M> loadPartyBalances(Iterable<String> ids) async {
  final want = ids.where((x) => x.isNotEmpty).toSet();
  if (want.isEmpty) return {};
  final d = await Api.report('debtors-creditors', {'tab': 'all', 'ids': want.join(','), 'plain': 1, 'page': 1, 'pageSize': want.length * 2 + 2, '_fix': 1});
  final m = <String, dynamic>{};
  for (final r in maps(asMap(d)['rows'])) {
    final e = (m[str(r['id'])] ??= <String, dynamic>{}) as Map;
    e[str(r['side'])] = {'t': n0(r['total']), 'g': n0(r['g']), 'c': n0(r['c'])};
  }
  return m;
}

/// Round 60: one General Entry. On top, the From parties (one or more, each with its amount); under them, the To
/// parties and expenses (one or more, each with its amount). All the lines go in ONE entry (one GE number). The entry
/// is saved only when the From total and the To total are the same.
/// Each line is { 'k': key, 'kind': 'party' | 'expense', 'to': party id, 'head': category, 'amt': text }.
/// Round 68: each From line is { 'k', 'kind': 'party' | 'expense', 'from': party id, 'head': expense category, 'amt' }.
class GeneralEntryForm extends StatefulWidget {
  final M? init;
  final void Function(dynamic r)? onSaved;
  final VoidCallback? onCancel;
  final List<M>? devLines; // development only: lines filled on open (screenshots)
  final String cat; // round 39: the group picked on the page
  final String? devKind; // development only: open with an expense category line
  final String? devFrom, devAmt; // development only: the first From party and its amount (screenshots)
  final List<M>? devFroms; // development only (round 60): the From parties filled on open
  final bool devSave; // development only: press Save once on open (the "amount left" prompt)
  /// round 69: true = the older From / To form (the entries saved before round 69 open in it); a new entry and a
  /// Debit / Credit entry open the new Dr / Cr form (JournalEntryForm)
  final bool legacy;
  const GeneralEntryForm({super.key, this.init, this.onSaved, this.onCancel, this.devLines, this.cat = '', this.devKind, this.devFrom, this.devAmt, this.devFroms, this.devSave = false, this.legacy = false});
  bool get journal => !legacy && devLines == null && devFroms == null && devFrom == null && devKind == null && (init == null || init!['id'] == null || truthy(init!['journal']));
  @override
  State<GeneralEntryForm> createState() => _GeneralEntryFormState();
}

/// the lines of a saved entry / a request, in the round 50 form (old entries: their one To party or expense category)
List<M> geLinesOf(M? v) {
  if (v == null) return [];
  final ls = maps(v['lines']);
  if (ls.isNotEmpty) {
    return [
      for (final l in ls)
        geHeadKind(str(l['kind'])) || (str(l['to']).isEmpty && str(l['head']).isNotEmpty)
            ? {'kind': str(l['kind']) == 'income' ? 'income' : 'expense', 'to': '', 'head': str(l['head']), 'amt': numStr(n0(l['amt']))}
            : {'kind': 'party', 'to': str(l['to']), 'head': '', 'amt': numStr(n0(l['amt']))},
    ];
  }
  if (geHeadKind(str(v['kind'])) || (str(v['to']).isEmpty && str(v['head']).isNotEmpty)) {
    return [
      {'kind': str(v['kind']) == 'income' ? 'income' : 'expense', 'to': '', 'head': str(v['head']), 'amt': str(v['amt'] ?? '')},
    ];
  }
  if (str(v['to']).isEmpty && v['id'] == null) return [];
  return [
    {'kind': 'party', 'to': str(v['to']), 'head': '', 'amt': str(v['amt'] ?? '')},
  ];
}

/// round 60: the From parties of a saved entry / a request ({ 'from': id, 'amt': text }); an old entry has one
List<M> geFromsOf(M? v) {
  if (v == null) return [];
  // round 68: a From line can be an expense category
  final fs = maps(v['froms']).where((x) => str(x['from']).isNotEmpty || str(x['head']).isNotEmpty).toList();
  if (fs.isNotEmpty) {
    return [
      for (final x in fs)
        geFromIsExp(x) ? {'kind': 'expense', 'from': '', 'head': str(x['head']), 'amt': numStr(n0(x['amt']))} : {'kind': 'party', 'from': str(x['from']), 'head': '', 'amt': numStr(n0(x['amt']))},
    ];
  }
  if (str(v['from']).isEmpty) return [];
  final a = v['amt'] == null || str(v['amt']).isEmpty ? '' : numStr(n0(v['amt']));
  return [
    {'kind': 'party', 'from': str(v['from']), 'head': '', 'amt': a.isEmpty ? numStr(r2(sum(geLinesOf(v), (x) => n0(x['amt'])))) : a},
  ];
}

class _GeneralEntryFormState extends State<GeneralEntryForm> with Refetch {
  M get db => store.db!;
  M? get init => widget.init;
  late M f = init != null ? {..._geBlank(), ...init!} : {..._geBlank(), 'cat': widget.cat, ...?_insDate()}; // round 139: Alt + I
  M heads = {};
  int _k = 0;
  M _key(M l) => {...l, 'k': ++_k};

  /// round 60: the top section – the parties the amount comes from, each with its own amount
  late List<M> froms = _startFroms();
  List<M> _startFroms() {
    if (widget.devFroms != null) return [for (final x in widget.devFroms!) _key({'kind': geFromIsExp(x) ? 'expense' : 'party', 'from': str(x['from']), 'head': str(x['head']), 'amt': str(x['amt'])})];
    if (widget.devFrom != null) return [_key({'kind': 'party', 'from': widget.devFrom, 'head': '', 'amt': widget.devAmt ?? ''})];
    final l = geFromsOf(init).map(_key).toList();
    return l.isNotEmpty ? l : [_key({'kind': 'party', 'from': '', 'head': '', 'amt': ''})];
  }

  /// the bottom section – To parties, expense categories and income categories
  /// round 64: a new entry starts with no line: Add Party / Add Expense / Add Income open the line that is wanted
  late List<M> lines = _start();
  List<M> _start() {
    if (widget.devLines != null) {
      return [for (final l in widget.devLines!) _key({'kind': str(l['kind']).ifEmpty('party'), 'to': str(l['to']), 'head': str(l['head']), 'amt': str(l['amt'])})];
    }
    final l = geLinesOf(init).map(_key).toList();
    if (l.isNotEmpty) return l;
    return [
      if (widget.devKind == 'expense' || widget.devKind == 'income') _key({'kind': widget.devKind, 'to': '', 'head': '', 'amt': ''}),
    ];
  }

  List<int> _of(String kind) => [for (var i = 0; i < lines.length; i++) if (lines[i]['kind'] == kind) i];
  // round 68: the From party lines and the From expense lines
  List<int> _fOf(bool exp) => [for (var i = 0; i < froms.length; i++) if (geFromIsExp(froms[i]) == exp) i];
  double get fromTotal => r2(sum(froms, (x) => n0(x['amt'])));
  double get toTotal => r2(sum(lines, (l) => n0(l['amt'])));

  /// From total less To total: more than 0 = the bottom is short, less than 0 = the top is short
  double get diff => r2(fromTotal - toTotal);
  double get amt => fromTotal;
  Set<String> get fromIds => {...froms.where((x) => !geFromIsExp(x)).map((x) => str(x['from'])).where((x) => x.isNotEmpty)};
  Set<String> get toIds => {...lines.map((l) => str(l['to'])).where((x) => x.isNotEmpty)};

  void _clearTotals() {
    err['left'] = '';
    err['from'] = '';
    err['fx'] = '';
  }

  // a To / expense line: a party / category picked on a line with no amount gets what the bottom is short of
  void sl(int i, String k, String v) => setState(() {
        lines[i] = {...lines[i], k: v};
        if ((k == 'to' || k == 'head') && v.isNotEmpty && str(lines[i]['amt']).trim().isEmpty && diff > 0.005) lines[i] = {...lines[i], 'amt': numStr(diff)};
        err['l$i'] = '';
        _clearTotals();
      });

  // a From line: the same, the other way
  void sf(int i, String k, String v) => setState(() {
        froms[i] = {...froms[i], k: v};
        if ((k == 'from' || k == 'head') && v.isNotEmpty && str(froms[i]['amt']).trim().isEmpty && diff < -0.005) froms[i] = {...froms[i], 'amt': numStr(-diff)};
        if (k == 'from' && v.isNotEmpty) {
          // the same party is never on both sides
          for (var j = 0; j < lines.length; j++) {
            if (str(lines[j]['to']) == v) lines[j] = {...lines[j], 'to': ''};
          }
        }
        err['f$i'] = '';
        _clearTotals();
      });
  M err = {};
  M b = {};
  bool busy = false;
  void s(String k, String v) => setState(() {
        f[k] = v;
        err[k] = '';
      });
  String name(dynamic id) => str(maps(db['parties']).firstWhere((p) => p['id'] == id, orElse: () => {})['name']);
  bool get memo => init?['id'] != null && !truthy(init!['posted']);

  @override
  void initState() {
    super.initState();
    if (widget.devSave) Future.delayed(const Duration(milliseconds: 1500), () => mounted ? save() : null);
  }

  String? _sideHint(dynamic id, String side) {
    if (str(id).isEmpty) return null;
    final a = n0(asMap(asMap(b[str(id)])[side])['t']);
    return a > 0.005 ? (side == 'recv' ? 'To receive ' : 'To pay ') + money(a) : null;
  }

  String autoBill(dynamic id) {
    final r = asMap(asMap(b[str(id)])['recv']);
    return r.isNotEmpty && n0(r['g']) > n0(r['c']) ? 'GST' : 'CASH';
  }

  String get bill => str(f['bill']).ifEmpty(str(init?['bill']).ifEmpty(autoBill(froms.where((x) => !geFromIsExp(x)).firstOrNull?['from'] ?? '')));

  List<double>? after(dynamic id, String side, int sign, double a) {
    final x = asMap(asMap(b[str(id)])[side]);
    if (x.isEmpty || !(a > 0)) return null;
    final now = bill == 'GST' ? n0(x['g']) : n0(x['c']);
    return [now, (now + sign * a).clamp(0, double.infinity).toDouble()];
  }

  // a new To / expense line gets what the bottom is short of
  void addLine(String kind, [double? a]) => setState(() {
        final x = a ?? (diff > 0.005 ? diff : null);
        lines.add(_key({'kind': kind, 'to': '', 'head': '', 'amt': x != null && x > 0 ? numStr(x) : ''}));
        _clearTotals();
      });

  // a new From line (a party, or round 68: an expense category) gets what the top is short of
  void addFrom([double? a, String kind = 'party']) => setState(() {
        final x = a ?? (diff < -0.005 ? -diff : null);
        froms.add(_key({'kind': kind, 'from': '', 'head': '', 'amt': x != null && x > 0 ? numStr(x) : ''}));
        _clearTotals();
      });

  bool check() {
    final e = <String, dynamic>{};
    if (str(f['date']).isEmpty) e['date'] = 'Select the date';
    final seenF = <String>{}, fromHeads = <String>{};
    for (var i = 0; i < froms.length; i++) {
      final p = str(froms[i]['from']);
      if (geFromIsExp(froms[i])) {
        // round 68: a From expense line
        final h = str(froms[i]['head']);
        if (h.isEmpty) {
          e['f$i'] = 'Select the expense category';
        } else if (!fromHeads.add(h.toLowerCase())) {
          e['f$i'] = 'This category is already on another From line';
        } else if (!(n0(froms[i]['amt']) > 0)) {
          e['f$i'] = 'Amount must be more than 0';
        }
      } else if (p.isEmpty) {
        e['f$i'] = 'Select the From party';
      } else if (!seenF.add(p)) {
        e['f$i'] = 'This party is already on another line';
      } else if (!(n0(froms[i]['amt']) > 0)) {
        e['f$i'] = 'Amount must be more than 0';
      }
    }
    if (froms.isEmpty) e['from'] = 'Add a From party or a From expense';
    final seenP = <String>{}, seenH = <String>{};
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      if (geHeadKind(l['kind'])) {
        final h = str(l['head']);
        if (h.isEmpty) {
          e['l$i'] = 'Select the ${l['kind']} category';
        } else if (!seenH.add('${l['kind']}|${h.toLowerCase()}')) {
          e['l$i'] = 'This category is already on another line';
        } else if (l['kind'] == 'expense' && fromHeads.contains(h.toLowerCase())) {
          e['l$i'] = 'This expense is also on the From side – an expense can be on one side only';
        } else if (!(n0(l['amt']) > 0)) {
          e['l$i'] = 'Amount must be more than 0';
        }
      } else {
        final to = str(l['to']);
        if (to.isEmpty) {
          e['l$i'] = 'Select the To party';
        } else if (seenF.contains(to)) {
          e['l$i'] = 'This party is a From party – a party can be on one side only';
        } else if (!seenP.add(to)) {
          e['l$i'] = 'This party is already on another line';
        } else if (!(n0(l['amt']) > 0)) {
          e['l$i'] = 'Amount must be more than 0';
        }
      }
    }
    if (lines.isEmpty) e['left'] = 'Add a party, an expense or an income';
    // round 68: an expense on the From side can only go to a To party (the server posts Dr To party / Cr Expense)
    final fe = r2(sum(froms.where(geFromIsExp), (x) => n0(x['amt']))), tp = r2(sum(lines.where((l) => !geHeadKind(l['kind'])), (l) => n0(l['amt'])));
    if (fe > 0.005 && fe - tp > 0.005) {
      e['fx'] = 'The From expenses total ${money(fe)} but the To parties total only ${money(tp)}. An expense on the From side can only go to a To party (not to another expense or an income). Add a To party for ${money(r2(fe - tp))}, or take that much from a From party.';
    }
    setState(() => err = e);
    return e.isEmpty;
  }

  /// round 60: the two totals must be the same before the entry is saved
  Future<void> _askMatch() async {
    final topShort = diff < 0, d = diff.abs();
    setState(() => err['left'] = 'The totals do not match: ${money(d)} difference');
    final r = await showDialog<String>(
      context: context,
      barrierColor: C.overlay,
      builder: (ctx) => ModalBox(
        title: 'Totals do not match',
        maxWidth: 470,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('From parties / Expenses: ${money(fromTotal)}\nTo parties / Expenses / Income: ${money(toTotal)}', style: ts(size: 14, height: 1.6, w: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(
                  topShort
                      ? 'The From side is ${money(d)} less. Add a From party or a From expense for ${money(d)}, or change an amount.'
                      : 'The To parties / Expenses / Income are ${money(d)} less. Add a party, an expense or an income for ${money(d)}, or change an amount.',
                  style: ts(size: 14, height: 1.5)),
              const SizedBox(height: 6),
              Text('The general entry is created only when both totals are the same.', style: ts(size: 12.5, color: C.mu)),
            ]),
          ),
          Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
            Btn('Go back', onTap: () => Navigator.of(ctx).pop(null)),
            if (topShort) ...[
              Btn('From expense for ${money(d)}', icon: 'TrendingUp', onTap: () => Navigator.of(ctx).pop('fromExp')),
              Btn.primary('From party for ${money(d)}', icon: 'Users', onTap: () => Navigator.of(ctx).pop('from')),
            ] else ...[
              Btn('Expense for ${money(d)}', icon: 'TrendingDown', onTap: () => Navigator.of(ctx).pop('expense')),
              Btn('Income for ${money(d)}', icon: 'TrendingUp', onTap: () => Navigator.of(ctx).pop('income')),
              Btn.primary('To party for ${money(d)}', icon: 'Users', onTap: () => Navigator.of(ctx).pop('party')),
            ],
          ]),
        ]),
      ),
    );
    if (r == 'from') addFrom(d);
    if (r == 'fromExp') addFrom(d, 'expense');
    if (r == 'party' || r == 'expense' || r == 'income') addLine(r!, d);
  }

  Future<void> save() async {
    if (busy || !check()) return;
    if (diff.abs() > 0.005) return _askMatch();
    setState(() => busy = true);
    try {
      final id = init?['id'];
      final ls = [
        for (final l in lines)
          geHeadKind(l['kind']) ? {'kind': l['kind'], 'head': str(l['head']), 'amt': r2(n0(l['amt']))} : {'kind': 'party', 'to': str(l['to']), 'amt': r2(n0(l['amt']))},
      ];
      // round 68: a From expense line is sent as { kind: 'expense', head, amt }
      final fs = [for (final x in froms) geFromIsExp(x) ? {'kind': 'expense', 'head': str(x['head']), 'amt': r2(n0(x['amt']))} : {'from': str(x['from']), 'amt': r2(n0(x['amt']))}];
      final body = {
        for (final k in ['id', 'date', 'mode', 'ref', 'nar']) if (f[k] != null) k: f[k],
        'from': str(fs.where((x) => x['from'] != null).firstOrNull?['from']),
        'froms': fs,
        'cat': str(f['cat']),
        'bill': bill,
        'amt': amt,
        'lines': ls,
      }..remove(id == null ? 'id' : '_');
      final r = id == null ? await Api.transfers.create(body) : await Api.transfers.update(str(id), body);
      final what = [for (final l in ls) geHeadKind(l['kind']) ? '${l['head']} (${l['kind']}) ${money(l['amt'])}' : '${name(l['to'])} ${money(l['amt'])}'].join(', ');
      final who = fs.length == 1 ? geFromText(db, fs.first) : [for (final x in fs) '${geFromText(db, x)} ${money(x['amt'])}'].join(', ');
      final no = str(asMap(r)['base']).ifEmpty(str(asMap(r)['no']));
      if (asMap(r)['pending'] != true) notify('${id == null ? 'Saved' : 'Updated'} general entry $no: $who → $what', 'ok');
      final wasMemo = memo;
      if (id == null) {
        setState(() {
          f = {..._geBlank(), 'date': f['date'], 'mode': f['mode'], 'cat': f['cat']};
          froms = [_key({'kind': 'party', 'from': '', 'head': '', 'amt': ''})];
          lines = [];
          err = {};
        });
      }
      widget.onSaved?.call(r);
      if (!wasMemo) store.up();
    } catch (e) {
      notify(_err(e, 'Could not save'), 'bad');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // round 69: a new entry and a Debit / Credit entry use the new Dr / Cr form
    if (widget.journal) return JournalEntryForm(init: init, onSaved: widget.onSaved, onCancel: widget.onCancel, cat: widget.cat);
    // round 116: the balances of the From parties only (asked again when they change)
    final fromIds = {for (final x in froms) str(x['from'])}.where((x) => x.isNotEmpty).toList()..sort();
    want('bal', fromIds.join(','), () async {
      try {
        final m = await loadPartyBalances(fromIds);
        setS(() => b = {...b, ...m});
      } catch (_) {}
    });
    want('heads', 'h', () async {
      final h = await Api.headsGet();
      if (h is Map) setS(() => heads = Map<String, dynamic>.from(h));
    });
    final pIdx = _of('party'), hIdx = _of('expense'), iIdx = _of('income');
    final fpIdx = _fOf(false), feIdx = _fOf(true), pr = geProfit(froms, lines);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyS, control: true): save},
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Grid(cols: 3, children: [
          Fld(l: 'Date', t: 'date', minDate: Api.entryMinDate, req: true, v: f['date'], c: (v) => s('date', v), e: str(err['date'])),
          Fld(l: 'Mode', ns: true, v: f['mode'], c: (v) => s('mode', v), o: GE_MODES.map((m) => [m, m]).toList(), hint: geModeHint(str(f['mode']))),
          Fld(l: 'Reference (cheque / UTR no)', v: f['ref'], c: (v) => s('ref', v), noCaps: true, noCheck: true),
        ]),
        // round 60: top – the parties the amount comes from; round 68: and expense categories (the amount is taken
        // out of the expense, so profit goes up)
        _box(
          'From parties / Expenses',
          'Received – where the amount comes from',
          'Users',
          [
            for (final i in fpIdx) _fromRow(i),
            if (feIdx.isNotEmpty && fpIdx.isNotEmpty) const Divider(height: 14),
            for (final i in feIdx) _fromRow(i),
          ],
          Wrap(spacing: 8, runSpacing: 6, children: [
            Btn('Add Party', icon: 'Users', sm: true, onTap: () => addFrom()),
            Btn('Add Expense', icon: 'TrendingUp', sm: true, onTap: () => addFrom(null, 'expense')),
          ]),
          froms.isEmpty ? str(err['from']).ifEmpty('Pick where the amount comes from: Add Party or Add Expense') : null,
          total: fromTotal,
          totalLabel: 'From total',
        ),
        // bottom – the parties, expenses and incomes it goes to (round 64: nothing until one of the three is picked)
        _box(
          'To parties / Expenses / Income',
          'Paid – where the amount goes',
          'CornerDownRight',
          [
            for (final i in pIdx) _lineRow(i),
            if (hIdx.isNotEmpty && pIdx.isNotEmpty) const Divider(height: 14),
            for (final i in hIdx) _lineRow(i),
            if (iIdx.isNotEmpty && (pIdx.isNotEmpty || hIdx.isNotEmpty)) const Divider(height: 14),
            for (final i in iIdx) _lineRow(i),
          ],
          Wrap(spacing: 8, runSpacing: 6, children: [
            Btn('Add Party', icon: 'Users', sm: true, onTap: () => addLine('party')),
            Btn('Add Expense', icon: 'TrendingDown', sm: true, onTap: () => addLine('expense')),
            Btn('Add Income', icon: 'TrendingUp', sm: true, onTap: () => addLine('income')),
          ]),
          lines.isEmpty ? str(err['left']).ifEmpty('Pick where the amount goes: Add Party, Add Expense or Add Income') : null,
          total: toTotal,
          totalLabel: 'To total',
        ),
        _matchBar(),
        Fld(l: 'Narration (optional)', v: f['nar'], c: (v) => s('nar', v), ph: 'e.g. Paid on our behalf for the March bill', noCheck: true),
        const SizedBox(height: 6),
        if (memo)
          _note([Text('This entry was saved before balances were linked, so it stays a record only and does not change any balance.', style: ts(size: 12.5, color: C.mu))])
        else ...[
          Row(children: [
            Text('Account', style: ts(size: 12.5, color: C.mu)),
            const SizedBox(width: 8),
            Seg(v: bill, c: (v) => s('bill', v), o: billOpts(const [
              ['GST', 'GST'],
              ['CASH', 'STP']
            ], bill)),
          ]),
          const SizedBox(height: 6),
          _note([
            Text(
                'One entry, in the ${bill == 'GST' ? 'GST' : 'STP'} account of each party. Party: lowers what the From party owes you and what you owe the To party (or makes the To party owe you). Expense: the From party paid your expense – it lowers what they owe you and the expense lowers profit. Income: the amount is taken from the From party into income – it lowers what you owe them (on a customer it is a charge that raises what they owe) and adds to profit. From Expense: the amount is taken out of that expense (e.g. freight you paid, now charged to the To party) – the expense goes down and profit goes up; it can go only to a To party. STP and Bank never change, whatever the Mode.',
                style: ts(size: 12.5, color: C.mu)),
            for (final x in froms.where((x) => !geFromIsExp(x)))
              if (after(x['from'], 'recv', -1, n0(x['amt'])) case final y?)
                Padding(padding: const EdgeInsets.only(top: 4), child: Text('${name(x['from'])} to receive: ${money(y[0])} → ${money(y[1])}', style: ts(size: 12.5, w: FontWeight.w600))),
            for (final i in pIdx)
              if (after(lines[i]['to'], 'pay', -1, n0(lines[i]['amt'])) case final y?)
                Padding(padding: const EdgeInsets.only(top: 2), child: Text('${name(lines[i]['to'])} to pay: ${money(y[0])} → ${money(y[1])}', style: ts(size: 12.5, w: FontWeight.w600))),
            // round 68: what the entry does to profit (From expense + To income − To expense)
            if (pr.fromExp > 0.005 || pr.toInc > 0.005 || pr.toExp > 0.005)
              Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                      'Profit ${pr.net >= 0 ? 'goes up' : 'goes down'} by ${money(pr.net.abs())}: ${[
                        if (pr.fromExp > 0.005) '+${money(pr.fromExp)} From expense (${[for (final i in feIdx) str(froms[i]['head']).ifEmpty('category not picked')].join(', ')})',
                        if (pr.toInc > 0.005) '+${money(pr.toInc)} income (${[for (final i in iIdx) str(lines[i]['head']).ifEmpty('category not picked')].join(', ')})',
                        if (pr.toExp > 0.005) '−${money(pr.toExp)} expense (${[for (final i in hIdx) str(lines[i]['head']).ifEmpty('category not picked')].join(', ')})',
                      ].join(' ')}.',
                      style: ts(size: 12.5, w: FontWeight.w600, color: pr.net < -0.005 ? C.bad : C.ok))),
            if (iIdx.isNotEmpty) ...[
              for (final w in geIncomeWarnings())
                Padding(padding: const EdgeInsets.only(top: 2), child: Text(w, style: ts(size: 12.5, w: FontWeight.w600, color: C.warn))),
            ],
          ]),
        ],
        const SizedBox(height: 10),
        PinnedFoot(child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Btn.primary(init?['id'] != null ? 'Update entry' : 'Save entry', icon: 'Save', onTap: busy ? null : save),
          if (widget.onCancel != null) Btn('Cancel', onTap: widget.onCancel),
          if (!isPhone(context)) Text('Ctrl + S = save', style: ts(size: 12, color: C.mu)),
        ])),
      ]),
    );
  }

  /// round 64: the From parties whose money goes to an income line: what it does to them. The journals pair the From
  /// parties with the lines in order (as the server does), so this follows the same order.
  List<String> geIncomeWarnings() {
    final out = <String>[];
    final got = <String, double>{};
    // round 68: the same pairing as the server (gePairs)
    for (final (fi, li, take) in gePairs(froms, lines)) {
      final p = str(froms[fi]['from']);
      if (lines[li]['kind'] == 'income' && p.isNotEmpty && !geFromIsExp(froms[fi])) got[p] = r2((got[p] ?? 0) + take);
    }
    for (final e in got.entries) {
      final pay = n0(asMap(asMap(b[e.key])['pay'])['t']);
      out.add(pay > 0.005
          ? '${name(e.key)}: ${money(e.value)} to income – what you owe them goes ${money(pay)} → ${money(r2(pay - e.value) < 0 ? 0 : r2(pay - e.value))}${pay < e.value - 0.005 ? ' (then they owe you ${money(r2(e.value - pay))})' : ''}.'
          : '${name(e.key)}: ${money(e.value)} to income – you do not owe them now, so this is charged to them and raises what they owe you by ${money(e.value)}.');
    }
    return out;
  }

  /// round 60: From total · To total · Difference, and what to do about a difference
  Widget _matchBar() {
    final d = diff, ok = d.abs() <= 0.005 && fromTotal > 0, empty = fromTotal <= 0 && toTotal <= 0;
    final tone = ok ? C.ok : empty ? C.mu : C.bad;
    Widget cell(String k, String v, [Color? c]) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(k, style: ts(size: 11.5, color: C.mu)),
          Text(v, style: ts(w: FontWeight.w700, color: c)),
        ]);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: ok ? C.okBg : empty ? C.hd : C.badBg,
        border: Border.all(color: ok ? C.ok : empty ? C.bd : C.bad, width: str(err['left']).isNotEmpty ? 1.6 : 1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 22, runSpacing: 6, children: [
          cell('From total', money(fromTotal)),
          cell('To parties / Expenses / Income total', money(toTotal)),
          cell('Difference', money(d.abs()), tone),
        ]),
        if (ok)
          Padding(padding: const EdgeInsets.only(top: 4), child: Text('Both totals match – the entry can be saved.', style: ts(size: 12.5, color: C.ok, w: FontWeight.w600)))
        else if (!empty) ...[
          const SizedBox(height: 6),
          Text(
            d > 0
                ? 'To parties / Expenses / Income are ${money(d)} less than the From parties. The entry cannot be saved until both totals are the same.'
                : 'The From side is ${money(-d)} less than the To parties / Expenses / Income. The entry cannot be saved until both totals are the same.',
            style: ts(size: 12.5, w: FontWeight.w600, color: tone),
          ),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 6, children: [
            if (d > 0) ...[
              Btn('To party for ${money(d)}', icon: 'Users', sm: true, onTap: () => addLine('party', d)),
              Btn('Expense for ${money(d)}', icon: 'TrendingDown', sm: true, onTap: () => addLine('expense', d)),
              Btn('Income for ${money(d)}', icon: 'TrendingUp', sm: true, onTap: () => addLine('income', d)),
            ] else ...[
              Btn('From party for ${money(-d)}', icon: 'Users', sm: true, onTap: () => addFrom(-d)),
              Btn('From expense for ${money(-d)}', icon: 'TrendingUp', sm: true, onTap: () => addFrom(-d, 'expense')),
            ],
          ]),
        ],
        // round 68: a From expense that has no To party to go to
        if (str(err['fx']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(str(err['fx']), style: ts(size: 12.5, w: FontWeight.w600, color: C.bad))),
      ]),
    );
  }

  Widget _box(String t, String sub, String ic, List<Widget> rows, Widget add, String? empty, {double? total, String totalLabel = 'Total'}) => Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(8)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Ic(ic, size: 16, color: C.mu),
            const SizedBox(width: 6),
            Expanded(
              child: Text.rich(TextSpan(children: [
                TextSpan(text: t, style: ts(w: FontWeight.w700)),
                TextSpan(text: '  $sub', style: ts(size: 12, color: C.mu)),
              ])),
            ),
          ]),
          const SizedBox(height: 6),
          ...rows,
          if (empty != null) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(empty, style: ts(size: 12.5, color: C.mu))),
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(child: Align(alignment: Alignment.centerLeft, child: add)),
            if (total != null) Text('$totalLabel: ${money(total)}', style: ts(w: FontWeight.w700)),
          ]),
        ]),
      );

  Widget _row(Object k, Text no, Widget who, Widget amtF, Widget? del) => KeyedSubtree(
        key: ValueKey(k),
        child: LayoutBuilder(builder: (ctx, bc) {
          if (bc.maxWidth < 520) {
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
              decoration: BoxDecoration(color: C.hd, borderRadius: BorderRadius.circular(8)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [no, const Spacer(), if (del != null) del]),
                who,
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: amtF)]),
              ]),
            );
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 26, child: Padding(padding: const EdgeInsets.only(top: 30), child: no)),
              Expanded(flex: 3, child: who),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: amtF),
              if (del != null) Padding(padding: const EdgeInsets.only(top: 26, left: 4), child: del),
            ]),
          );
        }),
      );

  /// one From party line: party, its amount and remove
  Widget _fromRow(int i) {
    final x = froms[i];
    if (geFromIsExp(x)) return _fromExpRow(i);
    final who = PartyBox(
        l: 'From party',
        req: true,
        v: str(x['from']),
        c: (v) => sf(i, 'from', v),
        title: 'From party ${i + 1}',
        // the To parties and the parties already on another From line are not offered again
        exclude: {
          ...toIds,
          for (var j = 0; j < froms.length; j++)
            if (j != i && str(froms[j]['from']).isNotEmpty) str(froms[j]['from']),
        },
        e: str(err['f$i']).isEmpty ? null : str(err['f$i']),
        hint: _sideHint(x['from'], 'recv'));
    final amtF = Fld(l: 'Amount (₹)', t: 'number', req: true, v: x['amt'], c: (v) => sf(i, 'amt', v), hint: n0(x['amt']) > 0 ? money(n0(x['amt'])) : null);
    final del = froms.length > 1
        ? Btn.bad('', icon: 'Trash', sm: true, tip: 'Remove this party', onTap: () => setState(() {
              froms.removeAt(i);
              err.removeWhere((k, _) => k.startsWith('f'));
            }))
        : null;
    return _row('gef${x['k']}', Text('${_fOf(false).indexOf(i) + 1}.', style: ts(color: C.mu, w: FontWeight.w600)), who, amtF, del);
  }

  /// round 68: one From expense line: the expense category, its amount and remove
  Widget _fromExpRow(int i) {
    final x = froms[i];
    final who = Fld(
      l: 'From expense',
      req: true,
      ns: true,
      v: str(x['head']),
      c: (v) => sf(i, 'head', v),
      e: str(err['f$i']),
      o: [
        const ['', 'Select the expense category'],
        ...asList(heads['expCats']).map((c) => [str(c), str(c)]),
      ],
      hint: 'Taken out of this expense – adds to profit (goes to a To party)',
      onNew: () async {
        final h = await addCategory(heads, 'Expense');
        if (h != null && mounted) {
          final l = asList(h['expCats']).map(str).toList();
          setState(() {
            heads = h;
            if (l.isNotEmpty) froms[i] = {...froms[i], 'head': l.last};
          });
        }
      },
    );
    final amtF = Fld(l: 'Amount (₹)', t: 'number', req: true, v: x['amt'], c: (v) => sf(i, 'amt', v), hint: n0(x['amt']) > 0 ? money(n0(x['amt'])) : null);
    final del = Btn.bad('', icon: 'Trash', sm: true, tip: 'Remove this expense', onTap: () => setState(() {
          froms.removeAt(i);
          err.removeWhere((k, _) => k.startsWith('f'));
        }));
    return _row('gef${x['k']}', Text('E${_fOf(true).indexOf(i) + 1}', style: ts(color: C.mu, w: FontWeight.w600)), who, amtF, del);
  }

  /// one To line: a To party (or an expense category), its amount and remove; on a phone the party takes the full
  /// width and the amount goes under it
  Widget _lineRow(int i) {
    final l = lines[i], exp = geHeadKind(l['kind']), inc = l['kind'] == 'income';
    final pos = _of(str(l['kind'])).indexOf(i) + 1;
    final hk = inc ? 'incCats' : 'expCats';
    final Widget who = exp
        ? Fld(
            l: inc ? 'Income' : 'Expense',
            req: true,
            ns: true,
            v: str(l['head']),
            c: (v) => sl(i, 'head', v),
            e: str(err['l$i']),
            o: [
              ['', 'Select the ${inc ? 'income' : 'expense'} category'],
              ...asList(heads[hk]).map((c) => [str(c), str(c)]),
            ],
            hint: inc ? 'Taken from the From party into income – adds to profit' : null,
            onNew: () async {
              final h = await addCategory(heads, inc ? 'Income' : 'Expense');
              if (h != null && mounted) {
                final x = asList(h[hk]).map(str).toList();
                setState(() {
                  heads = h;
                  if (x.isNotEmpty) lines[i] = {...lines[i], 'head': x.last};
                });
              }
            },
          )
        : PartyBox(
            l: 'To party',
            req: true,
            v: str(l['to']),
            c: (v) => sl(i, 'to', v),
            title: 'To party $pos',
            prefer: 'Supplier',
            // the From parties and the parties already on another line are not offered again
            exclude: {
              ...fromIds,
              for (var j = 0; j < lines.length; j++)
                if (j != i && str(lines[j]['to']).isNotEmpty) str(lines[j]['to']),
            },
            e: str(err['l$i']).isEmpty ? null : str(err['l$i']),
            hint: _sideHint(l['to'], 'pay'));
    final amtF = Fld(l: 'Amount (₹)', t: 'number', req: true, v: l['amt'], c: (v) => sl(i, 'amt', v), hint: n0(l['amt']) > 0 ? money(n0(l['amt'])) : null);
    final del = lines.isNotEmpty
        ? Btn.bad('', icon: 'Trash', sm: true, tip: inc ? 'Remove this income' : exp ? 'Remove this expense' : 'Remove this party', onTap: () => setState(() {
              lines.removeAt(i);
              err.removeWhere((k, _) => k.startsWith('l'));
            }))
        : null;
    return _row('gel${l['k']}', Text(inc ? 'I$pos' : exp ? 'E$pos' : '$pos.', style: ts(color: C.mu, w: FontWeight.w600)), who, amtF, del);
  }

  Widget _note(List<Widget> c) => Container(
        padding: const EdgeInsets.all(10),
        margin: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(color: C.hd, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(8)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: c),
      );
}

// ───────────────────────── Round 69: General Entry as a Debit / Credit journal ─────────────────────────
/// The two sections, in this order: Credit (Cr.) – To and Debit (Dr.) – By. Each offers Add Party, Add Expense, Add
/// Income and Add Bank; none is open at first, any number of lines may be added on either side. Total Debit must equal
/// total Credit before it is saved. The server posts balanced journals (Tally style) with the entry's GE number.
/// A line is { 'k', 'side': 'dr' | 'cr', 'kind': 'party' | 'expense' | 'income' | 'bank', 'to', 'head', 'acct', 'bill', 'amt' }.
/// round 70: a party line is GST or Cash (the party's own GST / Cash ledger, picked on the line); an expense / income
/// line is Cash only; a bank line has neither. Lines are added with the + of each section.
const GE_J_KINDS = ['party', 'expense', 'income', 'bank'];
bool geJHead(dynamic k) => k == 'expense' || k == 'income';
String geJKey(M l) =>
    '${l['kind']}|${str(l['kind']) == 'party' ? '${str(l['to'])}|${str(l['bill'])}' : str(l['kind']) == 'bank' ? str(l['acct']).toLowerCase() : str(l['head']).toLowerCase()}';

/// one account on both sides: the party itself (GST or Cash), else the line's own key
/// round 137: a party's STP and GST are two ledgers – the same party may be Cr in STP and Dr in GST (STP → GST transfer)
String geJAccKey(M l) => str(l['kind']) == 'party' ? 'party|${str(l['to'])}|${str(l['bill']) == 'GST' ? 'GST' : 'CASH'}' : geJKey(l);

/// the ledger word of a party line
String geJBillW(dynamic b) => str(b).toUpperCase() == 'GST' ? 'GST' : 'STP';

/// round 70: two lines can share one journal when they are not both expense / income and their bills agree (a bank
/// line goes with anything) – the same rule as the server
/// round 73: GST ↔ Cash works both ways – only two expense / income lines cannot share a journal
bool geJOk(M d, M c) => !(geJHead(d['kind']) && geJHead(c['kind']));
String geJLineBill(M l) => str(l['kind']) == 'bank' ? '' : geJHead(l['kind']) ? 'CASH' : (str(l['bill']).toUpperCase() == 'GST' ? 'GST' : 'CASH');

/// the amount that cannot be posted (max flow over the allowed Dr–Cr pairs, in paise); 0 = every rupee pairs
double geJUnpaired(List<M> dr, List<M> cr) {
  final n = dr.length, m = cr.length, s0 = n + m, t0 = s0 + 1;
  final cap = List.generate(t0 + 1, (_) => List<int>.filled(t0 + 1, 0));
  for (var i = 0; i < n; i++) {
    cap[s0][i] = (n0(dr[i]['amt']) * 100).round();
  }
  for (var j = 0; j < m; j++) {
    cap[n + j][t0] = (n0(cr[j]['amt']) * 100).round();
  }
  for (var i = 0; i < n; i++) {
    for (var j = 0; j < m; j++) {
      if (geJOk(dr[i], cr[j])) cap[i][n + j] = 1 << 50;
    }
  }
  var total = 0;
  while (true) {
    final prev = List<int>.filled(t0 + 1, -1);
    prev[s0] = s0;
    final q = [s0];
    while (q.isNotEmpty && prev[t0] < 0) {
      final u = q.removeAt(0);
      for (var v = 0; v <= t0; v++) {
        if (prev[v] < 0 && cap[u][v] > 0) {
          prev[v] = u;
          q.add(v);
        }
      }
    }
    if (prev[t0] < 0) break;
    var f = 1 << 60;
    for (var v = t0; v != s0; v = prev[v]) {
      f = math.min(f, cap[prev[v]][v]);
    }
    for (var v = t0; v != s0; v = prev[v]) {
      cap[prev[v]][v] -= f;
      cap[v][prev[v]] += f;
    }
    total += f;
  }
  final want = (sum(dr, (l) => n0(l['amt'])) * 100).round();
  return r2((want - total) / 100);
}

/// what one line does, in plain words (the nature of the account, as in Tally)
String geJNature(String side, String kind) => switch ((side, kind)) {
      ('dr', 'party') => 'Debit: the party owes you more / you owe them less',
      ('cr', 'party') => 'Credit: the party owes you less / you owe them more',
      ('dr', 'expense') => 'Debit: expense goes up – profit goes down',
      ('cr', 'expense') => 'Credit: expense goes down – profit goes up',
      ('dr', 'income') => 'Debit: income goes down – profit goes down',
      ('cr', 'income') => 'Credit: income goes up – profit goes up',
      ('dr', 'bank') => 'Debit: money comes in',
      _ => 'Credit: money goes out',
    };

/// the profit effect of the lines: + Cr expense / income, − Dr expense / income
double geJProfit(List<M> lines) => r2(sum(lines.where((l) => geJHead(l['kind'])), (l) => (str(l['side']) == 'cr' ? 1 : -1) * n0(l['amt'])));

/// the lines of a saved Debit / Credit entry (as the server sends them)
List<M> geJLinesOf(M? v) => [
      for (final side in const ['cr', 'dr'])
        for (final l in maps(v?[side]))
          {
            'side': side,
            'kind': GE_J_KINDS.contains(str(l['kind'])) ? str(l['kind']) : 'party',
            'to': str(l['to']),
            'head': str(l['head']),
            'acct': str(l['acct']),
            // round 70: the line's own GST / Cash (a line saved before round 70 takes the entry's bill)
            'bill': str(l['kind']) == 'bank'
                ? ''
                : geJHead(l['kind'])
                ? 'CASH'
                : (str(l['bill']).ifEmpty(str(v?['bill']).ifEmpty('CASH')).toUpperCase() == 'GST' ? 'GST' : 'CASH'), // round 91: the key, not the label
            'amt': numStr(n0(l['amt'])),
          },
    ];

class JournalEntryForm extends StatefulWidget {
  final M? init;
  final void Function(dynamic r)? onSaved;
  final VoidCallback? onCancel;
  final String cat;
  final List<M>? devLines; // development / tests: lines filled on open
  final bool aiPending;
  /// round 102: false where the form sits inside another page (the AI Assistant's draft) – the cursor is not moved there
  final bool autoFocus;
  const JournalEntryForm({super.key, this.init, this.onSaved, this.onCancel, this.cat = '', this.devLines, this.aiPending = false, this.autoFocus = true});
  @override
  State<JournalEntryForm> createState() => _JournalEntryFormState();
}

class _JournalEntryFormState extends State<JournalEntryForm> with Refetch {
  M get db => store.db!;
  M? get init => widget.init;
  late M f = init != null ? {..._geBlank(), ...init!} : {..._geBlank(), 'cat': widget.cat};
  M heads = {}, err = {};
  bool busy = false;
  int _k = 0;
  M _key(M l) => {...l, 'k': ++_k};
  late List<M> lines = [for (final l in widget.devLines ?? geJLinesOf(init)) _key({'to': '', 'head': '', 'acct': '', 'bill': '', 'amt': '', ...l})];
  // round 102 (desktop): the Credit / Debit searches, the Amount of each line and the Narration take the cursor by keys
  final _srch = {'cr': FocusNode(debugLabel: 'geSearchCr'), 'dr': FocusNode(debugLabel: 'geSearchDr')};
  final _amtFn = <dynamic, FocusNode>{};
  final _narFn = FocusNode(debugLabel: 'geNarration');
  FocusNode _amtOf(M l) => _amtFn.putIfAbsent(l['k'], () => FocusNode(debugLabel: 'geAmt${l['k']}'));

  @override
  void dispose() {
    for (final n in [..._srch.values, ..._amtFn.values, _narFn]) {
      n.dispose();
    }
    super.dispose();
  }

  /// round 102: a search result → a new line of that side, filled in; the cursor goes to its Amount
  void addHit(String side, GeHit h) {
    add(side, h.kind);
    final i = lines.length - 1;
    setState(() {
      lines[i] = {
        ...lines[i],
        if (h.kind == 'party') ...{'to': h.value, 'bill': h.bill},
        if (geJHead(h.kind)) 'head': h.value,
        if (h.kind == 'bank') 'acct': h.value,
        '_s': true,
      };
    });
    // round 106 (phone): the keyboard closes so the new line (and its Amount) shows
    if (!desktopApp) {
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
    final fn = _amtOf(lines[i]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && fn.context != null) fn.requestFocus();
    });
  }

  List<int> _of(String side) => [for (var i = 0; i < lines.length; i++) if (lines[i]['side'] == side) i];
  double tot(String side) => r2(sum(lines.where((l) => l['side'] == side), (l) => n0(l['amt'])));
  double get diff => r2(tot('dr') - tot('cr'));
  void s(String k, String v) => setState(() {
        f[k] = v;
        err[k] = '';
      });

  void add(String side, String kind, [double? a]) => setState(() {
        // a new line gets what its side is short of
        final short = side == 'dr' ? -diff : diff;
        final x = a ?? (short > 0.005 ? short : null);
        // round 70: a party line waits for GST or Cash; an expense / income line is Cash; a bank line has neither
        lines.add(_key({'side': side, 'kind': kind, 'to': '', 'head': '', 'acct': '', 'bill': geJHead(kind) ? 'CASH' : '', 'amt': x != null ? numStr(x) : ''}));
        err['tot'] = '';
      });
  void sl(int i, String k, String v) => setState(() {
        lines[i] = {...lines[i], k: v};
        final side = str(lines[i]['side']), short = side == 'dr' ? -diff : diff;
        if (k != 'amt' && v.isNotEmpty && str(lines[i]['amt']).trim().isEmpty && short > 0.005) lines[i] = {...lines[i], 'amt': numStr(short)};
        err['l$i'] = '';
        err['tot'] = '';
      });

  /// round 138: a party picked on one side that is already on the other side takes the other ledger
  /// (Cr STP → Dr GST, or the reverse), so the entry is an STP ↔ GST transfer straight away
  void pickParty(int i, String v) {
    final side = str(lines[i]['side']);
    final there = lines.where((x) => x['kind'] == 'party' && str(x['side']) != side && str(x['to']) == v && str(x['to']).isNotEmpty).toList();
    sl(i, 'to', v);
    if (there.isEmpty || Api.gstOnly) return;
    final used = {for (final x in there) if (str(x['bill']).isNotEmpty) geJBillW(x['bill'])};
    final mine = str(lines[i]['bill']);
    if (used.length == 1 && (mine.isEmpty || used.contains(geJBillW(mine)))) {
      sl(i, 'bill', used.first == 'GST' ? 'CASH' : 'GST');
    }
  }

  bool check() {
    final e = <String, dynamic>{};
    if (str(f['date']).isEmpty) e['date'] = 'Select the date';
    final seen = {'dr': <String>{}, 'cr': <String>{}};
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i], side = str(l['side']), kind = str(l['kind']);
      if (kind == 'party' && str(l['to']).isEmpty) {
        e['l$i'] = 'Select the party';
      } else if (kind == 'party' && str(l['bill']).isEmpty) {
        e['l$i'] = 'Select GST or STP for the party';
      } else if (geJHead(kind) && str(l['head']).isEmpty) {
        e['l$i'] = 'Select the $kind category';
      } else if (kind == 'bank' && str(l['acct']).isEmpty) {
        e['l$i'] = 'Select the bank / cash account';
      } else if (!(n0(l['amt']) > 0)) {
        e['l$i'] = 'Amount must be more than 0';
      } else if (!seen[side]!.add(geJKey(l))) {
        e['l$i'] = 'Already on another line of this side';
      }
    }
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i], other = str(l['side']) == 'dr' ? 'cr' : 'dr';
      if (e['l$i'] == null && lines.any((x) => str(x['side']) == other && geJAccKey(x) == geJAccKey(l))) e['l$i'] = 'On both Debit and Credit in the same ledger – pick STP on one side and GST on the other';
    }
    if (_of('cr').isEmpty) e['cr'] = 'Add at least one Credit (Cr) line';
    if (_of('dr').isEmpty) e['dr'] = 'Add at least one Debit (Dr) line';
    final heads0 = r2(sum(lines.where((l) => geJHead(l['kind'])), (l) => n0(l['amt'])));
    if (e.isEmpty && diff.abs() > 0.005) e['tot'] = 'Total Debit ${money(tot('dr'))} and total Credit ${money(tot('cr'))} must be the same.';
    if (e.isEmpty && heads0 - tot('dr') > 0.005) {
      e['tot'] = 'The expense / income lines add up to ${money(heads0)}, more than the entry total ${money(tot('dr'))}. Each expense or income line needs a party or a bank on the other side.';
    }
    if (e.isEmpty) {
      final left = geJUnpaired([for (final i in _of('dr')) lines[i]], [for (final i in _of('cr')) lines[i]]);
      if (left > 0.005) {
        e['tot'] =
            '${money(left)} cannot be posted: an expense or income line needs a party or a bank / cash account on the other side. Add a party or a bank line.';
      }
    }
    setState(() => err = e);
    return e.isEmpty;
  }

  /// round 103 (desktop): one save only
  Future<void> save() => saveOnce(this, _saveNow);

  Future<void> _saveNow() async {
    if (busy || !check()) return;
    setState(() => busy = true);
    try {
      final id = init?['id'];
      M out(M l) => {
            'kind': l['kind'],
            if (l['kind'] == 'party') 'to': str(l['to']),
            if (geJHead(l['kind'])) 'head': str(l['head']),
            if (l['kind'] == 'bank') 'acct': str(l['acct']),
            if (l['kind'] != 'bank') 'bill': geJLineBill(l),
            'amt': r2(n0(l['amt'])),
          };
      // round 70: no Mode / Reference / Account on the form (an older entry keeps its Mode / Reference)
      final body = {
        for (final k in ['id', 'date', 'nar']) if (f[k] != null) k: f[k],
        if (id != null) ...{'mode': str(init?['mode']), 'ref': str(init?['ref'])},
        'cat': str(f['cat']),
        'dr': [for (final i in _of('dr')) out(lines[i])],
        'cr': [for (final i in _of('cr')) out(lines[i])],
        if (widget.aiPending && id == null) '_ai': true,
      }..remove(id == null ? 'id' : '_');
      final r = id == null ? await Api.transfers.create(body) : await Api.transfers.update(str(id), body);
      final no = str(asMap(r)['base']).ifEmpty(str(asMap(r)['no']));
      if (asMap(r)['pending'] != true) notify('${id == null ? 'Saved' : 'Updated'} general entry $no: Dr ${money(tot('dr'))} = Cr ${money(tot('cr'))}', 'ok');
      if (id == null) {
        setState(() {
          f = {..._geBlank(), 'date': f['date'], 'cat': f['cat']};
          lines = [];
          err = {};
        });
      }
      widget.onSaved?.call(r);
      store.up();
    } catch (e) {
      notify(_err(e, 'Could not save'), 'bad');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    want('heads', 'h', () async {
      final h = await Api.headsGet();
      if (h is Map) setS(() => heads = Map<String, dynamic>.from(h));
    });
    final pr = geJProfit(lines);
    return EntryKeys(
      onSave: save,
      onCancel: widget.onCancel,
      autoFocus: widget.autoFocus,
      onAdd: () => _srch[_of('cr').isEmpty ? 'cr' : 'dr']!.requestFocus(),
      child: CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyS, control: true): save},
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Grid(cols: 3, children: [
          Fld(l: 'Date', t: 'date', minDate: Api.entryMinDate, req: true, v: f['date'], c: (v) => s('date', v), e: str(err['date'])),
        ]),
        // round 103 (desktop): a two-column table – Credit (Cr.) – To on the left, Debit (Dr.) – By on the right. Enter
        // goes down the Credit column first, then the Debit column.
        if (deskLayout)
          LayoutBuilder(builder: (_, bc) => bc.maxWidth >= 760
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(key: const ValueKey('geColCr'), child: EntryCol(child: _section('cr', 'Credit (Cr.) – To', 'ArrowUpRight'))),
                  const SizedBox(width: 12),
                  Expanded(key: const ValueKey('geColDr'), child: EntryCol(child: _section('dr', 'Debit (Dr.) – By', 'ArrowDownLeft'))),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _section('cr', 'Credit (Cr.) – To', 'ArrowUpRight'),
                  _section('dr', 'Debit (Dr.) – By', 'ArrowDownLeft'),
                ]))
        else ...[
          _section('cr', 'Credit (Cr.) – To', 'ArrowUpRight'),
          _section('dr', 'Debit (Dr.) – By', 'ArrowDownLeft'),
        ],
        _bar(),
        Fld(l: 'Narration (optional)', fn: _narFn, v: f['nar'], c: (v) => s('nar', v), ph: 'e.g. Freight charged to the customer', noCheck: true),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.all(10),
          margin: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(color: C.hd, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(8)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                'Tally rules: every line is posted by the nature of its account. Party: Debit = owes you more / you owe less, Credit = the other way. Expense: Debit raises it (profit down), Credit lowers it (profit up). Income: Credit raises it (profit up), Debit lowers it. Bank / STP: Debit = money in, Credit = money out. A party line goes to the GST or the STP ledger of the party, as picked on the line; expense and income lines are STP only. GST and STP lines can go against each other in both directions (GST to STP, STP to GST).',
                style: ts(size: 12.5, color: C.mu)),
            if (lines.any((l) => geJHead(l['kind'])))
              Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Profit ${pr >= 0 ? 'goes up' : 'goes down'} by ${money(pr.abs())}.', style: ts(size: 12.5, w: FontWeight.w600, color: pr < -0.005 ? C.bad : C.ok))),
            for (final i in _of('cr'))
              if (str(lines[i]['kind']) == 'bank' && str(lines[i]['acct']).isNotEmpty)
                Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('${acc(db, lines[i]['acct'])}: ${money(bal(db, str(lines[i]['acct'])))} → ${money(r2(bal(db, str(lines[i]['acct'])) - n0(lines[i]['amt'])))}', style: ts(size: 12.5, w: FontWeight.w600))),
            for (final i in _of('dr'))
              if (str(lines[i]['kind']) == 'bank' && str(lines[i]['acct']).isNotEmpty)
                Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('${acc(db, lines[i]['acct'])}: ${money(bal(db, str(lines[i]['acct'])))} → ${money(r2(bal(db, str(lines[i]['acct'])) + n0(lines[i]['amt'])))}', style: ts(size: 12.5, w: FontWeight.w600))),
          ]),
        ),
        const SizedBox(height: 10),
        PinnedFoot(child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          EntryBtn.save(child: Btn.primary(init?['id'] != null ? 'Update entry' : 'Save entry', icon: 'Save', onTap: busy ? null : save)),
          if (widget.onCancel != null) EntryBtn.cancel(child: Btn('Cancel', onTap: widget.onCancel)),
          if (!isPhone(context)) Text(desktopApp ? 'Ctrl + S or Ctrl + Enter = save · Enter = next field · Backspace = back · Esc = close' : 'Ctrl + S = save', style: ts(size: 12, color: C.mu)),
        ])),
      ]),
    ));
  }

  Widget _section(String side, String title, String ic) {
    final idx = _of(side);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(border: Border.all(color: str(err[side]).isNotEmpty ? C.bad : C.bd), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: desktopApp ? CrossAxisAlignment.start : CrossAxisAlignment.center, children: [
          desktopApp ? Padding(padding: const EdgeInsets.only(top: 8), child: Ic(ic, size: 16, color: C.mu)) : Ic(ic, size: 16, color: C.mu),
          const SizedBox(width: 6),
          // round 102 (desktop app): a search between the title and the (+)
          if (desktopApp) ...[
            Padding(padding: const EdgeInsets.only(top: 7), child: Text(title, style: ts(w: FontWeight.w700))),
            const SizedBox(width: 12),
            Expanded(
              child: GeSearch(
                side: side,
                focus: _srch[side]!,
                hits: () => geHits(db, heads),
                onPick: (h) => addHit(side, h),
                onSkip: () => side == 'cr' ? _srch['dr']!.requestFocus() : _narFn.requestFocus(),
              ),
            ),
            const SizedBox(width: 8),
          ] else
            Expanded(child: Text(title, style: ts(w: FontWeight.w700))),
          // round 70: one + per section → Add Party / Add Expense / Add Income / Add Bank
          PopupMenuButton<String>(
            key: ValueKey('gejAdd$side'),
            tooltip: 'Add a line to ${side == 'dr' ? 'Debit (Dr.) – By' : 'Credit (Cr.) – To'}',
            onSelected: (k) => add(side, k),
            itemBuilder: (_) => [
              for (final (k, w, ic) in const [
                ('party', 'Add Party', 'Users'),
                ('expense', 'Add Expense', 'TrendingDown'),
                ('income', 'Add Income', 'TrendingUp'),
                ('bank', 'Add Bank', 'Landmark'),
              ])
                PopupMenuItem(
                  value: k,
                  child: Row(children: [Ic(ic, size: 16, color: C.mu), const SizedBox(width: 8), Text(w)]),
                ),
            ],
            child: MouseRegion(
              cursor: SystemMouseCursors.click, // round 106: the pointer over the (+)
              child: Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: C.ac, borderRadius: BorderRadius.circular(8)),
                child: const Icon(Icons.add, size: 20, color: Colors.white),
              ),
            ),
          ),
        ]),
        // round 106 (phone): the same search as the desktop app – Party, Expense, Income and Bank in one box, under the
        // section title; a tap on a result adds the line filled in
        if (!desktopApp) ...[
          const SizedBox(height: 6),
          GeSearch(
            side: side,
            focus: _srch[side]!,
            hits: () => geHits(db, heads),
            onPick: (h) => addHit(side, h),
            onSkip: () {},
          ),
        ],
        const SizedBox(height: 6),
        for (final i in idx) _line(i),
        if (idx.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(str(err[side]).ifEmpty(desktopApp ? 'Nothing added yet – tap + to add a Party, an Expense, an Income or a Bank' : 'Nothing added yet – search above, or tap + to add a Party, an Expense, an Income or a Bank'), style: ts(size: 12.5, color: str(err[side]).isNotEmpty ? C.bad : C.mu)),
          ),
        Align(alignment: Alignment.centerRight, child: Text('Total ${side == 'dr' ? 'Debit' : 'Credit'}: ${money(tot(side))}', style: ts(w: FontWeight.w700))),
      ]),
    );
  }

  /// round 87: the Bank / Cash accounts a line may pick (see [banksThatCanPay])
  List<String> _bankOpts(String side, M l) {
    final all = moneyAccts(db).where((a) => !(Api.gstOnly && a == 'Cash')).toList(); // round 91
    if (side != 'cr' || !(n0(l['amt']) > 0)) return all;
    final keep = str(l['acct']);
    final ok = {'Cash', for (final b in banksThatCanPay(db, l['amt'], keep)) str(b['id'])};
    return all.where((a) => a == keep || ok.contains(a) || !banks(db).any((b) => str(b['id']) == a)).toList();
  }

  Widget _line(int i) {
    final l = lines[i], side = str(l['side']), kind = str(l['kind']);
    final e = str(err['l$i']).isEmpty ? null : str(err['l$i']);
    // round 138: the same party may be on Credit and on Debit (its STP and GST ledgers, round 137), so the picker
    // hides only a party already on THIS side in the same ledger – not every party of the entry
    final myBill = str(l['bill']);
    final others = {
      for (var j = 0; j < lines.length; j++)
        if (j != i && lines[j]['kind'] == 'party' && str(lines[j]['to']).isNotEmpty && str(lines[j]['side']) == side && myBill.isNotEmpty && geJBillW(lines[j]['bill']) == geJBillW(myBill)) str(lines[j]['to'])
    };
    final hk = kind == 'income' ? 'incCats' : 'expCats';
    final Widget who0 = switch (kind) {
      'party' => PartyBox(l: 'Party', req: true, v: str(l['to']), c: (v) => pickParty(i, v), title: '${side == 'dr' ? 'Debit' : 'Credit'} party', exclude: others, e: e, hint: geJNature(side, kind)),
      'bank' => Fld(
          l: 'Bank / STP',
          req: true,
          ns: true,
          v: str(l['acct']),
          c: (v) => sl(i, 'acct', v),
          e: str(err['l$i']),
          o: [
            const ['', 'Select the bank / cash account'],
            // round 87: on the Credit side (money goes out) only the accounts that can pay the line's amount, and every
            // OD account whatever the amount; the Debit side (money comes in) lists them all
            for (final a in _bankOpts(side, l)) [a, '${accOpt(db, a)} · ${money(bal(db, a))}'],
          ],
          hint: geJNature(side, kind)),
      _ => Fld(
          l: kind == 'income' ? 'Income' : 'Expense',
          req: true,
          ns: true,
          v: str(l['head']),
          c: (v) => sl(i, 'head', v),
          e: str(err['l$i']),
          o: [
            ['', 'Select the $kind category'],
            ...asList(heads[hk]).map((c) => [str(c), str(c)]),
          ],
          hint: geJNature(side, kind),
          onNew: () async {
            final h = await addCategory(heads, kind == 'income' ? 'Income' : 'Expense');
            if (h != null && mounted) {
              final x = asList(h[hk]).map(str).toList();
              setState(() {
                heads = h;
                if (x.isNotEmpty) lines[i] = {...lines[i], 'head': x.last};
              });
            }
          }),
    };
    final Widget who = kind == 'bank' ? who0 : Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [who0, _billRow(i)]);
    final amtF = Fld(
      l: 'Amount (₹)',
      t: 'number',
      req: true,
      v: l['amt'],
      c: (v) => sl(i, 'amt', v),
      hint: n0(l['amt']) > 0 ? money(n0(l['amt'])) : null,
      fn: desktopApp ? _amtOf(l) : null,
      // round 102: a line added from the search → Enter goes back to that search for the next line
      onEnter: desktopApp && l['_s'] == true ? () => _srch[side]!.requestFocus() : null,
    );
    final del = Btn.bad('', icon: 'Trash', sm: true, tip: 'Remove this line', onTap: () => setState(() {
          lines.removeAt(i);
          err.removeWhere((k, _) => k.startsWith('l'));
        }));
    final tag = Text('${side == 'dr' ? 'Dr' : 'Cr'} ${_of(side).indexOf(i) + 1}', style: ts(color: C.mu, w: FontWeight.w600));
    return KeyedSubtree(
      key: ValueKey('gej${l['k']}'),
      child: LayoutBuilder(builder: (ctx, bc) {
        // round 104 (desktop): Party and Amount on one line also in the two-column layout (the columns are narrower
        // than 520, so they were one under the other)
        if (bc.maxWidth < (desktopApp ? 300 : 520)) {
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
            decoration: BoxDecoration(color: C.hd, borderRadius: BorderRadius.circular(8)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Row(children: [tag, const Spacer(), del]), who, amtF]),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: bc.maxWidth < 520 ? 34 : 38, child: Padding(padding: const EdgeInsets.only(top: 30), child: tag)),
            Expanded(flex: 3, child: who),
            const SizedBox(width: 8),
            Expanded(flex: 2, child: amtF),
            Padding(padding: const EdgeInsets.only(top: 26, left: 4), child: del),
          ]),
        );
      }),
    );
  }

  /// round 70: GST / Cash of a line – a party picks one (and sees both its balances); expense / income: Cash only
  Widget _billRow(int i) {
    final l = lines[i], kind = str(l['kind']), party = str(l['to']);
    String b(String bill) {
      final v = partyBal(db, party, bill);
      return v.abs() < 0.005 ? '₹0.00' : '${money(v.abs())} ${v > 0 ? 'Dr' : 'Cr'}';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Seg(
          key: ValueKey('gejBill${l['k']}'),
          v: kind == 'party' ? str(l['bill']) : 'CASH',
          c: (v) => sl(i, 'bill', v),
          o: billOpts(const [
            ['GST', 'GST'],
            ['CASH', 'STP'],
          ], kind == 'party' ? str(l['bill']) : 'CASH'),
          off: kind == 'party' ? const {} : const {'GST'},
          offTip: 'Expense and income lines are STP only',
        ),
        if (kind == 'party' && party.isNotEmpty) ...[
          Text('GST Balance: ${b('GST')}', style: ts(size: 12.5, w: FontWeight.w600, color: str(l['bill']) == 'GST' ? null : C.mu)),
          Text('STP Balance: ${b('CASH')}', style: ts(size: 12.5, w: FontWeight.w600, color: str(l['bill']) == 'CASH' ? null : C.mu)),
        ],
        if (kind == 'party' && str(l['bill']).isEmpty) Text('Select GST or STP', style: ts(size: 12, color: C.warn)),
        if (kind != 'party') Text('STP only (GST not available)', style: ts(size: 12, color: C.mu)),
      ]),
    );
  }

  /// Total Debit · Total Credit · Difference, and a button to add the difference on the short side
  Widget _bar() {
    final d = diff, ok = d.abs() <= 0.005 && tot('dr') > 0, empty = tot('dr') <= 0 && tot('cr') <= 0;
    final tone = ok ? C.ok : empty ? C.mu : C.bad;
    Widget cell(String k, String v, [Color? c]) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(k, style: ts(size: 11.5, color: C.mu)),
          Text(v, style: ts(w: FontWeight.w700, color: c)),
        ]);
    final shortSide = d > 0 ? 'cr' : 'dr', w = shortSide == 'cr' ? 'Credit' : 'Debit';
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: ok ? C.okBg : empty ? C.hd : C.badBg, border: Border.all(color: ok ? C.ok : empty ? C.bd : C.bad), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 22, runSpacing: 6, children: [
          cell('Total Debit (Dr)', money(tot('dr'))),
          cell('Total Credit (Cr)', money(tot('cr'))),
          cell('Difference', money(d.abs()), tone),
        ]),
        if (ok)
          Padding(padding: const EdgeInsets.only(top: 4), child: Text('Debit = Credit – the entry can be saved.', style: ts(size: 12.5, color: C.ok, w: FontWeight.w600)))
        else if (!empty) ...[
          const SizedBox(height: 6),
          Text('$w is ${money(d.abs())} less. The entry cannot be saved until total Debit and total Credit are the same.', style: ts(size: 12.5, w: FontWeight.w600, color: tone)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final k in GE_J_KINDS) Btn('$w ${k == 'bank' ? 'bank' : k} for ${money(d.abs())}', sm: true, onTap: () => add(shortSide, k, d.abs())),
          ]),
        ],
        if (str(err['tot']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(str(err['tot']), style: ts(size: 12.5, w: FontWeight.w600, color: C.bad))),
      ]),
    );
  }
}

/// round 38: the journal entry behind a general entry row of the list (or one built from the row)
M geVoucher(M db, M r) =>
    vouchersOf(db).where((x) => isGE(x) && str(x['ref']) == str(r['no'])).firstOrNull ??
    {
      'id': r['id'],
      'type': 'Journal',
      'cat': 'General entry',
      'date': r['date'],
      'ref': r['no'],
      'dr': 'P:${r['to']}',
      'cr': 'P:${r['from']}',
      'amt': r['amt'],
      'bill': r['bill'],
      'nar': [str(r['mode']), str(r['ref']), str(r['nar'])].where((x) => x.isNotEmpty).join(' · '),
      'by': r['by'],
    };

class GeneralEntryPage extends StatefulWidget {
  final PageArgs a;
  const GeneralEntryPage(this.a, {super.key});
  @override
  State<GeneralEntryPage> createState() => _GeneralEntryPageState();
}

class _GeneralEntryPageState extends State<GeneralEntryPage> with Refetch {
  M? get nav => widget.a.nav;
  M get db => store.db!;
  late String tab = str(nav?['tab']).ifEmpty('new');
  late M fl = {'from': str(nav?['from']), 'to': str(nav?['to']), 'party': str(nav?['party'])}; // round 95: General Entry opens on All time (was This month)
  String q = '', _fk = '';
  int page = 1, reload = 0;
  bool busy = true /* skeleton until the first load */;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1, 'summary': {}};

  Future<void> del(M r) async {
    if (!await askConfirm('${r['fromName']} → ${r['toName']} ${money(r['amt'])}\n\nDelete this general entry?', title: 'Delete ${r['no']}', okText: 'Delete')) return;
    try {
      await Api.transfers.remove(str(r['id']));
      notify('Deleted general entry ${r['no']}', 'ok');
      setState(() => reload++);
      if (truthy(r['posted'])) store.up();
    } catch (e) {
      notify(_err(e, 'Could not delete'), 'bad');
    }
  }

  Map<String, dynamic> get _params => {
        if (truthy(fl['from'])) 'from': fl['from'],
        if (truthy(fl['to'])) 'to': fl['to'],
        if (truthy(fl['party'])) 'party': fl['party'],
        if (q.isNotEmpty) 'search': q,
      };

  Future<void> exportAll() async {
    dynamic all;
    try {
      all = await Api.transfers.list(_params);
    } catch (_) {
      all = [];
    }
    final rows = maps(all is Map ? all['rows'] : all);
    csv('general-entries', ['No', 'Date', 'To party', 'From party', 'Amount', 'Mode', 'Reference', 'Narration', 'By'],
        rows.map((r) => [r['no'], r['date'], r['fromName'], r['toName'], r['amt'], r['mode'], r['ref'], r['nar'], r['by']]).toList());
  }

  /// round 38: the cards open every general entry matching the filter, each one tappable
  Future<void> geAll() async {
    dynamic all;
    try {
      all = await Api.transfers.list(_params);
    } catch (_) {
      all = [];
    }
    final db = store.db!;
    final rows = maps(all is Map ? all['rows'] : all);
    openListPage('General entries',
        sub: '${rows.length} entr${rows.length == 1 ? 'y' : 'ies'} · tap one to open it',
        h: const ['No', 'Date', 'To party', 'From party', 'Amount', 'Narration'],
        rows: [for (final r in rows) [str(r['no']), fmtD(r['date']), str(r['fromName']), str(r['toName']), money(r['amt']), cut(str(r['nar']).ifEmpty('–'), 200)]],
        taps: [for (final r in rows) () => openDetail('entry', {...geVoucher(db, r), 'ge': r})],
        foot: ['', '', '', 'Total', money(sum(rows, (r) => n0(r['amt']))), ''],
        empty: 'No general entries');
  }

  void edit(M r) => openModal((ctx) => GeneralEntryForm(init: r, onSaved: (_) {
            Navigator.of(ctx).pop();
            setState(() => reload++);
          }, onCancel: () => Navigator.of(ctx).pop()), title: 'Edit general entry ${r['no']}', wide: true);

  @override
  Widget build(BuildContext context) {
    final fk = jsonOf([fl, q]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
      // round 44: the old list's page count goes too – the phone's "load more" must not ask for page 2 of the new
      // tab before its page 1 has come (that answer was then dropped and the list stayed empty)
      data = {...data, 'page': 1, 'pages': 1};
    }
    page = keepPage(page);
    final key = jsonOf([fk, page, reload]);
    if (tab == 'list') {
      want('list', key, () async {
        setS(() => busy = true);
        try {
          final k = await pageKeeping(data, page, 10, (p, s) => Api.transfers.list({'page': p, 'pageSize': s, ..._params})); // round 178
          if (still('list', key)) setS(() => data = k.into(data));
        } catch (e) {
          notify(_err(e, 'Could not load entries'), 'bad');
        } finally {
          if (still('list', key)) setS(() => busy = false);
        }
      });
    }
    final rows = maps(data['rows']);
    final pg = n0(data['page']).toInt().clamp(1, 1 << 30);
    final parties = maps(db['parties']).toList()..sort((a, b) => str(a['name']).compareTo(str(b['name'])));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(
          alignment: Alignment.centerLeft,
          child: TabsBar(v: tab, c: (v) => setState(() => tab = v), o: const [
            ['new', 'New entry', 'Plus'],
            ['list', 'Entry list', 'List']
          ])),
      const SizedBox(height: 12),
      if (tab == 'new') AppCard(title: 'New general entry', ic: 'Repeat', child: GeneralEntryForm(onSaved: (_) => setState(() => reload++))),
      if (tab == 'list') ...[
        CardGrid(cols: 4, children: [
          Stat(ic: 'Repeat', k: 'Entries', v: '${n0(data['total']).toInt()}', on: geAll),
          Stat(ic: 'IndianRupee', k: 'Total amount', v: money(asMap(data['summary'])['totalAmount'] ?? 0), on: geAll),
        ]),
        const SizedBox(height: 14),
        AppCard(
          title: 'General entries',
          ic: 'Repeat',
          action: Btn('Export PDF', icon: 'Download', onTap: exportAll),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FilterBar(
                v: fl,
                c: (v) => setState(() => fl = v),
                parties: parties.map((p) => <String, dynamic>{'id': p['id'], 'name': p['name']}).toList(),
                children: [SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search no / party / reference / narration', maxWidth: 260)]),
            Tbl(
              loading: busy,
              empty: 'No general entries in this period',
              // round 38: tap an entry to open its details (all parties paid, when it paid several)
              onRow: (i) => openDetail('entry', {...geVoucher(db, rows[i]), 'ge': rows[i]}),
              h: const ['#', 'No', 'Date', 'To party', 'From party', 'Amount', 'Mode', 'Reference', 'Narration', ''],
              rows: [
                for (var i = 0; i < rows.length; i++)
                  () {
                    final r = rows[i];
                    return [
                      sno(i, pg, n0(data['pageSize'] ?? 10).toInt()),
                      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(str(r['no']), style: ts(w: FontWeight.w700)),
                        if (!truthy(r['posted'])) Text('record only', style: ts(size: 11, color: C.mu)),
                        if (truthy(r['posted']) && truthy(r['bill'])) Text('${r['bill'] == 'GST' ? 'GST' : 'STP'} a/c', style: ts(size: 11, color: C.mu)),
                      ]),
                      fmtD(r['date']),
                      str(r['fromName']),
                      str(r['toName']),
                      money(r['amt']),
                      str(r['mode']).ifEmpty('—'),
                      str(r['ref']).ifEmpty('—'),
                      cut(str(r['nar']).ifEmpty('—'), 220),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        if (canMod(ctl.me, 'general', 'e')) ...[Btn('', icon: 'Pencil', sm: true, tip: 'Edit', onTap: () => edit(r)), const SizedBox(width: 4)],
                        if (canMod(ctl.me, 'general', 'd')) Btn.bad('', icon: 'Trash', sm: true, tip: 'Delete', onTap: () => del(r)),
                      ]),
                    ];
                  }(),
              ],
            ),
            Pager(page: pg, pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p), noLen: true),
          ]),
        ),
      ],
    ]);
  }
}

/// round 102 (desktop app): the search between a General Entry section's title and its (+). It finds parties (GST and
/// STP each), expense heads, income heads and bank / cash accounts; each result shows its category. Enter or a click
/// adds the line with it filled in and the search stays ready for the next one. Enter with nothing typed goes on.
class GeSearch extends StatefulWidget {
  final String side;
  final List<GeHit> Function() hits;
  final void Function(GeHit h) onPick;
  final void Function() onSkip;
  final FocusNode focus;
  const GeSearch({super.key, required this.side, required this.hits, required this.onPick, required this.onSkip, required this.focus});
  @override
  State<GeSearch> createState() => _GeSearchState();
}

class GeHit {
  final String kind, value, bill, name, cat;
  /// round 146: more words the item is found by (a party's company, code, mobile, city)
  final String more;
  const GeHit(this.kind, this.value, this.name, this.cat, [this.bill = '', this.more = '']);
}

/// round 146: a party is also found by its company, code, mobile numbers and city
String _geMore(M p) => [p['company'], p['code'], p['mobile'], p['altMobile'], p['altMobile2'], p['city'], p['group'] ?? p['area']].where(truthy).map(str).join(' ');

/// round 146: the General Entry search – every match (not only the first 10 in book order), best first: a name that
/// starts with the words typed, then a word of the name that starts with them, then the rest (parties before the
/// other kinds when equal). A party's GST and STP lines stay together.
List<GeHit> geFind(List<GeHit> all, String q) {
  if (q.trim().isEmpty) return const [];
  final found = smartFilter(all, q, (GeHit h) => '${h.name} ${h.cat} ${h.more}');
  final t = q.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  int rank(GeHit h) {
    final n = h.name.toLowerCase();
    if (n == t) return 0;
    if (n.startsWith(t)) return 1;
    if (RegExp('(^|[^a-z0-9])${RegExp.escape(t)}').hasMatch(n)) return 2;
    if (n.contains(t)) return 3;
    return 4;
  }

  final idx = {for (var i = 0; i < found.length; i++) found[i]: i};
  final l = [...found]..sort((a, b) {
      final r = rank(a).compareTo(rank(b));
      if (r != 0) return r;
      final k = (a.kind == 'party' ? 0 : 1).compareTo(b.kind == 'party' ? 0 : 1);
      if (k != 0) return k;
      return idx[a]!.compareTo(idx[b]!);
    });
  return l;
}

/// every party / expense / income / bank a General Entry line may take, for [GeSearch]
List<GeHit> geHits(M db, M heads) => [
  for (final p in partiesOf(db).where((p) => !truthy(p['inactive']) && str(p['name']).trim().isNotEmpty)) ...[
    GeHit('party', str(p['id']), str(p['name']), 'Party · GST${p['type'] == 'Supplier' ? ' · Creditor' : ' · Debtor'}', 'GST', _geMore(p)),
    if (!Api.gstOnly && !stpHidden()) GeHit('party', str(p['id']), str(p['name']), 'Party · STP${p['type'] == 'Supplier' ? ' · Creditor' : ' · Debtor'}', 'CASH', _geMore(p)),
  ],
  for (final h in books.catsOf(heads, 'Expense', db)) GeHit('expense', h, h, 'Expense'),
  for (final h in books.catsOf(heads, 'Income', db)) GeHit('income', h, h, 'Income'),
  for (final a in moneyAccts(db).where((a) => !(Api.gstOnly && a == 'Cash'))) GeHit('bank', a, accOpt(db, a), a == 'Cash' ? 'Cash' : 'Bank'),
];

class _GeSearchState extends State<GeSearch> with EntryNode<GeSearch> {
  @override
  FocusNode get entryFocus => widget.focus;
  final ctl = TextEditingController();
  final _sc = ScrollController();
  final _keys = <int, GlobalKey>{};
  int hi = 0;
  List<GeHit> found = const [];

  @override
  void dispose() {
    ctl.dispose();
    _sc.dispose();
    super.dispose();
  }

  // round 146: every party that matches (best first, up to 60) in a list that scrolls – it used to show only the first
  // 10 matches in book order, so a party could be missing when others matched first
  void _find(String q) {
    setState(() {
      hi = 0;
      found = geFind(widget.hits(), q).take(60).toList();
    });
    if (_sc.hasClients) _sc.jumpTo(0);
  }

  void _hiTo(int n) {
    setState(() => hi = n);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _keys[hi]?.currentContext;
      if (c != null && c.mounted) Scrollable.ensureVisible(c, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      final c2 = _keys[hi]?.currentContext;
      if (c2 != null && c2.mounted) Scrollable.ensureVisible(c2, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    });
  }

  void _pick(GeHit h) {
    ctl.clear();
    setState(() => found = const []);
    widget.onPick(h);
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isMetaPressed || hw.isAltPressed) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowDown && found.isNotEmpty) {
      _hiTo(math.min(found.length - 1, hi + 1));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp && found.isNotEmpty) {
      _hiTo(math.max(0, hi - 1));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape && ctl.text.isNotEmpty) {
      ctl.clear();
      _find('');
      return KeyEventResult.handled;
    }
    if ((k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) && !hw.isShiftPressed) {
      if (found.isNotEmpty) {
        _pick(found[hi.clamp(0, found.length - 1)]);
      } else if (ctl.text.trim().isEmpty) {
        widget.onSkip();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final field = SizedBox(
      height: Z.hIn,
      child: stdDensity(
        context,
        Focus(
          onKeyEvent: _key,
          skipTraversal: true,
          canRequestFocus: false,
          child: TextField(
            key: ValueKey('geSearch${widget.side}'),
            controller: ctl,
            focusNode: widget.focus,
            onChanged: _find,
            // round 106 (phone): the keyboard's Done / Search key adds the first result
            onSubmitted: desktopApp ? null : (_) {
              if (found.isNotEmpty) _pick(found.first);
            },
            textInputAction: desktopApp ? null : TextInputAction.search,
            style: ts(),
            decoration: inputDeco(
              ph: 'Search party, expense, income or bank…',
              prefix: Ic('Search', size: 14, color: C.mu),
            ).copyWith(constraints: BoxConstraints.tightFor(height: Z.hIn)),
          ),
        ),
      ),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      field,
      if (found.isNotEmpty || ctl.text.trim().isNotEmpty)
        Container(
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(10), boxShadow: C.shPop),
          child: found.isEmpty
              ? Padding(padding: const EdgeInsets.all(8), child: Text('No party, expense, income or bank matches “${ctl.text.trim()}”', style: ts(size: Z.fsXs, color: C.mu)))
              : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: SingleChildScrollView(
                      controller: _sc,
                      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var n = 0; n < found.length; n++)
                    MouseRegion(
                      key: _keys.putIfAbsent(n, () => GlobalKey()),
                      cursor: SystemMouseCursors.click,
                      onEnter: (_) => setState(() => hi = n),
                      child: GestureDetector(
                        onTap: () => _pick(found[n]),
                        child: Container(
                          key: ValueKey('geHit${widget.side}$n'),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(color: n == hi ? C.acSoft : Colors.transparent, borderRadius: BorderRadius.circular(7)),
                          // round 151: the full name on its own line(s), the type (Party · GST · Debtor) under it – a
                          // narrow box squeezed the name to nothing beside the type tag
                          child: Tooltip(
                            message: '${found[n].name} – ${found[n].cat}',
                            waitDuration: const Duration(milliseconds: 600),
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Ic(switch (found[n].kind) { 'party' => 'Users', 'expense' => 'TrendingDown', 'income' => 'TrendingUp', _ => 'Landmark' }, size: 14, color: C.mu),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                                  Text(found[n].name.isEmpty ? '(no name)' : found[n].name, key: ValueKey('geName${widget.side}$n'), maxLines: 3, softWrap: true, style: ts(w: FontWeight.w600, height: 1.25)),
                                  const SizedBox(height: 2),
                                  Text(found[n].cat, key: ValueKey('geType${widget.side}$n'), maxLines: 2, softWrap: true, style: ts(size: Z.fsXs, w: FontWeight.w600, color: found[n].bill == 'CASH' ? C.warn : C.ac)),
                                ]),
                              ),
                            ]),
                          ),
                        ),
                      ),
                    ),
                      ]),
                    ),
                  ),
                  Padding(padding: const EdgeInsets.fromLTRB(8, 4, 8, 2), child: Text(desktopApp ? '↑ ↓ choose · Enter adds the line · Esc clears' : 'Tap a result to add the line', style: ts(size: 11, color: C.mu))),
                ]),
        ),
    ]);
  }
}
