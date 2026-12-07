// Round 102 (Windows / Linux / Mac desktop app only): the keyboard layer of the entry forms – General Entry,
// Receipt, Payment, Challan and Purchase. Inside an [EntryKeys] form:
//  • the first input gets the cursor when the form opens;
//  • Enter / Tab go to the next input, Shift + Enter / Shift + Tab to the one before (in screen order);
//  • Enter on the last input asks "Accept? Yes / No" like Tally (Y or Enter saves, N or Esc stays);
//  • Ctrl + Enter or Ctrl + S saves, Alt + N adds a line where the form has lines;
//  • a dropdown opens by itself when it gets the cursor, and the date box takes a typed date.
// On the phone app (Android APK) [EntryKeys] only returns its child, so nothing changes there.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

class EntryKeys extends StatefulWidget {
  final Widget child;
  final void Function()? onSave, onAdd;
  /// the question asked on the last input; '' saves without asking
  final String accept;
  final bool autoFocus;
  const EntryKeys({super.key, required this.child, this.onSave, this.onAdd, this.accept = 'Accept?', this.autoFocus = true});

  /// the form this input is in – null on the phone app or outside an entry form
  static EntryKeysState? of(BuildContext c) => desktopApp ? c.dependOnInheritedWidgetOfExactType<_EntryScope>()?.s : null;
  static EntryKeysState? maybe(BuildContext c) => desktopApp ? c.getInheritedWidgetOfExactType<_EntryScope>()?.s : null;

  @override
  State<EntryKeys> createState() => EntryKeysState();
}

class _EntryScope extends InheritedWidget {
  final EntryKeysState s;
  const _EntryScope({required this.s, required super.child});
  @override
  bool updateShouldNotify(_EntryScope old) => old.s != s;
}

class EntryKeysState extends State<EntryKeys> {
  final _nodes = <FocusNode>{};
  bool _asking = false;
  /// a node that wants the cursor next (e.g. the Amount of a line just added from the search)
  FocusNode? _want;

  void register(FocusNode n) => _nodes.add(n);
  void unregister(FocusNode n) => _nodes.remove(n);

  /// the inputs that can take the cursor now, in reading order (top to bottom, then left to right)
  List<FocusNode> get order {
    final l = <(Rect, FocusNode)>[];
    for (final n in _nodes) {
      final c = n.context;
      if (c == null || !c.mounted || !n.canRequestFocus || n.skipTraversal) continue;
      final r = c.findRenderObject();
      if (r is! RenderBox || !r.attached || !r.hasSize || r.size.isEmpty) continue;
      l.add((r.localToGlobal(Offset.zero) & r.size, n));
    }
    l.sort((a, b) {
      final dy = a.$1.center.dy - b.$1.center.dy;
      if (dy.abs() > 14) return dy.sign.toInt();
      return a.$1.left.compareTo(b.$1.left);
    });
    return [for (final x in l) x.$2];
  }

  FocusNode? _cur(List<FocusNode> o) {
    final p = FocusManager.instance.primaryFocus;
    if (p == null) return null;
    for (final n in o) {
      if (n == p || p.ancestors.contains(n)) return n;
    }
    return null;
  }

  /// moves on from [from] (or the input that has the cursor). [enter]: on the last input, ask "Accept?".
  /// Returns false when there is nothing to move to (the caller may then do its own thing).
  bool next({FocusNode? from, bool back = false, bool enter = false}) {
    final o = order;
    if (o.isEmpty) return false;
    final c = from != null && o.contains(from) ? from : _cur(o);
    final i = c == null ? -1 : o.indexOf(c);
    if (!back && i == o.length - 1) {
      if (enter && widget.onSave != null) {
        ask();
        return true;
      }
      return false; // Tab on the last input → the buttons
    }
    if (back && i <= 0) return i == 0;
    final t = o[i < 0 ? 0 : i + (back ? -1 : 1)];
    t.requestFocus();
    return true;
  }

  void focusFirst() {
    final o = order;
    if (o.isNotEmpty) o.first.requestFocus();
  }

  /// the inputs there are now (see [focusNewSince])
  Set<FocusNode> snap() => {..._nodes};

  /// after lines were added: the cursor goes to the first input that was not there before (e.g. the new line's Qty)
  void focusNewSince(Set<FocusNode> before) {
    void go() {
      if (!mounted) return;
      final n = order.where((x) => !before.contains(x)).firstOrNull;
      n?.requestFocus();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => WidgetsBinding.instance.addPostFrameCallback((_) => go()));
  }

  /// the first input inside [area] (e.g. a line of the challan) gets the cursor
  void focusInside(BuildContext area) {
    final ab = area.findRenderObject();
    if (ab is! RenderBox || !ab.attached) return;
    final ar = ab.localToGlobal(Offset.zero) & ab.size;
    for (final n in order) {
      final r = n.context?.findRenderObject();
      if (r is RenderBox && ar.contains((r.localToGlobal(Offset.zero) & r.size).center)) {
        n.requestFocus();
        return;
      }
    }
  }

  /// the next input to get the cursor once it is built
  void want(FocusNode n) {
    _want = n;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_want == n && n.context != null) n.requestFocus();
      _want = null;
    });
  }

  Future<void> ask() async {
    if (_asking || widget.onSave == null) return;
    if (widget.accept.isEmpty) return widget.onSave!();
    _asking = true;
    final back = FocusManager.instance.primaryFocus;
    final yes = await showDialog<bool>(context: context, builder: (c) => AcceptBox(q: widget.accept));
    _asking = false;
    if (!mounted) return;
    if (yes == true) {
      widget.onSave!();
    } else if (back != null && back.context != null) {
      back.requestFocus();
    }
  }

  @override
  void initState() {
    super.initState();
    if (!desktopApp || !widget.autoFocus) return;
    // after the page is laid out (and once more after the opening animation) the first input gets the cursor,
    // unless an input of the form already has it
    void go() {
      if (!mounted) return;
      if (_cur(order) == null) focusFirst();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => WidgetsBinding.instance.addPostFrameCallback((_) => go()));
    Future.delayed(const Duration(milliseconds: 320), go);
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    final ctrl = hw.isControlPressed || hw.isMetaPressed;
    final k = e.logicalKey;
    final enterKey = k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter;
    if (ctrl && enterKey && widget.onSave != null) {
      widget.onSave!();
      return KeyEventResult.handled;
    }
    if (ctrl && k == LogicalKeyboardKey.keyS && widget.onSave != null) {
      widget.onSave!();
      return KeyEventResult.handled;
    }
    if (hw.isAltPressed && !ctrl && k == LogicalKeyboardKey.keyN && widget.onAdd != null) {
      widget.onAdd!();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.tab && !ctrl && !hw.isAltPressed) {
      // Tab / Shift + Tab go through the inputs only (the line's delete buttons and icons are skipped)
      final o = order;
      if (_cur(o) != null && next(back: hw.isShiftPressed)) return KeyEventResult.handled;
      return KeyEventResult.ignored;
    }
    if (enterKey && hw.isShiftPressed && !ctrl) {
      if (_cur(order) != null && next(back: true)) return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    if (!desktopApp) return widget.child;
    return _EntryScope(
      s: this,
      child: Focus(canRequestFocus: false, skipTraversal: true, onKeyEvent: _key, child: widget.child),
    );
  }
}

/// Tally's "Accept? Yes / No": Y or Enter → yes, N or Esc → no
class AcceptBox extends StatelessWidget {
  final String q;
  const AcceptBox({super.key, this.q = 'Accept?'});
  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: (_, e) {
      if (e is! KeyDownEvent) return KeyEventResult.ignored;
      final k = e.logicalKey;
      if (k == LogicalKeyboardKey.keyY || k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
        Navigator.of(context).pop(true);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.keyN || k == LogicalKeyboardKey.escape) {
        Navigator.of(context).pop(false);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: AlertDialog(
      backgroundColor: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      contentPadding: const EdgeInsets.fromLTRB(22, 20, 22, 8),
      content: Text(q, style: ts(size: 16, w: FontWeight.w700)),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: Text('No  (N)', style: ts(color: C.tx2))),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: C.ac),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text('Yes  (Y / Enter)', style: ts(color: Colors.white, w: FontWeight.w600)),
        ),
      ],
    ),
  );
}

/// typed date on the desktop: "5" → the 5th of this month, "5/3" or "5-3" → 5 March this year, "5/3/26",
/// "05032026", "050326" → 5 March 2026. Returns yyyy-mm-dd or null.
String? typedDate(String s, {DateTime? now}) {
  now ??= DateTime.now();
  final t = s.trim();
  if (t.isEmpty) return null;
  int? d, m, y;
  final parts = t.split(RegExp(r'[\/\-\.\s]+')).where((x) => x.isNotEmpty).toList();
  if (parts.length == 1 && RegExp(r'^\d+$').hasMatch(t)) {
    if (t.length <= 2) {
      d = int.parse(t);
    } else if (t.length == 4) {
      d = int.parse(t.substring(0, 2));
      m = int.parse(t.substring(2, 4));
    } else if (t.length == 6) {
      d = int.parse(t.substring(0, 2));
      m = int.parse(t.substring(2, 4));
      y = int.parse(t.substring(4, 6));
    } else if (t.length == 8) {
      d = int.parse(t.substring(0, 2));
      m = int.parse(t.substring(2, 4));
      y = int.parse(t.substring(4, 8));
    } else {
      return null;
    }
  } else {
    if (parts.length > 3 || parts.any((x) => !RegExp(r'^\d+$').hasMatch(x))) return null;
    d = int.parse(parts[0]);
    if (parts.length > 1) m = int.parse(parts[1]);
    if (parts.length > 2) y = int.parse(parts[2]);
  }
  m ??= now.month;
  y ??= now.year;
  if (y < 100) y += 2000;
  if (m < 1 || m > 12 || d < 1) return null;
  final last = DateTime(y, m + 1, 0).day;
  if (d > last) return null;
  String p2(int x) => x.toString().padLeft(2, '0');
  return '$y-${p2(m)}-${p2(d)}';
}

/// an input of an [EntryKeys] form: its focus node is listed with the form, so Enter / Tab can reach it in order
mixin EntryNode<W extends StatefulWidget> on State<W> {
  FocusNode get entryFocus;
  EntryKeysState? entry;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = EntryKeys.of(context);
    if (!identical(s, entry)) {
      entry?.unregister(entryFocus);
      entry = s;
      s?.register(entryFocus);
    }
  }

  @override
  void dispose() {
    entry?.unregister(entryFocus);
    super.dispose();
  }

  /// Enter: the next input of the form (or Accept? on the last one); outside a form the usual next focus
  void entryEnter() {
    if (entry != null && entry!.next(from: entryFocus, enter: true)) return;
    FocusScope.of(context).nextFocus();
  }
}

/// round 102: a row of choices (Seg, the challan's Tax / STP cards) that the keyboard can reach in an entry form:
/// ← / → or Space change the choice, Enter goes on. Outside a desktop entry form it is just [child].
class KeyChoice extends StatefulWidget {
  final String v;
  final List<String> opts;
  final void Function(String) c;
  final Widget child;
  const KeyChoice({super.key, required this.v, required this.opts, required this.c, required this.child});
  @override
  State<KeyChoice> createState() => _KeyChoiceState();
}

class _KeyChoiceState extends State<KeyChoice> with EntryNode<KeyChoice> {
  final focus = FocusNode();
  @override
  FocusNode get entryFocus => focus;
  @override
  void initState() {
    super.initState();
    focus.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  void _step(int d) {
    final o = widget.opts;
    if (o.isEmpty) return;
    final i = o.indexOf(widget.v);
    widget.c(o[((i < 0 ? 0 : i) + d) % o.length]);
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isMetaPressed || hw.isAltPressed) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.space) {
      _step(1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowUp) {
      _step(-1);
      return KeyEventResult.handled;
    }
    if ((k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) && !hw.isShiftPressed) {
      entryEnter();
      return KeyEventResult.handled;
    }
    // the first letter of a choice picks it (G → GST, S → STP, B → Bank …)
    final ch = e.character?.toUpperCase();
    if (ch != null && ch.length == 1 && RegExp(r'[A-Z]').hasMatch(ch)) {
      final m = widget.opts.where((x) => x.toUpperCase().startsWith(ch)).toList();
      if (m.isNotEmpty) {
        final i = m.indexOf(widget.v);
        widget.c(m[(i + 1) % m.length]);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    if (entry == null || widget.opts.length < 2) return widget.child;
    final on = focus.hasFocus;
    return Focus(
      focusNode: focus,
      onKeyEvent: _key,
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          border: Border.all(color: on ? C.ac : Colors.transparent, width: 1.5),
          borderRadius: BorderRadius.circular(11),
        ),
        child: widget.child,
      ),
    );
  }
}
