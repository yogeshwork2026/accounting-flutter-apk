// Round 138 (desktop app): keyboard navigation over a set of cards (the Dashboard).
//  • [KeyNavScope] holds the cards of one page; [KeyCell] is one card.
//  • ← → ↑ ↓ move to the nearest card in that direction (by where the cards are on screen, so any grid works).
//  • Tab / Shift + Tab: the next / previous card in reading order (left to right, top to bottom).
//  • Enter (or Space) opens the card – the same as a click.
//  • [KeyNavScope.initial] gets the focus once when it first shows, unless the user is already typing somewhere.
// On the phone app the cards are returned as they are.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

class KeyNavScope extends StatefulWidget {
  final Widget child;
  /// the id of the card that gets the focus when the page opens
  final String? initial;
  /// round 150: quick keys – the words that pick a card (card id → words, first match wins in this order). Typing the
  /// start of a word (C, O, G, God, Pending …) puts the cursor on that card; Enter opens it.
  final List<(String, List<String>)>? quick;
  const KeyNavScope({super.key, required this.child, this.initial, this.quick});
  static KeyNavScopeState? of(BuildContext c) => c.findAncestorStateOfType<KeyNavScopeState>();
  @override
  State<KeyNavScope> createState() => KeyNavScopeState();
}

class KeyNavScopeState extends State<KeyNavScope> {
  final Map<String, KeyCellState> _cells = {};
  static final _live = <KeyNavScopeState>[];
  static String _typed = '';
  static DateTime _at = DateTime(2000);

  @override
  void initState() {
    super.initState();
    _live.add(this);
  }

  @override
  void dispose() {
    _live.remove(this);
    super.dispose();
  }

  /// round 150: the card whose word starts with [b] (letters only, any case); null when none
  String? match(String b) {
    final q = widget.quick;
    if (q == null || b.isEmpty) return null;
    for (final (id, words) in q) {
      final c = _cells[id];
      if (c == null || !c.mounted) continue;
      if (words.any((w) => w.startsWith(b))) return id;
    }
    return null;
  }

  /// round 150: a letter typed while the cursor is not in a text box, on a page with quick keys – the cursor goes to
  /// the card it picks (the letters typed within a second add up: G → GST, G O D → Stock in godown)
  static bool quickKey(String ch) {
    if (!desktopApp || typingNow()) return false;
    final c = ch.toLowerCase();
    if (!RegExp(r'^[a-z]$').hasMatch(c)) return false;
    for (final st in _live.reversed) {
      if (!st.mounted || st.widget.quick == null) continue;
      final r = ModalRoute.of(st.context);
      if (r != null && !r.isCurrent) continue;
      final ro = st.context.findRenderObject();
      if (ro is! RenderBox || !ro.attached) continue;
      final now = DateTime.now();
      var b = now.difference(_at) < const Duration(milliseconds: 1200) ? _typed + c : c;
      var id = st.match(b);
      if (id == null && b != c) {
        b = c;
        id = st.match(b);
      }
      _at = now;
      _typed = id == null ? '' : b;
      if (id == null) return false;
      st._cells[id]!.focus.requestFocus();
      final cx = st._cells[id]!.context;
      if (cx.mounted) Scrollable.ensureVisible(cx, duration: const Duration(milliseconds: 90), alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      return true;
    }
    return false;
  }
  bool _didInitial = false;
  String? last; // the card that had the focus last (kept when the page redraws)

  void _add(KeyCellState c) {
    _cells[c.widget.id] = c;
    final want = last ?? widget.initial;
    if (!_didInitial && want != null && c.widget.id == want) {
      _didInitial = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !c.mounted) return;
        if (typingNow()) return; // never take the cursor out of a text box
        c.focus.requestFocus();
      });
    }
  }

  void _remove(KeyCellState c) {
    if (_cells[c.widget.id] == c) _cells.remove(c.widget.id);
  }

  Rect? _rect(KeyCellState c) {
    final r = c.context.findRenderObject();
    if (r is! RenderBox || !r.attached || !r.hasSize) return null;
    return r.localToGlobal(Offset.zero) & r.size;
  }

  List<KeyCellState> ordered() {
    final l = [for (final c in _cells.values) if (c.mounted && _rect(c) != null) c];
    l.sort((a, b) {
      final ra = _rect(a)!, rb = _rect(b)!;
      if ((ra.top - rb.top).abs() > 12) return ra.top.compareTo(rb.top);
      return ra.left.compareTo(rb.left);
    });
    return l;
  }

  /// the card next to [from] in direction [d] (null: none that way)
  KeyCellState? next(KeyCellState from, TraversalDirection d) {
    final a = _rect(from);
    if (a == null) return null;
    KeyCellState? best;
    var bestScore = double.infinity;
    for (final c in _cells.values) {
      if (c == from || !c.mounted) continue;
      final b = _rect(c);
      if (b == null) continue;
      double main, cross;
      switch (d) {
        case TraversalDirection.right:
          if (b.left < a.center.dx) continue;
          main = b.left - a.right;
          cross = (b.center.dy - a.center.dy).abs();
        case TraversalDirection.left:
          if (b.right > a.center.dx) continue;
          main = a.left - b.right;
          cross = (b.center.dy - a.center.dy).abs();
        case TraversalDirection.down:
          if (b.top < a.center.dy) continue;
          main = b.top - a.bottom;
          cross = (b.center.dx - a.center.dx).abs();
        case TraversalDirection.up:
          if (b.bottom > a.center.dy) continue;
          main = a.top - b.bottom;
          cross = (b.center.dx - a.center.dx).abs();
      }
      // a card in the same row / column wins over a nearer one beside it
      final score = (main < 0 ? 0 : main) + cross * 3;
      if (score < bestScore) {
        bestScore = score;
        best = c;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// is the cursor in a text box (a key there is for the text, not for moving around)?
bool typingNow() {
  final c = FocusManager.instance.primaryFocus?.context;
  if (c == null || !c.mounted) return false;
  return c.widget is EditableText || c.findAncestorStateOfType<EditableTextState>() != null;
}

class KeyCell extends StatefulWidget {
  final String id;
  final VoidCallback? onEnter;
  final Widget child;
  final double radius;
  const KeyCell({super.key, required this.id, required this.child, this.onEnter, this.radius = 14});
  @override
  State<KeyCell> createState() => KeyCellState();
}

class KeyCellState extends State<KeyCell> {
  late final FocusNode focus = FocusNode(debugLabel: 'card ${widget.id}');
  KeyNavScopeState? _scope;
  bool _on = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = KeyNavScope.of(context);
    if (s != _scope) {
      _scope?._remove(this);
      _scope = s;
      _scope?._add(this);
    }
  }

  @override
  void didUpdateWidget(KeyCell old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) {
      _scope?._cells.remove(old.id);
      _scope?._add(this);
    }
  }

  @override
  void dispose() {
    _scope?._remove(this);
    focus.dispose();
    super.dispose();
  }

  void _go(KeyCellState? c) {
    if (c == null) return;
    c.focus.requestFocus();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isMetaPressed || hw.isAltPressed) return KeyEventResult.ignored;
    final k = e.logicalKey, s = _scope;
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter || k == LogicalKeyboardKey.space) {
      if (e is KeyRepeatEvent) return KeyEventResult.handled;
      widget.onEnter?.call();
      return KeyEventResult.handled;
    }
    if (s == null) return KeyEventResult.ignored;
    final dir = switch (k) {
      LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
      LogicalKeyboardKey.arrowRight => TraversalDirection.right,
      LogicalKeyboardKey.arrowUp => TraversalDirection.up,
      LogicalKeyboardKey.arrowDown => TraversalDirection.down,
      _ => null,
    };
    if (dir != null) {
      final n = s.next(this, dir);
      // nothing that way: ↑ / ↓ still scroll the page (the layer under this one), ← / → stay put
      if (n == null) return dir == TraversalDirection.left || dir == TraversalDirection.right ? KeyEventResult.handled : KeyEventResult.ignored;
      _go(n);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.tab) {
      final l = s.ordered(), i = l.indexOf(this);
      if (i < 0) return KeyEventResult.ignored;
      final j = hw.isShiftPressed ? i - 1 : i + 1;
      if (j < 0 || j >= l.length) return KeyEventResult.ignored; // past the last card: the usual Tab order goes on
      _go(l[j]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    if (!desktopApp) return widget.child;
    return Focus(
      focusNode: focus,
      onKeyEvent: _key,
      onFocusChange: (v) {
        setState(() => _on = v);
        if (v) {
          _scope?.last = widget.id;
          Scrollable.ensureVisible(context, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd, duration: const Duration(milliseconds: 120));
          Scrollable.ensureVisible(context, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart, duration: const Duration(milliseconds: 120));
        }
      },
      child: Container(
        foregroundDecoration: _on
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(widget.radius),
                border: Border.all(color: C.ac, width: 2.2),
                boxShadow: [BoxShadow(color: C.ac.withValues(alpha: .28), blurRadius: 10, spreadRadius: 1)],
              )
            : null,
        child: widget.child,
      ),
    );
  }
}
