// Port of Categories (more.jsx): two levels – a Category and optionally a Sub-category inside it.
import 'package:flutter/material.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import '../core/search.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/icons.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'stock.dart' show shareStockPdf;

String catErr(String n, M db, dynamic id, dynamic parent) {
  n = n.trim();
  if (n.isEmpty) return '';
  if (n.length < 2 && !RegExp(r'\d').hasMatch(n)) return 'Name is too short';
  if (catsOf(db).any((c) => c['id'] != id && str(c['parent']) == str(parent) && str(c['name']).trim().toLowerCase() == n.toLowerCase())) return '"$n" already exists here';
  return '';
}

/// round 108: the optional HSN code, unit and selling price of a category (the defaults of its products)
List<Widget> catDefaultFields(M d, void Function(String k, String v) set, {double? width}) => [
      Fld(l: 'HSN code (optional)', v: str(d['hsn']), c: (v) => set('hsn', v), e: vHsn(str(d['hsn']).trim()).isEmpty ? null : vHsn(str(d['hsn']).trim()), ml: 8, ph: '4, 6 or 8 digits', width: width),
      Fld(l: 'Unit (optional)', ns: true, v: str(d['unit']), c: (v) => set('unit', v), o: [
        ['', '— none —'],
        ...UNITS.map((u) => [u, u])
      ], width: width),
      Fld(l: 'Selling price (₹, optional)', t: 'number', v: str(d['sell']), c: (v) => set('sell', v), e: str(d['sell']).trim().isNotEmpty && !(num0(d['sell']) >= 0) ? 'Must be 0 or more' : null, ph: '0.00', width: width),
    ];

/// round 108: what the server is sent for the defaults ('' clears one)
M catDefaultBody(M d) => {
      'hsn': str(d['hsn']).trim(),
      'unit': str(d['unit']).trim(),
      'sell': str(d['sell']).trim(),
    };
String catDefaultErr(M d) => vHsn(str(d['hsn']).trim()).ifEmpty(str(d['sell']).trim().isNotEmpty && !(num0(d['sell']) >= 0) ? 'Selling price must be 0 or more' : '');

/// a button lined up with the inputs of a field row (.fld.btn-fld)
Widget btnFld(Widget b) => Padding(padding: const EdgeInsets.only(top: 21), child: b);

class CategoriesPage extends StatefulWidget {
  final PageArgs a;
  const CategoriesPage(this.a, {super.key});
  @override
  State<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends State<CategoriesPage> with Refetch {
  String mode = 'new', cn = '', sub = '', pc = '', q = '', tf = '', pf = '';
  M stk = {};
  M defs = {}; // round 108: HSN code, unit, selling price typed on the add form
  List<M>? cats;
  bool busy = true /* skeleton until the first load */;
  bool stkReady = false;
  int reload = 0;

  @override
  Widget build(BuildContext context) {
    final db = store.db!;
    // round 23: every role may open this page (view); adding / editing / deleting stays with the admin and a manager
    // who has "Add / edit products" – the same rule the server uses
    // round 45: the Add / Edit / Delete ticks of Categories, each on its own
    final ca = can(ctl.me, 'category', 'a'), ce = can(ctl.me, 'category', 'e'), cd = can(ctl.me, 'category', 'd');
    want('cats', '$reload', () async {
      setS(() => busy = true);
      try {
        final r = await Api.categories.list({});
        if (r is List) setS(() => cats = maps(r));
      } finally {
        setS(() => busy = false);
      }
    });
    want('stock', '', () async {
      final x = await Api.report('stock');
      if (x is Map) setS(() => stk = Map<String, dynamic>.from(x));
      setS(() => stkReady = true);
    });
    // round 11: skeleton until both the categories and the stock are in, so the page draws once with the right
    // numbers (it used to draw from the old book, then redraw with new figures and order)
    final firstLoad = cats == null || !stkReady;
    final active = (cats != null && cats!.isNotEmpty ? cats! : catsOf(db))
        .map((c) => <String, dynamic>{'id': c['id'], 'code': str(c['code']), 'name': c['name'], 'parent': truthy(c['parent']) ? c['parent'] : (truthy(c['parentId']) ? c['parentId'] : null), 'hsn': str(c['hsn']), 'unit': str(c['unit']), 'sell': c['sell'] == null ? '' : c['sell']})
        .toList();
    final adb = {...db, 'cats': active};
    List<M> kids(M c) => active.where((x) => eqId(x['parent'], c['id'])).toList();
    // round 11 (speed): products of each category worked out once per draw (1,700 products × every category × every
    // figure on the card was slow)
    final byCat = <String, List<M>>{};
    for (final p in productsOf(db)) {
      (byCat[str(p['cid'])] ??= []).add(p);
    }
    final psMemo = <String, List<M>>{};
    List<M> ps(M c) => psMemo.putIfAbsent(str(c['id']), () => [for (final id in catAll(adb, c['id'])) ...?byCat[str(id)]]);

    bool isSub(dynamic id) => catDepth(adb, id) > 0;
    String lvl(dynamic id) => isSub(id) ? 'Sub-category' : 'Category';
    final tops = active.where((c) => !truthy(c['parent'])).toList();

    Future<bool> addNewWith(String name0, String sub0, [M def = const {}]) async {
      final name = name0.trim();
      if (catDefaultErr(def).isNotEmpty) {
        notify(catDefaultErr(def));
        return false;
      }
      if (name.isEmpty) {
        notify('Enter the category name');
        return false;
      }
      if (active.any((c) => !truthy(c['parent']) && str(c['name']).toLowerCase() == name.toLowerCase())) {
        notify('Category "$name" already exists');
        return false;
      }
      final sn = sub0.trim();
      try {
        final created = await Api.categories.create({'name': name, ...catDefaultBody(def)});
        final id = asMap(created)['id'];
        if (sn.isNotEmpty) await Api.categories.create({'name': sn, 'parentId': id});
        setState(() => reload++);
        await store.up();
        notify('Saved category $name${sn.isNotEmpty ? ' › $sn' : ''}');
        return true;
      } catch (e) {
        notify(e is ApiError ? e.message : 'Could not save category');
        return false;
      }
    }

    Future<void> addNew() async {
      if (await addNewWith(cn, sub, defs)) setS(() {
        cn = sub = '';
        defs = {};
      });
    }

    Future<bool> addSubWith(String pc, String sub0, [M def = const {}]) async {
      bool no(String m) {
        notify(m);
        return false;
      }

      if (catDefaultErr(def).isNotEmpty) return no(catDefaultErr(def));

      if (pc.isEmpty) return no('Select the category');
      final sn = sub0.trim();
      if (sn.isEmpty) return no('Enter the sub-category name');
      if (active.any((c) => eqId(c['parent'], pc) && str(c['name']).toLowerCase() == sn.toLowerCase())) return no('Sub-category "$sn" already exists here');
      try {
        await Api.categories.create({'name': sn, 'parentId': pc, ...catDefaultBody(def)});
        setState(() => reload++);
        await store.up();
        notify('Saved sub-category ${catName(adb, pc)} › $sn');
        return true;
      } catch (e) {
        notify(e is ApiError ? e.message : 'Could not save sub-category');
        return false;
      }
    }

    Future<void> addSub() async {
      if (await addSubWith(pc, sub, defs)) setS(() {
        sub = '';
        defs = {};
      });
    }

    Future<void> del(M c) async {
      final k = ps(c).length;
      if (k > 0) return notify('$k product(s) use "${c['name']}". Move them to another category first.');
      if (kids(c).isNotEmpty) return notify('Remove the sub-categories of "${c['name']}" first.');
      if (!await askConfirm('Delete ${catName(adb, c['id'])}?')) return;
      try {
        await Api.categories.remove(str(c['id']));
        setS(() => reload++);
        await store.up();
        notify('Deleted category ${c['name']}');
      } catch (e) {
        notify(e is ApiError ? e.message : 'Could not delete category');
      }
    }

    // round 108: the category's own defaults, shown in the list
    String defTxt(M c) {
      final t = [if (str(c['hsn']).isNotEmpty) str(c['hsn']), if (str(c['unit']).isNotEmpty) str(c['unit']), if (str(c['sell']).isNotEmpty) money(n0(c['sell']))].join(' · ');
      return t.isEmpty ? '–' : t;
    }

    void edit(M c0) => openModal((ctx) => _EditCat(c0: c0, adb: adb, lvl: lvl(c0['id']), count: ps(c0).length, done: () => setS(() => reload++)), title: 'Edit ${lvl(c0['id']).toLowerCase()}', maxWidth: 520);

    // search: a matching sub-category is shown with its category; a matching category shows all its sub-categories
    // round 14: extra spaces ignored; with no exact match, related categories (typing mistakes, word starts)
    final words = searchWords(q);
    final hits = smartFilter(active, q, (M c) => '${catName(adb, c['id'])} ${c['code']}').map((c) => c['id']).toSet();
    bool hit(M c) => hits.contains(c['id']);
    final show = <String>{};
    if (words.isNotEmpty) {
      for (final c in active.where(hit)) {
        show.add(str(c['id']));
        if (truthy(c['parent'])) {
          show.add(str(c['parent']));
        } else {
          show.addAll(kids(c).map((k) => str(k['id'])));
        }
      }
    }
    final list = catTree(adb)
        .where((c) =>
            (words.isEmpty || show.contains(str(c['id']))) &&
            (pf.isEmpty || eqId(c['id'], pf) || eqId(c['parent'], pf)) &&
            (tf.isEmpty || (tf == 'sub' ? truthy(c['parent']) : !truthy(c['parent']))))
        .toList();
    // round 10: products kept in sq.ft count in sq.ft, every other product in pieces (as before)
    double qtyOf(M p) => n0(asMap(stk[str(p['id'])])['qty']).toDouble();
    double pcsQty(M c) => r2(sum(ps(c).where((p) => !isSqUnit(p['unit'])), qtyOf));
    double sqQty(M c) => r2(sum(ps(c).where((p) => isSqUnit(p['unit'])), qtyOf));
    bool hasSq(M c) => ps(c).any((p) => isSqUnit(p['unit']));
    bool hasPcs(M c) => ps(c).any((p) => !isSqUnit(p['unit']));
    String stockTxt(M c) => [
          if (hasPcs(c) || !hasSq(c)) '${numStr(pcsQty(c))} piece',
          if (hasSq(c)) '${numStr(sqQty(c))} sq.ft',
        ].join(' · ');
    double val(M c) => sum(ps(c), (p) => n0(asMap(stk[str(p['id'])])['value']));
    String codeOf(M c, int i) => str(c['code']).ifEmpty((isSub(c['id']) ? 'SUBCAT-' : 'CAT-') + (i + 1).toString().padLeft(3, '0'));

    // round 9: a category opens Products & Stocks with only its products (sub-categories included)
    // round 10: share a category's (or sub-category's) stock as a PDF
    void shareCat(M c) => shareStockPdf(adb, catName(adb, c['id']), ps(c), qtyOf);
    void openProducts(M c) => ctl.go('Products & Stocks', {'cat': str(c['id']), 'back': 'Categories'});

    void exportX() => csv('categories', ['S No', 'Code', 'Name', 'Type', 'Products', 'Stock qty (piece)', 'Stock qty (sq.ft)', 'Stock value'],
        [for (var i = 0; i < list.length; i++) [sno(i), codeOf(list[i], i), catName(adb, list[i]['id']), lvl(list[i]['id']), ps(list[i]).length, pcsQty(list[i]), sqQty(list[i]), r2(val(list[i]))]]);

    // round 5 phone layout: search, export and add on one line; the add form opens as a bottom sheet; compact cards
    if (isPhone(context)) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        phoneSearchRow(search: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search category or code', maxWidth: 1000), buttons: [
          sqBtn('Download', 'Export PDF', exportX),
          if (ca)
            sqBtn('Plus', 'Add category', () => openModal((ctx) => _AddCatForm(tops: tops, addNew: addNewWith, addSub: addSubWith), title: 'Add category / sub-category'), primary: true),
        ]),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Seg(v: tf, c: (v) => setState(() => tf = v), o: const [
            ['', 'All'],
            ['cat', 'Categories'],
            ['sub', 'Sub-categories']
          ]),
        ),
        if (firstLoad)
          Tbl(loading: true, h: const ['Name'], rows: const [])
        else if (list.isEmpty)
          Tbl(h: const ['Name'], rows: const [], empty: 'No categories found')
        else if (tf.isEmpty)
          // round 11: "All" shows each category as one card with its sub-categories listed inside it
          for (final c in list.where((c) => !isSub(c['id'])))
            _CatGroup(
              code: codeOf(c, list.indexOf(c)),
              name: str(c['name']),
              value: money(val(c)),
              products: ps(c).length,
              stock: stockTxt(c),
              onTap: () => openProducts(c),
              actions: [
                Btn('View products', icon: 'Package', onTap: () => openProducts(c)),
                Btn('Share stock', icon: 'Share2', onTap: () => shareCat(c)),
                if (ce) Btn('Edit', icon: 'Pencil', onTap: () => edit({...c, 'code': codeOf(c, list.indexOf(c))})),
                if (cd) Btn.bad('Delete', icon: 'Trash', onTap: () => del(c)),
              ],
              subs: [
                for (final k in list.where((k) => eqId(k['parent'], c['id'])))
                  _SubRow(
                    name: str(k['name']),
                    value: money(val(k)),
                    products: ps(k).length,
                    stock: stockTxt(k),
                    onTap: () => openProducts(k),
                    actions: [
                      Btn('View products', icon: 'Package', onTap: () => openProducts(k)),
                      Btn('Share stock', icon: 'Share2', onTap: () => shareCat(k)),
                      if (ce) Btn('Edit', icon: 'Pencil', onTap: () => edit({...k, 'code': codeOf(k, list.indexOf(k))})),
                      if (cd) Btn.bad('Delete', icon: 'Trash', onTap: () => del(k)),
                    ],
                  ),
              ],
            )
        else
          for (var i = 0; i < list.length; i++)
            () {
              final c = list[i], s = isSub(c['id']);
              return PhoneCard(
                code: codeOf(c, i),
                title: Text(s ? catName(adb, c['id']) : str(c['name'])),
                tag: s ? Tag(lvl(c['id'])) : Tag(lvl(c['id']), fg: C.info, bg: C.infoBg, border: C.infoBd),
                amount: money(val(c)),
                amountLbl: 'Stock value',
                amountColor: C.acTx,
                facts: [('Products', '${ps(c).length}'), ('Stock', stockTxt(c)), if (!s && kids(c).isNotEmpty) ('Sub', '${kids(c).length}'), if (defTxt(c) != '–') ('Defaults', defTxt(c))],
                menuTitle: str(c['name']),
                onTap: () => openProducts(c),
                actions: [
                  Btn('View products', icon: 'Package', onTap: () => openProducts(c)),
                  Btn('Share stock', icon: 'Share2', onTap: () => shareCat(c)),
                  if (ce) Btn('Edit', icon: 'Pencil', onTap: () => edit({...c, 'code': codeOf(c, i)})),
                  if (cd) Btn.bad('Delete', icon: 'Trash', onTap: () => del(c)),
                ],
              );
            }(),
      ]);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (ca) ...[
        AppCard(
          title: 'Add category / sub-category',
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Seg(
                  v: mode,
                  c: (m) => setState(() {
                        mode = m;
                        cn = sub = pc = '';
                        defs = {};
                      }),
                  o: const [
                    ['new', 'New category'],
                    ['sub', 'Add sub-category']
                  ]),
            ),
            Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.start, children: [
              if (mode == 'new') ...[
                Fld(l: 'Category name', req: true, v: cn, c: (v) => setState(() => cn = v), ph: 'e.g. Plywood', width: 260),
                Fld(l: 'Sub-category name (optional)', v: sub, c: (v) => setState(() => sub = v), ph: 'e.g. 18 mm', width: 260),
                ...catDefaultFields(defs, (k, v) => setState(() => defs = {...defs, k: v}), width: 180),
                btnFld(Btn.primary('Add category', icon: 'Plus', onTap: addNew, height: Z.hIn)),
              ] else ...[
                Fld(l: 'Category', req: true, v: pc, c: (v) => setState(() => pc = v), o: tops.map((c) => [c['id'], c['name']]).toList(), width: 260),
                Fld(l: 'Sub-category name', req: true, v: sub, c: (v) => setState(() => sub = v), ph: 'e.g. 18 mm', width: 260),
                ...catDefaultFields(defs, (k, v) => setState(() => defs = {...defs, k: v}), width: 180),
                btnFld(Btn.primary('Add sub-category', icon: 'Plus', onTap: addSub, height: Z.hIn)),
              ],
            ]),
            Text(
                (mode == 'new' ? 'Adds a main category. Fill the sub-category only if you want one inside it (optional).' : 'Adds a sub-category inside the category you pick.') +
                    ' HSN code, unit and selling price are optional: new products of this category start with them.',
                style: ts(size: Z.fsXs, color: C.mu)),
          ]),
        ),
        const SizedBox(height: 14),
      ],
      AppCard(
        title: 'Categories & Sub-Category (${active.length})',
        action: Btn('Export PDF', icon: 'Download', onTap: exportX),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search category, sub-category or code', maxWidth: 300),
              Select(v: pf, c: (v) => setState(() => pf = v), o: tops.map((c) => [c['id'], c['name']]).toList(), blank: 'All categories', width: 220),
              Seg(v: tf, c: (v) => setState(() => tf = v), o: const [
                ['', 'All'],
                ['cat', 'Categories'],
                ['sub', 'Sub-categories']
              ]),
              if (q.isNotEmpty || pf.isNotEmpty || tf.isNotEmpty)
                Btn('Clear filters',
                    onTap: () => setState(() {
                          q = pf = tf = '';
                        })),
            ]),
          ),
          Tbl(
            pageRows: true, // round 66: page numbers on the desktop app
            loading: firstLoad,
            empty: 'No categories found',
            h: const ['S No', 'Code', 'Name', 'Type', 'HSN · Unit · Price', 'Sub-categories', 'Products', 'Stock qty', 'Stock value', ''],
            numCols: const {5, 6, 7},
            onRow: (i) => openProducts(list[i]),
            rows: [
              for (var i = 0; i < list.length; i++)
                () {
                  final c = list[i], s = isSub(c['id']);
                  return [
                    sno(i),
                    Text(codeOf(c, i), style: ts(w: FontWeight.w600)),
                    Padding(
                      padding: EdgeInsets.only(left: s ? 20 : 0),
                      child: Text.rich(softWrap: false, TextSpan(children: [
                        if (s) TextSpan(text: '└ ', style: ts(color: C.mu)),
                        TextSpan(text: str(c['name']), style: ts(w: s ? FontWeight.w400 : FontWeight.w600)),
                      ])),
                    ),
                    s ? Tag(lvl(c['id'])) : Tag(lvl(c['id']), fg: C.info, bg: C.infoBg, border: C.infoBd),
                    defTxt(c),
                    s ? '–' : (kids(c).isEmpty ? '–' : '${kids(c).length}'),
                    '${ps(c).length}',
                    stockTxt(c),
                    money(val(c)),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                            Btn('Products', icon: 'Package', sm: true, tip: 'Open Products & Stocks with this category', onTap: () => openProducts(c)),
                            const SizedBox(width: 6),
                            Btn('', icon: 'Share2', sm: true, tip: 'Share this category\'s stock as a PDF', onTap: () => shareCat(c)),
                            if (ce) ...[
                            const SizedBox(width: 6),
                            Btn('Edit', icon: 'Pencil', sm: true, onTap: () => edit({...c, 'code': codeOf(c, i)})),
                            ],
                            if (cd) ...[
                            const SizedBox(width: 6),
                            Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => del(c)),
                            ],
                          ]),
                  ];
                }(),
            ],
          ),
        ]),
      ),
    ]);
  }
}

class _EditCat extends StatefulWidget {
  final M c0, adb;
  final String lvl;
  final int count;
  final VoidCallback done;
  const _EditCat({required this.c0, required this.adb, required this.lvl, required this.count, required this.done});
  @override
  State<_EditCat> createState() => _EditCatState();
}

class _EditCatState extends State<_EditCat> {
  late M ed = {...widget.c0, 'sell': widget.c0['sell'] == null || widget.c0['sell'] == '' ? '' : numRaw(n0(widget.c0['sell']))};
  bool busy = false;
  @override
  Widget build(BuildContext context) {
    final name = str(ed['name']);
    Future<void> save() async {
      if (name.trim().isEmpty) return notify('Enter a name');
      final er = catErr(name, widget.adb, ed['id'], ed['parent']);
      if (er.isNotEmpty) return notify(er);
      final code = str(ed['code']).trim().toUpperCase();
      if (catDefaultErr(ed).isNotEmpty) return notify(catDefaultErr(ed));
      if (busy) return;
      setState(() => busy = true);
      try {
        final r = asMap(await Api.categories.update(str(ed['id']), {'name': name.trim(), 'code': code, ...catDefaultBody(ed)}));
        // round 108: a changed HSN code / unit / selling price was written to the products too – the book is read again
        await store.up();
        widget.done();
        final n = n0(r['applied']).toInt();
        notify('Saved ${widget.lvl.toLowerCase()} ${name.trim()}${n > 0 ? ' · updated $n product${n == 1 ? '' : 's'}' : ''}', 'ok');
        if (context.mounted) Navigator.of(context).pop();
      } catch (e) {
        notify(e is ApiError ? e.message : 'Could not update category');
      } finally {
        if (mounted) setState(() => busy = false);
      }
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Wrap(spacing: 12, children: [
        Fld(l: 'Code', v: str(ed['code']).ifEmpty('–'), c: (_) {}, dis: true, hint: 'Codes cannot be changed', width: 180),
        Fld(
            l: 'Name',
            req: true,
            e: name.trim().isNotEmpty ? catErr(name, widget.adb, ed['id'], ed['parent']) : 'Name is required',
            v: name,
            c: (v) => setState(() => ed['name'] = v),
            width: 260),
      ]),
      const SizedBox(height: 6),
      Wrap(spacing: 12, children: catDefaultFields(ed, (k, v) => setState(() => ed[k] = v), width: 180)),
      Text('${widget.count} product(s) will show the new name. A changed HSN code, unit or selling price is written to all ${widget.count} product(s) of this ${widget.lvl.toLowerCase()} (each product can still be changed on its own form).',
          style: ts(size: Z.fsXs, color: C.mu)),
      const SizedBox(height: 10),
      Btn.primary(busy ? 'Saving…' : 'Save changes', icon: 'Save', onTap: busy ? null : save),
    ]);
  }
}


/// round 5: the add category / sub-category form, in a bottom sheet on the phone
class _AddCatForm extends StatefulWidget {
  final List<M> tops;
  final Future<bool> Function(String name, String sub, [M def]) addNew;
  final Future<bool> Function(String parent, String sub, [M def]) addSub;
  const _AddCatForm({required this.tops, required this.addNew, required this.addSub});
  @override
  State<_AddCatForm> createState() => _AddCatFormState();
}

class _AddCatFormState extends State<_AddCatForm> {
  String mode = 'new', cn = '', sub = '', pc = '';
  M defs = {};
  bool busy = false;
  Future<void> go() async {
    setState(() => busy = true);
    final ok = mode == 'new' ? await widget.addNew(cn, sub, defs) : await widget.addSub(pc, sub, defs);
    if (!mounted) return;
    setState(() => busy = false);
    if (ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Seg(
            v: mode,
            c: (m) => setState(() {
                  mode = m;
                  cn = sub = pc = '';
                }),
            o: const [
              ['new', 'New category'],
              ['sub', 'Add sub-category']
            ]),
        const SizedBox(height: 10),
        if (mode == 'new') ...[
          Fld(l: 'Category name', req: true, v: cn, c: (v) => setState(() => cn = v), ph: 'e.g. Plywood', autoFocus: true),
          Fld(l: 'Sub-category name (optional)', v: sub, c: (v) => setState(() => sub = v), ph: 'e.g. 18 mm'),
        ] else ...[
          Fld(l: 'Category', req: true, v: pc, c: (v) => setState(() => pc = v), o: widget.tops.map((c) => [c['id'], c['name']]).toList()),
          Fld(l: 'Sub-category name', req: true, v: sub, c: (v) => setState(() => sub = v), ph: 'e.g. 18 mm'),
        ],
        ...catDefaultFields(defs, (k, v) => setState(() => defs = {...defs, k: v})),
        const SizedBox(height: 8),
        Btn.primary(busy ? 'Saving…' : (mode == 'new' ? 'Add category' : 'Add sub-category'), icon: 'Plus', full: true, onTap: busy ? null : go),
      ]);
}


/// round 11 (phone, "All"): a category card with its sub-categories inside it
class _CatGroup extends StatelessWidget {
  final String code, name, value, stock;
  final int products;
  final VoidCallback onTap;
  final List<Widget> actions, subs;
  const _CatGroup({required this.code, required this.name, required this.value, required this.stock, required this.products, required this.onTap, required this.actions, required this.subs});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(mouseCursor: kClick, 
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(code, style: ts(size: 11, w: FontWeight.w600, color: C.acTx, ls: .3)),
                    Text(name, style: ts(size: 15.5, w: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text.rich(TextSpan(children: [
                      TextSpan(text: 'Products ', style: ts(size: 12, color: C.mu)),
                      TextSpan(text: '$products', style: ts(size: 12.5, w: FontWeight.w600)),
                      TextSpan(text: '   ·   Stock ', style: ts(size: 12, color: C.mu)),
                      TextSpan(text: stock, style: ts(size: 12.5, w: FontWeight.w600)),
                    ])),
                  ]),
                ),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(value, style: ts(size: 14.5, w: FontWeight.w700, color: C.acTx)),
                  Text('STOCK VALUE', style: ts(size: 9.5, color: C.mu, w: FontWeight.w600, ls: .5)),
                ]),
                moreBtn(name, actions),
              ]),
            ),
          ),
          if (subs.isNotEmpty) ...[
            Container(
              color: C.bg,
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
              child: Text('${subs.length} SUB-CATEGOR${subs.length == 1 ? 'Y' : 'IES'}', style: ts(size: 10, w: FontWeight.w700, color: C.mu, ls: .6)),
            ),
            for (var i = 0; i < subs.length; i++) ...[
              if (i > 0) Divider(height: 1, thickness: 1, color: C.bdCard, indent: 12),
              subs[i],
            ],
            const SizedBox(height: 4),
          ],
        ]),
      );
}

class _SubRow extends StatelessWidget {
  final String name, value, stock;
  final int products;
  final VoidCallback onTap;
  final List<Widget> actions;
  const _SubRow({required this.name, required this.value, required this.stock, required this.products, required this.onTap, required this.actions});
  @override
  Widget build(BuildContext context) => InkWell(mouseCursor: kClick, 
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(children: [
            Ic('CornerDownRight', size: 16, color: C.ph),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: ts(size: 14, w: FontWeight.w600)),
                Text('$products products · $stock', style: ts(size: 12, color: C.mu)),
              ]),
            ),
            Text(value, style: ts(size: 13, w: FontWeight.w600, color: C.tx2)),
            moreBtn(name, actions),
          ]),
        ),
      );
}
