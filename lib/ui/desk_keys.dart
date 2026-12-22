// Round 103 (Windows / Linux / Mac desktop app only): keys that work on every page when nothing on the page used them.
//  • Esc closes what is open (pop-up, selection page, entry form – one at a time); Esc on a page with nothing open goes
//    back to the Dashboard (Tally: Esc, Esc … to the Gateway).
//  • ↑ / ↓ scroll the page (or the list / pop-up that has the cursor), Page Up / Page Down a screen at a time,
//    Ctrl + Home / Ctrl + End to the top / bottom.
// A dropdown, the date box, a choice row and the product list use the arrows themselves first; this layer only gets
// the keys they leave. On the phone app it only returns its child.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// round 138: Backspace on a page – back to the page seen before (set by the shell). Returns false when there is none.
bool Function()? deskBackHook;

/// round 152: when Esc / Backspace last closed a page or pop-up (Global Search comes back after the ledger it opened
/// is closed this way)
DateTime lastBackKey = DateTime(2000);
bool get justWentBack => DateTime.now().difference(lastBackKey) < const Duration(seconds: 2);

/// round 150: the pages that Backspace closes (a challan / receipt / purchase … details page, a party ledger): they
/// add themselves while they are open. A form is never closed by Backspace (typed work is kept).
final backPages = <State>{};

/// round 153: a page's own back steps (a tab / category opened inside the page, e.g. Debtors & Creditors): the back
/// arrow, the phone's Back and Backspace undo them one at a time, newest first, before the page itself is left.
/// A page adds its handler while it is open; the handler answers true when it went one step back.
final innerBack = <bool Function()>[];
bool popInnerBack() {
  for (final h in innerBack.reversed.toList()) {
    if (h()) return true;
  }
  return false;
}

/// round 150: the entry details pages among [backPages] (Page Up / Page Down step through the list's entries there)
final entryPages = <State>{};

/// round 150: the entry details page in front, closed (true when one was)
Future<bool> closeEntryPage() async {
  for (final st in entryPages.toList().reversed) {
    if (!st.mounted) continue;
    final r = ModalRoute.of(st.context);
    if (r == null || !r.isCurrent) continue;
    return Navigator.of(st.context).maybePop();
  }
  return false;
}

/// is an entry details page in front?
bool entryPageOnTop() => entryPages.any((st) {
      if (!st.mounted) return false;
      final r = ModalRoute.of(st.context);
      return r != null && r.isCurrent;
    });

/// round 150: Backspace on a details page in front – back to the page / list it was opened from
bool closeBackPage() {
  for (final st in backPages.toList().reversed) {
    if (!st.mounted) continue;
    final r = ModalRoute.of(st.context);
    if (r == null || !r.isCurrent) continue;
    lastBackKey = DateTime.now();
    Navigator.of(st.context).maybePop();
    return true;
  }
  return false;
}

/// round 150: the entry list of the page in front (set by FocusGuard: widgets.dart pageEntryList)
FocusNode? Function(FocusNode? from)? pageListHook;
/// round 152: picks the first (from above) / last (from below) entry of a list the keyboard comes onto
void Function(FocusNode list, bool fromTop)? enterListHook;

/// round 150: ↑ / ↓ on a list page go to its entries – from a button / choice above it (↓) or under it (↑), from the
/// Search box (↓), or when the keyboard is on nothing that can be seen. Never from inside a pop-up form.
bool toPageList(FocusNode? from, bool down, {bool typing = false}) {
  final list = pageListHook?.call(from);
  if (list == null || from == list || (from != null && from.ancestors.contains(list))) return false;
  if (typing && !(down && from?.debugLabel == 'search')) return false;
  final a = from == null ? null : focusRect(from), l = focusRect(list);
  if (l == null) return false;
  if (a != null && !typing) {
    if (down && !(l.bottom > a.bottom + 1)) return false;
    if (!down && !(l.top < a.top - 1)) return false;
  }
  list.requestFocus();
  enterListHook?.call(list, down);
  return true;
}

Rect? focusRect(FocusNode n) {
  final c = n.context;
  if (c == null || !c.mounted) return null;
  final r = c.findRenderObject();
  if (r is! RenderBox || !r.attached || !r.hasSize || r.size.isEmpty) return null;
  return r.localToGlobal(Offset.zero) & r.size;
}

/// round 141: the controls the keyboard can go to around [from]: the page / pop-up it is on (its own focus scope),
/// never the ones it is inside of
List<FocusNode> focusPeers(FocusNode from) {
  final scope = from.nearestScope;
  if (scope == null) return const [];
  return [
    for (final n in scope.traversalDescendants)
      if (n != from && n is! FocusScopeNode && n.canRequestFocus && !from.ancestors.contains(n) && !n.ancestors.contains(from) && _currentRoute(n) && focusRect(n) != null) n,
  ];
}

bool _currentRoute(FocusNode n) {
  final c = n.context;
  if (c == null || !c.mounted) return false;
  final r = ModalRoute.of(c);
  return r == null || r.isCurrent;
}

/// round 141: the nearest control in direction [d] (null: none that way)
FocusNode? focusNear(FocusNode from, TraversalDirection d) {
  final a = focusRect(from);
  if (a == null) return null;
  FocusNode? best;
  var bestScore = double.infinity;
  for (final c in focusPeers(from)) {
    final b = focusRect(c)!;
    double main, cross, overlap;
    switch (d) {
      case TraversalDirection.right:
        if (b.left < a.center.dx || b.center.dx <= a.center.dx) continue;
        main = b.left - a.right;
        cross = (b.center.dy - a.center.dy).abs();
        overlap = math.min(a.bottom, b.bottom) - math.max(a.top, b.top);
      case TraversalDirection.left:
        if (b.right > a.center.dx || b.center.dx >= a.center.dx) continue;
        main = a.left - b.right;
        cross = (b.center.dy - a.center.dy).abs();
        overlap = math.min(a.bottom, b.bottom) - math.max(a.top, b.top);
      case TraversalDirection.down:
        if (b.top < a.center.dy || b.center.dy <= a.center.dy) continue;
        main = b.top - a.bottom;
        cross = (b.center.dx - a.center.dx).abs();
        overlap = math.min(a.right, b.right) - math.max(a.left, b.left);
      case TraversalDirection.up:
        if (b.bottom > a.center.dy || b.center.dy >= a.center.dy) continue;
        main = a.top - b.bottom;
        cross = (b.center.dx - a.center.dx).abs();
        overlap = math.min(a.right, b.right) - math.max(a.left, b.left);
    }
    // ← / →: only what is on the same line (a button row, cards side by side)
    if ((d == TraversalDirection.left || d == TraversalDirection.right) && overlap <= 0) continue;
    // something in the same row / column wins over a nearer one beside it
    final double score = (main < 0 ? 0.0 : main) + (overlap > 0 ? 0.0 : cross * 3);
    if (score < bestScore) {
      bestScore = score;
      best = c;
    }
  }
  return best;
}

/// round 141: is [n] (at least partly) inside the window and the list / page it scrolls in?
bool onScreen(FocusNode n) {
  final r = focusRect(n);
  final c = n.context;
  if (r == null || c == null) return false;
  Rect view = Offset.zero & (WidgetsBinding.instance.platformDispatcher.implicitView?.physicalSize ?? const Size(1e5, 1e5)) / (WidgetsBinding.instance.platformDispatcher.implicitView?.devicePixelRatio ?? 1);
  final s = Scrollable.maybeOf(c);
  final sr = s?.context.findRenderObject();
  if (sr is RenderBox && sr.attached && sr.hasSize) view = view.intersect(sr.localToGlobal(Offset.zero) & sr.size);
  return r.bottom > view.top + 4 && r.top < view.bottom - 4;
}

/// round 138: a scrolling area that the arrow keys never scroll (the left menu)
class NoKeyScroll extends StatelessWidget {
  final Widget child;
  const NoKeyScroll({super.key, required this.child});
  @override
  Widget build(BuildContext context) => child;
}

class DeskKeys extends StatelessWidget {
  final Widget child;
  /// the app's root navigator and the navigator inside the shell (full-page forms)
  final GlobalKey<NavigatorState> root;
  final GlobalKey<NavigatorState> Function() shell;
  /// Esc on a page where nothing is open: go to the Dashboard. Returns false when already there.
  final bool Function() home;
  const DeskKeys({super.key, required this.child, required this.root, required this.shell, required this.home});

  @override
  Widget build(BuildContext context) {
    if (!desktopApp) return child;
    return Focus(canRequestFocus: false, skipTraversal: true, onKeyEvent: (_, e) => deskKey(e, root: root, shell: shell(), home: home), child: child);
  }
}

/// the key handling of [DeskKeys] (also used by the tests)
KeyEventResult deskKey(KeyEvent e, {required GlobalKey<NavigatorState> root, required GlobalKey<NavigatorState> shell, required bool Function() home}) {
  if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
  final hw = HardwareKeyboard.instance;
  final ctrl = hw.isControlPressed || hw.isMetaPressed;
  final k = e.logicalKey;
  if (k == LogicalKeyboardKey.escape && !ctrl && !hw.isAltPressed) {
    if (e is KeyRepeatEvent) return KeyEventResult.handled; // a held Esc closes one thing, not everything
    final r = root.currentState, s = shell.currentState;
    if (r != null && r.canPop()) {
      lastBackKey = DateTime.now();
      r.maybePop();
      return KeyEventResult.handled;
    }
    if (s != null && s.canPop()) {
      lastBackKey = DateTime.now();
      s.maybePop();
      return KeyEventResult.handled;
    }
    return home() ? KeyEventResult.handled : KeyEventResult.ignored;
  }
  // round 138: Backspace (not in a text box, nothing open) goes back to the page seen before
  if (k == LogicalKeyboardKey.backspace && !ctrl && !hw.isAltPressed && !hw.isShiftPressed) {
    if (e is KeyRepeatEvent) return KeyEventResult.handled;
    final fc0 = FocusManager.instance.primaryFocus?.context;
    final typing = fc0 != null && fc0.mounted && (fc0.widget is EditableText || fc0.findAncestorStateOfType<EditableTextState>() != null);
    if (typing) return KeyEventResult.ignored;
    // round 150: a details page in front (not a form): Backspace goes back to where it was opened from
    if (closeBackPage()) return KeyEventResult.handled;
    // a pop-up or an entry form is open: Backspace does nothing here (Esc closes it) – no typed work is ever lost
    final r = root.currentState, s = shell.currentState;
    if ((r != null && r.canPop()) || (s != null && s.canPop())) return KeyEventResult.ignored;
    return (deskBackHook?.call() ?? false) ? KeyEventResult.handled : KeyEventResult.ignored;
  }
  if (hw.isAltPressed || hw.isShiftPressed) return KeyEventResult.ignored;
  // a multi-line text box keeps its arrows
  final fc = FocusManager.instance.primaryFocus?.context;
  final et = fc == null || !fc.mounted ? null : fc.findAncestorStateOfType<EditableTextState>();
  if (et != null && et.widget.maxLines != 1) return KeyEventResult.ignored;
  // round 150: ↑ / ↓ on a list page always move through its entries (not to the Search box, not a page scroll)
  if (!ctrl && (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowUp)) {
    final from = FocusManager.instance.primaryFocus;
    if (toPageList(from is FocusScopeNode ? null : from, k == LogicalKeyboardKey.arrowDown, typing: et != null)) return KeyEventResult.handled;
  }
  // round 141: a button / card / option has the keyboard – the arrows go to the nearest one in that direction (like
  // Tally). ↑ / ↓ go to one only when it is on the screen; else the page scrolls (so a long page can still be read).
  if (et == null && !ctrl) {
    final d = switch (k) {
      LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
      LogicalKeyboardKey.arrowRight => TraversalDirection.right,
      LogicalKeyboardKey.arrowUp => TraversalDirection.up,
      LogicalKeyboardKey.arrowDown => TraversalDirection.down,
      _ => null,
    };
    final from = FocusManager.instance.primaryFocus;
    if (d != null && from != null && from is! FocusScopeNode && from.context != null && from.context!.mounted) {
      final FocusNode? to = focusNear(from, d);
      if (to != null && (d == TraversalDirection.left || d == TraversalDirection.right || onScreen(to))) {
        to.requestFocus();
        return KeyEventResult.handled;
      }
      if (d == TraversalDirection.left || d == TraversalDirection.right) return KeyEventResult.handled;
    }
  }
  double? by;
  var to = 0; // -1 top, 1 bottom
  if (!ctrl && k == LogicalKeyboardKey.arrowDown) by = 60;
  if (!ctrl && k == LogicalKeyboardKey.arrowUp) by = -60;
  if (!ctrl && k == LogicalKeyboardKey.pageDown) by = double.infinity;
  if (!ctrl && k == LogicalKeyboardKey.pageUp) by = double.negativeInfinity;
  if (ctrl && k == LogicalKeyboardKey.home) to = -1;
  if (ctrl && k == LogicalKeyboardKey.end) to = 1;
  if (by == null && to == 0) return KeyEventResult.ignored;
  final p = scrollTarget();
  if (p == null) return KeyEventResult.ignored;
  if (reversedList(p)) {
    // a list shown from the bottom: offset 0 is the newest (bottom), so every move goes the other way
    if (by != null) by = -by;
    to = -to;
  }
  final page = p.viewportDimension * .85;
  double t;
  if (to != 0) {
    t = to < 0 ? p.minScrollExtent : p.maxScrollExtent;
  } else if (by == double.infinity) {
    t = p.pixels + page;
  } else if (by == double.negativeInfinity) {
    t = p.pixels - page;
  } else {
    t = p.pixels + by!;
  }
  t = t.clamp(p.minScrollExtent, p.maxScrollExtent);
  if ((t - p.pixels).abs() < .5) return KeyEventResult.handled;
  if (e is KeyRepeatEvent || by == 60 || by == -60) {
    p.jumpTo(t);
  } else {
    p.animateTo(t, duration: const Duration(milliseconds: 140), curve: Curves.easeOut);
  }
  return KeyEventResult.handled;
}

/// the vertical list / page the arrows should scroll: the one around the cursor that can scroll, else the biggest
/// one that can scroll on the top-most page / pop-up
ScrollPosition? scrollTarget() {
  final f = FocusManager.instance.primaryFocus;
  final c = f?.context;
  if (c != null && c.mounted) {
    // a multi-line text box keeps its arrows (it never gets here, but be safe)
    ScrollableState? s = Scrollable.maybeOf(c);
    while (s != null) {
      final p = s.position;
      if (_vertical(s) && p.hasContentDimensions && p.maxScrollExtent > p.minScrollExtent + 1 && s.context.findAncestorWidgetOfExactType<NoKeyScroll>() == null) return p;
      s = Scrollable.maybeOf(s.context);
    }
  }
  // nothing around the cursor: look down from the page / pop-up that has the cursor (or the whole app)
  BuildContext? top = c;
  if (f != null) {
    FocusNode? n = f;
    while (n != null && n is! FocusScopeNode) {
      n = n.parent;
    }
    top = n?.context ?? c;
  }
  top ??= WidgetsBinding.instance.rootElement;
  if (top == null || !top.mounted) return null;
  ScrollPosition? best;
  double bestArea = 0;
  void visit(Element el) {
    if (el.widget is NoKeyScroll) return; // round 138: the left menu never scrolls with the arrows
    if (el is StatefulElement && el.state is ScrollableState) {
      final s = el.state as ScrollableState;
      final p = s.position;
      final r = el.findRenderObject();
      if (_vertical(s) && p.hasContentDimensions && p.maxScrollExtent > p.minScrollExtent + 1 && r is RenderBox && r.attached && r.hasSize) {
        final a = r.size.width * r.size.height;
        if (a > bestArea) {
          bestArea = a;
          best = p;
        }
      }
    }
    el.visitChildren(visit);
  }

  (top as Element).visitChildren(visit);
  return best;
}

/// round 138: a list shown from the bottom (the order chats) scrolls with the arrows too
bool _vertical(ScrollableState s) => s.axisDirection == AxisDirection.down || s.axisDirection == AxisDirection.up;

/// ↓ moves the content up on screen whichever way the list runs
bool reversedList(ScrollPosition p) => p.axisDirection == AxisDirection.up;
