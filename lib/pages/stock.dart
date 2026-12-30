// Port of Stock / ProductForm (pages.jsx): Products & Stocks list from /reports/products-stocks, add / edit product with
// opening stock, inline stock adjust + selling price, transfer between godowns, delete, CSV export.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import '../core/search.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/store.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'product_summary.dart' show openProductSummary;
import 'common.dart';
import 'registry.dart' show createForm;
import 'print.dart' show shareTablePdf;

/// round 108: a product counted in pieces (PCS) – the Product form shows no sq.ft box for it
bool isPcsUnit(dynamic u) => RegExp(r'^(pcs?|pieces?|nos?)\.?$', caseSensitive: false).hasMatch(str(u).trim());

/// round 108: the HSN code, unit and selling price set on a category (a sub-category's own first, then its main category's)
M catDefaultsOf(M db, dynamic cat, dynamic sub) {
  M? c(dynamic id) => truthy(id) ? catsOf(db).where((x) => eqId(x['id'], id)).firstOrNull : null;
  final s0 = c(sub), c0 = c(cat);
  String pick(String k) => str(s0?[k]).trim().ifEmpty(str(c0?[k]).trim());
  return {'hsn': pick('hsn'), 'unit': pick('unit'), 'sell': pick('sell').isEmpty ? '' : numRaw(n0(pick('sell')))};
}

String gdName(M db, dynamic id) => str(godowns(db).where((g) => eqId(g['id'], id)).firstOrNull?['name'] ?? id);

M prodErr(M f, M db, bool sh) {
  final e = <String, dynamic>{};
  String t(String k) => str(f[k]).trim();
  bool bad(String k, {double max = double.infinity}) {
    final v = double.tryParse(t(k));
    return v == null || v < 0 || v > max;
  }

  if (t('cat').isEmpty && sh) e['cat'] = 'Category is required';
  if (t('name').isEmpty) {
    if (sh || str(f['name']).isNotEmpty) e['name'] = 'Product name is required';
  } else if (productsOf(db).any((p) => !eqId(p['id'], f['id']) && str(p['name']).trim().toLowerCase() == t('name').toLowerCase())) {
    e['name'] = 'This product already exists';
  }
  if (t('unit').isEmpty && sh) e['unit'] = 'Primary unit is required';
  if (isSqUnit(f['unit'])) {
    // round 7: kept in sq.ft – 1 sq.ft per unit, nothing to enter
  } else if (isPcsUnit(f['unit'])) {
    // round 108: PCS – no sq.ft box, nothing to enter
  } else if (t('sqft').isNotEmpty && bad('sqft')) {
    // round 131: the "SQFT Per Unit" box is shown only for the Sq.Ft unit; other units keep the silent value
    // auto-filled from the size in the name (8x4 → 32) and never need one typed
    e['sqft'] = 'Sq.ft must be 0 or more';
  }
  if (isSqUnit(f['unit']) && t('af').isNotEmpty && bad('af')) e['af'] = 'Sq.ft per piece must be 0 or more';
  if (t('hsn').isEmpty) {
    if (sh || str(f['hsn']).isNotEmpty) e['hsn'] = 'HSN code is required';
  } else {
    final h = vHsn(t('hsn'));
    if (h.isNotEmpty) e['hsn'] = h;
  }
  if (t('gst').isEmpty) {
    if (sh) e['gst'] = 'GST % is required';
  } else if (bad('gst', max: 40)) {
    e['gst'] = 'Enter valid GST % (0-40)';
  }
  if (t('obQty').isEmpty) {
    if (sh) e['obQty'] = 'Opening qty is required';
  } else if (double.tryParse(t('obQty')) == null) {
    // round 155: a minus Opening qty may be entered too (Add and Edit product), e.g. -5
    e['obQty'] = 'Enter a valid Opening qty (e.g. 10, 2.5 or -5)';
  }
  if (t('obRate').isEmpty) {
    if (sh) e['obRate'] = '${isSqUnit(f['unit']) ? 'Rate per square feet' : 'Rate per unit'} is required';
  } else if (bad('obRate')) {
    e['obRate'] = '${isSqUnit(f['unit']) ? 'Rate per square feet' : 'Rate per unit'} must be 0 or more';
  }
  if (t('sell').isNotEmpty && bad('sell')) e['sell'] = 'Selling price must be 0 or more';
  return e;
}

double _txnNet(M db, dynamic id) => txnNet(db, id); // round 120: in logic.dart (with the server's total)

/// round 120: the product forms work on the masters + the server's stock totals (an older server without them: the
/// whole book, as before)
Future<bool> stockReady() async => store.full || asMap(store.db?['_stkO'])['tn'] != null || await bookReady();

/// round 54: the Edit product page on its own (from Pending Actions / the Dashboard's Negative stock card)
void openProductEdit(M p, {VoidCallback? done}) async {
  if (await stockReady()) _openProductEdit(p, done: done); // round 120
}

void _openProductEdit(M p, {VoidCallback? done}) => openModal((ctx) => ProductForm(init: p, done: done ?? () {}), title: 'Edit product: ${p['name']}', page: true, wide: true);

class ProductForm extends StatefulWidget {
  final M? init;
  final VoidCallback done;
  /// round 97: opened from Create / Edit Challan ("Create new product"): called with the new product's id once the
  /// server has saved it, so the challan can add it as a line
  final void Function(String id)? onSaved;
  const ProductForm({super.key, this.init, required this.done, this.onSaved});
  @override
  State<ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<ProductForm> {
  late final M db = store.db!;
  M? get init => widget.init;
  late M f;
  bool sh = false, busy = false;
  /// round 108: the values last filled in from the category (a value the user typed is never replaced)
  M _fromCat = {};

  /// round 108: the category's HSN code, unit and selling price go into the boxes that are empty or still hold the
  /// previous category's value
  void _catFill() {
    final d = catDefaultsOf(db, f['cat'], f['sub']);
    for (final k in const ['hsn', 'unit', 'sell']) {
      final v = str(d[k]);
      final cur = str(f[k]).trim();
      // round 111: a category with no HSN code leaves the HSN box blank (the previous category's HSN is taken out;
      // an HSN the user typed stays)
      if (v.isEmpty) {
        if (k == 'hsn' && cur.isNotEmpty && cur == str(_fromCat['hsn'])) {
          f['hsn'] = '';
          _fromCat.remove('hsn');
        }
        continue;
      }
      final fresh = cur.isEmpty || cur == str(_fromCat[k]) || (k == 'unit' && init == null && cur == 'Sheet' && !_fromCat.containsKey('unit'));
      if (!fresh || cur == v) continue;
      if (k == 'unit') {
        s('unit', v, notify: false);
      } else {
        f[k] = v;
      }
      _fromCat[k] = v;
    }
  }

  /// for tests: the same fill as picking a category
  void catFillForTest() => _catFill();

  dynamic parentOf(dynamic id) => catsOf(db).where((c) => eqId(c['id'], id)).firstOrNull?['parent'];

  @override
  void initState() {
    super.initState();
    final i = init;
    final curStock = i != null ? (i['stock'] != null ? n0(i['stock']) : stockQty(db, i['id'])) : null;
    final curAvg = i != null ? (i['avgCost'] != null ? n0(i['avgCost']) : avg(db, i['id'])) : null;
    final sp = truthy(i?['cid']) ? parentOf(i!['cid']) : null;
    f = {
      'code': str(i?['code']).ifEmpty(nextProductCode(productsOf(db))),
      'name': '',
      'unit': 'Sheet',
      'hsn': '',
      'alt': '',
      'af': '',
      ...?i,
      'cat': truthy(sp) ? sp : str(i?['cid']),
      'sub': truthy(sp) ? i!['cid'] : '',
      'gst': str(i?['gst'] ?? 18),
      'sell': truthy(i?['sell']) ? str(i!['sell']) : '',
      'sqft': truthy(i?['sqft']) ? str(i!['sqft']) : '',
      'obQty': curStock != null ? numRaw(curStock) : '0',
      'obRate': curAvg != null ? numRaw(r4(curAvg)) : '0',
    };
    for (final k in ['code', 'name', 'unit', 'hsn', 'cat', 'sub', 'gst', 'sell', 'sqft', 'obQty', 'obRate']) {
      f[k] = str(f[k]);
    }
  }

  void s(String k, String v, {bool notify = true}) {
    if (!notify) return _set(k, v);
    setState(() {
      _set(k, v);
      if (k == 'sub') _catFill(); // round 108
    });
  }

  void _set(String k, String v) {
        final prev = {...f};
        f[k] = v;
        // round 7: a product kept in sq.ft is 1 sq.ft per unit; its pieces are set with "Sq.ft per piece"
        if (k == 'unit' && isSqUnit(v)) {
          f['sqft'] = '1';
          f['alt'] = 'Pcs';
        } else if (k == 'unit' && isSqUnit(prev['unit'])) {
          f['sqft'] = '';
          f['alt'] = '';
          f['af'] = '';
        }
        // typing a size like "8x4" in the name fills square feet per unit (until it is changed by hand)
        if (k == 'name' && !isSqUnit(f['unit']) && (str(prev['sqft']).isEmpty || num0(prev['sqft']) == sizeSqft(prev['name']))) {
          final sq = sizeSqft(v);
          f['sqft'] = sq != 0 ? numRaw(sq) : '';
        }
  }

  void save() {
    setState(() => sh = true);
    if (prodErr(f, db, true).isNotEmpty) return notify('Please fix the highlighted fields');
    final p = {...f}..removeWhere((k, _) => k == 'cat' || k == 'sub' || k == 'cid');
    final targetQty = str(f['obQty']).isEmpty ? 0.0 : num0(f['obQty']).toDouble();
    final targetRate = str(f['obRate']).isEmpty ? 0.0 : num0(f['obRate']).toDouble();
    final id = init != null ? init!['id'] : uid('I');
    final adjustedObQty = r2(targetQty - (init != null ? _txnNet(db, id) : 0));
    final finalCode = str(p['code']).trim().toUpperCase().ifEmpty(truthy(init?['code']) ? str(init!['code']).trim().toUpperCase() : nextProductCode(productsOf(db)));
    final dup = productsOf(db).where((x) => !eqId(x['id'], id) && str(x['code']).toUpperCase() == finalCode).firstOrNull;
    if (dup != null) return notify('Product code "$finalCode" already exists for ${dup['name']}. Must be unique.');
    final rec = {
      ...p,
      'code': finalCode,
      'cid': truthy(f['sub']) ? f['sub'] : f['cat'],
      'name': str(p['name']).trim(),
      'hsn': str(p['hsn']).trim(),
      'gst': num0(p['gst']),
      'sell': str(p['sell']).isEmpty ? '' : r2(num0(p['sell']).toDouble()),
      'sqft': str(p['sqft']).isEmpty ? '' : num0(p['sqft']),
      'af': truthy(p['alt']) ? num0(p['af']) : '',
      // round 7: sq.ft products – 1 sq.ft per unit, pieces as the second unit (left out when no size is given)
      if (isSqUnit(p['unit'])) ...{'sqft': 1, 'alt': num0(p['af']) > 0 ? 'Pcs' : '', 'af': num0(p['af']) > 0 ? num0(p['af']) : ''},
      'obQty': adjustedObQty,
      'obRate': targetRate,
    };
    // list-only fields from the report are not part of the product record
    for (final k in ['stock', 'avgCost', 'value', 'byGodown', 'categoryName', 'categoryId']) {
      rec.remove(k);
    }
    if (init != null) {
      final t = deepCopy(db) as M;
      setObStock(t, init!['id'], adjustedObQty, targetRate);
      // round 165: the Admin may set any stock, also below zero (e.g. -2 when more was sold than entered)
      if (!isAdmin(ctl.me) && stockQty(t, init!['id']) < 0) return notify('Stock cannot be negative: more has already been sold');
    }
    void apply(M d) {
      if (init != null) {
        final x = productsOf(d).where((x) => eqId(x['id'], id)).firstOrNull;
        if (x != null) x.addAll(rec);
      } else {
        (d['products'] as List).add({...rec, 'id': id});
      }
      setObStock(d, id, adjustedObQty, targetRate);
    }

    // round 97: from a challan – wait for the server, then go back to the challan with the product added
    final onSaved = widget.onSaved;
    if (onSaved != null) {
      if (busy) return;
      setState(() => busy = true);
      store.upSlice(apply).then((_) {
        if (!mounted) return;
        setState(() => busy = false);
        if (DataLayer.lastFailed) return; // the server refused: the error was shown, the form stays open
        Navigator.of(context).pop();
        widget.done();
        final inBook = productsOf(store.db!).any((x) => eqId(x['id'], id));
        if (DataLayer.lastQueued || !inBook) {
          notify('Product ${rec['name']} was sent to the admin for approval. Add it to the challan after it is approved.');
          return;
        }
        notify('Saved product ${rec['name']} and added it to the challan', 'ok');
        onSaved(str(id));
      });
      return;
    }
    // round 167: the page behind (Product Summary, Products list) loads again only once the server has the change, so
    // the next Edit opens with the saved values (before: it loaded at once and kept the old stock / rate)
    final done = widget.done;
    store.upSlice(apply).then((_) => done(), onError: (_) => done());
    notify('Saved product ${rec['name']}');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final e = prodErr(f, db, sh);
    String? er(String k) => e[k] == null ? null : str(e[k]);
    final subs = truthy(f['cat']) ? catsOf(db).where((c) => eqId(c['parent'], f['cat'])).toList() : <M>[];
    final unit = str(f['unit']).ifEmpty('Sheet');
    final obVal = num0(f['obQty']) > 0 && num0(f['obRate']) > 0 ? money(num0(f['obQty']) * num0(f['obRate'])) : '₹0.00';
    final avgCost = init != null ? (avg(db, init!['id']) != 0 ? avg(db, init!['id']) : num0(f['obRate']).toDouble()) : num0(f['obRate']).toDouble();
    final below = num0(f['sell']) > 0 && avgCost > 0 && num0(f['sell']) < avgCost;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyS, control: true): save},
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AppCard(
          title: 'Product Master & Specifications',
          ic: 'Package',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Grid(cols: subs.isNotEmpty ? 3 : 2, children: [
              Fld(
                  l: 'Category',
                  req: true,
                  e: er('cat'),
                  v: f['cat'],
                  c: (v) => setState(() {
                        f['cat'] = v;
                        f['sub'] = '';
                        _catFill(); // round 108: the category's HSN code, unit and selling price
                      }),
                  o: catsOf(db).where((c) => !truthy(c['parent'])).map((c) => [c['id'], c['name']]).toList()),
              if (subs.isNotEmpty)
                Fld(
                    l: 'Sub-category (optional)',
                    ns: true,
                    v: f['sub'],
                    c: (v) => s('sub', v),
                    o: [
                      ['', '— none (use category) —'],
                      ...subs.map((c) => [c['id'], c['name']])
                    ],
                    hint: '"${catsOf(db).where((c) => eqId(c['id'], f['cat'])).firstOrNull?['name'] ?? ''}" has sub-categories'),
              Fld(l: 'Product name', req: true, e: er('name'), v: f['name'], c: (v) => s('name', v), ph: 'e.g. 18mm 8x4 BWP', autoFocus: init == null),
            ]),
            // round 131: "SQFT Per Unit" only when the primary unit is SQFT (Add and Edit); hidden for PCS and every other unit
            Grid(cols: isSqUnit(f['unit']) ? 2 : 1, children: [
              Fld(l: 'Primary unit (stock kept in this)', req: true, ns: true, e: er('unit'), v: f['unit'], c: (v) => s('unit', v), o: UNITS),
              if (isSqUnit(f['unit']))
                Fld(l: 'SQFT Per Unit (one piece)', t: 'number', e: er('af'), v: f['af'], c: (v) => s('af', v), ph: 'e.g. 32 for 8x4', hint: 'Stock is shown in sq.ft (with the pieces it makes)'),
            ]),
          ]),
        ),
        const SizedBox(height: 14),
        AppCard(
          title: 'Opening Stock, Pricing & Tax',
          ic: 'IndianRupee',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Grid(cols: 3, children: [
              Fld(l: 'Opening qty ($unit)', req: true, t: 'number', e: er('obQty'), v: f['obQty'], c: (v) => s('obQty', v), ph: '0', hint: 'A minus qty (e.g. -5) is allowed'), // round 155
              Fld(l: isSqUnit(f['unit']) ? 'Rate per square feet (₹)' : 'Rate per unit (₹)', req: true, t: 'number', e: er('obRate'), v: f['obRate'], c: (v) => s('obRate', v), ph: '0.00'),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(padding: const EdgeInsets.only(bottom: 5), child: Text('Opening stock value', style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2))),
                  Container(
                    height: Z.hIn,
                    alignment: Alignment.centerLeft,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(color: C.mutedBg, border: Border.all(color: C.bdIn), borderRadius: BorderRadius.circular(8)),
                    child: Text(obVal, style: ts(w: FontWeight.w600)),
                  ),
                ]),
              ),
            ]),
            Grid(cols: 3, children: [
              Fld(l: 'HSN code', req: true, e: er('hsn'), okm: truthy(f['hsn']) && e['hsn'] == null ? 'Valid HSN' : '', v: f['hsn'], c: (v) => s('hsn', v), ml: 8, ph: '4, 6 or 8 digits'),
              Fld(l: 'GST %', req: true, t: 'number', e: er('gst'), v: f['gst'], c: (v) => s('gst', v), dl: GST_RATES.map((x) => '$x').toList(), hint: 'Default rate used on bills'),
              Fld(
                l: 'Selling price per $unit (₹, incl. GST)', // round 10: text only
                t: 'number',
                e: er('sell') ?? (below ? 'Selling price (${money(num0(f['sell']))}) is below avg cost (${money(avgCost)})' : null),
                inputStyle: below ? ts(color: C.bad, w: FontWeight.w600) : null,
                v: f['sell'],
                c: (v) => s('sell', v),
                ph: '0.00',
                hint: below ? null : 'Auto-filled on new challans and quotations',
              ),
            ]),
          ]),
        ),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
              child: Text(init != null ? 'Changing the GST % or HSN updates the default for new bills.' : 'Opening stock is credited to Opening Balance automatically.',
                  style: ts(size: Z.fsXs, color: C.mu))),
          Btn.primary(busy ? 'Saving…' : init != null ? 'Save changes' : (widget.onSaved != null ? 'Save & add to challan' : 'Add product'), icon: 'Save', height: 38, onTap: busy ? null : save),
        ]),
      ]),
    );
  }
}

class StockPage extends StatefulWidget {
  final PageArgs a;
  final String kind;
  const StockPage(this.a, {super.key, this.kind = ''});
  @override
  State<StockPage> createState() => _StockPageState();
}

class _StockPageState extends State<StockPage> with Refetch {
  String q = '', gf = '';
  // round 9: opened from a category (Categories & Sub-Category) → only that category's products
  late String cf = str(widget.a.nav?['cat']);
  int page = 1, reload = 0;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1};
  M stk = {};
  bool busy = true /* skeleton until the first load */, adjBusy = false;
  // round 11: the server's list is waited for (skeleton) instead of first drawing every product of the book (1,700 rows
  // made opening the page slow); the book is used only when the server cannot be reached
  bool got = false, failed = false;
  M? adj; // inline adjust {id, sell, qty}
  String _fk = '';

  void _refetch() async {
    await DataLayer.whenSaved();
    setS(() => reload++);
    ctl.fetchAlerts();
  }

  @override
  Widget build(BuildContext context) {
    final db = store.db!;
    final me = ctl.me!;
    // round 28: full = "Products & Stock: full" (edit, delete, transfer too); tax = full or "add, view and adjust only"
    // round 45: each button follows its own tick of Product (Add / Edit / Delete); moving stock needs Edit and Delete
    final pa = can(me, 'product', 'a'), pe = can(me, 'product', 'e'), pd = can(me, 'product', 'd');
    final full = pe && pd;
    final tax = pa || pe;
    final G = godowns(db);
    final fk = jsonOf([cf, q]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
      // round 44: the old list's page count goes too – the phone's "load more" must not ask for page 2 of the new
      // tab before its page 1 has come (that answer was then dropped and the list stayed empty)
      data = {...data, 'page': 1, 'pages': 1};
    }
    page = keepPage(page);
    final key = jsonOf([fk, page, reload]);
    want('list', key, () async {
      setS(() => busy = true);
      try {
        // round 36: 30 at a time; round 66: desktop "Show N"; round 178: after an edit the rows shown load again in place
        final k = await pageKeeping(data, page, listSize(30), (p, s) => Api.report('products-stocks', {'page': p, 'pageSize': s, 'category': cf, 'search': q}));
        if (still('list', key)) {
          setS(() {
            data = k.into(data);
            got = true;
            failed = false;
          });
        }
      } catch (_) {
        if (still('list', key)) setS(() => failed = true);
      } finally {
        if (still('list', key)) setS(() => busy = false);
      }
    });
    want('stock', '$reload', () async {
      final x = await Api.report('stock');
      if (x is Map) setS(() => stk = Map<String, dynamic>.from(x));
    });

    double sq(dynamic pid, [String? gd]) {
      final s = asMap(stk[str(pid)]);
      if (s.isEmpty) return 0;
      return gd != null && gd.isNotEmpty ? n0(asMap(s['byGodown'])[gd]) : n0(s['qty']);
    }

    double av(dynamic pid) => n0(asMap(stk[str(pid)])['avg']);
    final rows = maps(data['rows']);
    final inCat = cf.isNotEmpty ? catAll(db, cf).map(str).toSet() : null;
    final list = rows.isNotEmpty || !failed
        ? rows
        : smartFilter(productsOf(db).where((p) => inCat == null || inCat.contains(str(p['cid']))), q, (M p) => '${p['name']} ${p['hsn'] ?? ''} ${catName(db, p['cid'])}').take(100).toList();
    final skel = (!got && !failed) || (busy && rows.isEmpty);
    double qty(M p) => p['stock'] != null && gf.isEmpty ? n0(p['stock']) : sq(p['id'], gf);
    double costAvg(M p) => p['avgCost'] != null ? n0(p['avgCost']) : av(p['id']);
    double itemVal(M p) => p['value'] != null && gf.isEmpty ? n0(p['value']) : qty(p) * costAvg(p);
    String extra(M p, double n) => isSqUnit(p['unit'])
        ? (n0(p['af']) > 0 ? '= ${numStr(r2(n / n0(p['af'])))} ${str(p['alt']).ifEmpty('Pcs')}' : '') // round 10: sq.ft first, pieces under it
        : [
            if (truthy(p['alt']) && n0(p['af']) > 0) '${numStr(r2(n / n0(p['af'])))} ${p['alt']}',
            // round 11: no sq.ft under products kept in pieces / sheets (sq.ft is only for Sq.Ft products)
          ].join(' · ');

    Future<void> editProduct(M? p) async {
      if (!await stockReady()) return; // round 120
      openModal((ctx) => ProductForm(init: p, done: _refetch), title: p != null ? 'Edit product: ${p['name']}' : 'New product', page: true, wide: true);
    }

    Future<void> del(M p) async {
      if (!await stockReady()) return; // round 120: the server refuses a product that has transactions
      final db = store.db!;
      final used = purchasesOf(db).any((x) => eqId(x['pid'], p['id']) && !truthy(x['ob'])) ||
          challansOf(db).any((c) => maps(c['items']).any((i) => eqId(i['pid'], p['id']))) ||
          quotesOf(db).any((c) => maps(c['items']).any((i) => eqId(i['pid'], p['id'])));
      if (used) return notify('Product has transactions; cannot delete');
      // round 135: the server says where the product is really used (live challans / sales, purchases, quotations).
      // A challan in the Deleted tab is not a transaction: its line of this product is taken off with the product.
      var binNote = '';
      try {
        final u = asMap(await Api.api('/products/${str(p['id'])}/usage'));
        if (truthy(u['used'])) return notify(str(u['message']).ifEmpty('Product has transactions and cannot be deleted'));
        final bin = (u['deleted'] is List ? u['deleted'] as List : const []).map(str).where((x) => x.isNotEmpty).toList();
        if (bin.isNotEmpty) binNote = '\n\nIt is also on deleted challan${bin.length == 1 ? '' : 's'} ${bin.take(3).join(', ')}${bin.length > 3 ? ' …' : ''} (Deleted tab); that line is removed there.';
      } catch (_) {
        /* older server: the delete itself checks */
      }
      if (!await askConfirm('Delete product ${p['name']}?$binNote')) return;
      try {
        await Api.products.remove(str(p['id']));
        store.upSlice((d) {
          d['products'] = productsOf(d).where((x) => !eqId(x['id'], p['id'])).toList();
          d['purchases'] = purchasesOf(d).where((x) => !eqId(x['pid'], p['id'])).toList();
          d['vouchers'] = vouchersOf(d).where((v) => v['ob'] != 'S:${p['id']}').toList();
        });
        _refetch();
        notify('Deleted ${p['name']}');
      } catch (e) {
        notify(e is ApiError ? e.message : 'Error deleting product');
      }
    }

    Future<void> saveAdj(M p) async {
      final a = adj;
      if (a == null) return;
      final target = str(a['qty']).isEmpty ? 0.0 : double.tryParse(str(a['qty']));
      if (target == null) return notify('Enter a valid quantity');
      if (target < 0 && !isAdmin(ctl.me)) return notify('Quantity must be 0 or more'); // round 165: the Admin may go below 0
      final newSell = str(a['sell']).isEmpty ? '' : r2(num0(a['sell']).toDouble());
      if (newSell is double && newSell < 0) return notify('Enter a valid selling price');
      if (!await stockReady()) return; // round 120: the new stock is worked out from the server's totals
      final db = store.db!;
      final id = p['id'];
      final adjusted = r2(target - _txnNet(db, id));
      final inDb = productsOf(db).where((x) => eqId(x['id'], id)).firstOrNull ?? p;
      final rate = p['avgCost'] != null && n0(p['avgCost']) > 0 ? n0(p['avgCost']) : (n0(inDb['obRate']) != 0 ? n0(inDb['obRate']) : avg(db, id));
      final t = deepCopy(db) as M;
      setObStock(t, id, adjusted, rate);
      if (!isAdmin(ctl.me) && stockQty(t, id) < 0) return notify('Stock cannot be negative: more has already been sold');
      setState(() => adjBusy = true);
      try {
        await store.upSlice((d) {
          final r = productsOf(d).where((x) => eqId(x['id'], id)).firstOrNull;
          if (r != null) {
            r['sell'] = newSell;
            r['obQty'] = adjusted;
            r['obRate'] = rate;
          }
          setObStock(d, id, adjusted, rate);
        });
        setS(() => adj = null);
        _refetch();
        notify('Saved changes for ${p['name']}');
      } catch (e) {
        notify(e is ApiError ? e.message : 'Error saving changes');
      } finally {
        setS(() => adjBusy = false);
      }
    }

    Future<void> transfer(M p) async {
      if (!await stockReady()) return; // round 120
      final from = gf.isNotEmpty ? gf : str(G[0]['id']);
      openModal((ctx) => _TransferForm(pid: p['id'], from: from, to: str(G.firstWhere((g) => g['id'] != from)['id']), done: _refetch), title: 'Transfer stock: ${prod(db, p['id'])['name']}', maxWidth: 560);
    }

    const tones = ['blue', 'teal', 'amber', 'purple', 'green', 'rose'];
    final page0 = n0(data['page'] ?? 1).toInt().clamp(1, 1 << 30);
    final multiG = G.length > 1 && gf.isEmpty;
    final h = [
      'S No',
      'Code',
      'Category',
      'Product',
      if (tax) ...['HSN', 'GST'],
      'Selling price',
      if (multiG) ...G.map((g) => str(g['name'])),
      gf.isNotEmpty ? 'Qty in ${gdName(db, gf)}' : 'Total qty',
      'Avg cost/unit',
      'Value',
      if (tax) ''
    ];

    Widget qtyCell(M p, double n) {
      final isAdj = adj?['id'] == p['id'];
      if (isAdj) {
        final aq = num0(adj!['qty']).toDouble();
        return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Btn('−', sm: true, tip: 'Decrease 1', onTap: () => setState(() => adj!['qty'] = numStr(r2((aq - 1).clamp(0, double.infinity))))),
            const SizedBox(width: 4),
            SizedBox(
                width: 70,
                height: 26,
                child: _MiniInput(v: str(adj!['qty']), c: (v) => setState(() => adj!['qty'] = v), onEnter: () => saveAdj(p), onEsc: () => setState(() => adj = null), center: true)),
            const SizedBox(width: 4),
            Btn('+', sm: true, tip: 'Increase 1', onTap: () => setState(() => adj!['qty'] = numStr(r2(aq + 1)))),
            const SizedBox(width: 4),
            Text(str(p['unit']), style: ts(size: 12, color: C.mu)),
          ]),
          if (extra(p, aq).isNotEmpty) Text(extra(p, aq), style: ts(size: 11, color: C.mu)),
        ]);
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text(numStr(stockShow(p, n).$1), style: ts(size: 13.5, w: FontWeight.w700, color: n <= 0 ? const Color(0xFFEF4444) : C.tx)),
          const SizedBox(width: 6),
          Text(stockShow(p, n).$2, style: ts(size: 12, color: C.mu, w: FontWeight.w500)),
          if (n <= 5) ...[
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(color: n <= 0 ? const Color(0xFFFEE2E2) : const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(4)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Ic('AlertTriangle', size: 9, color: n <= 0 ? const Color(0xFFDC2626) : const Color(0xFFB45309)),
                const SizedBox(width: 2),
                Text(n <= 0 ? 'Out of stock' : 'Low', style: ts(size: 10, w: FontWeight.w600, color: n <= 0 ? const Color(0xFFDC2626) : const Color(0xFFB45309))),
              ]),
            ),
          ],
        ]),
        if (extra(p, n).isNotEmpty) Text(extra(p, n), style: ts(size: 11.5, color: C.mu)),
      ]);
    }

    final purchaseForm = createForm('purchase');
    // round 10: share stock as a PDF: one product, or every product of the filter (category / search / godown)
    final gdTxt = gf.isNotEmpty ? 'Godown: ${gdName(db, gf)}' : null;
    void shareOne(M p) => shareStockPdf(db, str(p['name']), [productsOf(db).where((x) => eqId(x['id'], p['id'])).firstOrNull ?? p], (x) => sq(x['id'], gf), sub: gdTxt);
    void shareList() {
      final all = smartFilter(productsOf(db).where((p) => inCat == null || inCat.contains(str(p['cid']))), q, (M p) => '${p['name']} ${p['hsn'] ?? ''} ${catName(db, p['cid'])}');
      shareStockPdf(db, cf.isNotEmpty ? catName(db, cf) : (q.isNotEmpty ? '“$q”' : 'All products'), all, (x) => sq(x['id'], gf), sub: gdTxt);
    }

    void exportX() => csv('products', ['Category', 'Product', 'HSN', 'GST %', 'Unit', 'Selling price', ...G.map((g) => g['name']), 'Total qty', 'Sq.ft', 'Avg cost', 'Value'], [
          for (final p in list)
            [
              catName(db, p['cid'] ?? p['categoryId']),
              p['name'],
              p['hsn'],
              p['gst'],
              p['unit'],
              p['sell'],
              ...G.map((g) => numStr(sq(p['id'], str(g['id'])))),
              numStr(sq(p['id'])),
              n0(p['sqft']) > 0 ? numStr(r2(sq(p['id']) * n0(p['sqft']))) : '',
              r2(costAvg(p)),
              r2(itemVal(p))
            ]
        ]);

    // round 5 phone layout: no card title (the app bar shows it), search + export + add on one line, compact cards with ⋮
    // actions; round 16: with a Category dropdown under the search
    if (isPhone(context)) {
      M fullP(M p) => productsOf(db).where((x) => eqId(x['id'], p['id'])).firstOrNull != null ? {...productsOf(db).firstWhere((x) => eqId(x['id'], p['id'])), 'stock': p['stock'], 'avgCost': p['avgCost']} : p;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        phoneSearchRow(search: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search product, size, HSN or category', maxWidth: 1000), buttons: [
          sqBtn('Download', 'Export PDF', exportX),
          if (can(me, 'purchase', 'a') && purchaseForm != null) sqBtn('ShoppingCart', 'New purchase entry', purchaseForm),
          if (pa) sqBtn('Plus', 'Add product', () => editProduct(null), primary: true),
        ]),
        // round 16: a Category dropdown on the phone too – the list shows only that category's products and stock
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Expanded(
              child: LayoutBuilder(
                builder: (_, cons) => Select(
                    v: cf,
                    c: (v) => setState(() => cf = v),
                    o: catTree(db).map((c) => [c['id'], catName(db, c['id'])]).toList(),
                    blank: 'All categories',
                    width: cons.maxWidth,
                    height: 40), // round 18: same height as the buttons above
              ),
            ),
            if (cf.isNotEmpty) ...[
              const SizedBox(width: 8),
              sqBtn('Share2', 'Share this category\'s stock as a PDF', shareList),
            ],
          ]),
        ),
        if (G.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Seg(v: gf, c: (v) => setState(() => gf = v), o: [
              ['', 'All godowns'],
              ...G.map((g) => [str(g['id']), str(g['name'])])
            ]),
          ),
        if (skel)
          Tbl(loading: true, h: const ['Product'], rows: const [])
        else if (list.isEmpty)
          Tbl(h: const ['Product'], rows: const [], empty: 'No products found')
        else
          // round 36: drawn in blocks – the list scrolls smoothly to the last product
          LazyRows(
            count: list.length,
            item: (_, i) {
              final p = list[i];
              final n = qty(p), v = itemVal(p);
              return PhoneCard(
                code: str(p['code']),
                title: Text(str(p['name'])),
                amount: money(v),
                amountLbl: 'Value',
                amountColor: C.acTx,
                facts: [
                  ('Stock', '${numStr(stockShow(p, n).$1)} ${stockShow(p, n).$2}${extra(p, n).isNotEmpty && isSqUnit(p['unit']) ? ' (${extra(p, n).substring(2)})' : ''}'),
                  if (n0(p['sell']) > 0) ('Price', money(p['sell'])),
                  if (tax) ('GST', '${numStr(n0(p['gst'] ?? 18))}%'),
                ],
                // round 7: no category name or sq.ft line on the card; only the stock warning
                below: n <= 5 ? Text(n <= 0 ? 'Out of stock' : 'Low stock', style: ts(size: 12, w: FontWeight.w600, color: n <= 0 ? C.bad : C.warn)) : null,
                menuTitle: str(p['name']),
                // round 164: a tap opens the Product Summary (the Product Details page is gone)
                onTap: () => openProductSummary(p['id'], name: str(p['name']), row: fullP(p)),
                actions: [
                  if (pe) Btn('Edit', icon: 'Pencil', onTap: () => editProduct(fullP(p))),
                  if (pe)
                    Btn('Adjust stock / price',
                        icon: 'Sliders',
                        onTap: () => openModal(
                            (ctx) => _PhoneAdjust(
                                p: p,
                                qty: numStr(n),
                                sell: p['sell'] != null && p['sell'] != '' ? str(p['sell']) : '',
                                save: (q2, s2) async {
                                  setState(() => adj = {'id': p['id'], 'sell': s2, 'qty': q2});
                                  await saveAdj(p);
                                  return adj == null;
                                }),
                            title: 'Adjust ${p['name']}')),
                  Btn('Share stock', icon: 'Share2', onTap: () => shareOne(p)),
                  if (full && G.length > 1) Btn('Transfer', icon: 'ArrowRight', onTap: () => transfer(p)),
                  if (pd) Btn.bad('Delete', icon: 'Trash', onTap: () => del(p)),
                ],
              );
            },
          ),
        if (n0(data['pages']) > 1 || deskLayout) Pager(page: page0, pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p)),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppCard(
        title: 'Products & stock',
        action: Wrap(spacing: 8, runSpacing: 6, children: [
          if (pa)
            Btn.primary('Add product', icon: 'Plus', onTap: () {
              setState(() => adj = null);
              editProduct(null);
            }),
          if (can(me, 'purchase', 'a'))
            Btn('New purchase entry',
                icon: 'ShoppingCart',
                onTap: purchaseForm),
          Btn('Share stock', icon: 'Share2', tip: 'Share the stock of the listed products as a PDF', onTap: shareList),
          Btn('Export PDF',
              icon: 'Download',
              onTap: () => csv('products', [
                    'Category',
                    'Product',
                    'HSN',
                    'GST %',
                    'Unit',
                    'Selling price',
                    ...G.map((g) => g['name']),
                    'Total qty',
                    'Sq.ft',
                    'Avg cost',
                    'Value'
                  ], [
                    for (final p in list)
                      [
                        catName(db, p['cid'] ?? p['categoryId']),
                        p['name'],
                        p['hsn'],
                        p['gst'],
                        p['unit'],
                        p['sell'],
                        ...G.map((g) => numStr(sq(p['id'], str(g['id'])))),
                        numStr(sq(p['id'])),
                        n0(p['sqft']) > 0 ? numStr(r2(sq(p['id']) * n0(p['sqft']))) : '',
                        r2(costAvg(p)),
                        r2(itemVal(p))
                      ]
                  ])),
        ]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search product, size, HSN or category', maxWidth: 280),
              Select(v: cf, c: (v) => setState(() => cf = v), o: catTree(db).map((c) => [c['id'], catName(db, c['id'])]).toList(), blank: 'All categories', width: 260),
              if (G.length > 1)
                Seg(v: gf, c: (v) => setState(() => gf = v), o: [
                  ['', 'All godowns'],
                  ...G.map((g) => [str(g['id']), str(g['name'])])
                ]),
            ]),
          ),
          Tbl(
            loading: skel,
            empty: 'No products found',
            // round 38: tap a product to open its details
            onRow: (i) => openProductSummary(list[i]['id'], name: str(list[i]['name']), row: list[i]), // round 164
            h: h,
            rows: [
              for (var i = 0; i < list.length; i++)
                () {
                  final p = list[i], n = qty(p), a = costAvg(p), v = itemVal(p);
                  final isAdj = adj?['id'] == p['id'];
                  final ci = catsOf(db).indexWhere((c) => eqId(c['id'], p['cid'] ?? p['categoryId']));
                  final tone = tones[(ci < 0 ? 0 : ci) % 6];
                  return [
                    sno(i, page0, n0(data['pageSize'] ?? 10).toInt()),
                    Text(str(p['code']).ifEmpty('–'), style: ts(w: FontWeight.w600)),
                    str(p['categoryName']).ifEmpty(catName(db, p['cid'] ?? p['categoryId'])),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Tile('Package', c: tone, box: 26, icon: 13, radius: 7),
                      const SizedBox(width: 8),
                      Text(str(p['name']), style: ts(w: FontWeight.w600)),
                    ]),
                    if (tax) ...[str(p['hsn']).ifEmpty('–'), '${numStr(n0(p['gst'] ?? 18))}%'],
                    isAdj
                        ? Row(mainAxisSize: MainAxisSize.min, children: [
                            Text('₹', style: ts(size: 13, color: C.mu)),
                            const SizedBox(width: 4),
                            SizedBox(
                                width: 85,
                                height: 28,
                                child: _MiniInput(v: str(adj!['sell']), c: (v) => setState(() => adj!['sell'] = v), onEnter: () => saveAdj(p), onEsc: () => setState(() => adj = null), autofocus: true, ph: '0.00')),
                          ])
                        : (n0(p['sell']) > 0 ? money(p['sell']) : '–'),
                    if (multiG) ...G.map((g) => '${numStr(asMap(p['byGodown'])[g['id']] != null ? n0(asMap(p['byGodown'])[g['id']]) : sq(p['id'], str(g['id'])))} ${p['unit']}'),
                    qtyCell(p, n),
                    money(a),
                    money(isAdj ? num0(adj!['qty']) * a : v),
                    if (tax)
                      isAdj
                          ? Row(mainAxisSize: MainAxisSize.min, children: [
                              Btn.primary('Save', icon: 'Check', sm: true, onTap: adjBusy ? null : () => saveAdj(p)),
                              const SizedBox(width: 6),
                              Btn('Cancel', icon: 'X', sm: true, onTap: adjBusy ? null : () => setState(() => adj = null)),
                            ])
                          : Row(mainAxisSize: MainAxisSize.min, children: [
                              Btn('Summary', icon: 'PieChart', sm: true, tip: 'Open the Product Summary', onTap: () => openProductSummary(p['id'], name: str(p['name']), row: {...p, 'stock': n})), // round 164
                              if (pe) ...[
                                const SizedBox(width: 4),
                                Btn('Edit', icon: 'Pencil', sm: true, onTap: () {
                                  setState(() => adj = null);
                                  editProduct(productsOf(db).where((x) => eqId(x['id'], p['id'])).firstOrNull != null ? {...productsOf(db).firstWhere((x) => eqId(x['id'], p['id'])), 'stock': p['stock'], 'avgCost': p['avgCost']} : p);
                                }),
                              ],
                              if (pe) const SizedBox(width: 4),
                              if (pe) Btn('Adjust', icon: 'Sliders', sm: true, onTap: () => setState(() => adj = {'id': p['id'], 'sell': p['sell'] != null && p['sell'] != '' ? str(p['sell']) : '', 'qty': numStr(n)})),
                              if (full && G.length > 1) ...[const SizedBox(width: 4), Btn('Transfer', icon: 'ArrowRight', sm: true, onTap: () => transfer(p))],
                              if (pd) ...[const SizedBox(width: 4), Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => del(p))],
                              const SizedBox(width: 4),
                              Btn('', icon: 'Share2', sm: true, tip: 'Share stock as PDF', onTap: () => shareOne(p)),
                            ]),
                  ];
                }(),
            ],
            foot: [
              '',
              Text('${numStr(n0(data['total'] ?? list.length))} products', style: ts(w: FontWeight.w600)),
              if (tax) ...['', ''],
              '',
              if (multiG) ...G.map((_) => ''),
              '',
              '',
              '',
              Text(money(sum(list, itemVal)), style: ts(w: FontWeight.w600)),
              if (tax) '',
            ],
          ),
          if (n0(data['pages']) > 1 || deskLayout) Pager(page: page0, pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p)),
        ]),
      ),
    ]);
  }
}

/// small inline number box used by Adjust
class _MiniInput extends StatefulWidget {
  final String v;
  final void Function(String) c;
  final VoidCallback onEnter, onEsc;
  final bool autofocus, center;
  final String? ph;
  const _MiniInput({required this.v, required this.c, required this.onEnter, required this.onEsc, this.autofocus = false, this.center = false, this.ph});
  @override
  State<_MiniInput> createState() => _MiniInputState();
}

class _MiniInputState extends State<_MiniInput> {
  late final tc = TextEditingController(text: widget.v);
  @override
  void didUpdateWidget(_MiniInput o) {
    super.didUpdateWidget(o);
    if (tc.text != widget.v) tc.value = TextEditingValue(text: widget.v, selection: TextSelection.collapsed(offset: widget.v.length));
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): widget.onEsc},
        child: TextField(
          controller: tc,
          autofocus: widget.autofocus,
          textAlign: widget.center ? TextAlign.center : TextAlign.start,
          style: ts(size: 13, w: widget.center ? FontWeight.w600 : FontWeight.w400),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          onChanged: widget.c,
          onSubmitted: (_) => widget.onEnter(),
          decoration: InputDecoration(
            isDense: true,
            hintText: widget.ph,
            contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: BorderSide(color: C.ac)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(4), borderSide: BorderSide(color: C.ac, width: 1.5)),
            filled: true,
            fillColor: C.card,
          ),
        ),
      );
}

class _TransferForm extends StatefulWidget {
  final dynamic pid;
  final String from, to;
  final VoidCallback done;
  const _TransferForm({required this.pid, required this.from, required this.to, required this.done});
  @override
  State<_TransferForm> createState() => _TransferFormState();
}

class _TransferFormState extends State<_TransferForm> {
  late M tr = {'qty': '', 'from': widget.from, 'to': widget.to, 'date': today()};
  @override
  Widget build(BuildContext context) {
    final db = store.db!;
    final G = godowns(db);
    final p = prod(db, widget.pid);
    void save() {
      final n = num0(tr['qty']).toDouble(), have = stockQty(db, widget.pid, str(tr['from']));
      if (!(n > 0)) return notify('Enter the quantity to move');
      if (tr['from'] == tr['to']) return notify('Pick two different godowns');
      if (n > have) return notify('Only ${numStr(have)} in ${gdName(db, tr['from'])}');
      if (!truthy(tr['date'])) return notify('Select the date');
      store.upSlice((d) => transferStock(d, widget.pid, str(tr['from']), str(tr['to']), n, str(tr['date'])));
      Navigator.of(context).pop();
      widget.done();
      notify('Saved transfer of ${numStr(n)} ${p['unit']} ${p['name']} from ${gdName(db, tr['from'])} to ${gdName(db, tr['to'])}');
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Grid(cols: 2, children: [
        Fld(l: 'From godown', ns: true, v: tr['from'], c: (v) => setState(() => tr['from'] = v), o: G.map((g) => [g['id'], '${g['name']} · ${numStr(stockQty(db, widget.pid, str(g['id'])))}']).toList()),
        Fld(l: 'To godown', ns: true, v: tr['to'], c: (v) => setState(() => tr['to'] = v), o: G.map((g) => [g['id'], g['name']]).toList()),
        Fld(l: 'Qty (${p['unit']})', t: 'number', v: tr['qty'], c: (v) => setState(() => tr['qty'] = v), hint: 'Available ${numStr(stockQty(db, widget.pid, str(tr['from'])))}'),
        Fld(l: 'Date', t: 'date', req: true, v: tr['date'], c: (v) => setState(() => tr['date'] = v)),
      ]),
      Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text('Moves stock only; total stock, average cost and accounts do not change.', style: ts(size: Z.fsXs, color: C.mu))),
      Align(alignment: Alignment.centerLeft, child: Btn.primary('Save transfer', icon: 'Save', onTap: save)),
    ]);
  }
}


// ───────── round 164: the Product Summary's ⋮ menu (Edit, Adjust Stock, Price, Share Stock, Delete) ─────────
/// the product as the book has it, with the stock / cost the list showed
M _bookP(M p) {
  final db = store.db;
  final b = db == null ? null : productsOf(db).where((x) => eqId(x['id'], p['id'])).firstOrNull;
  return b == null ? p : {...b, if (p['stock'] != null) 'stock': p['stock'], if (p['avgCost'] != null) 'avgCost': p['avgCost']};
}

/// the stock of [p] now (the server's figure when the list had it, else the book's)
double _stockNow(M p) => p['stock'] != null ? n0(p['stock']) : (store.db == null ? 0 : stockQtyFast(store.db!, p['id']));

/// round 164: save a new stock qty and / or selling price of [p] (as Adjust on the Products & Stock page). True when saved.
Future<bool> saveProductAdj(M p, String qty, String sell) async {
  final target = qty.trim().isEmpty ? 0.0 : double.tryParse(qty.trim());
  // round 165: the Admin may set any stock, also below zero
  if (target == null || (target < 0 && !isAdmin(ctl.me))) {
    notify(target == null ? 'Enter a valid quantity' : 'Quantity must be 0 or more');
    return false;
  }
  final newSell = sell.trim().isEmpty ? '' : r2(num0(sell).toDouble());
  if (newSell is double && newSell < 0) {
    notify('Enter a valid selling price');
    return false;
  }
  if (!await stockReady()) return false;
  final db = store.db!;
  final id = p['id'];
  final adjusted = r2(target - _txnNet(db, id));
  final inDb = productsOf(db).where((x) => eqId(x['id'], id)).firstOrNull ?? p;
  final rate = p['avgCost'] != null && n0(p['avgCost']) > 0 ? n0(p['avgCost']) : (n0(inDb['obRate']) != 0 ? n0(inDb['obRate']) : avg(db, id));
  final t = deepCopy(db) as M;
  setObStock(t, id, adjusted, rate);
  if (!isAdmin(ctl.me) && stockQty(t, id) < 0) {
    notify('Stock cannot be negative: more has already been sold');
    return false;
  }
  try {
    await store.upSlice((d) {
      final r = productsOf(d).where((x) => eqId(x['id'], id)).firstOrNull;
      if (r != null) {
        r['sell'] = newSell;
        r['obQty'] = adjusted;
        r['obRate'] = rate;
      }
      setObStock(d, id, adjusted, rate);
    });
    notify('Saved changes for ${p['name']}');
    return true;
  } catch (e) {
    notify(e is ApiError ? e.message : 'Error saving changes');
    return false;
  }
}

/// round 164: delete [p] (refused when it has transactions). True when deleted.
Future<bool> deleteProduct(M p) async {
  if (!await stockReady()) return false;
  final db = store.db!;
  final used = purchasesOf(db).any((x) => eqId(x['pid'], p['id']) && !truthy(x['ob'])) ||
      challansOf(db).any((c) => maps(c['items']).any((i) => eqId(i['pid'], p['id']))) ||
      quotesOf(db).any((c) => maps(c['items']).any((i) => eqId(i['pid'], p['id'])));
  if (used) {
    notify('Product has transactions; cannot delete');
    return false;
  }
  var binNote = '';
  try {
    final u = asMap(await Api.api('/products/${str(p['id'])}/usage'));
    if (truthy(u['used'])) {
      notify(str(u['message']).ifEmpty('Product has transactions and cannot be deleted'));
      return false;
    }
    final bin = (u['deleted'] is List ? u['deleted'] as List : const []).map(str).where((x) => x.isNotEmpty).toList();
    if (bin.isNotEmpty) binNote = '\n\nIt is also on deleted challan${bin.length == 1 ? '' : 's'} ${bin.take(3).join(', ')}${bin.length > 3 ? ' …' : ''} (Deleted tab); that line is removed there.';
  } catch (_) {}
  if (!await askConfirm('Delete product ${p['name']}?$binNote')) return false;
  try {
    await Api.products.remove(str(p['id']));
    store.upSlice((d) {
      d['products'] = productsOf(d).where((x) => !eqId(x['id'], p['id'])).toList();
      d['purchases'] = purchasesOf(d).where((x) => !eqId(x['pid'], p['id'])).toList();
      d['vouchers'] = vouchersOf(d).where((v) => v['ob'] != 'S:${p['id']}').toList();
    });
    notify('Deleted ${p['name']}');
    return true;
  } catch (e) {
    notify(e is ApiError ? e.message : 'Error deleting product');
    return false;
  }
}

/// round 164: the ⋮ menu of the Product Summary – each item follows its Product tick (Edit / Delete).
/// [changed] runs after a save; [deleted] after the product was deleted.
List<Btn> productMenu(M p0, {VoidCallback? changed, VoidCallback? deleted}) {
  final me = ctl.me;
  if (me == null) return const [];
  final pe = can(me, 'product', 'e'), pd = can(me, 'product', 'd');
  final p = _bookP(p0);
  String sellOf(M x) => x['sell'] != null && x['sell'] != '' ? str(x['sell']) : '';
  void adjust(String only) {
    final x = _bookP(p0);
    openModal(
      (ctx) => _PhoneAdjust(
        p: x,
        qty: numStr(_stockNow(x)),
        sell: sellOf(x),
        only: only,
        save: (q, s) async {
          final ok = await saveProductAdj(x, q, s);
          if (ok) changed?.call();
          return ok;
        },
      ),
      title: only == 'sell' ? 'Price: ${x['name']}' : 'Adjust stock: ${x['name']}',
    );
  }

  return [
    if (pe)
      Btn('Edit', icon: 'Pencil', onTap: () async {
        if (!await stockReady()) return;
        openModal((ctx) => ProductForm(init: _bookP(p0), done: () => changed?.call()), title: 'Edit product: ${p['name']}', page: true, wide: true);
      }),
    if (pe) Btn('Adjust Stock', icon: 'Sliders', onTap: () => adjust('qty')),
    // round 165: no Price item (the selling price is changed in Edit)
    Btn('Share Stock', icon: 'Share2', onTap: () {
      final x = _bookP(p0), db = store.db;
      if (db == null) return;
      shareStockPdf(db, str(x['name']), [x], (_) => _stockNow(x));
    }),
    if (pd)
      Btn.bad('Delete', icon: 'Trash', onTap: () async {
        if (await deleteProduct(_bookP(p0))) deleted?.call();
      }),
  ];
}

/// round 5: Adjust (stock and selling price) in a bottom sheet on the phone
class _PhoneAdjust extends StatefulWidget {
  final M p;
  final String qty, sell;
  final Future<bool> Function(String qty, String sell) save;
  /// round 164: 'qty' (Adjust Stock) or 'sell' (Price) shows that box only; '' both
  final String only;
  const _PhoneAdjust({required this.p, required this.qty, required this.sell, required this.save, this.only = ''});
  @override
  State<_PhoneAdjust> createState() => _PhoneAdjustState();
}

class _PhoneAdjustState extends State<_PhoneAdjust> {
  late String q = widget.qty, s = widget.sell;
  bool busy = false;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Grid(cols: widget.only.isEmpty ? 2 : 1, children: [
          if (widget.only != 'sell') Fld(l: 'Stock qty (${str(widget.p['unit'])})', t: 'number', v: q, c: (v) => setState(() => q = v)),
          if (widget.only != 'qty') Fld(l: 'Selling price (₹)', t: 'number', v: s, c: (v) => setState(() => s = v), ph: '0.00'),
        ]),
        const SizedBox(height: 8),
        Btn.primary(busy ? 'Saving…' : 'Save changes', icon: 'Check', full: true, onTap: busy
            ? null
            : () async {
                setState(() => busy = true);
                final ok = await widget.save(q, s);
                if (!mounted) return;
                setState(() => busy = false);
                if (ok) Navigator.of(context).pop();
              }),
      ]);
}


/// round 10: share the stock of a product, a category or the listed products as a PDF (like an invoice).
/// Sq.ft products show sq.ft (and the pieces it makes), every other product its own unit; no cost or value is printed.
Future<void> shareStockPdf(M db, String title, List<M> products, double Function(M p) qtyOf, {String? sub}) async {
  final co = str(firstSettings(db)?['name']).ifEmpty('Accounting');
  String stockTxt(M p) {
    final n = qtyOf(p);
    final (q, u) = stockShow(p, n);
    final pcs = isSqUnit(p['unit']) && n0(p['af']) > 0 ? ' (${numStr(r2(n / n0(p['af'])))} ${str(p['alt']).ifEmpty('Pcs')})' : '';
    return '${numStr(q)} $u$pcs';
  }

  final pcsTot = r2(sum(products.where((p) => !isSqUnit(p['unit'])), qtyOf));
  final sqTot = r2(sum(products.where((p) => isSqUnit(p['unit'])), qtyOf));
  await shareTablePdf('stock-$title', [
    co,
    'Stock: $title',
    [if (sub != null && sub.isNotEmpty) sub, 'As on ${fmtD(today())}', '${products.length} product${products.length == 1 ? '' : 's'}'].join(' · '),
  ], const ['S No', 'Product', 'Category', 'Stock', 'Selling price'], [
    for (var i = 0; i < products.length; i++)
      [
        '${i + 1}',
        str(products[i]['name']),
        catName(db, products[i]['cid'] ?? products[i]['categoryId']),
        stockTxt(products[i]),
        n0(products[i]['sell']) > 0 ? money(products[i]['sell']) : '',
      ]
  ], foot: [
    '',
    'Total',
    '',
    [if (products.any((p) => !isSqUnit(p['unit'])) || products.isEmpty) '${numStr(pcsTot)} pcs', if (products.any((p) => isSqUnit(p['unit']))) '${numStr(sqTot)} sq.ft'].join(' · '),
    ''
  ], right: const {3, 4});
}
