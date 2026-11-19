// Port of transfers.jsx (Transfer: Contra between your own Cash / bank / OD / UPI accounts) and generalEntry.jsx
// (General Entry: one party paid another party on your behalf; posts Dr To party / Cr From party in the GST or Cash account).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../app/ctl.dart';
import 'common.dart';
import 'party_picker.dart' show PartyBox;
import 'details.dart';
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
      : {'date': today(), 'from': '', 'to': '', 'amt': '', 'nar': '', 'cat': widget.cat};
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
    final opts = moneyAccts(db).map((a) => [a, acc(db, a)]).toList();
    final fromOpts = [
      ['Cash', acc(db, 'Cash'), 'available ${money(availToPay(db, 'Cash'))}'],
      ...banksThatCanPay(db, f['amt'], init?['cr']).map((b) => [str(b['id']), acc(db, b['id']), 'available ${money(availToPay(db, str(b['id'])))}']),
    ];
    final avail = str(f['from']).isNotEmpty ? r2(availToPay(db, str(f['from'])) + (truthy(init?['id']) && init!['cr'] == f['from'] ? n0(init!['amt']) : 0)) : null;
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
        // round 41: no Category on a transfer (an old transfer keeps the category it was saved with)
        Fld(l: 'Note', v: f['nar'], c: (v) => set('nar', v), ph: 'e.g. Cash deposited in HDFC'),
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
              sub: 'Cash, bank, OD & UPI',
              on: () => openListPage('Cash, bank, OD & UPI accounts',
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
                    ...moneyAccts(db).map((a) => [a, acc(db, a)])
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

/// Round 50: one General Entry, split. The main party ("To party") gives the amount; it is spread over one or more
/// "From party" lines and expense category lines. All the lines go in ONE entry (one GE number). The entry cannot be
/// saved while any part of the amount is left over (or the lines add up to more than it).
/// Each line is { 'k': key, 'kind': 'party' | 'expense', 'to': party id, 'head': category, 'amt': text }.
class GeneralEntryForm extends StatefulWidget {
  final M? init;
  final void Function(dynamic r)? onSaved;
  final VoidCallback? onCancel;
  final List<M>? devLines; // development only: lines filled on open (screenshots)
  final String cat; // round 39: the group picked on the page
  final String? devKind; // development only: open with an expense category line
  final String? devFrom, devAmt; // development only: the main party and amount (screenshots)
  final bool devSave; // development only: press Save once on open (the "amount left" prompt)
  const GeneralEntryForm({super.key, this.init, this.onSaved, this.onCancel, this.devLines, this.cat = '', this.devKind, this.devFrom, this.devAmt, this.devSave = false});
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
        str(l['kind']) == 'expense' || (str(l['to']).isEmpty && str(l['head']).isNotEmpty)
            ? {'kind': 'expense', 'to': '', 'head': str(l['head']), 'amt': numStr(n0(l['amt']))}
            : {'kind': 'party', 'to': str(l['to']), 'head': '', 'amt': numStr(n0(l['amt']))},
    ];
  }
  if (str(v['kind']) == 'expense' || (str(v['to']).isEmpty && str(v['head']).isNotEmpty)) {
    return [
      {'kind': 'expense', 'to': '', 'head': str(v['head']), 'amt': str(v['amt'] ?? '')},
    ];
  }
  if (str(v['to']).isEmpty && v['id'] == null) return [];
  return [
    {'kind': 'party', 'to': str(v['to']), 'head': '', 'amt': str(v['amt'] ?? '')},
  ];
}

class _GeneralEntryFormState extends State<GeneralEntryForm> with Refetch {
  M get db => store.db!;
  M? get init => widget.init;
  late M f = init != null
      ? {..._geBlank(), ...init!, 'amt': init!['amt'] == null || str(init!['amt']).isEmpty ? '' : numStr(n0(init!['amt']))}
      : {..._geBlank(), 'cat': widget.cat, if (widget.devFrom != null) 'from': widget.devFrom, if (widget.devAmt != null) 'amt': widget.devAmt};
  M heads = {};
  int _k = 0;
  M _key(M l) => {...l, 'k': ++_k};
  late List<M> lines = _start();
  List<M> _start() {
    if (widget.devLines != null) {
      return [for (final l in widget.devLines!) _key({'kind': str(l['kind']).ifEmpty('party'), 'to': str(l['to']), 'head': str(l['head']), 'amt': str(l['amt'])})];
    }
    final l = geLinesOf(init).map(_key).toList();
    if (l.isNotEmpty) {
      // a request from the Pending tab of round 49 had no total: the lines are the amount
      if (str(f['amt']).isEmpty || n0(f['amt']) == 0) f['amt'] = numStr(r2(sum(l, (x) => n0(x['amt']))));
      return l;
    }
    return [
      if (widget.devKind == 'expense') _key({'kind': 'expense', 'to': '', 'head': '', 'amt': ''}) else _key({'kind': 'party', 'to': '', 'head': '', 'amt': ''}),
    ];
  }

  List<int> _of(String kind) => [for (var i = 0; i < lines.length; i++) if (lines[i]['kind'] == kind) i];
  double get amt => r2(n0(f['amt']));
  double get given => r2(sum(lines, (l) => n0(l['amt'])));
  double get left => r2(amt - given);
  // round 51: a line's amount typed by hand stays; a line filled by itself ('auto') takes what is left
  void sl(int i, String k, String v) => setState(() {
        lines[i] = {...lines[i], k: v, if (k == 'amt') 'auto': false};
        // a party / category picked on a line with no amount gets what is still left
        if ((k == 'to' || k == 'head') && v.isNotEmpty && str(lines[i]['amt']).trim().isEmpty && left > 0.005) lines[i] = {...lines[i], 'amt': numStr(left), 'auto': true};
        err['l$i'] = '';
        err['left'] = '';
      });

  /// round 51: the To party's amount goes to the From party lines by itself – the line filled by itself (the first line
  /// of a new entry) takes the amount less what the other lines already have
  void setAmt(String v) => setState(() {
        f['amt'] = v;
        err['amt'] = '';
        err['left'] = '';
        final i = lines.lastIndexWhere((l) => l['auto'] == true || (str(l['amt']).trim().isEmpty && lines.length == 1));
        if (i < 0) return;
        double others = 0;
        for (var j = 0; j < lines.length; j++) {
          if (j != i) others += n0(lines[j]['amt']);
        }
        final rest = r2(amt - others);
        lines[i] = {...lines[i], 'amt': rest > 0.005 ? numStr(rest) : '', 'auto': true};
      });
  M err = {};
  M b = {};
  bool busy = false;
  void s(String k, String v) => setState(() {
        f[k] = v;
        err[k] = '';
        err['left'] = '';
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

  String get bill => str(f['bill']).ifEmpty(str(init?['bill']).ifEmpty(autoBill(f['from'])));

  List<double>? after(dynamic id, String side, int sign, double a) {
    final x = asMap(asMap(b[str(id)])[side]);
    if (x.isEmpty || !(a > 0)) return null;
    final now = bill == 'GST' ? n0(x['g']) : n0(x['c']);
    return [now, (now + sign * a).clamp(0, double.infinity).toDouble()];
  }

  // round 51: a new line gets what is still left of the amount
  void addLine(String kind, [double? a]) => setState(() {
        final x = a ?? (left > 0.005 ? left : null);
        lines.add(_key({'kind': kind, 'to': '', 'head': '', 'amt': x != null && x > 0 ? numStr(x) : '', 'auto': x != null && x > 0}));
        err['left'] = '';
      });

  bool check() {
    final e = <String, dynamic>{};
    if (str(f['date']).isEmpty) e['date'] = 'Select the date';
    if (str(f['from']).isEmpty) e['from'] = 'Select the To party';
    if (!(amt > 0)) e['amt'] = 'Amount must be more than 0';
    final seenP = <String>{}, seenH = <String>{};
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      if (l['kind'] == 'expense') {
        final h = str(l['head']);
        if (h.isEmpty) {
          e['l$i'] = 'Select the expense category';
        } else if (!seenH.add(h.toLowerCase())) {
          e['l$i'] = 'This category is already on another line';
        } else if (!(n0(l['amt']) > 0)) {
          e['l$i'] = 'Amount must be more than 0';
        }
      } else {
        final to = str(l['to']);
        if (to.isEmpty) {
          e['l$i'] = 'Select the From party';
        } else if (to == str(f['from'])) {
          e['l$i'] = 'Must be different from the To party';
        } else if (!seenP.add(to)) {
          e['l$i'] = 'This party is already on another line';
        } else if (!(n0(l['amt']) > 0)) {
          e['l$i'] = 'Amount must be more than 0';
        }
      }
    }
    if (lines.isEmpty) e['left'] = 'Add a From party or an expense category';
    setState(() => err = e);
    return e.isEmpty;
  }

  /// round 50: what is left of the amount must go somewhere before the entry is saved
  Future<void> _askLeft() async {
    final over = left < 0;
    final msg = over
        ? 'The lines add up to ${money(given)}, which is ${money(-left)} more than the amount ${money(amt)}.\nLower a line, or raise the amount.'
        : '${money(left)} of ${money(amt)} from ${name(f['from']).ifEmpty('the To party')} is not distributed yet.\nWhich party should receive the remaining ${money(left)}? You can also put it on an expense category.';
    setState(() => err['left'] = over ? 'The lines are ${money(-left)} more than the amount' : '${money(left)} is still left to distribute');
    final r = await showDialog<String>(
      context: rootCtx,
      barrierColor: C.overlay,
      builder: (ctx) => ModalBox(
        title: over ? 'More than the amount' : 'Amount left: ${money(left)}',
        maxWidth: 460,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final l in msg.split('\n')) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(l, style: ts(size: 14, height: 1.5))),
              Text('The entry is not saved until the whole amount is distributed.', style: ts(size: 12.5, color: C.mu)),
            ]),
          ),
          Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
            Btn('Go back', onTap: () => Navigator.of(ctx).pop(null)),
            if (!over) ...[
              Btn('Expense category for ${money(left)}', icon: 'TrendingDown', onTap: () => Navigator.of(ctx).pop('expense')),
              Btn.primary('Another party for ${money(left)}', icon: 'Users', onTap: () => Navigator.of(ctx).pop('party')),
            ],
          ]),
        ]),
      ),
    );
    if (r == 'party' || r == 'expense') addLine(r!, left);
  }

  Future<void> save() async {
    if (busy || !check()) return;
    if (left.abs() > 0.005) return _askLeft();
    setState(() => busy = true);
    try {
      final id = init?['id'];
      final ls = [
        for (final l in lines)
          l['kind'] == 'expense' ? {'kind': 'expense', 'head': str(l['head']), 'amt': r2(n0(l['amt']))} : {'kind': 'party', 'to': str(l['to']), 'amt': r2(n0(l['amt']))},
      ];
      final body = {
        for (final k in ['id', 'date', 'from', 'mode', 'ref', 'nar']) if (f[k] != null) k: f[k],
        'cat': str(f['cat']),
        'bill': bill,
        'amt': amt,
        'lines': ls,
      }..remove(id == null ? 'id' : '_');
      final r = id == null ? await Api.transfers.create(body) : await Api.transfers.update(str(id), body);
      final what = [for (final l in ls) l['kind'] == 'expense' ? '${l['head']} (expense) ${money(l['amt'])}' : '${name(l['to'])} ${money(l['amt'])}'].join(', ');
      final no = str(asMap(r)['base']).ifEmpty(str(asMap(r)['no']));
      if (asMap(r)['pending'] != true) notify('${id == null ? 'Saved' : 'Updated'} general entry $no: ${name(f['from'])} ${money(amt)} → $what', 'ok');
      final wasMemo = memo;
      if (id == null) {
        setState(() {
          f = {..._geBlank(), 'date': f['date'], 'mode': f['mode'], 'cat': f['cat']};
          lines = [_key({'kind': 'party', 'to': '', 'head': '', 'amt': ''})];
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
    want('bal', 'b', () async {
      try {
        final m = await loadPartyBalances();
        setS(() => b = m);
      } catch (_) {}
    });
    want('heads', 'h', () async {
      final h = await Api.headsGet();
      if (h is Map) setS(() => heads = Map<String, dynamic>.from(h));
    });
    final a = after(f['from'], 'recv', -1, given > 0 ? given : amt);
    final nf = str(f['from']).isNotEmpty ? name(f['from']) : 'the To party';
    final pIdx = _of('party'), hIdx = _of('expense');
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyS, control: true): save},
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Grid(cols: 3, children: [
          Fld(l: 'Date', t: 'date', req: true, v: f['date'], c: (v) => s('date', v), e: str(err['date'])),
          // round 50: the main party is now "To party" (it was "From party (paid by)"); it is shown on top
          PartyBox(
              l: 'To party',
              req: true,
              v: str(f['from']),
              c: (v) => setState(() {
                    f['from'] = v;
                    err['from'] = '';
                    // a From party line with the same party is emptied, so the same money is never on both sides
                    for (var i = 0; i < lines.length; i++) {
                      if (str(lines[i]['to']) == v) lines[i] = {...lines[i], 'to': ''};
                    }
                  }),
              title: 'To party',
              exclude: {...lines.map((l) => str(l['to'])).where((x) => x.isNotEmpty)},
              e: str(err['from']).isEmpty ? null : str(err['from']),
              hint: _sideHint(f['from'], 'recv')),
          Fld(l: 'Amount (₹)', t: 'number', req: true, v: f['amt'], c: setAmt, e: str(err['amt']), hint: amt > 0 ? money(amt) : null),
          Fld(l: 'Mode', ns: true, v: f['mode'], c: (v) => s('mode', v), o: GE_MODES.map((m) => [m, m]).toList()),
          Fld(l: 'Reference (cheque / UTR no)', v: f['ref'], c: (v) => s('ref', v), noCaps: true, noCheck: true),
        ]),
        _box(
          'From parties',
          'Distribute the amount to one or more parties',
          'Users',
          [for (final i in pIdx) _lineRow(i)],
          Btn('Add party', icon: 'Plus', sm: true, onTap: () => addLine('party')),
          pIdx.isEmpty ? 'No party yet' : null,
        ),
        // round 50: the expense categories of the same entry, under the parties
        _box(
          'Expense categories',
          'Put part of the amount on an expense of the shop',
          'TrendingDown',
          [for (final i in hIdx) _lineRow(i)],
          Btn('Add category', icon: 'Plus', sm: true, onTap: () => addLine('expense')),
          hIdx.isEmpty ? 'No expense category (optional)' : null,
        ),
        _leftBar(),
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
              const TextSpan(text: 'One entry. Saving lowers what '),
              TextSpan(text: nf, style: ts(size: 12.5, w: FontWeight.w700, color: C.tx)),
              TextSpan(text: ' owes you by ${amt > 0 ? money(amt) : 'the amount'} (${bill == 'GST' ? 'GST' : 'Cash'} account, one line in its ledger), lowers what you owe each From party by its own amount, and adds each expense line to its category. Cash and Bank do not change.'),
            ])),
            if (a != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${name(f['from'])} to receive: ${money(a[0])} → ${money(a[1])}', style: ts(size: 12.5, w: FontWeight.w600))),
            for (final i in pIdx)
              if (after(lines[i]['to'], 'pay', -1, n0(lines[i]['amt'])) case final y?)
                Padding(padding: const EdgeInsets.only(top: 2), child: Text('${name(lines[i]['to'])} to pay: ${money(y[0])} → ${money(y[1])}', style: ts(size: 12.5, w: FontWeight.w600))),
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

  /// round 50: Amount · Distributed · Left, and what to do with what is left
  Widget _leftBar() {
    final over = left < -0.005, open = left > 0.005, done = !over && !open && amt > 0;
    final tone = over ? C.bad : open ? C.warn : C.ok;
    Widget cell(String k, String v, [Color? c]) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(k, style: ts(size: 11.5, color: C.mu)),
          Text(v, style: ts(w: FontWeight.w700, color: c)),
        ]);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: over ? C.badBg : open ? C.warnBg : C.okBg,
        border: Border.all(color: over ? C.bad : open ? C.warnBd : C.ok, width: str(err['left']).isNotEmpty ? 1.6 : 1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 22, runSpacing: 6, children: [
          cell('Amount', money(amt)),
          cell('Distributed', money(given)),
          cell(over ? 'More than the amount' : 'Left', money(left.abs()), tone),
        ]),
        if (open || over) ...[
          const SizedBox(height: 6),
          Text(
            over
                ? 'The lines are ${money(-left)} more than the amount. Lower a line or raise the amount – the entry cannot be saved like this.'
                : 'Which party should receive the remaining ${money(left)}? The entry cannot be saved until the whole amount is distributed.',
            style: ts(size: 12.5, w: FontWeight.w600, color: tone),
          ),
          if (open) ...[
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 6, children: [
              Btn('Another party for ${money(left)}', icon: 'Users', sm: true, onTap: () => addLine('party', left)),
              Btn('Expense category for ${money(left)}', icon: 'TrendingDown', sm: true, onTap: () => addLine('expense', left)),
            ]),
          ],
        ] else if (done)
          Padding(padding: const EdgeInsets.only(top: 4), child: Text('The whole amount is distributed.', style: ts(size: 12.5, color: C.ok, w: FontWeight.w600))),
      ]),
    );
  }

  Widget _box(String t, String sub, String ic, List<Widget> rows, Widget add, String? empty) => Container(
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
          Align(alignment: Alignment.centerLeft, child: add),
        ]),
      );

  /// one line: a From party (or an expense category), its amount and remove; on a phone the party takes the full
  /// width and the amount goes under it
  Widget _lineRow(int i) {
    final l = lines[i], exp = l['kind'] == 'expense';
    final pos = _of(str(l['kind'])).indexOf(i) + 1;
    final Widget who = exp
        ? Fld(
            l: 'Category',
            req: true,
            ns: true,
            v: str(l['head']),
            c: (v) => sl(i, 'head', v),
            e: str(err['l$i']),
            o: [
              ['', 'Select the expense category'],
              ...asList(heads['expCats']).map((c) => [str(c), str(c)]),
            ],
            onNew: () async {
              final h = await addCategory(heads, 'Expense');
              if (h != null && mounted) {
                final x = asList(h['expCats']).map(str).toList();
                setState(() {
                  heads = h;
                  if (x.isNotEmpty) lines[i] = {...lines[i], 'head': x.last};
                });
              }
            },
          )
        : PartyBox(
            l: 'From party',
            req: true,
            v: str(l['to']),
            c: (v) => sl(i, 'to', v),
            title: 'From party $pos',
            prefer: 'Supplier',
            // the To party and the parties already on another line are not offered again
            exclude: {
              if (str(f['from']).isNotEmpty) str(f['from']),
              for (var j = 0; j < lines.length; j++)
                if (j != i && str(lines[j]['to']).isNotEmpty) str(lines[j]['to']),
            },
            e: str(err['l$i']).isEmpty ? null : str(err['l$i']),
            hint: _sideHint(l['to'], 'pay'));
    final amtF = Fld(l: 'Amount (₹)', t: 'number', req: true, v: l['amt'], c: (v) => sl(i, 'amt', v), hint: n0(l['amt']) > 0 ? money(n0(l['amt'])) : null);
    final del = lines.length > 1
        ? Btn.bad('', icon: 'Trash', sm: true, tip: exp ? 'Remove this category' : 'Remove this party', onTap: () => setState(() {
              lines.removeAt(i);
              err.removeWhere((k, _) => k.startsWith('l'));
            }))
        : null;
    final no = Text('$pos.', style: ts(color: C.mu, w: FontWeight.w600));
    return KeyedSubtree(
      key: ValueKey('gel${l['k']}'),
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
  }

  Widget _note(List<Widget> c) => Container(
        padding: const EdgeInsets.all(10),
        margin: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(color: C.hd, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(8)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: c),
      );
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
        taps: [for (final r in rows) () => openDetail('entry', geVoucher(db, r))],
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
              onRow: (i) => openDetail('entry', geVoucher(db, rows[i])),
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
