// Expense, Income, Transfer and General Entry pages (round 39, laid out again in round 40):
//   row 1 the filters, row 2 search + New (+), then (Expense / Income / Transfer) the category cards in one row that
//   scrolls by itself, or (General Entry) the All parties box, then the entries as the usual list.
//   Expense and Income also have a Categories tab: the list, Add (a form from the bottom) and Delete.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../app/ctl.dart';
import 'common.dart';
import 'expenses.dart' show payFromModes, payRecModes;
import 'statement.dart';
import 'transfers.dart' show TransferForm, GeneralEntryForm;
import 'entry_tabs.dart' show EntryTabs, bookPrint, bookEdit, bookDelete;
import 'list_tools.dart';

/// kind → (book, word, heads key, page title)
const _BOOK = {
  'Expense': ('expense', 'expense', 'expCats', 'Expenses'),
  'Income': ('income', 'income', 'incCats', 'Incomes'),
  'Transfer': ('transfer', 'transfer', 'trfCats', 'Transfers'),
  'General': ('general', 'general entry', 'geCats', 'General entries'),
};

/// the categories of a kind (from /api/heads); Expense / Income fall back to the book's own lists
List<String> catsOf(M heads, String kind, [M? db]) {
  final k = _BOOK[kind]!.$3;
  final l = asList(heads[k]).map(str).where((x) => x.isNotEmpty).toList();
  if (l.isNotEmpty || db == null) return l;
  if (kind == 'Expense') return expCats(db);
  if (kind == 'Income') return incCats(db);
  return l;
}

/// the name used for entries saved without a category
String noCat(String kind) => kind == 'Transfer' ? 'General transfer' : kind == 'General' ? 'General entry' : 'Uncategorised';

/// adds a category to a kind on the server (round 40: a form that opens from the bottom); returns the new heads
/// (null: not added)
Future<M?> addCategory(M heads, String kind, {M? db}) => openBottomForm<M>('Add ${_BOOK[kind]!.$2} category', (ctx, close) => _AddCat(heads: heads, kind: kind, db: db));

class _AddCat extends StatefulWidget {
  final M heads;
  final String kind;
  final M? db;
  const _AddCat({required this.heads, required this.kind, this.db});
  @override
  State<_AddCat> createState() => _AddCatState();
}

class _AddCatState extends State<_AddCat> {
  String name = '', head = 'Indirect';
  bool busy = false;
  bool get hasHead => widget.kind == 'Expense' || widget.kind == 'Income';

  Future<void> save() async {
    if (busy) return;
    final n = name.trim();
    if (n.isEmpty) return notify('Enter a category name');
    final heads = widget.heads, kind = widget.kind, key = _BOOK[kind]!.$3;
    final cur = catsOf(heads, kind, widget.db);
    if (cur.any((c) => c.toLowerCase() == n.toLowerCase())) return notify('Category already exists');
    final body = {...heads, key: [...cur, n]};
    if (hasHead && head == 'Direct') {
      final dk = kind == 'Income' ? 'incDirect' : 'expDirect';
      final dl = heads[dk] is List ? asList(heads[dk]).map(str).toList() : (kind == 'Income' ? ['Freight charged'] : [...DIRECT_EXP]);
      body[dk] = [...dl, n];
    }
    setState(() => busy = true);
    try {
      final r = await Api.headsReplace(body);
      notify('Category added: $n', 'ok');
      if (mounted) Navigator.of(context).pop(r is Map ? Map<String, dynamic>.from(r) : body);
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not add the category');
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Fld(l: 'Category name', req: true, v: name, c: (v) => setState(() => name = v), ph: widget.kind == 'Income' ? 'e.g. Commission' : 'e.g. Shop rent'),
        if (hasHead) ...[
          Text('Head', style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2)),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: Seg(v: head, c: (v) => setState(() => head = v), o: const [
              ['Direct', 'Direct'],
              ['Indirect', 'Indirect'],
            ]),
          ),
          Padding(padding: const EdgeInsets.only(top: 6), child: Text('Direct items count in gross profit, indirect ones in net profit.', style: ts(size: Z.fsXs, color: C.mu))),
        ],
        const SizedBox(height: 14),
        Btn.primary('Add category', icon: 'Plus', onTap: busy ? null : save),
      ]);
}

class BookPage extends StatefulWidget {
  final PageArgs a;
  final String kind; // Expense | Income | Transfer | General
  const BookPage(this.a, {super.key, required this.kind});
  @override
  State<BookPage> createState() => _BookPageState();
}

class _BookPageState extends State<BookPage> with Refetch {
  M? get nav => widget.a.nav;
  M get db => store.db!;
  String get kind => widget.kind;
  String get book => _BOOK[kind]!.$1;
  String get word => _BOOK[kind]!.$2;
  late String tab = nav?['tab'] == 'cats' ? 'cats' : 'txn';
  late M fl = {
    // round 101: Expenses, Incomes, Transfer and General Entry open on All Time (was this month)
    'from': str(nav?['from']),
    'to': str(nav?['to']),
    'party': str(nav?['party']),
  };
  late String cat = str(nav?['category']);
  String q = '';
  M heads = {};
  List<M> sums = []; // category totals of the period ({name, amt, count})
  num total = 0;
  int reload = 0, apprTotal = 0;

  List<String> get cats => catsOf(heads, kind, db);
  final _list = GlobalKey<StatementViewState>();

  Future<void> addCat() async {
    final h = await addCategory(heads, kind, db: db);
    if (h != null) setState(() => heads = h);
  }

  Future<void> delCat(String c) async {
    if (!await askConfirm('Delete the category "$c"?\n\nEntries already saved with it keep it; it is just not offered for new entries.', title: 'Delete category', okText: 'Delete')) return;
    final key = _BOOK[kind]!.$3;
    final body = {...heads, key: cats.where((x) => x != c).toList()};
    if (kind == 'Expense') body['expDirect'] = asList(heads['expDirect']).where((x) => x != c).toList();
    if (kind == 'Income') body['incDirect'] = asList(heads['incDirect']).where((x) => x != c).toList();
    try {
      final r = await Api.headsReplace(body);
      setState(() {
        heads = r is Map ? Map<String, dynamic>.from(r) : body;
        if (cat == c) cat = '';
      });
      notify('Deleted category $c', 'ok');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not delete the category');
    }
  }

  bool isDirectCat(String c) {
    final k = kind == 'Income' ? 'incDirect' : 'expDirect';
    final l = heads[k] is List ? asList(heads[k]).map(str).toList() : (kind == 'Income' ? ['Freight charged'] : DIRECT_EXP);
    return l.contains(c);
  }

  Future<void> flip(String c) async {
    final k = kind == 'Income' ? 'incDirect' : 'expDirect';
    final cur = heads[k] is List ? asList(heads[k]).map(str).toList() : (kind == 'Income' ? ['Freight charged'] : [...DIRECT_EXP]);
    final next = cur.contains(c) ? cur.where((x) => x != c).toList() : [...cur, c];
    try {
      final r = await Api.headsReplace({...heads, k: next});
      setState(() => heads = r is Map ? Map<String, dynamic>.from(r) : {...heads, k: next});
      notify('$c is now ${next.contains(c) ? 'Direct' : 'Indirect'}', 'ok');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not update the category');
    }
  }

  void _saved() {
    setState(() => reload++);
    store.up();
  }

  Future<void> openAdd() => _openAdd(); // round 119: a new entry needs no whole book (balances come as totals)

  Future<void> _openAdd() => openBottomForm('New $word', (ctx, close) {
        void done([_]) {
          close();
          _saved();
        }

        return switch (kind) {
          'Transfer' => TransferForm(onSaved: done),
          'General' => GeneralEntryForm(onSaved: done, cat: cat),
          _ => HeadEntryForm(kind: kind, cat: cat, onSaved: done),
        };
      });

  /// round 47: PDF / Share of the entries that match the filters and the tab on screen
  Future<void> _pdf({bool share = false}) async {
    final et = EntryTabs.of(context), f = ListFilter.of(fl, q: q, cat: cat);
    final tab = et?.tab ?? 'approved';
    final st = _list.currentState;
    if (et == null || tab == 'approved') {
      if (st == null) return;
      return share ? st.sharePdf() : st.exportPdf();
    }
    var rows = <M>[];
    if (tab == 'all') {
      try {
        final x = await Api.report('statement', {'book': book, 'from': str(fl['from']), 'to': str(fl['to']), 'category': cat, 'search': q, if (kind == 'General') 'party': str(fl['party']), 'pageSize': 'all'}..removeWhere((k, v) => str(v).isEmpty));
        rows = maps(x is Map ? x['rows'] : null);
      } catch (e) {
        return notify(e is ApiError ? e.message : 'Could not load the entries');
      }
    }
    final (h, out) = et.pdf(f, approved: [for (final r in rows) [str(r['date']), str(r['no']), str(r['name']).ifEmpty(str(r['cat'])), n0(r['debit']) + n0(r['credit'])]]);
    await listPdf('${_BOOK[kind]!.$4} · ${et.tabName}', f.lines(db), h, out, share: share);
  }

  @override
  Widget build(BuildContext context) {
    want('heads', '$reload', () async {
      final h = await Api.headsGet();
      if (h is Map) setS(() => heads = Map<String, dynamic>.from(h));
    });
    final parties = kind == 'General' ? (maps(db['parties']).toList()..sort((a, b) => str(a['name']).compareTo(str(b['name'])))).map((p) => <String, dynamic>{'id': p['id'], 'name': p['name']}).toList() : null;
    // every category: the saved list first, then any other name the entries of the period carry
    final names = <String>[...cats];
    for (final s in sums) {
      final n = str(s['name']);
      if (n.isNotEmpty && !names.contains(n)) names.add(n);
    }
    M? sumOf(String n) => sums.where((s) => s['name'] == n).firstOrNull;

    num amtOf(M r) => n0(r['debit']) + n0(r['credit']);
    final cols = <(String, dynamic Function(M r))>[
      ('Date', (r) => fmtD(r['date'])),
      if (kind == 'Expense' || kind == 'Income') ...[
        ('Category', (r) => Text(str(r['cat']).ifEmpty(noCat(kind)), style: ts(w: FontWeight.w600))),
        ('Head', (r) => str(r['head']).ifEmpty('–')),
        ('Description', (r) => cut(str(r['nar']).ifEmpty('–'), 280)),
      ] else ...[
        // round 148: a transfer has no number of its own – no "No" column (it showed only "–" on every row)
        if (kind != 'Transfer') ('No', (r) => Text(str(r['no']).ifEmpty('–'), style: ts(w: FontWeight.w600))),
        (kind == 'Transfer' ? 'From → To' : 'Party', (r) => Text(str(r['name']).ifEmpty('–'), style: ts(w: FontWeight.w600))),
        ('Narration', (r) => cut(str(r['nar']).ifEmpty('–'), 280)),
      ],
      ('Amount', (r) => money(amtOf(r))),
      // round 47: the same ⋮ menu as a challan (Details, Print, Share, Edit, Delete)
      ('', (r) => Wrap(spacing: 6, runSpacing: 4, children: [
            Btn('Details', icon: 'Eye', sm: true, onTap: () => openStmtRow(r)),
            Btn('Print', icon: 'Printer', sm: true, onTap: () => bookPrint(r)),
            Btn('Share', icon: 'Share2', sm: true, tip: 'Share as PDF', onTap: () => bookPrint(r, share: true)),
            if (canMod(ctl.me, book, 'e')) Btn('Edit', icon: 'Pencil', sm: true, onTap: () => bookEdit(r, _saved)),
            if (canMod(ctl.me, book, 'd')) Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => bookDelete(r, () => setS(() => reload++))),
          ])),
    ];
    final et = EntryTabs.of(context), f = ListFilter.of(fl, q: q, cat: cat);
    final other = et?.body(f);

    final txn = <Widget>[
      // round 47: row 1 Filter · period · Share · PDF; row 2 Search · New; row 3 the tabs (General Entry: the party is
      // picked under the tabs)
      FilterBar(v: fl, c: (v) => setState(() => fl = v), filterFirst: true, children: [
        shareBtn(() => _pdf(share: true)),
        pdfBtn(_pdf),
      ]),
      // row 2: search + New
      searchNewRow(
        SearchIn(v: q, c: (v) => setState(() => q = v), ph: kind == 'General' ? 'Search general entries: party, narration, number' : 'Search ${word}s: name, narration, number, amount', maxWidth: 1000),
        tip: 'New $word',
        onNew: openAdd,
      ),
      if (et != null) et.bar(approved: apprTotal, f: f),
      // round 41: Transfer has no category cards (and no category on the form)
      if (kind == 'Transfer')
        const SizedBox(height: 2)
      else if (kind == 'General')
        // row 3: All parties
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Combo(
            ns: true,
            v: str(fl['party']),
            c: (v) => setState(() => fl = {...fl, 'party': v}),
            o: [
              ['', 'All parties'],
              ...parties!.map((p) => [str(p['id']), str(p['name'])]),
            ],
            ph: 'All parties',
          ),
        )
      else
        // round 46: a Category dropdown instead of the sliding category cards (same filter: the list below shows only
        // that category's entries; the period's total and count are shown next to each name)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Combo(
            ns: true,
            v: cat,
            c: (v) => setState(() => cat = v),
            o: [
              ['', 'All categories · ${money(total)} (${sums.fold<int>(0, (a, s) => a + n0(s['count']).toInt())})'],
              for (final n in names) [n, '$n · ${money(n0(sumOf(n)?['amt']))} (${n0(sumOf(n)?['count']).toInt()})'],
            ],
            ph: 'All categories',
          ),
        ),
      if (other != null) other,
      if (other == null && et != null) et.pendingOnAll(f),
      if (other == null)
      StatementView(
        key: _list,
        book: book,
        title: '${_BOOK[kind]!.$4}${cat.isNotEmpty ? ' · $cat' : ''}',
        ic: kind == 'Expense' ? 'TrendingDown' : kind == 'Income' ? 'TrendingUp' : kind == 'Transfer' ? 'ArrowLeftRight' : 'Repeat',
        q: {'from': str(fl['from']), 'to': str(fl['to']), 'category': cat, 'search': q, 'order': 'desc', if (kind == 'General') 'party': str(fl['party'])},
        empty: 'No ${word}s in this period',
        bare: true,
        cols: cols,
        foot: (d) => ['Total', for (var i = 2; i < cols.length - 1; i++) '', money(n0(d['debit']) + n0(d['credit'])), ''],
        onData: (d) {
          final s = maps(d['cats']);
          final t = s.fold<num>(0, (a, x) => a + n0(x['amt']));
          final n = n0(d['total']).toInt();
          if (jsonOf(s) != jsonOf(sums) || t != total || n != apprTotal) {
            setS(() {
              sums = s;
              total = t;
              apprTotal = n;
            });
          }
        },
      ),
    ];

    final catsTab = AppCard(
      title: '${kind == 'General' ? 'General entry' : kind} categories',
      ic: 'Tag',
      box: true,
      action: Btn.primary('Add category', icon: 'Plus', onTap: addCat),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (cats.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('No categories yet. Tap Add category to make one. Entries without a category are listed as "${noCat(kind)}".', style: ts(color: C.mu)),
          ),
        for (final c in cats)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
            decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              Expanded(
                child: InkWell(mouseCursor: kClick, 
                  onTap: () => setState(() {
                    cat = c;
                    tab = 'txn';
                  }),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(c, style: ts(w: FontWeight.w600)),
                    Text('${money(n0(sumOf(c)?['amt']))} · ${n0(sumOf(c)?['count']).toInt()} entries in this period', style: ts(size: 12, color: C.mu)),
                  ]),
                ),
              ),
              if (kind == 'Expense' || kind == 'Income')
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Tooltip(
                    message: 'Switch to ${isDirectCat(c) ? 'Indirect' : 'Direct'}',
                    child: InkWell(mouseCursor: kClick, 
                      onTap: () => flip(c),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: isDirectCat(c) ? C.acSoft : C.mutedBg, borderRadius: BorderRadius.circular(99)),
                        child: Text(isDirectCat(c) ? 'Direct' : 'Indirect', style: ts(size: 11.5, color: isDirectCat(c) ? C.acTx : C.mu)),
                      ),
                    ),
                  ),
                ),
              Btn.bad('', icon: 'Trash', sm: true, tip: 'Delete category', onTap: () => delCat(c)),
            ]),
          ),
        if (kind == 'Expense' || kind == 'Income')
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Tap Direct / Indirect to switch. Direct items count in gross profit, indirect ones in net profit.', style: ts(size: Z.fsXs, color: C.mu)),
          ),
      ]),
    );

    // round 40: only Expense and Income keep the Categories tab
    if (kind == 'Transfer' || kind == 'General') return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: txn);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Align(
        alignment: Alignment.centerLeft,
        child: TabsBar(
          v: tab,
          c: (v) => setState(() => tab = v),
          o: const [
            ['txn', 'Transactions', 'List'],
            ['cats', 'Categories', 'Tag'],
          ],
        ),
      ),
      const SizedBox(height: 12),
      if (tab == 'txn') ...txn else catsTab,
    ]);
  }
}

/// Expense / Income entry: date, category, amount, paid from / received in, note. [init]: edit that entry.
class HeadEntryForm extends StatefulWidget {
  final String kind;
  final M? init;
  final String cat;
  final void Function(dynamic r)? onSaved;
  final VoidCallback? onCancel;
  const HeadEntryForm({super.key, required this.kind, this.init, this.cat = '', this.onSaved, this.onCancel});
  @override
  State<HeadEntryForm> createState() => _HeadEntryFormState();
}

class _HeadEntryFormState extends State<HeadEntryForm> {
  M get db => store.db!;
  String get kind => widget.kind;
  M? get init => widget.init;
  String get from => kind == 'Income' ? 'Received in' : 'Paid from';
  late M f = init != null
      ? {'date': init!['date'], 'cat': str(init!['cat']), 'amt': str(init!['amt']), 'mode': str(kind == 'Income' ? init!['dr'] : init!['cr']), 'nar': str(init!['nar'])}
      : {'date': today(), 'cat': widget.cat, 'amt': '', 'mode': Api.gstOnly ? '' : 'Cash', 'nar': ''};
  M heads = {};
  bool busy = false;

  @override
  void initState() {
    super.initState();
    Api.headsGet().then((h) {
      if (mounted && h is Map) setState(() => heads = Map<String, dynamic>.from(h));
    }).catchError((_) {});
  }

  Future<void> save() async {
    if (busy) return;
    if (str(f['date']).isEmpty) return notify('Select the date');
    if (str(f['cat']).isEmpty) return notify('Select a category');
    if (!(n0(f['amt']) > 0)) return notify('Enter a valid amount');
    if (str(f['mode']).isEmpty) return notify('Select $from');
    // round 63: the note / remark is optional in every module
    if (kind == 'Expense') {
      // round 120: the entry being edited must be on the phone to be left out of the balance it is checked against
      if (truthy(init?['id'])) await store.need(ids: [init!['id']]);
      final dbx = init != null ? {...db, 'vouchers': maps(db['vouchers']).where((v) => v['id'] != init!['id']).toList()} : db;
      final e = checkPayBalance(dbx, str(f['mode']), n0(f['amt']));
      if (e.isNotEmpty) return notify(e);
    }
    final body = {
      'date': f['date'],
      'type': kind,
      'dr': kind == 'Income' ? f['mode'] : 'Expense',
      'cr': kind == 'Income' ? 'Income' : f['mode'],
      'amt': r2(n0(f['amt'])),
      'nar': str(f['nar']).trim(),
      'cat': f['cat'],
    };
    setState(() => busy = true);
    try {
      // round 46: [init] without an id is a request from the Pending tab being edited: it is saved as a new entry
      final upd = truthy(init?['id']);
      final r = upd ? await Api.vouchers.update(str(init!['id']), body) : await Api.vouchers.create(body);
      notify('${upd ? 'Updated' : 'Saved'} ${kind.toLowerCase()} of ${money(n0(f['amt']))} · ${f['cat']}', 'ok');
      widget.onSaved?.call(r);
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not save the ${kind.toLowerCase()}');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cats = catsOf(heads, kind, db);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyS, control: true): save},
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Grid(cols: 2, children: [
          Fld(l: 'Date', t: 'date', minDate: Api.entryMinDate, req: true, v: f['date'], c: (v) => setState(() => f['date'] = v)),
          Fld(
            l: 'Category',
            req: true,
            v: f['cat'],
            c: (v) => setState(() => f['cat'] = v),
            o: cats.map((c) => [c, c, isDirect(db, kind, c) ? 'Direct' : 'Indirect']).toList(),
            ph: 'Search category…',
            onNew: () async {
              final h = await addCategory(heads, kind, db: db);
              if (h != null && mounted) {
                final now = catsOf(h, kind, db);
                setState(() {
                  heads = h;
                  if (now.isNotEmpty) f['cat'] = now.last;
                });
              }
            },
          ),
          Fld(l: 'Amount (₹)', t: 'number', req: true, v: f['amt'], c: (v) => setState(() => f['amt'] = v)),
          Fld(l: from, req: true, v: f['mode'], c: (v) => setState(() => f['mode'] = v), o: kind == 'Expense' ? payFromModes(db, f['amt'], init?['cr']) : payRecModes(db)),
        ]),
        Fld(l: 'Note (optional)', v: f['nar'], c: (v) => setState(() => f['nar'] = v), ph: kind == 'Income' ? 'e.g. Freight charged to Sharma' : 'e.g. Shop rent – October'),
        const SizedBox(height: 8),
        PinnedFoot(child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 8, spacing: 8, children: [
          if (!isPhone(context)) Text('Ctrl + S = save', style: ts(size: 12, color: C.mu)),
          Row(mainAxisSize: MainAxisSize.min, children: [
            if (widget.onCancel != null) ...[Btn('Cancel', onTap: widget.onCancel), const SizedBox(width: 8)],
            Btn.primary(truthy(init?['id']) ? 'Update ${kind.toLowerCase()}' : 'Save ${kind.toLowerCase()}', icon: 'Save', onTap: busy ? null : save),
          ]),
        ])),
      ]),
    );
  }
}
