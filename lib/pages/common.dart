// Shared bits for the screens: page arguments, and "refetch when the key or the data version changes"
// (React's useEffect(..., [deps, dv]) with useDataVersion()).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/widgets.dart';
import '../app/ctl.dart';
import '../core/js.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

class PageArgs {
  final M? nav;
  const PageArgs({this.nav});
}

mixin Refetch<W extends StatefulWidget> on State<W> {
  final Map<String, String> _keys = {};

  /// runs [f] once for every new [key] (and again after any save anywhere in the app)
  void want(String slot, String key, Future<void> Function() f) {
    final k = '$key|${store.dataVersion}';
    if (_keys[slot] == k) return;
    _keys[slot] = k;
    scheduleMicrotask(() async {
      try {
        await f();
      } catch (_) {}
    });
  }

  /// current key still the same as when the request started? (drop stale answers)
  bool still(String slot, String key) => _keys[slot] == '$key|${store.dataVersion}';
  void setS(VoidCallback fn) {
    if (mounted) setState(fn);
  }
}

/// list response from the backend → {rows,total,page,pages,summary}
M listOf(dynamic d) {
  if (d is Map) return Map<String, dynamic>.from(d);
  final l = maps(d);
  return {'rows': l, 'total': l.length, 'page': 1, 'pages': 1};
}

/// equal-width card grid that wraps on narrow windows (.dash-row r4 / r5, .k-ins three)
class CardGrid extends StatelessWidget {
  final int cols;
  final List<Widget> children;
  final double gap;
  final double minW;
  /// same height for every card in a row (needs intrinsic sizes, so only for simple cards; forms and tables must not use it)
  final bool? equal;
  const CardGrid({super.key, required this.cols, required this.children, this.gap = 14, this.minW = 210, this.equal});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, cs) {
        final eq0 = equal ?? children.every((c) => c is Stat);
        final phone = isPhone(context);
        final g = phone ? 10.0 : this.gap;
        var n = cols;
        // phone: stat cards two to a row; other cards one per row
        final mw = phone && eq0 && children.every((c) => c is Stat) ? 150.0 : minW;
        while (n > 1 && (cs.maxWidth - g * (n - 1)) / n < mw) {
          n--;
        }
        final gap = g;
        final w = (cs.maxWidth - gap * (n - 1)) / n;
        final rows = <Widget>[];
        for (var i = 0; i < children.length; i += n) {
          final part = children.sublist(i, i + n > children.length ? children.length : i + n);
          final eq = equal ?? children.every((c) => c is Stat);
          final row = Row(crossAxisAlignment: eq ? CrossAxisAlignment.stretch : CrossAxisAlignment.start, children: [
            for (var j = 0; j < part.length; j++) ...[if (j > 0) SizedBox(width: gap), SizedBox(width: w, child: part[j])],
          ]);
          rows.add(eq ? IntrinsicHeight(child: row) : row);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < rows.length; i++) ...[if (i > 0) SizedBox(height: gap), rows[i]],
        ]);
      });
}

/// Export CSV (ui.jsx csv): written to the Downloads folder (desktop) or the app's documents folder (Android)
Future<void> csv(String name, List<dynamic> head, List<List<dynamic>> rows) async {
  String q(dynamic x) => '"${str(x).replaceAll('"', '""')}"';
  final text = '\uFEFF${[head, ...rows].map((r) => r.map(q).join(',')).join('\n')}';
  try {
    Directory? dir;
    if (Platform.isAndroid) {
      dir = await getExternalStorageDirectory();
    } else {
      dir = await getDownloadsDirectory();
    }
    dir ??= await getApplicationDocumentsDirectory();
    final stamp = DateTime.now().toIso8601String().substring(0, 19).replaceAll(':', '-');
    final f = File('${dir.path}${Platform.pathSeparator}${name}_$stamp.csv');
    await f.writeAsBytes(utf8.encode(text));
    Toasts.push('CSV saved: ${f.path}', 'ok');
  } catch (e) {
    notify('Could not save the CSV file: $e');
  }
}
