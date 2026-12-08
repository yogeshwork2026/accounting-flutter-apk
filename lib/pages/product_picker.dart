// Round 17: the product selection page of a challan / sale / quotation – the same cards, search and Category dropdown
// as Products & Stocks. Products come from the server 10 at a time; more load while scrolling. Tapping a product
// returns its id (the form adds it and this page closes).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/search.dart';
import '../app/ctl.dart';
import '../ui/theme.dart';
import '../ui/icons.dart';
import '../ui/widgets.dart';
import 'common.dart';

/// opens the page; [added] = products already on the document (marked "Added")
Future<String?> pickProductPage({bool stock = true, Set<String> added = const {}, String title = 'Select product'}) =>
    openModal<String>(
      (ctx) => ProductPicker(stock: stock, added: added),
      title: title,
      page: phoneLayout,
      maxWidth: 640,
    );

/// round 22: the products ticked on the selection page, in the order they were ticked, with their quantity
class PickSel extends ChangeNotifier {
  final qty = <String, double>{};
  final names = <String, String>{};
  bool has(String id) => qty.containsKey(id);
  double get totalQty => qty.values.fold(0.0, (a, b) => a + b);
  void toggle(String id, String name) {
    qty.containsKey(id) ? qty.remove(id) : qty[id] = 1;
    names[id] = name;
    notifyListeners();
  }

  /// round 27: untick these products at once
  void drop(Iterable<String> ids) {
    for (final id in ids) {
      qty.remove(id);
    }
    notifyListeners();
  }

  void set(String id, double q) {
    if (q <= 0) {
      qty.remove(id);
    } else {
      qty[id] = q;
    }
    notifyListeners();
  }
}

/// round 22: pick several products at once – tap to tick a product, change its quantity with − / + (or type it), then
/// "Add" at the bottom adds them all. Cancel and Add stay at the bottom while the list scrolls.
/// Returns (product id, quantity) for every ticked product, or null when cancelled.
/// round 24: [pre] = the products already on the form with their quantity – they open ticked with that quantity, so
/// + / − on this page keeps the form's quantity in step (un-ticking one takes it off the form)
Future<List<(String, double)>?> pickProductsPage({bool stock = true, Map<String, double> pre = const {}}) {
  final sel = PickSel()..qty.addAll(pre);
  // round 36: going back (back button, swipe, the X or Back) keeps what was ticked – the form gets the selection just as
  // with Done / Add. Nothing changes on the form when nothing was changed here.
  List<(String, double)>? kept(List<(String, double)>? r) {
    if (r != null) return r;
    final same = sel.qty.length == pre.length && sel.qty.entries.every((e) => pre[e.key] == e.value);
    return same ? null : [for (final e in sel.qty.entries) (e.key, e.value)];
  }

  return openModal<List<(String, double)>>(
    (ctx) => ProductPicker(stock: stock, sel: sel, pre: pre),
    title: 'Select products',
    page: phoneLayout,
    maxWidth: 640,
    foot: (ctx) => ListenableBuilder(
      listenable: sel,
      builder: (ctx, _) {
        final n = sel.qty.length;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (n > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '$n product${n == 1 ? '' : 's'} selected · Total qty ${numStr(sel.totalQty)}',
                  textAlign: TextAlign.center,
                  style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2),
                ),
              ),
            Row(
              children: [
                Expanded(child: Btn('Back', icon: 'ArrowLeft', full: true, height: 44, tip: 'Go back – the ticked products are kept', onTap: () => Navigator.of(ctx).pop())),
                const SizedBox(width: 10),
                Expanded(
                  child: Btn.primary(
                    pre.isNotEmpty
                        ? 'Done${n > 0 ? ' · $n product${n == 1 ? '' : 's'}' : ''}'
                        : (n == 0 ? 'Add' : 'Add $n product${n == 1 ? '' : 's'}'),
                    icon: pre.isNotEmpty ? 'Check' : 'Plus',
                    full: true,
                    height: 44,
                    onTap: n == 0 && pre.isEmpty
                        ? null
                        : () => Navigator.of(ctx).pop([for (final e in sel.qty.entries) (e.key, e.value)]),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    ),
  ).then(kept);
}

/// round 28: the one product of a line, on the "Change product" page – the line's product opens ticked; untick it and
/// tick another one (or tick another straight away), then "Replace"
class PickOne extends ChangeNotifier {
  final String current;
  String? id;
  final names = <String, String>{};
  PickOne(this.current, String name) : id = current {
    names[current] = name;
  }
  void toggle(String x, String name) {
    names[x] = name;
    id = id == x ? null : x;
    notifyListeners();
  }

  void clear() {
    id = null;
    notifyListeners();
  }
}

/// round 28: the pencil on a product line opens this page: the line's product is shown selected at the top; unselect it
/// and select a different product, then "Replace product". Returns the new product id, or null (cancelled / no change).
/// [added] = the other products already on the document (they cannot be picked twice).
Future<String?> pickReplacePage({bool stock = true, required String current, Set<String> added = const {}}) {
  final one = PickOne(current, str(prod(store.db!, current)['name']));
  return openModal<String>(
    (ctx) => ProductPicker(stock: stock, added: added, one: one),
    title: 'Change product',
    page: phoneLayout,
    maxWidth: 640,
    foot: (ctx) => ListenableBuilder(
      listenable: one,
      builder: (ctx, _) {
        final id = one.id, same = id == one.current;
        return Row(
          children: [
            Expanded(child: Btn('Cancel', full: true, height: 44, onTap: () => Navigator.of(ctx).pop())),
            const SizedBox(width: 10),
            Expanded(
              child: Btn.primary(
                id == null
                    ? 'Select a product'
                    : same
                    ? 'No change'
                    : 'Replace product',
                icon: 'Check',
                full: true,
                height: 44,
                onTap: id == null || same ? null : () => Navigator.of(ctx).pop(id),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// development only: the open picker (screenshots / tests)
ProductPickerState? devPicker;

class ProductPicker extends StatefulWidget {
  final bool stock;
  final Set<String> added;

  /// round 22: set = several products can be ticked (with − / + quantity); null = a tap returns one product
  final PickSel? sel;

  /// round 24: products already on the form (with their quantity) – shown ticked with an "On challan" tag
  final Map<String, double> pre;

  /// round 28: set = change the product of one line (single choice, the line's product opens ticked)
  final PickOne? one;
  const ProductPicker({super.key, this.stock = true, this.added = const {}, this.sel, this.pre = const {}, this.one});
  @override
  State<ProductPicker> createState() => ProductPickerState();
}

class ProductPickerState extends State<ProductPicker> {
  static const pageSize = 20; // round 36: 20 at a time (was 10)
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
    widget.sel?.addListener(_selChanged);
    widget.one?.addListener(_selChanged);
    _load(reset: true);
  }

  void _selChanged() => setState(() {});
  final _qc = <String, TextEditingController>{};
  TextEditingController _qtyCtl(String id) =>
      _qc.putIfAbsent(id, () => TextEditingController(text: numStr(widget.sel!.qty[id] ?? 1)));

  void devSetQ(String id, double q) => _setQ(id, q);

  /// − / + / tick: the new quantity, shown in the box too
  void _setQ(String id, double q) {
    widget.sel!.set(id, q);
    if (q > 0) _qtyCtl(id).text = numStr(q);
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
    widget.sel?.removeListener(_selChanged);
    widget.one?.removeListener(_selChanged);
    for (final c in _qc.values) {
      c.dispose();
    }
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

  // round 102 (desktop app): ↑ / ↓ choose a product, Enter ticks it (or picks it), Ctrl + Enter adds the ticked ones
  int kh = -1;
  final _hk = GlobalKey();
  void _kMove(int d) {
    if (rows.isEmpty) return;
    setState(() => kh = (kh + d).clamp(0, rows.length - 1));
    if (kh >= rows.length - 3) more();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _hk.currentContext;
      if (c != null) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 120), alignment: .4);
    });
  }

  // round 103: Enter takes the highlighted product and goes back to the form (its Qty) – the way Tally picks a stock
  // item. Several products: Shift + Enter (or Insert) ticks the highlighted one and stays; Ctrl + Enter adds all
  // ticked. Page Up / Page Down jump 5. Esc goes back (the ticked ones are kept).
  KeyEventResult _keys(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance, ctrl = hw.isControlPressed || hw.isMetaPressed;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowDown && !ctrl) {
      _kMove(1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp && !ctrl) {
      _kMove(-1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.pageDown && !ctrl) {
      _kMove(5);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.pageUp && !ctrl) {
      _kMove(-5);
      return KeyEventResult.handled;
    }
    final enter = k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter;
    if (e is KeyRepeatEvent && (enter || k == LogicalKeyboardKey.insert)) return KeyEventResult.handled;
    if (enter && ctrl && widget.sel != null) {
      final sel = widget.sel!;
      if (sel.qty.isEmpty && widget.pre.isEmpty) return KeyEventResult.handled;
      Navigator.of(context).pop([for (final x in sel.qty.entries) (x.key, x.value)]);
      return KeyEventResult.handled;
    }
    final tick = (enter && hw.isShiftPressed) || k == LogicalKeyboardKey.insert;
    if ((enter || tick) && !ctrl && rows.isEmpty) return KeyEventResult.handled;
    if ((enter || tick) && !ctrl && rows.isNotEmpty) {
      final r = rows[kh < 0 ? 0 : kh.clamp(0, rows.length - 1)];
      final id = str(r['id']), name = str(r['name']);
      if (kh < 0) setState(() => kh = 0);
      final sel = widget.sel, one = widget.one;
      if (sel != null) {
        if (tick) {
          _setQ(id, sel.has(id) ? 0 : 1);
          return KeyEventResult.handled;
        }
        // Enter: this product (ticked if it was not) and every other ticked one go on the form
        if (!sel.has(id)) {
          sel.names[id] = name;
          _setQ(id, 1);
        }
        Navigator.of(context).pop([for (final x in sel.qty.entries) (x.key, x.value)]);
      } else if (one != null) {
        if (widget.added.contains(id)) {
          notify('${name.ifEmpty('This product')} is already on the challan – change its Qty there');
        } else if (id == one.current) {
          Navigator.of(context).pop();
        } else {
          Navigator.of(context).pop(id);
        }
      } else {
        pick(id);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _load({bool reset = false}) async {
    final g = reset ? ++gen : gen;
    if (reset) {
      rows.clear();
      kh = -1;
      page = 0;
      pages = 1;
      offline = false;
    }
    setState(() => busy = true);
    try {
      requests++;
      final r = listOf(
        await Api.report('products-stocks', {
          'page': page + 1,
          'pageSize': pageSize,
          'category': cat,
          'search': q.trim(),
        }),
      );
      if (g != gen || !mounted) return;
      setState(() {
        rows.addAll(maps(r['rows']));
        if (desktopApp && reset && rows.isNotEmpty) kh = 0; // round 103: the first product is highlighted
        page++;
        pages = n0(r['pages'] ?? 1).toInt().clamp(1, 1 << 30);
        total = n0(r['total'] ?? rows.length).toInt();
      });
    } catch (_) {
      if (g != gen || !mounted) return;
      // no server: the products the app already has
      final inCat = cat.isNotEmpty ? catAll(db, cat).map(str).toSet() : null;
      final all = smartFilter(
        productsOf(db).where((p) => inCat == null || inCat.contains(str(p['cid']))),
        q,
        (M p) => '${p['name']} ${p['code'] ?? ''} ${p['hsn'] ?? ''} ${catName(db, p['cid'])}',
      );
      setState(() {
        offline = true;
        rows
          ..clear()
          ..addAll(all.take(100).map((p) => {...p, 'stock': stockQtyFast(db, p['id'])}));
        total = rows.length;
        if (desktopApp) kh = rows.isEmpty ? -1 : 0; // round 103: the first product is highlighted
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
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // round 30: the search box and the All categories dropdown are the same width and height, and bigger; the
        // dropdown opens a taller list and filters as you type in it
        LayoutBuilder(
          builder: (_, cons) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SearchIn(v: q, c: _search, ph: desktopApp ? 'Search product · ↑ ↓ choose · Enter add · Shift + Enter tick more · Esc back' : 'Search product, size, HSN or category', maxWidth: cons.maxWidth, autoFocus: desktopApp),
              const SizedBox(height: 10),
              Select(
                v: cat,
                c: (v) {
                  setState(() => cat = v);
                  _load(reset: true);
                },
                o: cats,
                blank: 'All categories',
                ph: 'All categories · type to search',
                width: cons.maxWidth,
                listH: 420,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (widget.sel != null && rows.isNotEmpty) _selBar(widget.sel!),
        if (widget.one != null) _oneBar(widget.one!),
        if (rows.isEmpty && busy)
          Tbl(loading: true, h: const ['Product'], rows: const [])
        else if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'No products found',
              textAlign: TextAlign.center,
              style: ts(color: C.mu),
            ),
          )
        else
          // round 36: drawn in blocks – a long list scrolls smoothly to the end
          LazyRows(
            count: rows.length,
            item: (_, i) => i == kh
                ? Container(
                    key: _hk,
                    decoration: BoxDecoration(border: Border.all(color: C.ac, width: 2), borderRadius: BorderRadius.circular(14)),
                    child: _card(rows[i]),
                  )
                : _card(rows[i]),
          ),
        if (busy && rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: C.ac)),
                const SizedBox(width: 10),
                Text(
                  'Loading more products…',
                  style: ts(size: Z.fsSm, color: C.mu),
                ),
              ],
            ),
          )
        else if (hasMore && rows.isNotEmpty)
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: LinkBtn('Show more', onTap: more),
            ),
          )
        else if (rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              offline
                  ? 'Showing the products saved on this device'
                  : '${rows.length == 1 ? 'The only product' : 'All ${rows.length} products'} shown',
              textAlign: TextAlign.center,
              style: ts(size: Z.fsXs, color: C.mu),
            ),
          ),
      ],
    );
    // round 102: keys for the desktop app only (the phone app is as before)
    return desktopApp ? Focus(canRequestFocus: false, skipTraversal: true, onKeyEvent: _keys, child: body) : body;
  }

  /// round 27: "Select all shown" ticks every product in the list (qty 1, ticked ones keep theirs); "Unselect all"
  /// clears the ticks
  Widget _selBar(PickSel sel) {
    final n = sel.qty.length;
    if (n == 0) return const SizedBox();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          // round 30: no "Select all" box any more – products are ticked one by one
          const Spacer(),
          if (n > 0)
            LinkBtn(
              'Unselect all ($n)',
              onTap: () {
                sel.drop(sel.qty.keys.toList());
              },
            ),
        ],
      ),
    );
  }

  Widget _card(M p) {
    final id = str(p['id']), n = n0(p['stock']), added = widget.added.contains(id);
    final (sq, u) = pieceQty(p, n);
    final sel = widget.sel;
    if (sel != null) return _multiCard(p, id, n, added, sq, u, sel);
    if (widget.one != null) return _oneCard(p, id, n, added, sq, u, widget.one!);
    return PhoneCard(
      code: str(p['code']),
      title: Text(str(p['name'])),
      tag: added ? Tag('Added', icon: 'Check', fg: C.ok, bg: C.okBg, border: C.okBg) : null,
      amount: n0(p['sell']) > 0 ? money(p['sell']) : null,
      amountLbl: 'Price',
      amountColor: C.acTx,
      facts: [('Stock', '${numStr(sq)} ${u.ifEmpty(str(p['unit']))}'), ('GST', '${numStr(n0(p['gst'] ?? 18))}%')],
      below: widget.stock && n <= 5
          ? Text(
              n <= 0 ? 'Out of stock' : 'Low stock',
              style: ts(size: 12, w: FontWeight.w600, color: n <= 0 ? C.bad : C.warn),
            )
          : null,
      onTap: () {
        // round 24: a product without stock can be picked too (the stock goes negative)
        pick(id);
      },
    );
  }

  /// round 22: a product card of the multi-select page – tap ticks it; a ticked card shows − qty + right on it
  Widget _multiCard(M p, String id, double n, bool added, double sq, String u, PickSel sel) {
    final on = sel.has(id);
    final bp = prod(db, id);
    final unit = (sqPcs(bp) ? str(bp['alt']) : str(bp['unit'])).ifEmpty(str(p['unit']));
    Widget step(String ic, String tip, VoidCallback f) => Material(
      color: C.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: C.ac.withValues(alpha: .5)),
      ),
      child: InkWell(mouseCursor: kClick, 
        borderRadius: BorderRadius.circular(8),
        onTap: f,
        child: SizedBox(
          width: 36,
          height: 34,
          child: Center(
            child: Tooltip(
              message: tip,
              child: Ic(ic, size: 16, color: C.acTx, stroke: 2.2),
            ),
          ),
        ),
      ),
    );
    final q = sel.qty[id] ?? 0;
    return PhoneCard(
      selected: on,
      code: str(p['code']),
      // round 27: a Select / Unselect box on every product – a tap on the card (or the box) ticks or unticks it
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1, right: 8),
            child: _TickBox(on: on),
          ),
          Expanded(child: Text(str(p['name']))),
        ],
      ),
      tag: on && widget.pre.containsKey(id)
          ? Tag('On challan', icon: 'Check', fg: C.ok, bg: C.okBg, border: C.okBg)
          : null,
      amount: n0(p['sell']) > 0 ? money(p['sell']) : null,
      amountLbl: 'Price',
      amountColor: C.acTx,
      facts: [('Stock', '${numStr(sq)} ${u.ifEmpty(str(p['unit']))}'), ('GST', '${numStr(n0(p['gst'] ?? 18))}%')],
      below: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.stock && n <= 5)
            Text(
              n <= 0 ? 'Out of stock' : 'Low stock',
              style: ts(size: 12, w: FontWeight.w600, color: n <= 0 ? C.bad : C.warn),
            ),
          if (on)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 2),
              child: Row(
                children: [
                  Text(
                    'Qty',
                    style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2),
                  ),
                  const SizedBox(width: 10),
                  step('Minus', q <= 1 ? 'Remove' : 'Less', () => _setQ(id, q <= 1 ? 0 : q - 1)),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 64,
                    height: 34,
                    child: TextField(
                      controller: _qtyCtl(id),
                      textAlign: TextAlign.center,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: ts(w: FontWeight.w700),
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(vertical: 8),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: C.bdIn),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: C.bdIn),
                        ),
                      ),
                      onChanged: (v) {
                        final x = double.tryParse(v.trim());
                        if (x != null && x > 0)
                          sel.set(id, x); // a blank box keeps the last quantity until a number is typed
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  step('Plus', 'More', () => _setQ(id, q + 1)),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      unit,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ts(size: Z.fsSm, color: C.mu),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
      // round 27: a tap toggles – ticks a product (qty 1) or unticks it; − and + change the quantity
      onTap: () => _setQ(id, on ? 0 : 1),
    );
  }
}

/// round 28: the "Selected product" box on top of the Change product page – the ticked product (tap to unselect it)
extension _OneBar on ProductPickerState {
  Widget _oneBar(PickOne one) {
    final id = one.id, d = store.db!;
    final p = id == null ? const <String, dynamic>{} : prod(d, id);
    final name = id == null ? '' : str(p['name']).ifEmpty(one.names[id] ?? '');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: BoxDecoration(
        color: id == null ? C.mutedBg : C.acSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: id == null ? C.bd : C.ac.withValues(alpha: .6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Selected product',
            style: ts(size: Z.fsXs, w: FontWeight.w600, color: C.mu),
          ),
          const SizedBox(height: 6),
          if (id == null)
            Text(
              'None · tap a product below to select it',
              style: ts(size: Z.fsSm, color: C.mu),
            )
          else
            InkWell(mouseCursor: kClick, 
              borderRadius: BorderRadius.circular(8),
              onTap: one.clear,
              child: Row(
                children: [
                  const _TickBox(on: true),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: ts(w: FontWeight.w700),
                        ),
                        Text(
                          [if (id == one.current) 'On this line now', str(p['code']), catName(d, p['cid'])].where((x) => x.isNotEmpty).join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ts(size: 11, color: C.mu),
                        ),
                      ],
                    ),
                  ),
                  LinkBtn('Unselect', onTap: one.clear),
                ],
              ),
            ),
          if (id == one.current)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Unselect it, then select the product you want instead',
                style: ts(size: Z.fsXs, color: C.mu),
              ),
            ),
        ],
      ),
    );
  }

  /// a product card of the Change product page – one tick at a time; products already on the document can't be picked
  Widget _oneCard(M p, String id, double n, bool added, double sq, String u, PickOne one) {
    final on = one.id == id;
    return PhoneCard(
      selected: on,
      code: str(p['code']),
      title: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1, right: 8),
            child: _TickBox(on: on),
          ),
          Expanded(child: Text(str(p['name']))),
        ],
      ),
      tag: added
          ? Tag('On challan', icon: 'Check', fg: C.ok, bg: C.okBg, border: C.okBg)
          : id == one.current
          ? Tag('This line', icon: 'Package', fg: C.acTx, bg: C.acSoft, border: C.acSoft)
          : null,
      amount: n0(p['sell']) > 0 ? money(p['sell']) : null,
      amountLbl: 'Price',
      amountColor: C.acTx,
      facts: [('Stock', '${numStr(sq)} ${u.ifEmpty(str(p['unit']))}'), ('GST', '${numStr(n0(p['gst'] ?? 18))}%')],
      below: widget.stock && n <= 5
          ? Text(
              n <= 0 ? 'Out of stock' : 'Low stock',
              style: ts(size: 12, w: FontWeight.w600, color: n <= 0 ? C.bad : C.warn),
            )
          : null,
      onTap: () {
        if (added) return notify('${str(p['name']).ifEmpty('This product')} is already on the challan – change its Qty there');
        one.toggle(id, str(p['name']));
      },
    );
  }
}

/// round 27: the select box on the product cards (ticked / empty / part-ticked)
class _TickBox extends StatelessWidget {
  final bool on, part;
  const _TickBox({required this.on, this.part = false});
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 120),
    width: 20,
    height: 20,
    decoration: BoxDecoration(
      color: on || part ? C.ac : C.card,
      borderRadius: BorderRadius.circular(5),
      border: Border.all(color: on || part ? C.ac : C.bdIn, width: 1.6),
    ),
    child: on
        ? const Center(child: Ic('Check', size: 14, color: Colors.white, stroke: 3))
        : part
        ? const Center(child: Ic('Minus', size: 14, color: Colors.white, stroke: 3))
        : null,
  );
}
