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
import 'print.dart' show shareTablePdf;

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
/// round 178: [cat] + [only] – Edit of one category's changed rates: only those products, each ticked with its saved rates
Future<void> openPartyRateEditor(String party, {bool fromSaved = false, String? cat, List<String>? only}) => openModal(
      (ctx) => PartyRateEditor(party: party, fromSaved: fromSaved, cat: cat, only: only),
      title: 'Party rates: ${pname(_db, party)}',
      page: true,
      ownScroll: true,
      maxWidth: 900,
    );

/// opens the saved rates of [party] (page 3): its categories; round 178: with [cat], that category's products
Future<void> openPartyRatesOf(String party, {String? cat}) => openModal(
      (ctx) => PartyRatesOfParty(party: party, cat: cat),
      title: cat == null ? 'Saved rates: ${pname(_db, party)}' : 'Saved rates: ${catName(_db, cat).ifEmpty('No category')}',
      page: true,
      ownScroll: true,
      maxWidth: 900,
    );

// ───────────────────────── 1. the page in the menu ─────────────────────────
/// round 178: may the user add ('a'), edit ('e') or delete ('d') party rates? The Admin always; a Manager with that
/// tick on Users › Permissions › Party-Wise Product Rates (the server checks the same ticks)
bool prCan(String act) => can(ctl.me, PR_MOD, act);
const PR_NO = {'a': 'You do not have permission to add party-wise rates.', 'e': 'You do not have permission to edit party-wise rates.', 'd': 'You do not have permission to delete party-wise rates.'};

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

  bool get admin => prCan('a') || prCan('e'); // round 178: may set rates (Admin, or a Manager with Add / Edit)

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
  /// round 178: n = the products whose rate was changed (differs from the default), c = their categories
  List<M> get ratedParties {
    final by = <String, M>{};
    final cats = <String, Set<String>>{};
    for (final r in PartyRates.rows) {
      final k = str(r['party']);
      final o = by.putIfAbsent(k, () => <String, dynamic>{'id': k, 'name': str(partyById(_db, k)?['name']).ifEmpty(str(r['partyName'])), 'n': 0, 'c': 0, 'at': ''});
      if (rateChanged(r)) {
        o['n'] = n0(o['n']).toInt() + 1;
        final pr = prod(_db, r['pid']);
        (cats[k] ??= {}).add(str(pr.isNotEmpty ? pr['cid'] : r['cid']));
        o['c'] = cats[k]!.length;
      }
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
          AppCard(child: Text('You do not have permission to add or edit party-wise rates.', style: ts(color: C.mu))),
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
                                      Text('${p['c']} categor${n0(p['c']) == 1 ? 'y' : 'ies'} · ${p['n']} product${n0(p['n']) == 1 ? '' : 's'}', style: ts(size: Z.fsSm, color: C.tx2)),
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
  /// round 178: Edit of one category from the saved rates – the category, and the only products shown (each starts
  /// ticked with its saved rates)
  final String? cat;
  final List<String>? only;
  const PartyRateEditor({super.key, required this.party, this.fromSaved = false, this.cat, this.only});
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
    // round 178: Edit of a category – its changed products, ticked with their saved rates
    if (widget.cat != null) cat = widget.cat!;
    for (final pid in widget.only ?? const <String>[]) {
      final s = savedRateRow(party, pid);
      sel[pid] = {'inc': s == null ? '' : savedIncOf(s), 'exc': s == null ? '' : savedExcOf(s)};
    }
  }

  Set<String>? get _only => widget.only?.map((x) => x.toLowerCase()).toSet();
  bool _inOnly(M p) => _only == null || _only!.contains(str(p['id']).toLowerCase());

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

  /// "All products": on Edit of a category (every product starts ticked) the ticks go, so the one rate reaches them all
  void setAll(bool v) => setState(() {
        allCat = v;
        if (v && _only != null) sel.clear();
      });

  void setQ(String v) => setState(() {
        q = v;
        shownPages = 1;
      });

  /// the products of the category / search
  List<M> get productList {
    final s = q.trim().toLowerCase();
    return productsOf(_db).where((p) => (_only != null ? _inOnly(p) : _inCat(p, cat)) && (s.isEmpty || '${p['name']} ${p['code']}'.toLowerCase().contains(s))).toList()
      ..sort((a, b) => str(a['name']).toLowerCase().compareTo(str(b['name']).toLowerCase()));
  }

  /// every product of the picked category (for "All products")
  List<M> get catProducts => _only != null ? productsOf(_db).where(_inOnly).toList() : cat.isEmpty ? const [] : productsOf(_db).where((p) => _inCat(p, cat)).toList();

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
    if (allCat && (cat.isNotEmpty || _only != null)) {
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

  int get selCount => {...sel.keys, if (allCat && (cat.isNotEmpty || _only != null)) ...catProducts.map((p) => str(p['id']))}.length;

  Future<void> saveAll() async {
    setState(() => tried = true);
    if (!prCan('a') && !prCan('e')) return notify(PR_NO['a']!, 'bad');
    if (sel.isEmpty && !(allCat && (cat.isNotEmpty || _only != null))) return notify('Select at least one product', 'bad');
    if (allCat && (cat.isNotEmpty || _only != null)) {
      final e = ratesErr(allInc, allExc);
      if (e != null) return notify('All products: $e', 'bad');
    }
    final bad = sel.keys.where((k) => rowErr(k) != null).toList();
    if (bad.isNotEmpty) return notify('${str(prod(_db, bad.first)['name'])}: ${rowErr(bad.first)}', 'bad');
    final rows = changedRows;
    if (rows.isEmpty) return notify('No rate was changed – nothing to save');
    // round 178: a new rate needs Add, a change of a saved rate needs Edit
    final hasNew = rows.any((r) => savedRateRow(party, str(r['product'])) == null);
    if (hasNew && !prCan('a')) return notify(PR_NO['a']!, 'bad');
    final hasOld = rows.any((r) => savedRateRow(party, str(r['product'])) != null);
    if (hasOld && !prCan('e')) return notify(PR_NO['e']!, 'bad');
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
        // round 178: Edit of one category – the category is fixed (its changed products only)
        if (_only == null) ...[
          Combo(key: const ValueKey('preCat'), v: cat, c: setCat, o: _catOpts(), ns: true, ph: 'All categories · type to search'),
          const SizedBox(height: 8),
        ] else
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('${catName(_db, cat).ifEmpty('No category')} · products with changed rates', key: const ValueKey('preCatFixed'), style: ts(w: FontWeight.w600, color: C.acTx))),
        if (cat.isNotEmpty || _only != null)
          Container(
            key: const ValueKey('preAll'),
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.fromLTRB(4, 2, 10, 2),
            decoration: BoxDecoration(color: allCat ? C.acSoft : C.card, border: Border.all(color: allCat ? C.ac : C.bdCard), borderRadius: BorderRadius.circular(10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              InkWell(
                mouseCursor: kClick,
                onTap: () => setAll(!allCat),
                child: Row(children: [
                  Checkbox(value: allCat, onChanged: (v) => setAll(v == true), activeColor: C.ac, mouseCursor: kClick),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_only != null ? 'All ${catProducts.length} products shown' : 'All products of ${catName(_db, cat)}', style: ts(w: FontWeight.w600)),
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
    final viaAll = !on && allCat && (cat.isNotEmpty || _only != null);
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
// Round 178: a party opens to the CATEGORIES in which its rates were changed (a saved rate different from the
// product's default selling rate); a category opens to ITS changed products. Both levels have Share (PDF), Edit and
// Delete – a category's actions work on that category's changed products only, a product's on that product only.

/// round 178: a saved party rate that differs from the product's default (selling) rate – "a changed rate"
bool rateChanged(M r) {
  final pr = prod(_db, r['pid']);
  final sell = r2(n0(pr.isNotEmpty ? pr['sell'] : r['sell']).toDouble());
  final rs = [PartyRates.incOfRow(r), n0(r['rateExc']).toDouble()].where((x) => x > 0).map((x) => r2(x)).toList();
  if (rs.isEmpty) return false;
  if (!(sell > 0)) return true;
  return rs.any((x) => (x - sell).abs() > 0.005);
}

/// round 178: the changed rates of [party] (with the product's name, category and default rate), by product name
List<M> changedRatesOf(String party) {
  final out = <M>[];
  for (final r in PartyRates.rows.where((r) => eqId(r['party'], party))) {
    if (!rateChanged(r)) continue;
    final pr = prod(_db, r['pid']);
    final cid = str(pr.isNotEmpty ? pr['cid'] : r['cid']);
    out.add({
      ...r,
      'productName': str(pr['name']).ifEmpty(str(r['productName'])),
      'cid': cid,
      'catName': catName(_db, cid).ifEmpty('No category'),
      'sell': pr.isNotEmpty ? pr['sell'] : r['sell'],
    });
  }
  return out..sort((a, b) => str(a['productName']).toLowerCase().compareTo(str(b['productName']).toLowerCase()));
}

/// round 178: the categories of [party]'s changed rates: [{cid, name, rows}] by name
List<M> changedCatsOf(String party) {
  final by = <String, M>{};
  for (final r in changedRatesOf(party)) {
    final k = str(r['cid']);
    (by.putIfAbsent(k, () => <String, dynamic>{'cid': k, 'name': str(r['catName']), 'rows': <M>[]})['rows'] as List<M>).add(r);
  }
  return by.values.toList()..sort((a, b) => str(a['name']).toLowerCase().compareTo(str(b['name']).toLowerCase()));
}

/// round 178: Share – the rates as a PDF (Android: the share sheet; desktop: the PDF preview with Share / Save / Print)
Future<void> sharePartyRates(String party, List<M> rows, {String what = ''}) async {
  if (rows.isEmpty) return notify('No rate to share', 'bad');
  final name = pname(_db, party);
  await shareTablePdf(
    'Party rates - $name${what.isEmpty ? '' : ' - $what'}',
    ['Party-wise product rates', 'Party: $name', if (what.isNotEmpty) what, 'Date: ${dmy(today())}'],
    const ['#', 'Product', 'Category', 'Default rate', 'Rate incl. GST', 'Rate excl. GST'],
    [
      for (var i = 0; i < rows.length; i++)
        [
          '${i + 1}',
          str(rows[i]['productName']),
          str(rows[i]['catName']),
          n0(rows[i]['sell']) > 0 ? money(rows[i]['sell']) : '–',
          savedIncOf(rows[i]).isEmpty ? '–' : money(num0(savedIncOf(rows[i]))),
          savedExcOf(rows[i]).isEmpty ? '–' : money(num0(savedExcOf(rows[i]))),
        ],
    ],
    right: const {3, 4, 5},
  );
}

class PartyRatesOfParty extends StatefulWidget {
  final String party;

  /// round 178: null → the party's categories; a category id ('' = no category) → that category's changed products
  final String? cat;
  const PartyRatesOfParty({super.key, required this.party, this.cat});
  @override
  State<PartyRatesOfParty> createState() => PartyRatesOfPartyState();
}

class PartyRatesOfPartyState extends State<PartyRatesOfParty> {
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

  bool get catLevel => widget.cat == null;
  String get catLabel => catName(_db, widget.cat).ifEmpty('No category');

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

  bool get admin => prCan('a') || prCan('e'); // round 178: may set rates (Admin, or a Manager with Add / Edit)

  /// the changed rates of the party in category [c] (its own category, not the sub-categories)
  List<M> rowsOf(String c) => changedRatesOf(widget.party).where((r) => eqId(r['cid'], c) || (c.isEmpty && str(r['cid']).isEmpty)).toList();

  // ── category level ──
  /// Edit a category: the rate page with only this category's changed products, each ticked with its saved rates
  /// (change any of them, or give them all one rate with "All products of …")
  Future<void> editCat(M g) => openPartyRateEditor(widget.party, fromSaved: true, cat: str(g['cid']), only: [for (final r in g['rows'] as List<M>) str(r['pid'])]);

  Future<void> removeCat(M g) async {
    final rows = g['rows'] as List<M>;
    final n = rows.length;
    if (!await askConfirm(
        'Remove the party rates of all $n product${n == 1 ? '' : 's'} of ${g['name']} for ${pname(_db, widget.party)}?\n\nOnly this category is changed. The products stay in the Product Master; this party\'s challans go back to their default rates for them.',
        title: 'Remove category rates',
        okText: 'Remove')) {
      return;
    }
    try {
      final m = await PartyRates.removeMany(widget.party, [for (final r in rows) str(r['id'])]);
      notify(m, 'ok');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not remove the party rates', 'bad');
    }
  }

  // ── product level ──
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
            if (n0(r['sell']) > 0) Text('Default rate ${money(r['sell'])}', style: ts(size: 12, color: C.mu)),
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

  Widget _header(String sub) => Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(pname(_db, widget.party), key: const ValueKey('propParty'), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: 16, w: FontWeight.w700)),
            if (sub.isNotEmpty) Text(sub, key: const ValueKey('propCatName'), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 13, w: FontWeight.w600, color: C.acTx)),
          ]),
        ),
        if (prCan('a') && catLevel) Btn('Add products', key: const ValueKey('propAdd'), icon: 'Plus', sm: true, onTap: () => openPartyRateEditor(widget.party, fromSaved: true)),
      ]);

  /// the three actions of a category / product: Share, Edit, Delete (round 178: Edit / Delete by the user's ticks)
  List<Widget> _acts(String k, VoidCallback share, VoidCallback edit, VoidCallback del) => [
        IconBtn('Share2', key: ValueKey('${k}Share'), tip: 'Share (PDF)', onTap: share),
        if (prCan('e')) IconBtn('Pencil', key: ValueKey('${k}Edit'), tip: 'Edit', onTap: edit), // round 178: Edit tick
        if (prCan('d')) IconBtn('Trash', key: ValueKey('${k}Delete'), tip: 'Delete', onTap: del), // round 178: Delete tick
      ];

  @override
  Widget build(BuildContext context) => catLevel ? _cats(context) : _products(context);

  Widget _cats(BuildContext context) {
    final cats = changedCatsOf(widget.party);
    final n = cats.fold<int>(0, (t, g) => t + (g['rows'] as List).length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _header(''),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text('${cats.length} categor${cats.length == 1 ? 'y' : 'ies'} · $n product${n == 1 ? '' : 's'} with changed rates', key: const ValueKey('propCatCount'), style: ts(size: Z.fsSm, color: C.tx2, w: FontWeight.w600)),
        ),
        Expanded(
          child: cats.isEmpty
              ? Center(child: Text('No product of this party has a rate different from its default rate', textAlign: TextAlign.center, style: ts(color: C.mu)))
              : ListView.builder(
                  key: const ValueKey('propCats'),
                  padding: EdgeInsets.only(bottom: 20 + MediaQuery.viewPaddingOf(context).bottom),
                  itemCount: cats.length,
                  itemBuilder: (_, i) {
                    final g = cats[i], rows = g['rows'] as List<M>, k = 'prCat-${g['cid']}';
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: C.card,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: C.bdCard)),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: ValueKey(k),
                          mouseCursor: kClick,
                          onTap: () => openPartyRatesOf(widget.party, cat: str(g['cid'])),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                            child: Row(children: [
                              Ic('Tag', size: 16, color: C.acIc),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(str(g['name']), style: ts(w: FontWeight.w700)),
                                  Text('${rows.length} product${rows.length == 1 ? '' : 's'} with changed rates', style: ts(size: 12, color: C.mu)),
                                ]),
                              ),
                              ..._acts(k, () => sharePartyRates(widget.party, rows, what: 'Category: ${g['name']}'), () => editCat(g), () => removeCat(g)),
                              Ic('ChevronRight', size: 16, color: C.mu),
                            ]),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _products(BuildContext context) {
    final rows = rowsOf(widget.cat!);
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
            _header(catLabel),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('${rows.length} product${rows.length == 1 ? '' : 's'} with changed rates', key: const ValueKey('propCount'), style: ts(size: Z.fsSm, color: C.tx2, w: FontWeight.w600)),
            ),
            Expanded(
              child: rows.isEmpty
                  ? Center(child: Text('No changed rate left in this category', style: ts(color: C.mu)))
                  : ListView.builder(
                      key: const ValueKey('propList'),
                      padding: EdgeInsets.only(bottom: 20 + MediaQuery.viewPaddingOf(context).bottom),
                      itemCount: shown.length + 1,
                      itemBuilder: (_, i) => i == shown.length ? MoreOnScroll(page: shownPages, pages: pages, total: rows.length, onPage: (pg) => setState(() => shownPages = pg)) : _row(shown[i]),
                    ),
            ),
            if (!picking && prCan('d') && rows.isNotEmpty)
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
          onLongPress: prCan('d') ? () => togglePick(id) : null,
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
                        [n0(r['sell']) > 0 ? 'Default ${money(r['sell'])}' : 'No default rate', if (str(r['by']).isNotEmpty) 'by ${r['by']}'].where((x) => x.isNotEmpty).join(' · '),
                        style: ts(size: 11.5, color: C.mu),
                      ),
                    ],
                  ),
                ),
                if (!picking) ..._acts('prRate-${r['id']}-', () => sharePartyRates(widget.party, [r], what: str(r['productName'])), () => edit(r), () => remove(r)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
