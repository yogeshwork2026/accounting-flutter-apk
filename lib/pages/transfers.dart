// Port of transfers.jsx (Transfer: Contra between your own Cash / bank / OD / UPI accounts) and generalEntry.jsx
// (General Entry: one party paid another party on your behalf; posts Dr To party / Cr From party in the GST or Cash account).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../app/ctl.dart';
import 'common.dart';
import 'party_picker.dart' show PartyBox;

bool _isDeposit(M v) => v['cr'] == 'Cheque' || v['dr'] == 'Cheque';
String _err(Object e, String d) => e is ApiError ? e.message : d;

// ───────────────────────── Transfer ─────────────────────────
class TransferForm extends StatefulWidget {
  final M? init;
  final VoidCallback? onSaved, onCancel;
  const TransferForm({super.key, this.init, this.onSaved, this.onCancel});
  @override
  State<TransferForm> createState() => _TransferFormState();
}

class _TransferFormState extends State<TransferForm> {
  M get db => store.db!;
  M? get init => widget.init;
  late M f = init != null
      ? {'date': init!['date'], 'from': str(init!['cr']), 'to': str(init!['dr']), 'amt': str(init!['amt']), 'nar': str(init!['nar'])}
      : {'date': today(), 'from': '', 'to': '', 'amt': '', 'nar': ''};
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
    final dbx = init != null ? {...db, 'vouchers': maps(db['vouchers']).where((v) => v['id'] != init!['id']).toList()} : db;
    final balErr = checkPayBalance(dbx, str(f['from']), n0(f['amt']));
    if (balErr.isNotEmpty) return notify(balErr);
    final body = {'date': f['date'], 'type': 'Contra', 'dr': f['to'], 'cr': f['from'], 'amt': r2(n0(f['amt'])), 'nar': str(f['nar']).trim().ifEmpty('Transfer'), 'cat': 'Transfer'};
    setState(() => busy = true);
    try {
      if (init != null) {
        await Api.vouchers.update(str(init!['id']), body);
      } else {
        await Api.vouchers.create(body);
      }
      notify('${init != null ? 'Updated' : 'Saved'} transfer of ${money(n0(f['amt']))} from ${acc(db, f['from'])} to ${acc(db, f['to'])}', 'ok');
      if (init == null) f = {'date': f['date'], 'from': '', 'to': '', 'amt': '', 'nar': ''};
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
    final opts = moneyAccts(db).map((a) => [a, acc(db, a)]).toList();
    final fromOpts = [
      ['Cash', acc(db, 'Cash'), 'available ${money(availToPay(db, 'Cash'))}'],
      ...banksThatCanPay(db, f['amt'], init?['cr']).map((b) => [str(b['id']), acc(db, b['id']), 'available ${money(availToPay(db, str(b['id'])))}']),
    ];
    final avail = str(f['from']).isNotEmpty ? r2(availToPay(db, str(f['from'])) + (init != null && init!['cr'] == f['from'] ? n0(init!['amt']) : 0)) : null;
    String e(String k) => tried ? str(errs[k]) : '';
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyS, control: true): save},
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Grid(cols: 2, children: [
          Fld(l: 'Date', t: 'date', req: true, v: f['date'], c: (v) => set('date', v), e: e('date')),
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
        Fld(l: 'Note', v: f['nar'], c: (v) => set('nar', v), ph: 'e.g. Cash deposited in HDFC'),
        const SizedBox(height: 8),
        Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
          Text('Ctrl + S = save', style: ts(size: 12, color: C.mu)),
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (widget.onCancel != null) ...[Btn('Cancel', onTap: widget.onCancel), const SizedBox(width: 8)],
            Btn.primary(init != null ? 'Update transfer' : 'Save transfer', icon: 'Save', onTap: busy ? null : save),
          ]),
        ]),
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
  M fl = {'from': range('month')[0], 'to': range('month')[1]};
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
      await Api.vouchers.remove(str(v['id']));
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
    }
    page = keepPage(page);
    final key = jsonOf([fk, page, reload]);
    if (tab == 'list') {
      want('list', key, () async {
        setS(() => busy = true);
        try {
          final d = await Api.vouchers.list({
            'type': 'Contra',
            'page': page,
            'pageSize': 10,
            if (truthy(fl['from'])) 'from': fl['from'],
            if (truthy(fl['to'])) 'to': fl['to'],
            if (q.isNotEmpty) 'search': q,
            if (ac.isNotEmpty) 'account': ac,
          });
          if (still('list', key)) setS(() => data = more(data, listOf(d)));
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
              Tbl(h: const ['Account', 'Balance', 'Can pay'], rows: moneyAccts(db).map((a) => [acc(db, a), money(bal(db, a)), money(availToPay(db, a))]).toList()),
              const SizedBox(height: 6),
              Text('"Can pay" includes the sanctioned limit of an OD account.', style: ts(size: Z.fsXs, color: C.mu)),
              if (recent.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text('Recent transfers', style: ts(w: FontWeight.w700)),
                const SizedBox(height: 6),
                Tbl(h: const ['Date', 'From', 'To', 'Amount'], rows: recent.take(5).map((v) => [str(v['date']), acc(db, v['cr']), acc(db, v['dr']), money(v['amt'])]).toList()),
              ],
            ]),
          ),
        ]),
      if (tab == 'list') ...[
        FilterBar(v: fl, c: (v) => setState(() => fl = v)),
        CardGrid(cols: 3, children: [
          Stat(ic: 'Repeat', k: 'Total transferred', v: money(tot), sub: truthy(fl['from']) || truthy(fl['to']) ? 'In selected period' : 'All time'),
          Stat(ic: 'Receipt', k: 'Entries', v: '${n0(data['total']).toInt()}'),
          Stat(ic: 'Landmark', k: 'Accounts', v: '${moneyAccts(db).length}', sub: 'Cash, bank, OD & UPI'),
        ]),
        const SizedBox(height: 14),
        AppCard(
          title: 'Transfer register',
          action: Btn('Export Excel',
              icon: 'Download',
              onTap: () => csv('transfers-${str(fl['from']).ifEmpty('all')}-${str(fl['to']).ifEmpty('all')}', ['Date', 'From', 'To', 'Note', 'Amount'],
                  rows.map((v) => [v['date'], acc(db, v['cr']), acc(db, v['dr']), v['nar'], v['amt']]).toList())),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
              SizedBox(
                  width: isPhone(context) ? double.infinity : 220,
                  child: Fld(l: 'Account', ns: true, v: ac, c: (v) => setState(() => ac = v), o: [
                    ['', 'All accounts'],
                    ...moneyAccts(db).map((a) => [a, acc(db, a)])
                  ])),
              Padding(padding: const EdgeInsets.only(bottom: 4), child: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Note', maxWidth: 260)),
            ]),
            const SizedBox(height: 8),
            Tbl(
              loading: busy,
              empty: 'No transfers recorded',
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
                            Btn('', icon: 'Pencil', sm: true, tip: 'Edit', onTap: () => edit(rows[i])),
                            const SizedBox(width: 6),
                            Btn.bad('', icon: 'Trash', sm: true, tip: 'Delete', onTap: () => del(rows[i])),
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
M _geBlank() => {'date': today(), 'from': '', 'to': '', 'amt': '', 'mode': 'Cash', 'ref': '', 'nar': ''};

/// receivable / payable of every party (same figures as Debtors & Creditors): { id: { recv: {t,g,c}, pay: {t,g,c} } }
Future<M> loadPartyBalances() async {
  final d = await Api.report('debtors-creditors', {'tab': 'all', 'page': 1, 'pageSize': 100000});
  final m = <String, dynamic>{};
  for (final r in maps(asMap(d)['rows'])) {
    final e = (m[str(r['id'])] ??= <String, dynamic>{}) as Map;
    e[str(r['side'])] = {'t': n0(r['total']), 'g': n0(r['g']), 'c': n0(r['c'])};
  }
  return m;
}

class GeneralEntryForm extends StatefulWidget {
  final M? init;
  final void Function(dynamic r)? onSaved;
  final VoidCallback? onCancel;
  const GeneralEntryForm({super.key, this.init, this.onSaved, this.onCancel});
  @override
  State<GeneralEntryForm> createState() => _GeneralEntryFormState();
}

class _GeneralEntryFormState extends State<GeneralEntryForm> with Refetch {
  M get db => store.db!;
  M? get init => widget.init;
  late M f = init != null ? {..._geBlank(), ...init!, 'amt': str(init!['amt'])} : _geBlank();
  M err = {};
  M b = {};
  bool busy = false;
  void s(String k, String v) => setState(() {
        f[k] = v;
        err[k] = '';
      });
  String name(dynamic id) => str(maps(db['parties']).firstWhere((p) => p['id'] == id, orElse: () => {})['name']);
  bool get memo => init?['id'] != null && !truthy(init!['posted']);

  String? _sideHint(dynamic id, String side) {
    if (str(id).isEmpty) return null;
    final a = n0(asMap(asMap(b[str(id)])[side])['t']);
    return a > 0.005 ? (side == 'recv' ? 'To receive ' : 'To pay ') + money(a) : null;
  }

  List<List<dynamic>> sideOpts(String side) {
    final l = maps(db['parties']).map((p) => {'p': p, 'a': n0(asMap(asMap(b[str(p['id'])])[side])['t'])}).toList()
      ..sort((x, y) {
        final c = n0(y['a']).compareTo(n0(x['a']));
        return c != 0 ? c : str(asMap(x['p'])['name']).compareTo(str(asMap(y['p'])['name']));
      });
    return l.map((e) {
      final p = asMap(e['p']);
      return [
        p['id'],
        str(p['name']),
        [(side == 'recv' ? 'To receive ' : 'To pay ') + money(e['a']), p['type'] == 'Supplier' ? 'Creditor' : 'Debtor', p['code'], p['area'] ?? p['city']].where(truthy).map(str).join(' · ')
      ];
    }).toList();
  }

  String autoBill(dynamic id) {
    final r = asMap(asMap(b[str(id)])['recv']);
    return r.isNotEmpty && n0(r['g']) > n0(r['c']) ? 'GST' : 'CASH';
  }

  String get bill => str(f['bill']).ifEmpty(str(init?['bill']).ifEmpty(autoBill(f['from'])));

  List<double>? after(dynamic id, String side, int sign) {
    final x = asMap(asMap(b[str(id)])[side]);
    if (x.isEmpty || !(n0(f['amt']) > 0)) return null;
    final now = bill == 'GST' ? n0(x['g']) : n0(x['c']);
    return [now, (now + sign * n0(f['amt'])).clamp(0, double.infinity).toDouble()];
  }

  bool check() {
    final e = <String, dynamic>{};
    if (str(f['date']).isEmpty) e['date'] = 'Select the date';
    if (str(f['from']).isEmpty) e['from'] = 'Select the party who paid';
    if (str(f['to']).isEmpty) e['to'] = 'Select the party who received';
    if (str(f['from']).isNotEmpty && f['from'] == f['to']) e['to'] = 'From party and To party must be different';
    if (!(n0(f['amt']) > 0)) e['amt'] = 'Amount must be more than 0';
    setState(() => err = e);
    return e.isEmpty;
  }

  Future<void> save() async {
    if (busy || !check()) return;
    setState(() => busy = true);
    try {
      final body = {...f, 'amt': n0(f['amt']), 'bill': bill};
      final id = init?['id'];
      final r = id != null ? await Api.transfers.update(str(id), body) : await Api.transfers.create(body);
      notify('${id != null ? 'Updated' : 'Saved'} general entry ${str(asMap(r)['no'])}: ${name(f['from'])} → ${name(f['to'])} ${money(n0(f['amt']))}', 'ok');
      final wasMemo = memo;
      if (id == null) setState(() => f = {..._geBlank(), 'date': f['date'], 'mode': f['mode']});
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
    want('bal', 'b', () async {
      try {
        final m = await loadPartyBalances();
        setS(() => b = m);
      } catch (_) {}
    });
    final a = after(f['from'], 'recv', -1), z = after(f['to'], 'pay', -1);
    final nf = str(f['from']).isNotEmpty ? name(f['from']) : 'the From party', nt = str(f['to']).isNotEmpty ? name(f['to']) : 'the To party';
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyS, control: true): save},
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Grid(cols: 3, children: [
          Fld(l: 'Date', t: 'date', req: true, v: f['date'], c: (v) => s('date', v), e: str(err['date'])),
          // round 34: the standard party selection page (Debtors + Creditors, search, type tag) instead of dropdowns
          PartyBox(l: 'From party (paid by)', req: true, v: str(f['from']), c: (v) => s('from', v), title: 'From party (paid by)', e: str(err['from']).isEmpty ? null : str(err['from']), hint: _sideHint(f['from'], 'recv')),
          PartyBox(l: 'To party (paid to)', req: true, v: str(f['to']), c: (v) => s('to', v), title: 'To party (paid to)', prefer: 'Supplier', e: str(err['to']).isEmpty ? null : str(err['to']), hint: _sideHint(f['to'], 'pay')),
          Fld(l: 'Amount (₹)', t: 'number', req: true, v: f['amt'], c: (v) => s('amt', v), e: str(err['amt']), hint: n0(f['amt']) > 0 ? money(n0(f['amt'])) : null),
          Fld(l: 'Mode', ns: true, v: f['mode'], c: (v) => s('mode', v), o: GE_MODES.map((m) => [m, m]).toList()),
          Fld(l: 'Reference (cheque / UTR no)', v: f['ref'], c: (v) => s('ref', v), noCaps: true, noCheck: true),
        ]),
        Fld(l: 'Narration', v: f['nar'], c: (v) => s('nar', v), ph: 'e.g. Paid on our behalf for the March bill', noCheck: true),
        const SizedBox(height: 6),
        if (memo)
          _note([Text('This entry was saved before balances were linked, so it stays a record only and does not change any balance.', style: ts(size: 12.5, color: C.mu))])
        else ...[
          Row(children: [
            Text('Account', style: ts(size: 12.5, color: C.mu)),
            const SizedBox(width: 8),
            Seg(v: bill, c: (v) => s('bill', v), o: const [
              ['GST', 'GST'],
              ['CASH', 'Cash']
            ]),
          ]),
          const SizedBox(height: 6),
          _note([
            Text.rich(TextSpan(style: ts(size: 12.5, color: C.mu), children: [
              const TextSpan(text: 'Saving lowers what '),
              TextSpan(text: nf, style: ts(size: 12.5, w: FontWeight.w700, color: C.tx)),
              const TextSpan(text: ' owes you and what you owe '),
              TextSpan(text: nt, style: ts(size: 12.5, w: FontWeight.w700, color: C.tx)),
              TextSpan(text: ' by the same amount (${bill == 'GST' ? 'GST' : 'Cash'} account). Cash and Bank do not change.'),
            ])),
            if (a != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${name(f['from'])} to receive: ${money(a[0])} → ${money(a[1])}', style: ts(size: 12.5, w: FontWeight.w600))),
            if (z != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text('${name(f['to'])} to pay: ${money(z[0])} → ${money(z[1])}', style: ts(size: 12.5, w: FontWeight.w600))),
          ]),
        ],
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Btn.primary(init?['id'] != null ? 'Update entry' : 'Save entry', icon: 'Save', onTap: busy ? null : save),
          if (widget.onCancel != null) Btn('Cancel', onTap: widget.onCancel),
          if (!isPhone(context)) Text('Ctrl + S = save', style: ts(size: 12, color: C.mu)),
        ]),
      ]),
    );
  }

  Widget _note(List<Widget> c) => Container(
        padding: const EdgeInsets.all(10),
        margin: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(color: C.hd, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(8)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: c),
      );
}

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
  late M fl = {'from': nav?['from'] ?? range('month')[0], 'to': nav?['to'] ?? range('month')[1], 'party': str(nav?['party'])};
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
    csv('general-entries', ['No', 'Date', 'From party', 'To party', 'Amount', 'Mode', 'Reference', 'Narration', 'By'],
        rows.map((r) => [r['no'], r['date'], r['fromName'], r['toName'], r['amt'], r['mode'], r['ref'], r['nar'], r['by']]).toList());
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
    }
    page = keepPage(page);
    final key = jsonOf([fk, page, reload]);
    if (tab == 'list') {
      want('list', key, () async {
        setS(() => busy = true);
        try {
          final d = await Api.transfers.list({'page': page, 'pageSize': 10, ..._params});
          if (still('list', key)) setS(() => data = more(data, listOf(d)));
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
          Stat(ic: 'Repeat', k: 'Entries', v: '${n0(data['total']).toInt()}'),
          Stat(ic: 'IndianRupee', k: 'Total amount', v: money(asMap(data['summary'])['totalAmount'] ?? 0)),
        ]),
        const SizedBox(height: 14),
        AppCard(
          title: 'General entries',
          ic: 'Repeat',
          action: Btn('Export', icon: 'Download', onTap: exportAll),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FilterBar(
                v: fl,
                c: (v) => setState(() => fl = v),
                parties: parties.map((p) => <String, dynamic>{'id': p['id'], 'name': p['name']}).toList(),
                children: [SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search no / party / reference / narration', maxWidth: 260)]),
            Tbl(
              loading: busy,
              empty: 'No general entries in this period',
              h: const ['#', 'No', 'Date', 'From party', 'To party', 'Amount', 'Mode', 'Reference', 'Narration', ''],
              rows: [
                for (var i = 0; i < rows.length; i++)
                  () {
                    final r = rows[i];
                    return [
                      sno(i, pg, n0(data['pageSize'] ?? 10).toInt()),
                      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(str(r['no']), style: ts(w: FontWeight.w700)),
                        if (!truthy(r['posted'])) Text('record only', style: ts(size: 11, color: C.mu)),
                        if (truthy(r['posted']) && truthy(r['bill'])) Text('${r['bill'] == 'GST' ? 'GST' : 'Cash'} a/c', style: ts(size: 11, color: C.mu)),
                      ]),
                      fmtD(r['date']),
                      str(r['fromName']),
                      str(r['toName']),
                      money(r['amt']),
                      str(r['mode']).ifEmpty('—'),
                      str(r['ref']).ifEmpty('—'),
                      cut(str(r['nar']).ifEmpty('—'), 220),
                      Row(mainAxisSize: MainAxisSize.min, children: [
                        Btn('', icon: 'Pencil', sm: true, tip: 'Edit', onTap: () => edit(r)),
                        const SizedBox(width: 4),
                        Btn.bad('', icon: 'Trash', sm: true, tip: 'Delete', onTap: () => del(r)),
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
