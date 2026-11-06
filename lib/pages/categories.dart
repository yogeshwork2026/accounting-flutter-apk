// Port of Categories (more.jsx): two levels – a Category and optionally a Sub-category inside it.
import 'package:flutter/material.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';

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
  bool busy = false;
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

    Future<void> addNew() async {
      final name = cn.trim();
      if (name.isEmpty) return notify('Enter the category name');
      if (active.any((c) => !truthy(c['parent']) && str(c['name']).toLowerCase() == name.toLowerCase())) return notify('Category "$name" already exists');
      final sn = sub.trim();
      try {
        final created = await Api.categories.create({'name': name});
        final id = asMap(created)['id'];
        if (sn.isNotEmpty) await Api.categories.create({'name': sn, 'parentId': id});
        setState(() => reload++);
        await store.up();
        notify('Saved category $name${sn.isNotEmpty ? ' › $sn' : ''}');
        setS(() => cn = sub = '');
      } catch (e) {
        notify(e is ApiError ? e.message : 'Could not save category');
      }
    }

    Future<void> addSub() async {
      if (pc.isEmpty) return notify('Select the category');
      final sn = sub.trim();
      if (sn.isEmpty) return notify('Enter the sub-category name');
      if (active.any((c) => eqId(c['parent'], pc) && str(c['name']).toLowerCase() == sn.toLowerCase())) return notify('Sub-category "$sn" already exists here');
      try {
        await Api.categories.create({'name': sn, 'parentId': pc});
        setState(() => reload++);
        await store.up();
        notify('Saved sub-category ${catName(adb, pc)} › $sn');
        setS(() => sub = '');
      } catch (e) {
        notify(e is ApiError ? e.message : 'Could not save sub-category');
      }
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
    double qty(M c) => sum(ps(c), (p) => n0(asMap(stk[str(p['id'])])['qty']));
    double val(M c) => sum(ps(c), (p) => n0(asMap(stk[str(p['id'])])['value']));
    String codeOf(M c, int i) => str(c['code']).ifEmpty((isSub(c['id']) ? 'SUBCAT-' : 'CAT-') + (i + 1).toString().padLeft(3, '0'));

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
        action: Btn('Export CSV',
            icon: 'Download',
            onTap: () => csv('categories', ['S No', 'Code', 'Name', 'Type', 'Products', 'Stock qty', 'Stock value'],
                [for (var i = 0; i < list.length; i++) [sno(i), codeOf(list[i], i), catName(adb, list[i]['id']), lvl(list[i]['id']), ps(list[i]).length, qty(list[i]), r2(val(list[i]))]])),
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
                    numStr(qty(c)),
                    money(val(c)),
                    can
                        ? Row(mainAxisSize: MainAxisSize.min, children: [
                            Btn('Edit', icon: 'Pencil', sm: true, onTap: () => edit({...c, 'code': codeOf(c, i)})),
                            const SizedBox(width: 6),
                            Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => del(c)),
                          ])
                        : '',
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
        Fld(l: 'Code', v: str(ed['code']), c: (v) => setState(() => ed['code'] = v.toUpperCase()), ph: 'e.g. CAT-001', width: 180),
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
