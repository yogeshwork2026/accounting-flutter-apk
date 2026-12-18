// Round 103 (Windows / Linux / Mac desktop app only): keys that work on every page when nothing on the page used them.
//  • Esc closes what is open (pop-up, selection page, entry form – one at a time); Esc on a page with nothing open goes
//    back to the Dashboard (Tally: Esc, Esc … to the Gateway).
//  • ↑ / ↓ scroll the page (or the list / pop-up that has the cursor), Page Up / Page Down a screen at a time,
//    Ctrl + Home / Ctrl + End to the top / bottom.
// A dropdown, the date box, a choice row and the product list use the arrows themselves first; this layer only gets
// the keys they leave. On the phone app it only returns its child.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// round 138: Backspace on a page – back to the page seen before (set by the shell). Returns false when there is none.
bool Function()? deskBackHook;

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
      r.maybePop();
      return KeyEventResult.handled;
    }
    if (s != null && s.canPop()) {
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
