// Round 17: the product selection page of a challan / sale / quotation – the same cards, search and Category dropdown
// as Products & Stocks. Products come from the server 10 at a time; more load while scrolling. Tapping a product
// returns its id (the form adds it and this page closes).
import 'dart:async';
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/search.dart';
import '../app/ctl.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';

/// opens the page; [added] = products already on the document (marked "Added")
Future<String?> pickProductPage({bool stock = true, Set<String> added = const {}, String title = 'Select product'}) =>
    openModal<String>((ctx) => ProductPicker(stock: stock, added: added), title: title, page: phoneLayout, maxWidth: 640);

/// development only: the open picker (screenshots / tests)
ProductPickerState? devPicker;

class ProductPicker extends StatefulWidget {
  final bool stock;
  final Set<String> added;
  const ProductPicker({super.key, this.stock = true, this.added = const {}});
  @override
  State<ProductPicker> createState() => ProductPickerState();
}

class ProductPickerState extends State<ProductPicker> {
  static const pageSize = 10;
  M get db => store.db!;
  String q = '', cat = '';
  final rows = <M>[];
  int page = 0, pages = 1, total = 0, gen = 0, requests = 0;
  bool busy = false, offline = false;
  Timer? deb;
  ScrollPosition? pos;

  bool get hasMore => !offline && page < pages;

  @override
  void initState() {
    super.initState();
    devPicker = this;
    _load(reset: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // the page scrolls as a whole: follow that scroll to load the next 10 near the end
    final p = Scrollable.maybeOf(context)?.position;
    if (p != pos) {
      pos?.removeListener(_onScroll);
      pos = p;
      pos?.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    pos?.removeListener(_onScroll);
    deb?.cancel();
    if (devPicker == this) devPicker = null;
    super.dispose();
  }

  void _onScroll() {
    final p = pos;
    if (p != null && p.hasContentDimensions && p.pixels >= p.maxScrollExtent - 240) more();
  }

  void more() {
    if (!busy && hasMore) _load();
  }

  void pick(String id) => Navigator.of(context).pop(id);

  Future<void> _load({bool reset = false}) async {
    final g = reset ? ++gen : gen;
    if (reset) {
      rows.clear();
      page = 0;
      pages = 1;
      offline = false;
    }
    setState(() => busy = true);
    try {
      requests++;
      final r = listOf(await Api.report('products-stocks', {'page': page + 1, 'pageSize': pageSize, 'category': cat, 'search': q.trim()}));
      if (g != gen || !mounted) return;
      setState(() {
        rows.addAll(maps(r['rows']));
        page++;
        pages = n0(r['pages'] ?? 1).toInt().clamp(1, 1 << 30);
        total = n0(r['total'] ?? rows.length).toInt();
      });
    } catch (_) {
      if (g != gen || !mounted) return;
      // no server: the products the app already has
      final inCat = cat.isNotEmpty ? catAll(db, cat).map(str).toSet() : null;
      final all = smartFilter(productsOf(db).where((p) => inCat == null || inCat.contains(str(p['cid']))), q,
          (M p) => '${p['name']} ${p['code'] ?? ''} ${p['hsn'] ?? ''} ${catName(db, p['cid'])}');
      setState(() {
        offline = true;
        rows
          ..clear()
          ..addAll(all.take(100).map((p) => {...p, 'stock': stockQtyFast(db, p['id'])}));
        total = rows.length;
      });
    } finally {
      if (g == gen && mounted) {
        setState(() => busy = false);
        // the first 10 do not fill the screen yet: load the next ones straight away
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final p = pos;
          if (mounted && p != null && p.hasContentDimensions && p.maxScrollExtent <= 40) more();
        });
      }
    }
  }

  void _search(String v) {
    setState(() => q = v);
    deb?.cancel();
    deb = Timer(const Duration(milliseconds: 300), () => _load(reset: true));
  }

  @override
  Widget build(BuildContext context) {
    final cats = catTree(db).map((c) => [c['id'], catName(db, c['id'])]).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      SearchIn(v: q, c: _search, ph: 'Search product, size, HSN or category', maxWidth: 1000),
      const SizedBox(height: 8),
      LayoutBuilder(
        builder: (_, cons) => Select(
            v: cat,
            c: (v) {
              setState(() => cat = v);
              _load(reset: true);
            },
            o: cats,
            blank: 'All categories',
            width: cons.maxWidth),
      ),
      const SizedBox(height: 10),
      if (rows.isEmpty && busy)
        Tbl(loading: true, h: const ['Product'], rows: const [])
      else if (rows.isEmpty)
        Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Text('No products found', textAlign: TextAlign.center, style: ts(color: C.mu)))
      else
        for (final p in rows) _card(p),
      if (busy && rows.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: C.ac)),
            const SizedBox(width: 10),
            Text('Loading more products…', style: ts(size: Z.fsSm, color: C.mu)),
          ]),
        )
      else if (hasMore && rows.isNotEmpty)
        Center(child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: LinkBtn('Show more', onTap: more)))
      else if (rows.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(offline ? 'Showing the products saved on this device' : '${rows.length == 1 ? 'The only product' : 'All ${rows.length} products'} shown', textAlign: TextAlign.center, style: ts(size: Z.fsXs, color: C.mu)),
        ),
    ]);
  }

  Widget _card(M p) {
    final id = str(p['id']), n = n0(p['stock']), added = widget.added.contains(id);
    final (sq, u) = pieceQty(p, n);
    return PhoneCard(
      code: str(p['code']),
      title: Text(str(p['name'])),
      tag: added ? Tag('Added', icon: 'Check', fg: C.ok, bg: C.okBg, border: C.okBg) : null,
      amount: n0(p['sell']) > 0 ? money(p['sell']) : null,
      amountLbl: 'Price',
      amountColor: C.acTx,
      facts: [
        ('Stock', '${numStr(sq)} ${u.ifEmpty(str(p['unit']))}'),
        ('GST', '${numStr(n0(p['gst'] ?? 18))}%'),
      ],
      below: widget.stock && n <= 5 ? Text(n <= 0 ? 'Out of stock' : 'Low stock', style: ts(size: 12, w: FontWeight.w600, color: n <= 0 ? C.bad : C.warn)) : null,
      onTap: () {
        // a challan / sale cannot take a product that has no stock
        if (widget.stock && n <= 0 && !added) return notify('${p['name']} is out of stock');
        pick(id);
      },
    );
  }
}
