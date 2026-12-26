// Round 156: Product Inventory › Party-Wise Product Rates (Admin).
// Round 165: two rates per product (Including GST and / or Excluding GST), many products saved at once.
// Round 167: three pages –
//   1. This page: pick a Party (Debtor / Creditor) → its rate page opens (2). Under it, the parties that have rates;
//      tap one → its products page opens (3).
//   2. PartyRateEditor – the party's name on top; Search, a Product Category dropdown and "All products of this
//      category" (one Incl. / Excl. rate for every product of the category); the products (name, category · default
//      rate, scrolling with more on scroll) – tick one and its rate boxes open under it. Back and Save stay at the bottom.
//      A product that already has a rate shows "Rate set" and opens with its saved rates; it is saved again only when
//      its rates were changed (nothing is overwritten otherwise).
//   3. PartyRatesOfParty – the products that have a rate for the party (category dropdown, more on scroll), each with a
//      ⋮ menu: Edit, Delete.
//   Back goes one page back each time (3 → 1, 2 → 1), as the pages were opened.
//
// A challan for that party (manual form or AI Assistant) takes these rates for those products, and its GST type follows
// them: only Including → Inclusive, only Excluding → Exclusive, both → Inclusive (core/party_rates.dart,
// server lib/partyRates.js). Products without a party rate keep their default selling price.
import 'package:flutter/material.dart';
import '../app/ctl.dart' show ctl, store;
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/party_rates.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';

M get _db => store.db ?? const <String, dynamic>{};
String _rv(dynamic v) => n0(v) > 0 ? numRaw(r2(n0(v).toDouble())) : '';
String savedIncOf(M r) => _rv(PartyRates.incOfRow(r));
String savedExcOf(M r) => _rv(r['rateExc']);
M? savedRateRow(String pa, String pid) => PartyRates.rows.where((r) => eqId(r['party'], pa) && eqId(r['pid'], pid)).firstOrNull;
String rateText(M r) {
  final i = savedIncOf(r), e = savedExcOf(r);
  return [if (i.isNotEmpty) 'Incl. GST ${money(num0(i))}', if (e.isNotEmpty) 'Excl. GST ${money(num0(e))}'].join(' · ').ifEmpty('–');
}

List<List<String>> _catOpts() => [
      ['', 'All categories'],
      for (final c in catsOf(_db).toList()..sort((a, b) => catName(_db, a['id']).toLowerCase().compareTo(catName(_db, b['id']).toLowerCase()))) [str(c['id']), catName(_db, c['id'])],
    ];

bool _inCat(M p, String c) {
  if (c.isEmpty) return true;
  final ids = catAll(_db, c).map(str).toSet();
  return ids.any((x) => eqId(x, p['cid']));
}

/// "Rate must be …" for a pair of typed rates, or null
String? ratesErr(String inc, String exc) {
  final i = inc.trim(), e = exc.trim();
  if (i.isEmpty && e.isEmpty) return 'Enter a rate including or excluding GST';
  for (final v in [i, e]) {
    if (v.isNotEmpty && !(num0(v) > 0)) return 'A rate must be more than 0';
  }
  return null;
}

/// opens the rate page of [party] (page 2)
Future<void> openPartyRateEditor(String party, {bool fromSaved = false}) => openModal(
      (ctx) => PartyRateEditor(party: party, fromSaved: fromSaved),
      title: 'Party rates: ${pname(_db, party)}',
      page: true,
      ownScroll: true,
      maxWidth: 900,
    );

/// opens the saved rates of [party] (page 3)
Future<void> openPartyRatesOf(String party) => openModal(
      (ctx) => PartyRatesOfParty(party: party),
      title: 'Saved rates: ${pname(_db, party)}',
      page: true,
      ownScroll: true,
      maxWidth: 900,
    );

// ───────────────────────── 1. the page in the menu ─────────────────────────
class PartyRatesPage extends StatefulWidget {
  final PageArgs a;
  const PartyRatesPage(this.a, {super.key});
  @override
  State<PartyRatesPage> createState() => PartyRatesPageState();
}

class PartyRatesPageState extends State<PartyRatesPage> {
  int shownPages = 1;
  static const _per = 30;

  @override
  void initState() {
    super.initState();
    PartyRates.changed.addListener(_re);
    PartyRates.load(force: true);
  }

  @override
  void dispose() {
    PartyRates.changed.removeListener(_re);
    super.dispose();
  }

  void _re() {
    if (mounted) setState(() {});
  }

  bool get admin => isAdmin(ctl.me);

  List<List<String>> get partyOpts => [
        for (final p in partiesOf(_db).toList()..sort((a, b) => str(a['name']).toLowerCase().compareTo(str(b['name']).toLowerCase())))
          [str(p['id']), str(p['name']), [p['type'] == 'Supplier' ? 'Creditor' : 'Debtor', str(p['code']), str(p['group'])].where((x) => x.isNotEmpty).join(' · ')],
      ];

  /// picking a party opens its rate page; the box is empty again when it comes back
  void pickParty(String v) {
    if (v.isEmpty) return;
    openPartyRateEditor(v);
  }

  /// the parties that have rates: [{id, name, n, at}] – the latest changed first
  List<M> get ratedParties {
    final by = <String, M>{};
    for (final r in PartyRates.rows) {
      final k = str(r['party']);
      final o = by.putIfAbsent(k, () => <String, dynamic>{'id': k, 'name': str(partyById(_db, k)?['name']).ifEmpty(str(r['partyName'])), 'n': 0, 'at': ''});
      o['n'] = n0(o['n']).toInt() + 1;
      if (str(r['at']).compareTo(str(o['at'])) > 0) o['at'] = str(r['at']);
    }
    return by.values.toList()..sort((a, b) => str(b['at']).compareTo(str(a['at'])));
  }

  @override
  Widget build(BuildContext context) {
    final ps = ratedParties;
    final shown = ps.take(shownPages * _per).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (admin)
          AppCard(
            title: 'Set party rates',
            ic: 'Banknote',
            box: true,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // the box stays empty: a picked party opens its own page
              Fld(key: const ValueKey('prParty'), l: 'Select Party (Debtor / Creditor)', req: true, v: '', c: pickParty, o: partyOpts, ph: 'Type to search party'),
              Text('Pick a party – its products open on a new page, where you tick them and enter their rates.', style: ts(size: Z.fsSm, color: C.mu)),
            ]),
          )
        else
          AppCard(child: Text('Only the Admin can set party-wise rates.', style: ts(color: C.mu))),
        const SizedBox(height: 14),
        AppCard(
          title: 'Saved party rates · ${ps.length}',
          ic: 'List',
          child: !PartyRates.loaded
              ? const Loader()
              : ps.isEmpty
                  ? Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Center(child: Text('No party rates yet – pick a party above', style: ts(color: C.mu))))
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final p in shown)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Material(
                              color: C.card,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: C.bdCard)),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                key: ValueKey('prParty-${p['id']}'),
                                mouseCursor: kClick,
                                onTap: () => openPartyRatesOf(str(p['id'])),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  child: Row(
                                    children: [
                                      Expanded(child: Text(str(p['name']).ifEmpty('Deleted party'), style: ts(w: FontWeight.w700))),
                                      Text('${p['n']} product${n0(p['n']) == 1 ? '' : 's'}', style: ts(size: Z.fsSm, color: C.tx2)),
                                      const SizedBox(width: 4),
                                      Ic('ChevronRight', size: 16, color: C.mu),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        MoreOnScroll(page: shownPages, pages: (ps.length / _per).ceil().clamp(1, 1 << 30), total: ps.length, onPage: (pg) => setState(() => shownPages = pg)),
                      ],
                    ),
        ),
      ],
    );
  }
}

// ───────────────────────── 2. the rate page of one party ─────────────────────────
class PartyRateEditor extends StatefulWidget {
  final String party;
  /// round 168: opened from the party's saved rates ("Add products") – after Save it goes back there
  final bool fromSaved;
  const PartyRateEditor({super.key, required this.party, this.fromSaved = false});
  @override
  State<PartyRateEditor> createState() => PartyRateEditorState();
}

class PartyRateEditorState extends State<PartyRateEditor> with WidgetsBindingObserver {
  String cat = '', q = '';

  /// the ticked products with their typed rates {pid: {inc, exc}}
  final Map<String, Map<String, String>> sel = {};

  /// "All products of this category": one pair of rates for every product of the picked category
  bool allCat = false;
  String allInc = '', allExc = '';
  int shownPages = 1;
  static const _per = 30;
  static const perPage = _per; // round 168: 30 products a page, the next 30 on scroll (MoreOnScroll)
  bool busy = false, tried = false;

  String get party => widget.party;

  @override
  void initState() {
    super.initState();
    PartyRates.changed.addListener(_re);
    WidgetsBinding.instance.addObserver(this); // round 168: the keyboard opening / closing
  }

  @override
  void dispose() {
    PartyRates.changed.removeListener(_re);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool _kb = false;
  @override
  void didChangeMetrics() {
    final k = _keyboard(context) > 80;
    if (k != _kb && mounted) setState(() => _kb = k);
  }

  void _re() {
    if (mounted) setState(() {});
  }

  void setCat(String v) => setState(() {
        cat = v;
        shownPages = 1;
        if (v.isEmpty) allCat = false; // "All products" works on one category
      });

  void setQ(String v) => setState(() {
        q = v;
        shownPages = 1;
      });

  /// the products of the category / search
  List<M> get productList {
    final s = q.trim().toLowerCase();
    return productsOf(_db).where((p) => _inCat(p, cat) && (s.isEmpty || '${p['name']} ${p['code']}'.toLowerCase().contains(s))).toList()
      ..sort((a, b) => str(a['name']).toLowerCase().compareTo(str(b['name']).toLowerCase()));
  }

  /// every product of the picked category (for "All products")
  List<M> get catProducts => cat.isEmpty ? const [] : productsOf(_db).where((p) => _inCat(p, cat)).toList();

  void tick(String pid, bool on) => setState(() {
        if (!on) {
          sel.remove(pid);
          return;
        }
        // a product with a saved rate starts with its saved rates (they stay as they are unless changed)
        final s = savedRateRow(party, pid);
        sel[pid] = {'inc': s == null ? '' : savedIncOf(s), 'exc': s == null ? '' : savedExcOf(s)};
      });

  void setRate(String pid, String k, String v) => setState(() => (sel[pid] ??= {'inc': '', 'exc': ''})[k] = v);

  String? rowErr(String pid) {
    final r = sel[pid];
    return r == null ? null : ratesErr(str(r['inc']), str(r['exc']));
  }

  String _norm(dynamic v) => str(v).trim().isEmpty ? '' : _rv(num0(v));

  /// what Save sends: "All products" first (every product of the category), then the ticked products (a ticked product
  /// wins over "All products"); a product whose rates are the saved ones is not sent again
  List<M> get changedRows {
    final out = <String, M>{};
    if (allCat && cat.isNotEmpty) {
      for (final p in catProducts) {
        out[str(p['id'])] = {'product': str(p['id']), 'rateInc': allInc.trim(), 'rateExc': allExc.trim()};
      }
    }
    for (final e in sel.entries) {
      out[e.key] = {'product': e.key, 'rateInc': str(e.value['inc']).trim(), 'rateExc': str(e.value['exc']).trim()};
    }
    return [
      for (final r in out.values)
        if (() {
          final s = savedRateRow(party, str(r['product']));
          return s == null || _norm(r['rateInc']) != savedIncOf(s) || _norm(r['rateExc']) != savedExcOf(s);
        }())
          r,
    ];
  }

  int get selCount => {...sel.keys, if (allCat && cat.isNotEmpty) ...catProducts.map((p) => str(p['id']))}.length;

  Future<void> saveAll() async {
    setState(() => tried = true);
    if (!isAdmin(ctl.me)) return notify('Only the Admin can set party-wise rates.', 'bad');
    if (sel.isEmpty && !(allCat && cat.isNotEmpty)) return notify('Select at least one product', 'bad');
    if (allCat && cat.isNotEmpty) {
      final e = ratesErr(allInc, allExc);
      if (e != null) return notify('All products: $e', 'bad');
    }
    final bad = sel.keys.where((k) => rowErr(k) != null).toList();
    if (bad.isNotEmpty) return notify('${str(prod(_db, bad.first)['name'])}: ${rowErr(bad.first)}', 'bad');
    final rows = changedRows;
    if (rows.isEmpty) return notify('No rate was changed – nothing to save');
    setState(() => busy = true);
    try {
      final m = await PartyRates.saveMany(party, rows);
      notify('$m for ${pname(_db, party)}', 'ok');
      if (mounted) {
        setState(() {
          sel.clear();
          allCat = false;
          allInc = allExc = '';
          tried = false;
        });
        // round 168: saved → the party's saved rates (back there when it came from them, else that page opens instead)
        final nav = Navigator.of(context);
        nav.pop();
        if (!widget.fromSaved) openPartyRatesOf(party);
      }
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not save the party rates', 'bad');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = productList;
    final shown = l.take(shownPages * _per).toList();
    final pages = (l.length / _per).ceil().clamp(1, 1 << 30);
    final n = selCount;
    // only while a rate box has the keyboard (typing in Search / Category keeps them on screen)
    final typing = _keyboard(context) > 80 && inRate;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // round 168: while the keyboard is open only the products show (the typed row and its name stay in view)
        if (!typing) ...[
        // the party on top
        Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(10)),
            alignment: Alignment.center,
            child: Ic('Users', size: 18, color: C.acIc),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(pname(_db, party), key: const ValueKey('preParty'), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: 16, w: FontWeight.w700))),
        ]),
        const SizedBox(height: 10),
        // Search, Product Category and "All products of this category" on top
        SearchIn(key: const ValueKey('preSearch'), v: q, c: setQ, ph: 'Search product', maxWidth: 2000),
        const SizedBox(height: 8),
        // round 168: right under the search (no empty label row between them)
        Combo(key: const ValueKey('preCat'), v: cat, c: setCat, o: _catOpts(), ns: true, ph: 'All categories · type to search'),
        const SizedBox(height: 8),
        if (cat.isNotEmpty)
          Container(
            key: const ValueKey('preAll'),
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.fromLTRB(4, 2, 10, 2),
            decoration: BoxDecoration(color: allCat ? C.acSoft : C.card, border: Border.all(color: allCat ? C.ac : C.bdCard), borderRadius: BorderRadius.circular(10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              InkWell(
                mouseCursor: kClick,
                onTap: () => setState(() => allCat = !allCat),
                child: Row(children: [
                  Checkbox(value: allCat, onChanged: (v) => setState(() => allCat = v == true), activeColor: C.ac, mouseCursor: kClick),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('All products of ${catName(_db, cat)}', style: ts(w: FontWeight.w600)),
                      Text('${catProducts.length} product${catProducts.length == 1 ? '' : 's'} · the same rate for each', style: ts(size: 11.5, color: C.mu)),
                    ]),
                  ),
                ]),
              ),
              if (allCat)
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 0, 6),
                  child: _rateBoxes('all', allInc, allExc, (v) => setState(() => allInc = v), (v) => setState(() => allExc = v), tried ? ratesErr(allInc, allExc) : null),
                ),
            ]),
          ),
        ],
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text('${l.length} product${l.length == 1 ? '' : 's'} · $n selected', style: ts(size: Z.fsSm, color: C.tx2, w: FontWeight.w600)),
        ),
        // the products – this part scrolls
        Expanded(
          child: l.isEmpty
              ? Center(child: Text('No product found', style: ts(color: C.mu)))
              : ListView.builder(
                  key: const ValueKey('preList'),
                  padding: EdgeInsets.zero,
                  itemCount: shown.length + 1,
                  itemBuilder: (_, i) => i == shown.length
                      ? MoreOnScroll(page: shownPages, pages: pages, total: l.length, onPage: (pg) => setState(() => shownPages = pg))
                      : _productRow(shown[i]),
                ),
        ),
        // Back and Save – always at the bottom
        Container(
          // round 168: a little higher from the bottom edge
          padding: EdgeInsets.only(top: 10, bottom: (typing ? 6 : 22) + MediaQuery.viewPaddingOf(context).bottom),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: C.bdCard))),
          child: Row(children: [
            Expanded(child: Btn('Back', key: const ValueKey('preBack'), icon: 'ChevronLeft', full: true, onTap: () => Navigator.of(context).maybePop())),
            const SizedBox(width: 10),
            Expanded(
              child: Btn.primary(
                busy ? 'Saving…' : 'Save${n == 0 ? '' : ' ($n)'}',
                key: const ValueKey('preSave'),
                icon: 'Save',
                full: true,
                onTap: busy ? null : saveAll,
              ),
            ),
          ]),
        ),
      ],
    );
  }

  Widget _rateBoxes(String k, String inc, String exc, void Function(String) ci, void Function(String) ce, String? err) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Fld(key: ValueKey('preInc-$k'), l: 'Rate incl. GST', t: 'number', v: inc, c: ci, ph: '0.00', e: err)),
          const SizedBox(width: 10),
          Expanded(child: Fld(key: ValueKey('preExc-$k'), l: 'Rate excl. GST', t: 'number', v: exc, c: ce, ph: '0.00')),
        ],
      );

  /// the keyboard's height (a Scaffold takes it out of its body's MediaQuery, so it is read from the window)
  static double _keyboard(BuildContext c) {
    final v = View.maybeOf(c);
    return v == null ? MediaQuery.viewInsetsOf(c).bottom : v.viewInsets.bottom / v.devicePixelRatio;
  }

  /// a rate box of a product row has the focus
  bool inRate = false;

  Widget _productRow(M p) {
    final id = str(p['id']), on = sel.containsKey(id), s = savedRateRow(party, id);
    final viaAll = !on && allCat && cat.isNotEmpty;
    // round 168: typing a rate keeps the whole product (its name too) in view above the keyboard
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (f) {
        if (mounted && inRate != f) setState(() => inRate = f);
        if (!f) return;
        Future.delayed(const Duration(milliseconds: 350), () {
          final c = _rowKeys[id]?.currentContext;
          if (c != null && c.mounted) Scrollable.ensureVisible(c, alignment: 0.02, duration: const Duration(milliseconds: 200));
        });
      },
      child: Container(
      key: _rowKeys.putIfAbsent(id, () => GlobalKey(debugLabel: 'preRow-$id')),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(4, 4, 10, 4),
      decoration: BoxDecoration(color: on ? C.acSoft : C.card, border: Border.all(color: on ? C.ac : C.bdCard, width: on ? 1.5 : 1), borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            mouseCursor: kClick,
            onTap: () => tick(id, !on),
            child: Row(
              children: [
                Checkbox(value: on, onChanged: (v) => tick(id, v == true), activeColor: C.ac, mouseCursor: kClick),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // the name; under it the category and the default rate (no product code)
                      Text(str(p['name']), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w700)),
                      Text(
                        [catName(_db, p['cid']), n0(p['sell']) > 0 ? 'Default ${money(p['sell'])}' : 'No default rate'].where((x) => x.isNotEmpty).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(size: 12, color: C.mu),
                      ),
                      if (s != null && !on) Text('Saved: ${rateText(s)}', style: ts(size: 11.5, color: C.acTx, w: FontWeight.w600)),
                      if (viaAll) Text('Gets the "All products" rate', style: ts(size: 11.5, color: C.tx2)),
                    ],
                  ),
                ),
                if (s != null) ...[const SizedBox(width: 6), toneTag('Rate set', 'ok')],
              ],
            ),
          ),
          if (on)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 0, 6),
              child: _rateBoxes(id, sel[id]!['inc'] ?? '', sel[id]!['exc'] ?? '', (v) => setRate(id, 'inc', v), (v) => setRate(id, 'exc', v), tried ? rowErr(id) : null),
            ),
        ],
      ),
    ));
  }

  final _rowKeys = <String, GlobalKey>{};
}

// ───────────────────────── 3. the saved rates of one party ─────────────────────────
class PartyRatesOfParty extends StatefulWidget {
  final String party;
  const PartyRatesOfParty({super.key, required this.party});
  @override
  State<PartyRatesOfParty> createState() => PartyRatesOfPartyState();
}

class PartyRatesOfPartyState extends State<PartyRatesOfParty> {
  String cat = '';

  /// round 168: the rows picked for Delete (press and hold a row to start; then a tap picks / unpicks)
  final Set<String> picked = {};
  bool get picking => picked.isNotEmpty;
  void togglePick(String id) => setState(() => picked.contains(id) ? picked.remove(id) : picked.add(id));
  void pickAll(List<M> rows) => setState(() {
        final all = rows.map((r) => str(r['id'])).toSet();
        if (picked.containsAll(all)) {
          picked.clear();
        } else {
          picked.addAll(all);
        }
      });

  /// Delete the picked rates – only the party's own rates; the products stay in the Product Master
  Future<void> removePicked({bool ask = true}) async {
    if (picked.isEmpty) return;
    final n = picked.length;
    if (ask &&
        !await askConfirm('Remove the party rates of $n product${n == 1 ? '' : 's'} for ${pname(_db, widget.party)}?\n\nThe products stay in the Product Master; this party\'s challans go back to their default rates.',
            title: 'Remove party rates', okText: 'Remove')) {
      return;
    }
    try {
      final m = await PartyRates.removeMany(widget.party, picked.toList());
      notify(m, 'ok');
      if (mounted) setState(picked.clear);
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not remove the party rates', 'bad');
    }
  }
  int shownPages = 1;
  static const _per = 30;

  @override
  void initState() {
    super.initState();
    PartyRates.changed.addListener(_re);
  }

  @override
  void dispose() {
    PartyRates.changed.removeListener(_re);
    super.dispose();
  }

  void _re() {
    if (mounted) setState(() {});
  }

  bool get admin => isAdmin(ctl.me);

  List<M> rowsOf(String c) {
    final out = <M>[];
    for (final r in PartyRates.rows.where((r) => eqId(r['party'], widget.party))) {
      final pr = prod(_db, r['pid']);
      if (!_inCat(pr.isEmpty ? <String, dynamic>{'cid': r['cid']} : pr, c)) continue;
      out.add({
        ...r,
        'productName': str(pr['name']).ifEmpty(str(r['productName'])),
        'catName': catName(_db, pr.isEmpty ? r['cid'] : pr['cid']),
        'sell': pr.isNotEmpty ? pr['sell'] : r['sell'],
      });
    }
    return out..sort((a, b) => str(a['productName']).toLowerCase().compareTo(str(b['productName']).toLowerCase()));
  }

  /// ⋮ Edit: a pop-up with the two rates of the row
  Future<void> edit(M r) async {
    var inc = savedIncOf(r), exc = savedExcOf(r);
    final ok = await openModal<bool>(
      (ctx) => StatefulBuilder(
        builder: (ctx, ss) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${str(r['productName'])} · ${pname(_db, r['party'])}', style: ts(w: FontWeight.w600, color: C.tx2)),
            const SizedBox(height: 10),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Fld(key: const ValueKey('prEditInc'), l: 'Rate incl. GST', t: 'number', v: inc, c: (v) => ss(() => inc = v), ph: '0.00')),
              const SizedBox(width: 10),
              Expanded(child: Fld(key: const ValueKey('prEditExc'), l: 'Rate excl. GST', t: 'number', v: exc, c: (v) => ss(() => exc = v), ph: '0.00')),
            ]),
            const SizedBox(height: 6),
            Btn.primary('Save changes', key: const ValueKey('prEditSave'), icon: 'Check', full: true, onTap: () => Navigator.of(ctx).pop(true)),
          ],
        ),
      ),
      title: 'Edit party rate',
    );
    if (ok != true) return;
    await saveEdit(r, inc, exc);
  }

  Future<void> saveEdit(M r, String inc, String exc) async {
    final e = ratesErr(inc, exc);
    if (e != null) return notify(e, 'bad');
    try {
      final m = await PartyRates.save(party: str(r['party']), product: str(r['pid']), rateInc: inc, rateExc: exc, id: str(r['id']));
      notify('$m: ${str(r['productName'])}', 'ok');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not save the party rate', 'bad');
    }
  }

  Future<void> remove(M r) async {
    if (!await askConfirm('Remove the rates of ${str(r['productName'])} for ${pname(_db, r['party'])}?\n\nThis party\'s challans go back to the product\'s default rate.', title: 'Remove party rate', okText: 'Remove')) return;
    try {
      await PartyRates.remove(str(r['id']));
      notify('Party rate removed', 'ok');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not remove the party rate', 'bad');
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = rowsOf(cat);
    final shown = rows.take(shownPages * _per).toList();
    final pages = (rows.length / _per).ceil().clamp(1, 1 << 30);
    picked.retainWhere((id) => PartyRates.rows.any((r) => eqId(r['id'], id)));
    final allOn = rows.isNotEmpty && rows.every((r) => picked.contains(str(r['id'])));
    return PopScope(
      // round 168: Back first leaves the selection
      canPop: !picking,
      onPopInvokedWithResult: (did, _) {
        if (!did && picking) setState(picked.clear);
      },
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (picking)
          Container(
            key: const ValueKey('propPickBar'),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            decoration: BoxDecoration(color: C.acSoft, border: Border.all(color: C.ac), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              IconBtn('X', key: const ValueKey('propPickOff'), tip: 'Cancel', onTap: () => setState(picked.clear)),
              const SizedBox(width: 4),
              Expanded(child: Text('${picked.length} selected', style: ts(w: FontWeight.w700))),
              InkWell(
                key: const ValueKey('propPickAll'),
                mouseCursor: kClick,
                onTap: () => pickAll(rows),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Checkbox(value: allOn, onChanged: (_) => pickAll(rows), activeColor: C.ac, mouseCursor: kClick),
                  Text('Select All', style: ts(w: FontWeight.w600)),
                  const SizedBox(width: 8),
                ]),
              ),
              Btn.bad('Delete', key: const ValueKey('propDelete'), icon: 'Trash', sm: true, onTap: () => removePicked()),
            ]),
          ),
        Row(children: [
          Expanded(child: Text(pname(_db, widget.party), key: const ValueKey('propParty'), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: 16, w: FontWeight.w700))),
          if (admin) Btn('Add products', key: const ValueKey('propAdd'), icon: 'Plus', sm: true, onTap: () => openPartyRateEditor(widget.party, fromSaved: true)),
        ]),
        const SizedBox(height: 8),
        Fld(
          key: const ValueKey('propCat'),
          l: 'Product Category',
          v: cat,
          c: (v) => setState(() {
            cat = v;
            shownPages = 1;
          }),
          o: _catOpts(),
          ns: true,
          ph: 'All categories',
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text('${rows.length} product${rows.length == 1 ? '' : 's'} with party rates', style: ts(size: Z.fsSm, color: C.tx2, w: FontWeight.w600)),
        ),
        Expanded(
          child: rows.isEmpty
              ? Center(child: Text('No product of this category has a party rate', style: ts(color: C.mu)))
              : ListView.builder(
                  key: const ValueKey('propList'),
                  padding: EdgeInsets.only(bottom: 20 + MediaQuery.viewPaddingOf(context).bottom),
                  itemCount: shown.length + 1,
                  itemBuilder: (_, i) => i == shown.length ? MoreOnScroll(page: shownPages, pages: pages, total: rows.length, onPage: (pg) => setState(() => shownPages = pg)) : _row(shown[i]),
                ),
        ),
        if (!picking && admin && rows.isNotEmpty)
          Padding(
            padding: EdgeInsets.only(top: 4, bottom: MediaQuery.viewPaddingOf(context).bottom),
            child: Text('Press and hold a product to select several for Delete.', style: ts(size: 11.5, color: C.mu), textAlign: TextAlign.center),
          ),
      ],
    ));
  }

  Widget _row(M r) {
    final id = str(r['id']), on = picked.contains(id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        key: ValueKey('prRate-${r['id']}'),
        color: on ? C.acSoft : C.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: on ? C.ac : C.bdCard, width: on ? 1.5 : 1)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          mouseCursor: picking ? kClick : MouseCursor.defer,
          // round 168: press and hold → select; while selecting, a tap picks / unpicks
          onLongPress: admin ? () => togglePick(id) : null,
          onTap: picking ? () => togglePick(id) : null,
          child: Padding(
        padding: EdgeInsets.fromLTRB(picking ? 2 : 12, 8, 4, 8),
        child: Row(
          children: [
            if (picking) Checkbox(value: on, onChanged: (_) => togglePick(id), activeColor: C.ac, mouseCursor: kClick),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(str(r['productName']), style: ts(w: FontWeight.w700)),
                  Text(rateText(r), style: ts(size: 12.5, color: C.acTx, w: FontWeight.w600)),
                  Text(
                    [str(r['catName']), n0(r['sell']) > 0 ? 'Default ${money(r['sell'])}' : '', if (str(r['by']).isNotEmpty) 'by ${r['by']}'].where((x) => x.isNotEmpty).join(' · '),
                    style: ts(size: 11.5, color: C.mu),
                  ),
                ],
              ),
            ),
            if (admin && !picking)
              PopupMenuButton<String>(
                key: ValueKey('prMenu-${r['id']}'),
                tooltip: 'More',
                icon: Ic('MoreVertical', size: 18, color: C.tx2),
                onSelected: (v) => v == 'edit' ? edit(r) : remove(r),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'edit', child: Row(children: [Ic('Pencil', size: 15, color: C.tx2), const SizedBox(width: 10), Text('Edit', style: ts())])),
                  PopupMenuItem(value: 'delete', child: Row(children: [Ic('Trash', size: 15, color: C.bad), const SizedBox(width: 10), Text('Delete', style: ts(color: C.bad))])),
                ],
              ),
          ],
        ),
          ),
        ),
      ),
    );
  }
}
