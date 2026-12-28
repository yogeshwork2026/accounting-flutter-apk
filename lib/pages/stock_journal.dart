// Round 169: Stock Journal (Tally: Alt + F7). One voucher moves stock out of some products (Source – Consumption) and
// into others (Destination – Production), of the same category or of different ones. Used for:
//   • moving stock from one product into another (e.g. 8x4 18mm Ply → 8x4 18mm Ply (Grade B))
//   • manufacturing: raw material used (Source), finished goods made (Destination)
//   • consumption / damage: Source lines only · stock found / added: Destination lines only
// Saved on the server (/api/stock-journals). The stock of every product, its godown stock, the average cost and the
// Product Ledger count the journal. Only stock moves: no ledger account changes, as in Tally.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';

const SJ_PAGE = 'Stock Journal';

/// after a save / delete: the book's stock again, as the server has it now (tests put their own here)
Future<void> Function() sjRefresh = () => store.up();

/// may this login make (a) / change (e) / delete (d) a stock journal (the Product module's ticks)
bool sjCan(String act) => can(ctl.me, 'product', act);

/// Alt + F7, the Create menu and the page's "New" button: a new stock journal (or [init] to open / edit one)
void openStockJournal({M? init, VoidCallback? done}) {
  if (init == null && !sjCan('a')) return notify(NO_ACCESS);
  openModal(
    (ctx) => AppCard(
      title: init == null ? 'Stock Journal (Alt + F7)' : 'Stock Journal ${str(init['no'])}',
      ic: 'Layers',
      child: StockJournalForm(init: init, done: () {
        Navigator.of(ctx).maybePop();
        done?.call();
      }),
    ),
    title: init == null ? 'New Stock Journal' : 'Stock Journal ${str(init['no'])}',
    page: true,
    wide: true,
  );
}

// ───────────────────────── the list page ─────────────────────────
class StockJournalPage extends StatefulWidget {
  final PageArgs a;
  const StockJournalPage(this.a, {super.key});
  @override
  State<StockJournalPage> createState() => _StockJournalPageState();
}

class _StockJournalPageState extends State<StockJournalPage> with Refetch {
  String q = '';
  List<M> rows = [];
  bool busy = true;
  int _v = -1;

  Future<void> _load() async {
    try {
      final r = asMap(await Api.api('/stock-journals', params: {'pageSize': '500', if (q.trim().isNotEmpty) 'q': q.trim()}));
      if (!mounted) return;
      setState(() {
        rows = maps(r['rows']);
        busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => busy = false);
      notify(e is ApiError ? e.message : 'Could not load the stock journals', 'bad');
    }
  }

  String _items(M j, String side) {
    final l = maps(j['lines']).where((x) => x['side'] == side).toList();
    if (l.isEmpty) return '—';
    final t = l.take(2).map((x) => '${x['name']} × ${numStr(x['qty'])} ${str(x['unit'])}'.trim()).join(', ');
    return l.length > 2 ? '$t +${l.length - 2} more' : t;
  }

  @override
  Widget build(BuildContext context) {
    // the list is read again after any change of the book (a journal saved here or on another device)
    if (_v != store.dataVersion) {
      _v = store.dataVersion;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
    return AppCard(
      title: 'Stock Journal',
      ic: 'Layers',
      action: sjCan('a') ? Btn.primary(isPhone(context) ? 'New' : 'New Stock Journal (Alt + F7)', icon: 'Plus', sm: true, onTap: () => openStockJournal(done: _load)) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Move stock from one product into another (same or another category), record manufacturing (raw material used → goods made), consumption, or adjust stock. Only stock and its value change – no account is posted.',
            style: ts(size: Z.fsSm, color: C.mu)),
        const SizedBox(height: 8),
        Fld(key: const ValueKey('sjSearch'), l: 'Search', v: q, ph: 'Number, product or narration', noCheck: true, c: (v) {
          setState(() => q = v);
          _load();
        }),
        const SizedBox(height: 6),
        Tbl(
          loading: busy,
          h: const ['Date', 'No', 'Source (consumed / moved out)', 'Destination (made / moved in)', 'Value', 'Narration'],
          numCols: const {4},
          ids: [for (final j in rows) str(j['id'])],
          rows: [
            for (final j in rows)
              [dmy(j['date']), str(j['no']), _items(j, 'out'), _items(j, 'in'), money(n0(j['outValue']) > 0 ? j['outValue'] : j['inValue']), str(j['note']).ifEmpty('—')],
          ],
          empty: 'No stock journal yet. ${sjCan('a') ? 'Press Alt + F7 or New Stock Journal to make one.' : ''}',
          onRow: (i) => openStockJournal(init: rows[i], done: _load),
        ),
      ]),
    );
  }
}

// ───────────────────────── the voucher form ─────────────────────────
class StockJournalForm extends StatefulWidget {
  final M? init;
  final VoidCallback done;
  const StockJournalForm({super.key, this.init, required this.done});
  @override
  State<StockJournalForm> createState() => _StockJournalFormState();
}

class _StockJournalFormState extends State<StockJournalForm> {
  late String date = str(widget.init?['date']).ifEmpty(today());
  late String note = str(widget.init?['note']);
  late String no = str(widget.init?['no']);
  final lines = <String, List<M>>{'out': [], 'in': []};
  bool busy = false;
  String err = '';
  bool get editing => widget.init?['id'] != null;
  bool get canSave => editing ? sjCan('e') : sjCan('a');

  @override
  void initState() {
    super.initState();
    for (final l in maps(widget.init?['lines'])) {
      lines[l['side'] == 'out' ? 'out' : 'in']!.add({'pid': str(l['pid']), 'gd': str(l['gd']), 'qty': numStr(l['qty']), 'rate': n0(l['rate']) > 0 ? numStr(l['rate']) : ''});
    }
    for (final s in ['out', 'in']) {
      if (lines[s]!.isEmpty) lines[s]!.add(_blank());
    }
    if (!editing) {
      Api.api('/stock-journals', params: {'pageSize': '1'}).then((r) {
        if (mounted && no.isEmpty) setState(() => no = str(asMap(r)['nextNo']));
      }).catchError((_) {});
    }
  }

  M get db => store.db ?? <String, dynamic>{};
  M _blank() => {'pid': '', 'gd': myGd(db), 'qty': '', 'rate': '', 'cat': ''};

  /// round 169: the Category picked on a line (only to narrow its Product list; not saved)
  List<List<String>>? _catOpts;
  List<List<String>> get catOpts => _catOpts ??= [
        ['', 'All categories'],
        ...(catsOf(db).toList()..sort((a, b) => catName(db, a['id']).toLowerCase().compareTo(catName(db, b['id']).toLowerCase())))
            .map((c) => [str(c['id']), catName(db, c['id'])]),
      ];
  final _byCat = <String, List<List<String>>>{};
  List<List<String>> _prodOptsIn(String cat) {
    if (cat.isEmpty) return prodOpts;
    return _byCat.putIfAbsent(cat, () {
      final ids = catAll(db, cat).map(str).toSet();
      final inCat = {for (final p in productsOf(db)) if (ids.any((x) => eqId(x, p['cid']))) str(p['id'])};
      return prodOpts.where((o) => inCat.contains(o[0])).toList();
    });
  }

  /// round 169: a quantity typed on a Source line fills the Destination line of the same place while that one was not
  /// typed by hand (it can still be changed: as in Tally, the two sides may differ in quantity and unit)
  void _qty(String s, int i, String v) {
    final l = lines[s]![i];
    l['qty'] = v;
    l['qtyAuto'] = false;
    if (s != 'out') return;
    final ins = lines['in']!;
    if (i < ins.length && (!(n0(ins[i]['qty']) > 0) || ins[i]['qtyAuto'] == true)) {
      ins[i]['qty'] = v;
      ins[i]['qtyAuto'] = v.trim().isNotEmpty;
    }
  }

  /// the old lines of this journal, put back: on an edit the stock shown is the stock without this journal
  double _back(String pid, String gd) {
    var q = 0.0;
    for (final l in maps(widget.init?['lines'])) {
      if (str(l['pid']) != pid || str(l['gd']) != gd) continue;
      q += l['side'] == 'out' ? n0(l['qty']) : -n0(l['qty']);
    }
    return q;
  }

  double stockOf(String pid, String gd) => r4(stockQtyFast(db, pid, gd) + _back(pid, gd));

  List<List<String>>? _opts;
  List<List<String>> get prodOpts {
    if (_opts != null) return _opts!;
    final cn = <String, String>{};
    String cat(dynamic id) => cn.putIfAbsent(str(id), () => catName(db, id));
    final ps = productsOf(db).toList()..sort((a, b) => str(a['name']).toLowerCase().compareTo(str(b['name']).toLowerCase()));
    return _opts = [
      for (final p in ps) [str(p['id']), str(p['name']), [cat(p['cid']), 'Stock ${numStr(stockQtyFast(db, p['id']))} ${str(p['unit'])}'].where((x) => x.trim().isNotEmpty).join(' · ')],
    ];
  }

  double _avg(String pid) => r2(avg(db, pid).clamp(0, double.infinity).toDouble());

  /// the rate each line will be saved with (the server works it out the same way)
  Map<M, double> _rates() {
    final o = <M, double>{};
    var outVal = 0.0;
    for (final l in lines['out']!) {
      if (str(l['pid']).isEmpty) continue;
      final r = n0(l['rate']) > 0 ? n0(l['rate']).toDouble() : _avg(str(l['pid']));
      o[l] = r;
      outVal += r2(n0(l['qty']) * r);
    }
    final hasOut = o.isNotEmpty;
    final ins = lines['in']!.where((l) => str(l['pid']).isNotEmpty).toList();
    var fixedVal = 0.0, openQty = 0.0;
    for (final l in ins) {
      if (n0(l['rate']) > 0) {
        o[l] = n0(l['rate']).toDouble();
        fixedVal += r2(n0(l['qty']) * n0(l['rate']));
      } else {
        openQty += n0(l['qty']);
      }
    }
    final left = r2(outVal - fixedVal);
    for (final l in ins) {
      if (n0(l['rate']) > 0) continue;
      o[l] = hasOut && openQty > 0 ? r2((left < 0 ? 0 : left) / openQty) : _avg(str(l['pid']));
    }
    return o;
  }

  double _sideVal(String s, Map<M, double> rt) => r2(sum(lines[s]!.where((l) => str(l['pid']).isNotEmpty), (l) => r2(n0(l['qty']) * (rt[l] ?? 0))));

  String? _check() {
    final all = [...lines['out']!, ...lines['in']!].where((l) => str(l['pid']).isNotEmpty).toList();
    if (all.isEmpty) return 'Add at least one product to the Source (consumption) or Destination (production) side';
    for (final l in all) {
      if (!(n0(l['qty']) > 0)) return 'Enter the quantity of ${prod(db, l['pid'])['name']}';
    }
    if (!isAdmin(ctl.me)) {
      final need = <String, double>{};
      for (final l in lines['out']!.where((l) => str(l['pid']).isNotEmpty)) {
        final k = '${l['pid']}|${l['gd']}';
        need[k] = (need[k] ?? 0) + n0(l['qty']);
      }
      for (final l in lines['in']!.where((l) => str(l['pid']).isNotEmpty)) {
        final k = '${l['pid']}|${l['gd']}';
        if (need.containsKey(k)) need[k] = need[k]! - n0(l['qty']);
      }
      for (final e in need.entries) {
        final p = e.key.split('|');
        final have = stockOf(p[0], p[1]);
        if (e.value > have + 1e-9) return 'Only ${numStr(have)} ${prod(db, p[0])['unit']} of ${prod(db, p[0])['name']} in ${_gdName(p[1])}. Stock cannot go below zero.';
      }
    }
    return null;
  }

  String _gdName(String id) => str(godowns(db).where((g) => str(g['id']) == id).firstOrNull?['name']).ifEmpty('the godown');

  Future<void> save() async {
    if (busy || !canSave) return;
    final e = _check();
    if (e != null) {
      setState(() => err = e);
      return notify(e, 'bad');
    }
    setState(() {
      busy = true;
      err = '';
    });
    try {
      final body = {
        'date': date,
        'note': note.trim(),
        'lines': [
          for (final s in ['out', 'in'])
            for (final l in lines[s]!)
              if (str(l['pid']).isNotEmpty) {'pid': l['pid'], 'gd': l['gd'], 'side': s, 'qty': n0(l['qty']), if (n0(l['rate']) > 0) 'rate': n0(l['rate'])},
        ],
      };
      final r = asMap(editing
          ? await Api.api('/stock-journals/${Uri.encodeComponent(str(widget.init!['id']))}', method: 'PUT', body: body)
          : await Api.api('/stock-journals', method: 'POST', body: body));
      await sjRefresh(); // the stock of the products again, as the server has it now
      notify('Stock journal ${str(r['no']).ifEmpty(no)} ${editing ? 'updated' : 'saved'}');
      widget.done();
    } catch (x) {
      final m = x is ApiError ? x.message : 'Could not save the stock journal';
      if (mounted) setState(() => err = m);
      notify(m, 'bad');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> delete() async {
    if (!editing || busy) return;
    if (!await askConfirm('Delete stock journal ${str(widget.init!['no'])}? The stock it moved goes back.', title: 'Delete stock journal', okText: 'Delete')) return;
    setState(() => busy = true);
    try {
      await Api.api('/stock-journals/${Uri.encodeComponent(str(widget.init!['id']))}', method: 'DELETE');
      await sjRefresh();
      notify('Stock journal ${str(widget.init!['no'])} deleted');
      widget.done();
    } catch (x) {
      notify(x is ApiError ? x.message : 'Could not delete the stock journal', 'bad');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rt = _rates();
    final outV = _sideVal('out', rt), inV = _sideVal('in', rt);
    final ro = !canSave;
    return EntryKeys(
      onSave: save,
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.keyS, control: true): save},
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Grid(cols: 3, children: [
            Fld(l: 'Date', t: 'date', minDate: editing ? null : Api.entryMinDate, req: true, v: date, dis: ro, c: (v) => setState(() => date = v)),
            Fld(l: 'Voucher No', v: no.ifEmpty('Given on save'), dis: true, c: (_) {}),
          ]),
          if (deskLayout)
            LayoutBuilder(builder: (_, bc) => bc.maxWidth >= 900
                ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: EntryCol(child: _side('out', rt, ro))),
                    const SizedBox(width: 12),
                    Expanded(child: EntryCol(child: _side('in', rt, ro))),
                  ])
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_side('out', rt, ro), _side('in', rt, ro)]))
          else ...[
            _side('out', rt, ro),
            _side('in', rt, ro),
          ],
          Container(
            padding: const EdgeInsets.all(10),
            margin: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(color: C.hd, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(8)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Value out ${money(outV)} · Value in ${money(inV)}${(outV - inV).abs() > 0.005 && outV > 0 && inV > 0 ? ' · Difference ${money(r2(inV - outV))}' : ''}', style: ts(w: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(
                  'Source lines go out at the average cost (or the rate you type). Destination lines with no rate share the value that went out, by quantity – so the stock value stays the same. Only Source: consumption / damage. Only Destination: stock added.',
                  style: ts(size: 12.5, color: C.mu)),
            ]),
          ),
          Fld(l: 'Narration (optional)', v: note, dis: ro, noCheck: true, ph: 'e.g. 10 sheets cut into 8x2', c: (v) => setState(() => note = v)),
          if (err.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(err, style: ts(color: C.bad, size: 12.5))),
          const SizedBox(height: 10),
          PinnedFoot(
              child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (canSave) EntryBtn.save(child: Btn.primary(editing ? 'Update' : 'Save', icon: 'Save', onTap: busy ? null : save)),
            EntryBtn.cancel(child: Btn(canSave ? 'Cancel' : 'Close', onTap: busy ? null : widget.done)),
            if (editing && sjCan('d')) Btn.bad('Delete', icon: 'Trash', onTap: busy ? null : delete),
            if (!isPhone(context)) Text(desktopApp ? 'Ctrl + S = save · Enter = next field · Esc = close' : 'Ctrl + S = save', style: ts(size: 12, color: C.mu)),
          ])),
        ]),
      ),
    );
  }

  Widget _side(String s, Map<M, double> rt, bool ro) {
    final out = s == 'out';
    final G = godowns(db);
    final l0 = lines[s]!;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Ic(out ? 'ArrowUpRight' : 'ArrowDownLeft', size: 16, color: out ? C.bad : C.ok),
          const SizedBox(width: 6),
          Expanded(child: Text(out ? 'Source (Consumption) – stock goes out' : 'Destination (Production) – stock comes in', style: ts(w: FontWeight.w700))),
          if (!ro) Btn('Add line', icon: 'Plus', sm: true, onTap: () => setState(() => l0.add(_blank()))),
        ]),
        const SizedBox(height: 6),
        for (var i = 0; i < l0.length; i++) _line(s, i, rt, ro, G),
        Align(
          alignment: Alignment.centerRight,
          child: Text(
              'Total ${numStr(r4(sum(l0.where((l) => str(l['pid']).isNotEmpty), (l) => n0(l['qty']))))} · ${money(_sideVal(s, rt))}',
              style: ts(w: FontWeight.w600, size: 12.5)),
        ),
        if (!out) ?_mixNote(),
      ]),
    );
  }

  /// round 169: as in Tally, Source and Destination may have different units and quantities (10 Kg of glue into 4 Pcs,
  /// one 8x4 sheet into 2 sheets of 8x2). The form says so when they differ, so it is a choice and not a typing slip.
  Widget? _mixNote() {
    final o = lines['out']!.where((l) => str(l['pid']).isNotEmpty).toList(), n = lines['in']!.where((l) => str(l['pid']).isNotEmpty).toList();
    if (o.isEmpty || n.isEmpty) return null;
    String u(M l) => str(prod(db, l['pid'])['unit']).trim().toLowerCase();
    final units = {...o.map(u), ...n.map(u)};
    final qo = r4(sum(o, (l) => n0(l['qty']))), qi = r4(sum(n, (l) => n0(l['qty'])));
    final msg = units.length > 1
        ? 'Source and Destination are in different units (${units.where((x) => x.isNotEmpty).join(', ')}). That is allowed, as in Tally: check each quantity in its own unit.'
        : (qo - qi).abs() > 1e-9
        ? 'Source ${numStr(qo)} and Destination ${numStr(qi)} are not the same quantity. That is allowed, as in Tally (e.g. cutting or wastage).'
        : '';
    if (msg.isEmpty) return null;
    return Padding(padding: const EdgeInsets.only(top: 4), child: Text(msg, key: const ValueKey('sjMixNote'), style: ts(size: 12, color: C.warn)));
  }

  Widget _line(String s, int i, Map<M, double> rt, bool ro, List<M> G) {
    final l = lines[s]![i];
    final pid = str(l['pid']);
    final p = pid.isEmpty ? null : prod(db, pid);
    final unit = str(p?['unit']);
    final have = pid.isEmpty ? 0.0 : stockOf(pid, str(l['gd']));
    final rate = rt[l] ?? 0;
    final after = s == 'out' ? r4(have - n0(l['qty'])) : r4(have + n0(l['qty']));
    return Container(
      key: ObjectKey(l),
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.bd))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Grid(cols: 2, gapX: 8, children: [
              // round 169: a Category first – the Product list then shows only that category's products
              Fld(l: 'Category', ns: true, v: str(l['cat']), dis: ro, o: catOpts, c: (v) => setState(() {
                    l['cat'] = v;
                    if (v.isNotEmpty && pid.isNotEmpty && !_prodOptsIn(v).any((o) => o[0] == pid)) l['pid'] = '';
                  })),
              Fld(l: 'Product', v: pid, dis: ro, o: _prodOptsIn(str(l['cat'])), ph: 'Type to search product', c: (v) => setState(() => l['pid'] = v)),
            ]),
          ),
          if (!ro && (lines[s]!.length > 1 || pid.isNotEmpty))
            Padding(
              padding: const EdgeInsets.only(top: 22, left: 4),
              child: IconBtn('X', tip: 'Remove line', onTap: () => setState(() {
                lines[s]!.removeAt(i);
                if (lines[s]!.isEmpty) lines[s]!.add(_blank());
              })),
            ),
        ]),
        Grid(cols: G.length > 1 ? 4 : 3, gapX: 8, children: [
          if (G.length > 1)
            Fld(l: 'Godown', ns: true, v: l['gd'], dis: ro, o: [for (final g in G) [str(g['id']), str(g['name'])]], c: (v) => setState(() => l['gd'] = v)),
          Fld(
              l: 'Qty${unit.isEmpty ? '' : ' ($unit)'}',
              t: 'number',
              v: l['qty'],
              dis: ro,
              hint: l['qtyAuto'] == true ? 'Same as Source · change it if needed' : null,
              c: (v) => setState(() => _qty(s, i, v))),
          Fld(l: 'Rate', t: 'number', v: l['rate'], dis: ro, ph: rate > 0 ? numStr(rate) : 'Auto', c: (v) => setState(() => l['rate'] = v)),
          Fld(l: 'Amount', v: money(r2(n0(l['qty']) * rate)), dis: true, c: (_) {}),
        ]),
        if (p != null)
          Text('Stock in ${_gdName(str(l['gd']))}: ${numStr(have)} $unit → ${numStr(after)} $unit${n0(l['rate']) > 0 ? '' : ' · rate ${s == 'out' ? 'average cost' : 'worked out'}'}',
              style: ts(size: 12, color: after < 0 ? C.bad : C.mu)),
      ]),
    );
  }
}
