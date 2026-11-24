// Round 45: Ledger and Party Ledger – the latest 10 entries first; scrolling loads the 10 before them.
// Round 46: the latest entry is at the TOP (newest first, by date and time); scrolling DOWN loads the next 10 older
// entries under them.
//
// Why: the old pages asked for page numbers counted from the oldest entry. An entry added or back-dated elsewhere
// shifted every page by one, so the next page repeated a row (duplicate) and tapping Closing then scrolling skipped
// the pages in between (missing rows). Now the app asks for "the 10 entries before entry X" (GET /reports/ledger
// ?tail=1 / ?before=<id>): the place never shifts, rows are kept once by their key, and nothing is skipped.
// The running balance of every row is still worked out by the server over the whole ledger.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../core/api.dart';
import '../core/js.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

const LEDGER_STEP = 10;

/// the rows of one ledger loaded so far (oldest first, the latest at the end)
class TailRows {
  List<M> rows = [];
  M meta = {}; // opening, closing, debit, credit, partyBalances, name …
  bool hasMore = false, busy = false, loaded = false;
  String? cursor;
  int total = 0;
  String key = ''; // the filter these rows belong to

  /// round 66 (desktop app): page numbers counted from the latest entry (page 1 = the latest rows)
  int page = 1, pages = 1;
  int? _start;

  /// how many entries come before the first row shown (for the S No column)
  int get before => _start ?? (total - rows.length).clamp(0, 1 << 30);

  static String rowKey(M r) => '${r['id']}|${r['side'] ?? ''}|${r['debit']}|${r['credit']}';

  void _take(M r) {
    meta = Map<String, dynamic>.from(r)..remove('rows');
    total = n0(r['total']).toInt();
    hasMore = r['hasMore'] == true;
    cursor = r['cursor'] == null ? null : str(r['cursor']);
    _start = r['start'] == null ? null : n0(r['start']).toInt();
  }

  /// round 66 (desktop app): one page of [size] entries, page 1 holding the latest. The rows of the page replace the
  /// ones shown (nothing is added under them).
  Future<void> gotoPage(M params, int p, int size, {required String forKey}) async {
    busy = true;
    try {
      final r = await Api.report('ledger', {...params, 'tail': 1, 'page': math.max(1, p), 'pageSize': size, '_fix': 1});
      if (r is! Map || forKey != key) return;
      final m = Map<String, dynamic>.from(r);
      final seen = <String>{};
      rows = [for (final x in maps(m['rows'])) if (seen.add(rowKey(x))) x];
      _take(m);
      if (m['pages'] != null) {
        pages = math.max(1, n0(m['pages']).toInt());
        page = n0(m['page']).toInt().clamp(1, pages);
      } else {
        // an older server has no page numbers: it sends the latest rows only
        pages = 1;
        page = 1;
      }
      loaded = true;
    } finally {
      busy = false;
    }
  }

  /// the latest [n] entries (first load, a new filter, or again after a change – then as many as were shown)
  Future<void> latest(M params, {dynamic n, required String forKey}) async {
    busy = true;
    try {
      final r = await Api.report('ledger', {...params, 'tail': 1, 'pageSize': n ?? LEDGER_STEP});
      if (r is! Map || forKey != key) return;
      final m = Map<String, dynamic>.from(r);
      final seen = <String>{};
      rows = [for (final x in maps(m['rows'])) if (seen.add(rowKey(x))) x];
      _take(m);
      _start = null;
      loaded = true;
    } finally {
      busy = false;
    }
  }

  /// the [LEDGER_STEP] entries before the first one shown; false when nothing was added
  Future<bool> older(M params, {required String forKey}) async {
    if (!hasMore || busy || cursor == null) return false;
    busy = true;
    try {
      final r = await Api.report('ledger', {...params, 'before': cursor, 'pageSize': LEDGER_STEP});
      if (r is! Map || forKey != key) return false;
      final m = Map<String, dynamic>.from(r);
      if (m['reset'] == true) {
        // the first row shown was deleted meanwhile: load the latest again, as many as were shown plus 10
        busy = false;
        await latest(params, n: rows.length + LEDGER_STEP, forKey: forKey);
        return true;
      }
      final have = {for (final x in rows) rowKey(x)};
      final add = [for (final x in maps(m['rows'])) if (have.add(rowKey(x))) x];
      rows = [...add, ...rows];
      _take(m);
      return add.isNotEmpty;
    } finally {
      busy = false;
    }
  }
}

/// round 46: sits UNDER the rows (the latest entry is at the top, older ones below it): "Load next 10 older ↓" (or
/// "Start of the ledger"). While the person scrolls down and this comes on screen, the older rows load by themselves
/// and are added under the ones already shown.
class OlderLoader extends StatefulWidget {
  final TailRows t;
  final Future<void> Function() onOlder;
  final String startText;
  const OlderLoader({super.key, required this.t, required this.onOlder, this.startText = 'Start of the ledger'});
  @override
  State<OlderLoader> createState() => _OlderLoaderState();
}

class _OlderLoaderState extends State<OlderLoader> {
  ScrollPosition? pos;
  int _fill = 0; // loads made only to fill a screen that cannot scroll yet (at most 3 in a row)

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = Scrollable.maybeOf(context)?.position;
    if (p != pos) {
      pos?.removeListener(_check);
      pos = p;
      pos?.addListener(_check);
    }
  }

  bool get _visible {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return false;
    final y = box.localToGlobal(Offset.zero).dy;
    return y > -box.size.height && y < MediaQuery.sizeOf(context).height;
  }

  void _check() {
    final p = pos;
    if (!mounted || p == null || !widget.t.hasMore || widget.t.busy) return;
    if (p.userScrollDirection != ScrollDirection.reverse) return; // only while scrolling down
    _fill = 0;
    if (_visible) _load();
  }

  /// the rows do not fill the screen (nothing to scroll): load the next older ones by themselves
  void _fillScreen() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final p = pos;
      if (!mounted || p == null || !p.hasContentDimensions || !widget.t.loaded || !widget.t.hasMore || widget.t.busy) return;
      if (p.maxScrollExtent > 0 || _fill >= 3 || !_visible) return;
      _fill++;
      _load();
    });
  }

  Future<void> _load() async {
    if (widget.t.busy || !widget.t.hasMore) return;
    setState(() {});
    await widget.onOlder();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    pos?.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.t;
    if (!t.loaded || t.rows.isEmpty) return const SizedBox();
    if (t.hasMore && !t.busy) _fillScreen();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: t.busy
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: C.ac)),
                const SizedBox(width: 10),
                Text('Loading older entries…', style: ts(size: 12.5, color: C.mu)),
              ])
            : t.hasMore
            ? Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
                Text('Showing the latest ${t.rows.length} of ${t.total}', style: ts(size: 12, color: C.mu)),
                LinkBtn('Load next $LEDGER_STEP older ↓', onTap: () {
                  _fill = 0;
                  _load();
                }),
              ])
            : Text(t.total == 1 ? '1 entry' : '${widget.startText} · all ${t.total} entries shown', style: ts(size: 12, color: C.mu)),
      ),
    );
  }
}

/// round 46: the rows of a ledger with the latest at the top. A voucher's continuation lines (the Cr lines under a
/// Dr line in "All accounts") stay under their own first line. Returns (row, its place counted from the oldest
/// entry loaded, starting at 0) pairs; the S No of an entry is `before + place + 1`.
List<(M, int)> latestFirst(List<M> rows, {bool groups = false}) {
  if (!groups) return [for (var i = rows.length - 1; i >= 0; i--) (rows[i], i)];
  final g = <List<M>>[];
  for (final r in rows) {
    if (truthy(r['cont']) && g.isNotEmpty) {
      g.last.add(r);
    } else {
      g.add([r]);
    }
  }
  return [
    for (var i = g.length - 1; i >= 0; i--)
      for (final r in g[i]) (r, i),
  ];
}

/// round 66 (desktop app): page numbers under a ledger (‹ Previous · 1 2 3 … · Next › and "Show N"); page 1 holds the
/// latest entries, the last page the oldest ones and the opening balance
class TailPager extends StatelessWidget {
  final TailRows t;
  final void Function(int) onPage;
  const TailPager({super.key, required this.t, required this.onPage});
  @override
  Widget build(BuildContext context) {
    if (!t.loaded || t.total == 0) return const SizedBox();
    return Pager(page: t.page, pages: t.pages, total: t.total, onPage: onPage);
  }
}
