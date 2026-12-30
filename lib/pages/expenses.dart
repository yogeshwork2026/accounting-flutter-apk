// Port of extra.jsx Expenses (also the Incomes page) and create.jsx General (expense / income / transfer from the Create menu).
// Expense: Dr Expense / Cr Cash, bank or UPI. Income: Dr Cash, bank or UPI / Cr Income. Each entry has a category; every category is
// Direct or Indirect, which decides where it shows in the profit & loss.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/insert_vch.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../app/ctl.dart';
import 'common.dart';
import 'details.dart';

M headEntry(M f, String kind) => kind == 'Income'
    ? {...V('Income', f['mode'], 'Income', f['amt'], str(f['nar']).trim()), 'date': f['date'], 'cat': f['cat']}
    : {...V('Expense', 'Expense', f['mode'], f['amt'], str(f['nar']).trim()), 'date': f['date'], 'cat': f['cat']};

// round 91: in GST only view the STP account is not offered (cash expenses, incomes and transfers are STP entries)
List<List<dynamic>> payRecModes(M db) => [...moneyAccts(db).where((a) => !(Api.gstOnly && a == 'Cash')).map((a) => [a, accOpt(db, a)]), ['Cheque', 'Cheques in hand']];
List<List<dynamic>> payFromModes(M db, dynamic amt, dynamic keep) => [
      if (!Api.gstOnly) ['Cash', 'STP', 'available ${money(availToPay(db, 'Cash'))}'],
      ...banksThatCanPay(db, amt, keep).map((b) => [b['id'], acc(db, b['id']), 'available ${money(availToPay(db, str(b['id'])))}']),
      ['Cheque', 'Cheques in hand'],
    ];

class ExpensesPage extends StatefulWidget {
  final PageArgs a;
  final String? defaultKind;
  const ExpensesPage(this.a, {super.key, this.defaultKind});
  @override
  State<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends State<ExpensesPage> with Refetch {
  M? get nav => widget.a.nav;
  late String kind = widget.defaultKind ?? str(nav?['tab']).ifEmpty('Expense');
  String get word => kind.toLowerCase();
  String get from => kind == 'Income' ? 'Received in' : 'Paid from';
  M heads = {'expCats': [], 'incCats': [], 'expDirect': null, 'incDirect': null};
  M f = {'date': today(), 'cat': '', 'amt': '', 'mode': Api.gstOnly ? '' : 'Cash', 'nar': ''};
  String q = '', cf = '', _fk = '';
  late M fl = {'from': str(nav?['from']), 'to': str(nav?['to'])}; // round 101: All Time by default
  int page = 1, reload = 0;
  bool busy = true /* skeleton until the first load */;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1, 'summary': {}};
  late String tab = nav?['back'] != null ? 'list' : 'add';

  M get db => store.db!;
  List<String> get cats {
    final k = kind == 'Income' ? 'incCats' : 'expCats';
    final l = asList(heads[k]).map(str).toList();
    return l.isNotEmpty ? l : (kind == 'Income' ? incCats(db) : expCats(db));
  }

  bool isDirectHead(dynamic c) {
    if (kind == 'Income') return (heads['incDirect'] is List ? asList(heads['incDirect']).map(str).toList() : ['Freight charged']).contains(c);
    return (heads['expDirect'] is List ? asList(heads['expDirect']).map(str).toList() : DIRECT_EXP).contains(c);
  }

  String head(dynamic c) => isDirectHead(c) ? 'Direct' : 'Indirect';

  Future<void> save() async {
    if (str(f['date']).isEmpty) return notify('Select the date');
    if (str(f['cat']).isEmpty) return notify('Select a category');
    if (!(n0(f['amt']) > 0)) return notify('Enter a valid amount');
    if (str(f['mode']).isEmpty) return notify('Select $from');
    // round 63: the note / remark is optional in every module
    if (kind == 'Expense') {
      final e = checkPayBalance(db, str(f['mode']), n0(f['amt']));
      if (e.isNotEmpty) return notify(e);
    }
    try {
      await Api.vouchers.create({
        'date': f['date'],
        'type': kind,
        'dr': kind == 'Income' ? f['mode'] : 'Expense',
        'cr': kind == 'Income' ? 'Income' : f['mode'],
        'amt': n0(f['amt']),
        'nar': str(f['nar']).trim(),
        'cat': f['cat'],
      });
      final amt = n0(f['amt']), cat = f['cat'];
      setState(() {
        f = {'date': f['date'], 'cat': '', 'amt': '', 'mode': f['mode'], 'nar': ''};
        reload++;
      });
      store.up();
      notify('Saved $word of ${money(amt)} · $cat');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not save $word');
    }
  }

  Future<void> delEntry(dynamic id) async {
    if (!await askConfirm('Delete this $word entry?')) return;
    try {
      await Api.vouchers.trash(str(id));
      setState(() => reload++);
      store.up();
      notify('Deleted $word entry', 'ok');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not delete entry');
    }
  }

  Future<void> _putHeads(M updated, String okMsg) async {
    try {
      await Api.headsReplace(updated);
      setState(() => heads = updated);
      notify(okMsg, 'ok');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not update categories');
    }
  }

  Future<void> addCat() async {
    final n = await askPrompt('Category name', title: 'Add $word category', okText: 'Add category');
    if (n == null) return;
    final name = n.trim();
    if (name.isEmpty) return notify('Enter a category name');
    if (cats.any((c) => c.toLowerCase() == name.toLowerCase())) return notify('Category already exists');
    final key = kind == 'Income' ? 'incCats' : 'expCats';
    await _putHeads({...heads, key: [...cats, name]}, 'Category added: $name');
    setState(() => f['cat'] = name);
  }

  Future<void> delCat(String c) async {
    final key = kind == 'Income' ? 'incCats' : 'expCats', dkey = kind == 'Income' ? 'incDirect' : 'expDirect';
    await _putHeads({...heads, key: cats.where((x) => x != c).toList(), dkey: asList(heads[dkey]).where((x) => x != c).toList()}, 'Removed category $c');
  }

  Future<void> flip(String c) async {
    final dkey = kind == 'Income' ? 'incDirect' : 'expDirect';
    final cur = heads[dkey] is List ? asList(heads[dkey]).map(str).toList() : (kind == 'Income' ? ['Freight charged'] : [...DIRECT_EXP]);
    final next = cur.contains(c) ? cur.where((x) => x != c).toList() : [...cur, c];
    await _putHeads({...heads, dkey: next}, 'Updated $c to ${next.contains(c) ? 'Direct' : 'Indirect'}');
  }

  @override
  Widget build(BuildContext context) {
    want('heads', '$reload', () async {
      final h = await Api.headsGet();
      if (h is Map) setS(() => heads = {'expCats': h['expCats'] ?? [], 'incCats': h['incCats'] ?? [], 'expDirect': h['expDirect'], 'incDirect': h['incDirect']});
    });
    final fk = jsonOf([kind, fl, cf, q]);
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
          // round 178: after an edit the entries already shown load again in place (the list keeps its place)
          final k = await pageKeeping(data, page, 10, (p, s) => Api.vouchers.list({
            'type': kind,
            'page': p,
            'pageSize': s,
            if (truthy(fl['from'])) 'from': fl['from'],
            if (truthy(fl['to'])) 'to': fl['to'],
            if (cf.isNotEmpty) 'category': cf,
            if (q.isNotEmpty) 'search': q,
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
    final directAmt = sum(rows.where((r) => head(r['cat']) == 'Direct'), (r) => n0(r['amt'])), indirectAmt = sum(rows.where((r) => head(r['cat']) == 'Indirect'), (r) => n0(r['amt']));
    // round 38: the cards and the category rows open the matching entries
    void listOf_(String t, [bool Function(M v)? keep]) => openFilteredVouchers(t, kind, fl, 'ALL', q, extra: {if (cf.isNotEmpty) 'category': cf}, keep: keep);
    final byCat = <String, List<double>>{};
    for (final v in rows) {
      final c = str(v['cat']).ifEmpty('Uncategorized');
      final e = byCat.putIfAbsent(c, () => [0, 0]);
      e[0] += 1;
      e[1] += n0(v['amt']);
    }

    final addForm = AppCard(
      title: 'New $word',
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.keyS, control: true): save},
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Grid(cols: 2, children: [
            Fld(l: 'Date', t: 'date', minDate: Api.entryMinDate, req: true, v: f['date'], c: (v) => setState(() => f['date'] = v)),
            Fld(l: 'Category', req: true, v: f['cat'], c: (v) => setState(() => f['cat'] = v), o: cats.map((c) => [c, c, head(c)]).toList(), ph: 'Search category…'),
            Fld(l: 'Amount (₹)', t: 'number', req: true, v: f['amt'], c: (v) => setState(() => f['amt'] = v)),
            Fld(l: from, req: true, v: f['mode'], c: (v) => setState(() => f['mode'] = v), o: kind == 'Expense' ? payFromModes(db, f['amt'], f['mode']) : payRecModes(db)),
          ]),
          Fld(l: 'Note (optional)', v: f['nar'], c: (v) => setState(() => f['nar'] = v), ph: kind == 'Income' ? 'e.g. Freight charged to Sharma' : 'e.g. Shop rent – October'),
          const SizedBox(height: 8),
          Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 8, spacing: 8, children: [
            Text('Ctrl + S = save', style: ts(size: 12, color: C.mu)),
            Btn.primary('Save $word', icon: 'Save', onTap: save),
          ]),
        ]),
      ),
    );
    final manage = AppCard(
      title: 'Manage categories',
      action: Btn.primary('Add', icon: 'Plus', tip: 'Add $word category', onTap: addCat),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in cats)
            Container(
              padding: const EdgeInsets.only(left: 10, right: 4),
              decoration: BoxDecoration(color: C.hd, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(99)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(c, style: ts(w: FontWeight.w500)),
                const SizedBox(width: 6),
                InkWell(mouseCursor: kClick, 
                  onTap: () => flip(c),
                  child: Tooltip(
                      message: 'Switch to ${head(c) == 'Direct' ? 'Indirect' : 'Direct'}',
                      child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(color: head(c) == 'Direct' ? C.acSoft : C.mutedBg, borderRadius: BorderRadius.circular(99)),
                          child: Text(head(c), style: ts(size: 10.5, color: head(c) == 'Direct' ? C.acTx : C.mu)))),
                ),
                IconBtn('X', size: 12, box: 24, tip: 'Remove category', onTap: () => delCat(c)),
              ]),
            ),
          if (cats.isEmpty) Text('No categories yet. Click Add to create one.', style: ts(color: C.mu)),
        ]),
        const SizedBox(height: 8),
        Text('Tap Direct / Indirect to switch a category\'s head. Direct items count in gross profit, indirect ones in net profit.', style: ts(size: Z.fsXs, color: C.mu)),
      ]),
    );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(
          alignment: Alignment.centerLeft,
          child: TabsBar(v: tab, c: (v) => setState(() => tab = v), o: [
            ['add', 'Add $word', 'Plus'],
            ['list', '${kind == 'Income' ? 'Income' : 'Expense'} list', 'List'],
          ])),
      const SizedBox(height: 12),
      if (tab == 'add') CardGrid(cols: 2, minW: 340, children: [addForm, manage]),
      if (tab == 'list') ...[
        FilterBar(v: fl, c: (v) => setState(() => fl = v)),
        CardGrid(cols: 4, children: [
          Stat(
              ic: kind == 'Income' ? 'TrendingUp' : 'TrendingDown',
              k: 'Total ${word}s',
              v: money(tot),
              tone: kind == 'Income' ? 'ok' : (tot > 0 ? 'bad' : null),
              sub: truthy(fl['from']) || truthy(fl['to']) ? 'In selected period' : 'All time',
              on: () => listOf_('All ${word}s')),
          Stat(ic: 'Receipt', k: 'Entries', v: '${n0(data['total']).toInt()}', on: () => listOf_('${kind == 'Income' ? 'Income' : 'Expense'} entries')),
          Stat(ic: 'Percent', k: 'Direct', v: money(directAmt), sub: 'Part of gross profit', on: () => listOf_('Direct ${word}s', (v) => head(v['cat']) == 'Direct')),
          Stat(ic: 'Banknote', k: 'Indirect', v: money(indirectAmt), sub: 'After gross profit', on: () => listOf_('Indirect ${word}s', (v) => head(v['cat']) == 'Indirect')),
        ]),
        const SizedBox(height: 14),
        AppCard(
          title: kind == 'Income' ? 'Income register' : 'Expense register',
          action: Btn('Export PDF',
              icon: 'Download',
              onTap: () => csv('${word}s-${str(fl['from']).ifEmpty('all')}-${str(fl['to']).ifEmpty('all')}', ['Date', 'Category', 'Head', 'Description', from, 'Amount'],
                  rows.map((v) => [v['date'], str(v['cat']).ifEmpty('–'), head(v['cat']), v['nar'], acc(db, kind == 'Income' ? v['dr'] : v['cr']), v['amt']]).toList())),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
              SizedBox(width: 220, child: Fld(l: 'Category', v: cf, c: (v) => setState(() => cf = v), o: [['', 'All categories'], ...cats.map((c) => [c, c])])),
              Padding(padding: const EdgeInsets.only(bottom: 4), child: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Description / category', maxWidth: 260)),
            ]),
            const SizedBox(height: 8),
            Tbl(
              loading: busy,
              empty: 'No ${word}s recorded',
              // round 38: tap an entry to open its details
              onRow: (i) => openDetail('entry', {...rows[i], 'type': kind}),
              h: ['S No', 'Date', 'Category', 'Head', 'Description', from, 'Amount', ''],
              rows: [
                for (var i = 0; i < rows.length; i++)
                  [
                    sno(i, n0(data['page']).toInt().clamp(1, 1 << 30), n0(data['pageSize'] ?? 10).toInt()),
                    str(rows[i]['date']),
                    str(rows[i]['cat']).ifEmpty('–'),
                    head(rows[i]['cat']),
                    cut(str(rows[i]['nar']).ifEmpty('–'), 260),
                    acc(db, kind == 'Income' ? rows[i]['dr'] : rows[i]['cr']),
                    money(rows[i]['amt']),
                    Btn.bad('', icon: 'Trash', sm: true, tip: 'Delete', onTap: () => delEntry(rows[i]['id'])),
                  ]
              ],
              foot: ['', '', '${n0(data['total']).toInt()} entries', '', '', '', money(tot), ''],
            ),
            Pager(page: n0(data['page']).toInt().clamp(1, 1 << 30), pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p), noLen: true),
          ]),
        ),
        const SizedBox(height: 14),
        AppCard(
          title: 'Category summary',
          child: Tbl(
            h: const ['Category', 'Head', 'Entries', 'Amount', 'Share'],
            rows: [
              for (final e in byCat.entries)
                [
                  e.key,
                  head(e.key),
                  '${e.value[0].toInt()}',
                  money(e.value[1]),
                  '${(tot > 0 ? (e.value[1] / tot * 100).clamp(0, 100) : 0).toStringAsFixed(1)}%',
                ]
            ],
            foot: ['Total', '', '${sum(byCat.values, (v) => v[0]).toInt()}', money(tot), ''],
            onRow: (i) {
              final c = byCat.keys.elementAt(i);
              listOf_('$c · ${word}s', (v) => str(v['cat']).ifEmpty('Uncategorized') == c);
            },
          ),
        ),
      ],
    ]);
  }
}

/// Create menu → "Expense / income / transfer"
class GeneralCreate extends StatefulWidget {
  const GeneralCreate({super.key});
  @override
  State<GeneralCreate> createState() => _GeneralCreateState();
}

class _GeneralCreateState extends State<GeneralCreate> {
  M get db => store.db!;
  String kind = 'Expense';
  M f = {'date': InsertVch.take() ?? today(), 'cat': '', 'amt': '', 'mode': Api.gstOnly ? '' : 'Cash', 'to': '', 'nar': ''}; // round 139: Alt + I
  void set(String k, String v) => setState(() => f[k] = v);
  @override
  Widget build(BuildContext context) {
    final cats = kind == 'Income' ? incCats(db) : expCats(db);
    final M_ = moneyAccts(db).map((a) => [a, '${acc(db, a)} · ${money(bal(db, a))}']).toList();
    void save() {
      if (str(f['date']).isEmpty) return notify('Select the date');
      if (!(n0(f['amt']) > 0)) return notify('Enter a valid amount');
      if (kind == 'Transfer') {
        if (str(f['to']).isEmpty || f['to'] == f['mode']) return notify('Pick two different accounts');
        store.upSlice((d) => (d['vouchers'] as List).add({...V('Contra', f['to'], f['mode'], n0(f['amt']), str(f['nar']).trim().ifEmpty('Transfer')), 'date': f['date']}));
        notify('Saved transfer of ${money(n0(f['amt']))} from ${acc(db, f['mode'])} to ${acc(db, f['to'])}');
        Navigator.of(context).pop();
        return;
      }
      if (str(f['cat']).isEmpty) return notify('Select the head / category');
      store.upSlice((d) => (d['vouchers'] as List).add(headEntry({...f, 'amt': n0(f['amt'])}, kind)));
      notify('Saved ${kind.toLowerCase()} of ${money(n0(f['amt']))} · ${f['cat']} (${isDirect(db, kind, str(f['cat'])) ? 'direct' : 'indirect'})');
      Navigator.of(context).pop();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppCard(
        title: 'Expense / income / transfer',
        ic: 'Repeat',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Seg(
                v: kind,
                c: (k) => setState(() {
                      kind = k;
                      f = {'date': f['date'], 'cat': '', 'amt': '', 'mode': Api.gstOnly ? '' : 'Cash', 'to': '', 'nar': ''};
                    }),
                o: const [
                  ['Expense', 'Expense', 'TrendingDown'],
                  ['Income', 'Income', 'TrendingUp'],
                  ['Transfer', 'Transfer', 'ArrowRight']
                ]),
          ),
          const SizedBox(height: 10),
          Grid(cols: 3, children: [
            Fld(l: 'Date', t: 'date', minDate: Api.entryMinDate, req: true, v: f['date'], c: (v) => set('date', v)),
            Fld(l: 'Amount (₹)', t: 'number', req: true, v: f['amt'], c: (v) => set('amt', v)),
            if (kind != 'Transfer')
              Fld(
                  l: 'Head / category',
                  req: true,
                  v: f['cat'],
                  c: (v) => set('cat', v),
                  o: cats.map((c) => [c, '$c · ${isDirect(db, kind, c) ? 'Direct' : 'Indirect'} ${kind.toLowerCase()}']).toList(),
                  hint: 'Add categories or switch Direct / Indirect on the Expenses page'),
            Fld(l: kind == 'Income' ? 'Received in' : 'From account', height: Z.hPay, ns: true, v: f['mode'], c: (v) => set('mode', v), o: M_),
            if (kind == 'Transfer') Fld(l: 'To account', v: f['to'], c: (v) => set('to', v), o: M_.where((a) => a[0] != f['mode']).toList()),
            Fld(l: 'Narration (optional)', v: f['nar'], c: (v) => set('nar', v), ph: kind == 'Expense' ? 'e.g. Freight paid by PhonePe' : kind == 'Income' ? 'e.g. Commission received' : 'e.g. STP deposited in bank'),
          ]),
          Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 10),
              child: Text(kind == 'Transfer' ? 'Moves money between your own accounts; profit does not change.' : 'Direct items count in gross profit, indirect ones in net profit.',
                  style: ts(size: Z.fsXs, color: C.mu))),
          Align(alignment: Alignment.centerLeft, child: Btn.primary('Save entry', icon: 'Save', onTap: save)),
        ]),
      ),
    ]);
  }
}

