// Round 142: a list keeps its place.
// When the rows of a list change – a refresh after a change anywhere (the 30-second check, the live connection, pull
// to refresh), an approval that takes a row out, a new row added at the top – the row the user is looking at stays at
// the same place on the screen. Before, the page could go back to the top, or every row moved down / up by one.
//  • [KeepPlace] wraps a list; [RowMark] marks one row of it with the row's id (a challan id, a ledger line …).
//  • Each time the list gets other rows, the rows on the screen are noted first (from top to bottom, with where they
//    were); once the new rows are drawn, the page is scrolled so that the first of those rows that is still in the list
//    is exactly where it was. A row taken out (approved, deleted) → the next one stays in its place.
//  • While a list shows its loader (no rows for a moment), the place is kept and put back when the rows come.
//  • A new tab / filter ([KeepPlace.view] changes) is a new list: nothing is put back.
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';

class KeepPlace extends StatefulWidget {
  /// the tab / filters of the list: the place is put back only within the same view
  final String view;

  /// the ids of the rows, in the order shown
  final List<String> ids;
  final Widget child;
  const KeepPlace({super.key, required this.view, required this.ids, required this.child});

  /// for the tests: how many times a place was put back
  static int restored = 0;

  @override
  State<KeepPlace> createState() => KeepPlaceState();
}

class _Seen {
  final String id;
  final double dy; // the top of the row, from the top of the screen
  const _Seen(this.id, this.dy);
}

class KeepPlaceState extends State<KeepPlace> {
  final _marks = <RowMarkState>{};
  List<_Seen>? _seen;
  double _px = 0; // the scroll position when the rows were noted
  String _seenView = '';
  int _gen = 0;

  void _add(RowMarkState m) => _marks.add(m);
  void _remove(RowMarkState m) => _marks.remove(m);

  ScrollPosition? get _pos {
    final s = Scrollable.maybeOf(context, axis: Axis.vertical);
    final p = s?.position;
    return p != null && p.hasPixels && p.hasContentDimensions ? p : null;
  }

  static double? _top(BuildContext? c) {
    final r = c?.findRenderObject();
    if (r is! RenderBox || !r.attached || !r.hasSize) return null;
    return r.localToGlobal(Offset.zero).dy;
  }

  /// the rows on the screen now, from the top (the old rows: their places are still from the last frame)
  List<_Seen> _onScreen() {
    final h = MediaQuery.maybeSizeOf(context)?.height ?? 2000;
    final l = <_Seen>[];
    final ids = <String>{};
    for (final m in _marks) {
      if (!m.mounted) continue;
      final y = _top(m.context);
      final r = m.context.findRenderObject() as RenderBox?;
      if (y == null || r == null) continue;
      if (y + r.size.height <= 0 || y >= h) continue;
      l.add(_Seen(m.widget.id, y));
    }
    l.sort((a, b) => a.dy.compareTo(b.dy));
    // a row id shown twice (a ledger voucher's lines): its first line
    return [for (final x in l) if (ids.add(x.id)) x].take(12).toList();
  }

  @override
  void didUpdateWidget(KeepPlace old) {
    super.didUpdateWidget(old);
    if (listEquals(old.ids, widget.ids) && old.view == widget.view) return;
    final p = _pos;
    // a scroll that is moving (a fling, a drag) is the user's: it is not changed
    if (p == null || p.isScrollingNotifier.value) {
      _seen = null;
      return;
    }
    if (old.ids.isNotEmpty) {
      final s = _onScreen();
      if (s.isNotEmpty && p.pixels > 0.5) {
        _seen = s;
        _px = p.pixels;
        _seenView = old.view;
      } else if (old.view == widget.view) {
        _seen = null; // at the top: the top stays the top
        return;
      }
    }
    if (_seen == null || widget.view != _seenView) {
      _seen = null;
      return;
    }
    if (widget.ids.isEmpty) return; // the loader: put back when the rows come
    final my = ++_gen;
    WidgetsBinding.instance.addPostFrameCallback((_) => _restore(my, 0));
  }

  void _restore(int my, int tries) {
    if (!mounted || my != _gen) return;
    final seen = _seen, p = _pos;
    if (seen == null || p == null) return;
    final ids = widget.ids.toSet();
    for (final s in seen) {
      if (!ids.contains(s.id)) continue; // taken out: the next one keeps its place
      double? y;
      for (final m in _marks) {
        if (!m.mounted || m.widget.id != s.id) continue;
        final t = _top(m.context);
        if (t != null && (y == null || t < y)) y = t;
      }
      if (y == null) {
        // not drawn (a block of rows off the screen): back to where the page was, then measure again
        if (tries < 2) {
          _jump(p, _px);
          WidgetsBinding.instance.addPostFrameCallback((_) => _restore(my, tries + 1));
          return;
        }
        continue;
      }
      _jump(p, p.pixels + (y - s.dy));
      _seen = null;
      return;
    }
    // none of those rows is in the list any more: the page stays where it was
    _jump(p, _px);
    _seen = null;
  }

  void _jump(ScrollPosition p, double to) {
    final y = to.clamp(p.minScrollExtent, p.maxScrollExtent);
    if ((p.pixels - y).abs() <= .5) return;
    KeepPlace.restored++;
    p.jumpTo(y);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// one row of a [KeepPlace] list
class RowMark extends StatefulWidget {
  final String id;
  final Widget child;
  const RowMark({super.key, required this.id, required this.child});
  @override
  State<RowMark> createState() => RowMarkState();
}

class RowMarkState extends State<RowMark> {
  KeepPlaceState? _k;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final k = context.findAncestorStateOfType<KeepPlaceState>();
    if (identical(k, _k)) return;
    _k?._remove(this);
    _k = k;
    _k?._add(this);
  }

  @override
  void dispose() {
    _k?._remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
