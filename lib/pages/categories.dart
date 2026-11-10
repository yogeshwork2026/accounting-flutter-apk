// Port of Categories (more.jsx): two levels – a Category and optionally a Sub-category inside it.
import 'package:flutter/material.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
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
  List<M>? cats;
  bool busy = true /* skeleton until the first load */;
  int reload = 0;

  @override
  Widget build(BuildContext context) {
    final db = store.db!;
    final can = ctl.me?['role'] == 'admin';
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
    });
    final active = (cats != null && cats!.isNotEmpty ? cats! : catsOf(db))
        .map((c) => <String, dynamic>{'id': c['id'], 'code': str(c['code']), 'name': c['name'], 'parent': truthy(c['parent']) ? c['parent'] : (truthy(c['parentId']) ? c['parentId'] : null)})
        .toList();
    final adb = {...db, 'cats': active};
    List<M> kids(M c) => active.where((x) => eqId(x['parent'], c['id'])).toList();
    List<M> ps(M c) {
      final all = catAll(adb, c['id']).map(str).toSet();
      return productsOf(db).where((p) => all.contains(str(p['cid']))).toList();
    }

    bool isSub(dynamic id) => catDepth(adb, id) > 0;
    String lvl(dynamic id) => isSub(id) ? 'Sub-category' : 'Category';
    final tops = active.where((c) => !truthy(c['parent'])).toList();

    Future<bool> addNewWith(String name0, String sub0) async {
      final name = name0.trim();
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
        final created = await Api.categories.create({'name': name});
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
      if (await addNewWith(cn, sub)) setS(() => cn = sub = '');
    }

    Future<bool> addSubWith(String pc, String sub0) async {
      bool no(String m) {
        notify(m);
        return false;
      }

      if (pc.isEmpty) return no('Select the category');
      final sn = sub0.trim();
      if (sn.isEmpty) return no('Enter the sub-category name');
      if (active.any((c) => eqId(c['parent'], pc) && str(c['name']).toLowerCase() == sn.toLowerCase())) return no('Sub-category "$sn" already exists here');
      try {
        await Api.categories.create({'name': sn, 'parentId': pc});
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
      if (await addSubWith(pc, sub)) setS(() => sub = '');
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

    void edit(M c0) => openModal((ctx) => _EditCat(c0: c0, adb: adb, lvl: lvl(c0['id']), count: ps(c0).length, done: () => setS(() => reload++)), title: 'Edit ${lvl(c0['id']).toLowerCase()}', maxWidth: 520);

    // search: a matching sub-category is shown with its category; a matching category shows all its sub-categories
    final words = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    bool hit(M c) => words.every((w) => '${catName(adb, c['id'])} ${c['code']}'.toLowerCase().contains(w));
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
          sqBtn('Download', 'Export Excel', exportX),
          if (can)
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
        if (busy && cats == null && list.isEmpty)
          Tbl(loading: true, h: const ['Name'], rows: const [])
        else if (list.isEmpty)
          Tbl(h: const ['Name'], rows: const [], empty: 'No categories found')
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
                facts: [('Products', '${ps(c).length}'), ('Stock', stockTxt(c)), if (!s && kids(c).isNotEmpty) ('Sub', '${kids(c).length}')],
                menuTitle: str(c['name']),
                onTap: () => openProducts(c),
                actions: [
                  Btn('View products', icon: 'Package', onTap: () => openProducts(c)),
                  Btn('Share stock', icon: 'Share2', onTap: () => shareCat(c)),
                  if (can) Btn('Edit', icon: 'Pencil', onTap: () => edit({...c, 'code': codeOf(c, i)})),
                  if (can) Btn.bad('Delete', icon: 'Trash', onTap: () => del(c)),
                ],
              );
            }(),
      ]);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (can) ...[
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
                btnFld(Btn.primary('Add category', icon: 'Plus', onTap: addNew, height: Z.hIn)),
              ] else ...[
                Fld(l: 'Category', req: true, v: pc, c: (v) => setState(() => pc = v), o: tops.map((c) => [c['id'], c['name']]).toList(), width: 260),
                Fld(l: 'Sub-category name', req: true, v: sub, c: (v) => setState(() => sub = v), ph: 'e.g. 18 mm', width: 260),
                btnFld(Btn.primary('Add sub-category', icon: 'Plus', onTap: addSub, height: Z.hIn)),
              ],
            ]),
            Text(mode == 'new' ? 'Adds a main category. Fill the sub-category only if you want one inside it (optional).' : 'Adds a sub-category inside the category you pick.',
                style: ts(size: Z.fsXs, color: C.mu)),
          ]),
        ),
        const SizedBox(height: 14),
      ],
      AppCard(
        title: 'Categories & Sub-Category (${active.length})',
        action: Btn('Export Excel', icon: 'Download', onTap: exportX),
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
            loading: busy && cats == null,
            empty: 'No categories found',
            h: const ['S No', 'Code', 'Name', 'Type', 'Sub-categories', 'Products', 'Stock qty', 'Stock value', ''],
            numCols: const {4, 5, 6},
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
                    s ? '–' : (kids(c).isEmpty ? '–' : '${kids(c).length}'),
                    '${ps(c).length}',
                    stockTxt(c),
                    money(val(c)),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                            Btn('Products', icon: 'Package', sm: true, tip: 'Open Products & Stocks with this category', onTap: () => openProducts(c)),
                            const SizedBox(width: 6),
                            Btn('', icon: 'Share2', sm: true, tip: 'Share this category\'s stock as a PDF', onTap: () => shareCat(c)),
                            if (can) ...[
                            const SizedBox(width: 6),
                            Btn('Edit', icon: 'Pencil', sm: true, onTap: () => edit({...c, 'code': codeOf(c, i)})),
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
  late M ed = {...widget.c0};
  @override
  Widget build(BuildContext context) {
    final name = str(ed['name']);
    Future<void> save() async {
      if (name.trim().isEmpty) return notify('Enter a name');
      final er = catErr(name, widget.adb, ed['id'], ed['parent']);
      if (er.isNotEmpty) return notify(er);
      final code = str(ed['code']).trim().toUpperCase();
      try {
        await Api.categories.update(str(ed['id']), {'name': name.trim(), 'code': code});
        store.up((d) {
          final t = maps(d['cats']).where((c) => eqId(c['id'], ed['id'])).firstOrNull;
          if (t != null) {
            t['name'] = name.trim();
            if (code.isNotEmpty) t['code'] = code;
          }
        });
        widget.done();
        notify('Saved ${widget.lvl.toLowerCase()} ${name.trim()}');
        if (context.mounted) Navigator.of(context).pop();
      } catch (e) {
        notify(e is ApiError ? e.message : 'Could not update category');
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
      Text('${widget.count} product(s) will show the new name.', style: ts(size: Z.fsXs, color: C.mu)),
      const SizedBox(height: 10),
      Btn.primary('Save changes', icon: 'Save', onTap: save),
    ]);
  }
}


/// round 5: the add category / sub-category form, in a bottom sheet on the phone
class _AddCatForm extends StatefulWidget {
  final List<M> tops;
  final Future<bool> Function(String name, String sub) addNew;
  final Future<bool> Function(String parent, String sub) addSub;
  const _AddCatForm({required this.tops, required this.addNew, required this.addSub});
  @override
  State<_AddCatForm> createState() => _AddCatFormState();
}

class _AddCatFormState extends State<_AddCatForm> {
  String mode = 'new', cn = '', sub = '', pc = '';
  bool busy = false;
  Future<void> go() async {
    setState(() => busy = true);
    final ok = mode == 'new' ? await widget.addNew(cn, sub) : await widget.addSub(pc, sub);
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
        const SizedBox(height: 8),
        Btn.primary(busy ? 'Saving…' : (mode == 'new' ? 'Add category' : 'Add sub-category'), icon: 'Plus', full: true, onTap: busy ? null : go),
      ]);
}
