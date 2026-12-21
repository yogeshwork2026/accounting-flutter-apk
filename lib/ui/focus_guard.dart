// Round 141 (Windows / Linux / Mac desktop app only): the keyboard is never lost, and the left menu and the top bar can
// be used without the mouse (like the Gateway of Tally).
//  • [DeskZone] – the left menu ('menu') and the top bar ('bar'). Alt + M / Alt + T put the keyboard there. In the
//    menu ↑ / ↓ (or Tab / Shift + Tab) move, Enter opens the page and the keyboard goes onto that page; → or Esc go back
//    to the page. In the top bar ← / → (or Tab) move, Enter presses, ↓ or Esc go back to the page.
//    Tab on a page never runs into the menu or the top bar (each page / pop-up has its own Tab order).
//  • [FocusGuard] – when nothing has the keyboard (a page just opened, a pop-up closed, an entry was saved and its
//    form closed), the first control of the page / pop-up gets it: the list of entries when there is one, else the
//    first button / box from the top left (a Search box only when there is nothing else).
// On the phone app (Android APK) these only return their child.
// Round 146: after a mouse click the keyboard is never lost and never jumps to the top of the page. When a click leaves
// nothing with the keyboard (a click on a table cell, on empty space, or out of a text box), the control under the
// click gets it; else the control that had it last (still on the screen) gets it back; only then the first control.
// An arrow key pressed while nothing has the keyboard brings it back at once.
import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'desk_keys.dart' show focusRect, onScreen, pageListHook, enterListHook;
import 'key_nav.dart' show KeyNavScopeState;
import 'theme.dart';
import 'widgets.dart' show SearchIn, mainToList, focusMainHook, typeToSearch, pageEntryList, enterEntryList;

class DeskZone extends StatefulWidget {
  final String name;
  final Widget child;
  /// true: a column (the menu: ↑ / ↓); false: a row (the top bar: ← / →)
  final bool column;
  const DeskZone({super.key, required this.name, required this.child, this.column = true});

  static final _zones = <String, DeskZoneState>{};

  /// the zone that has the keyboard now (null: none)
  static String? active() {
    final p = FocusManager.instance.primaryFocus;
    if (p == null) return null;
    for (final z in _zones.entries) {
      if (z.value.mounted && p.ancestors.contains(z.value.node)) return z.key;
    }
    return null;
  }

  /// Alt + M / Alt + T: the keyboard goes to the zone (the menu: on the page that is open now)
  /// round 148: the same key again (the keyboard is already in the zone) gives it back to the page
  static bool enter(String name) {
    final z = _zones[name];
    if (z == null || !z.mounted) return false;
    if (active() == name) {
      FocusGuard.focusPage();
      return true;
    }
    final l = z.items();
    if (l.isEmpty) return false;
    final cur = l.where((n) => n.context?.findAncestorWidgetOfExactType<DeskZoneHome>() != null).firstOrNull;
    _show(cur ?? l.first);
    return true;
  }

  /// focus a menu item and scroll the menu so it is in view (round 148: ↑ / ↓ past the bottom of the menu)
  static void _show(FocusNode n) {
    n.requestFocus();
    final c = n.context;
    if (c != null && c.mounted) Scrollable.ensureVisible(c, alignment: .5, duration: const Duration(milliseconds: 80));
  }

  @override
  State<DeskZone> createState() => DeskZoneState();
}

/// marks the menu item of the page that is open now (Alt + M starts there)
class DeskZoneHome extends StatelessWidget {
  final Widget child;
  const DeskZoneHome({super.key, required this.child});
  @override
  Widget build(BuildContext context) => child;
}

class DeskZoneState extends State<DeskZone> {
  final node = FocusNode(debugLabel: 'zone', canRequestFocus: false, skipTraversal: true);

  @override
  void initState() {
    super.initState();
    DeskZone._zones[widget.name] = this;
  }

  @override
  void dispose() {
    if (DeskZone._zones[widget.name] == this) DeskZone._zones.remove(widget.name);
    node.dispose();
    super.dispose();
  }

  /// the controls of the zone in screen order
  List<FocusNode> items() {
    final l = [
      for (final n in node.descendants)
        if (n is! FocusScopeNode && n.canRequestFocus && focusRect(n) != null) n, // (skipTraversal is true for all: the zone is not in the Tab order)
    ];
    l.sort((a, b) {
      final ra = focusRect(a)!, rb = focusRect(b)!;
      if (widget.column) return (ra.top - rb.top).abs() > 4 ? ra.top.compareTo(rb.top) : ra.left.compareTo(rb.left);
      return (ra.left - rb.left).abs() > 4 ? ra.left.compareTo(rb.left) : ra.top.compareTo(rb.top);
    });
    return l;
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isMetaPressed || hw.isAltPressed) return KeyEventResult.ignored;
    final k = e.logicalKey, shift = hw.isShiftPressed;
    final p = FocusManager.instance.primaryFocus;
    if (p == null || !p.ancestors.contains(node)) return KeyEventResult.ignored;
    // a text box in the zone keeps its keys
    final c = p.context;
    if (c != null && c.mounted && (c.widget is EditableText || c.findAncestorStateOfType<EditableTextState>() != null)) return KeyEventResult.ignored;
    final col = widget.column;
    final back = k == LogicalKeyboardKey.escape || (col ? k == LogicalKeyboardKey.arrowRight : k == LogicalKeyboardKey.arrowDown);
    if (back && !shift) {
      if (e is KeyRepeatEvent) return KeyEventResult.handled;
      FocusGuard.focusPage();
      return KeyEventResult.handled;
    }
    int step = 0;
    if (k == LogicalKeyboardKey.tab) step = shift ? -1 : 1;
    if (!shift) {
      if (k == (col ? LogicalKeyboardKey.arrowDown : LogicalKeyboardKey.arrowRight)) step = 1;
      if (k == (col ? LogicalKeyboardKey.arrowUp : LogicalKeyboardKey.arrowLeft)) step = -1;
      if (k == LogicalKeyboardKey.home) step = -999;
      if (k == LogicalKeyboardKey.end) step = 999;
    }
    if (step == 0) {
      // the other arrows do nothing here (the page is not scrolled from the menu)
      final other = col ? (k == LogicalKeyboardKey.arrowLeft) : (k == LogicalKeyboardKey.arrowUp);
      return other ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    final l = items();
    if (l.isEmpty) return KeyEventResult.handled;
    final at = l.indexOf(p);
    final to = (at < 0 ? 0 : at + step).clamp(0, l.length - 1);
    DeskZone._show(l[to]);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    if (!desktopApp) return widget.child;
    // the zone is not part of the page's Tab order (Alt + M / Alt + T reach it)
    return Focus(focusNode: node, onKeyEvent: _key, descendantsAreTraversable: false, child: FocusTraversalGroup(child: widget.child));
  }
}

class FocusGuard {
  /// the navigator of the page area (the shell's); set by the shell
  static GlobalKey<NavigatorState>? shell;
  static Timer? _t;
  static bool _on = false;
  /// for the tests: how long to wait before the keyboard is given back
  static Duration wait = const Duration(milliseconds: 350);

  static void install() {
    if (_on || !desktopApp) return;
    _on = true;
    FocusManager.instance.addListener(_changed);
    mainToList = _toList;
    focusMainHook = (c) => focusMain(c);
    pageListHook = pageEntryList; // round 150
    enterListHook = enterEntryList; // round 152
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);
    HardwareKeyboard.instance.addHandler(_arrow);
  }

  static void uninstall() {
    if (!_on) return;
    _on = false;
    _t?.cancel();
    FocusManager.instance.removeListener(_changed);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    HardwareKeyboard.instance.removeHandler(_arrow);
    mainToList = null;
    focusMainHook = null;
    pageListHook = null;
    enterListHook = null;
    _last = null;
    _downAt = null;
  }

  /// round 146: the control that had the keyboard last (not a scope, not the menu / top bar)
  static FocusNode? _last;
  /// round 146: where and when the mouse was last pressed
  static Offset? _downAt;
  static DateTime _downTime = DateTime(2000);

  static void _pointer(PointerEvent e) {
    if (e is PointerDownEvent) {
      _downAt = e.position;
      _downTime = DateTime.now();
    }
  }

  /// round 146: ↑ ↓ ← → while nothing has the keyboard: it comes back (to what was clicked / used last) at once
  static bool _arrow(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    // round 149: a letter / number typed on a list or entry goes into the page's Search box
    final hw = HardwareKeyboard.instance;
    final ch = e.character;
    if (ch != null && ch.length == 1 && ch.codeUnitAt(0) > 32 && ch.codeUnitAt(0) != 127 && !hw.isControlPressed && !hw.isAltPressed && !hw.isMetaPressed) {
      if (KeyNavScopeState.quickKey(ch)) return true; // round 150: Dashboard quick keys (C, O, G, God …)
      if (typeToSearch(ch)) return true;
    }
    if (!_lost() && !_hidden()) return false;
    final k = e.logicalKey;
    if (k != LogicalKeyboardKey.arrowDown && k != LogicalKeyboardKey.arrowUp && k != LogicalKeyboardKey.arrowLeft && k != LogicalKeyboardKey.arrowRight) return false;
    _t?.cancel();
    return giveBack();
  }

  /// round 149: the keyboard is on something that cannot be seen (gone off the page, under a closed pop-up, a page that
  /// is not in front): for the arrows that is the same as nothing – they bring it back to the page in front
  static bool _hidden() {
    final p = FocusManager.instance.primaryFocus;
    if (p == null || p is FocusScopeNode) return false;
    final c = p.context;
    if (c == null || !c.mounted) return true;
    if (p.debugLabel == 'modalKeys' || p.debugLabel == 'zone') return false; // a pop-up's / the menu's own keys
    if (c.findAncestorWidgetOfExactType<EditableText>() != null || c.widget is EditableText) return false;
    return !_current(p) || focusRect(p) == null;
  }

  static bool _lost() {
    final p = FocusManager.instance.primaryFocus;
    return p == null || p is FocusScopeNode;
  }

  static void _changed() {
    if (!_lost()) {
      final p = FocusManager.instance.primaryFocus;
      if (p != null && !_inZone(p)) _last = p;
      return;
    }
    _t?.cancel();
    _t = Timer(wait, () {
      if (_lost()) giveBack();
    });
  }

  /// nothing has the keyboard: the first control of the page / pop-up that is in front gets it
  static bool giveBack() {
    final p = FocusManager.instance.primaryFocus;
    final scope = p is FocusScopeNode ? p : FocusManager.instance.rootScope;
    // round 146: 1. what was just clicked; 2. what had the keyboard last; 3. the first control
    return _clicked(scope) || _back(scope) || _focusFirst(scope);
  }

  static bool _usable(FocusNode n) => n is! FocusScopeNode && n.context != null && n.context!.mounted && n.canRequestFocus && !_inZone(n) && _current(n) && focusRect(n) != null && onScreen(n);

  /// round 146: a click a moment ago that left nothing with the keyboard: the (smallest) control under it gets it
  static bool _clicked(FocusNode scope) {
    final at = _downAt;
    if (at == null || DateTime.now().difference(_downTime) > const Duration(seconds: 2)) return false;
    _downAt = null;
    FocusNode? best;
    var area = double.infinity;
    for (final n in scope.traversalDescendants) {
      if (!_usable(n)) continue;
      final r = focusRect(n)!;
      if (!r.contains(at)) continue;
      final a = r.width * r.height;
      if (a < area) {
        area = a;
        best = n;
      }
    }
    if (best == null) return false;
    best.requestFocus();
    return true;
  }

  /// round 146: the control that had the keyboard last, when it is still on the page / pop-up in front
  static bool _back(FocusNode scope) {
    final n = _last;
    if (n == null || !_usable(n)) return false;
    if (scope != FocusManager.instance.rootScope && !n.ancestors.contains(scope)) return false;
    n.requestFocus();
    return true;
  }

  /// the keyboard onto the page (from the menu / top bar, or after a page opened from the menu)
  static bool focusPage() {
    final nav = shell?.currentState;
    if (nav == null) return giveBack();
    return _focusFirst(nav.focusNode);
  }

  /// after a page is opened from the menu: the keyboard goes onto the new page (unless the page took it itself)
  static void focusPageSoon() {
    Future.delayed(const Duration(milliseconds: 450), () {
      if (DeskZone.active() == 'menu' || _lost()) focusPage();
    });
  }

  static bool _focusFirst(FocusNode scope) {
    final l = [
      for (final n in scope.traversalDescendants)
        if (n is! FocusScopeNode && n.canRequestFocus && !_inZone(n) && _current(n) && focusRect(n) != null && onScreen(n)) n,
    ];
    if (l.isEmpty) return false;
    l.sort((a, b) {
      final ra = focusRect(a)!, rb = focusRect(b)!;
      return (ra.top - rb.top).abs() > 12 ? ra.top.compareTo(rb.top) : ra.left.compareTo(rb.left);
    });
    // round 147: 0. the page's main button ("+ New Challan" …) – Enter presses it, ↓ goes to the list
    // 1. a list of entries (its first entry is picked) or a Dashboard card; 2. the first control that is not a
    // Search box (typing a letter there would hide the list); 3. the first one
    final pick = l.where((n) => n.debugLabel == 'main button').firstOrNull ??
        l.where((n) => n.debugLabel == 'entry list' || (n.debugLabel ?? '').startsWith('card ')).firstOrNull ??
        l.where((n) => n.context?.findAncestorWidgetOfExactType<SearchIn>() == null).firstOrNull ??
        l.first;
    pick.requestFocus();
    return true;
  }

  /// round 147: the main buttons on the page / pop-up in front, top left first
  static List<FocusNode> _mains(FocusNode scope) {
    final l = [for (final n in scope.traversalDescendants) if (n.debugLabel == 'main button' && _usable(n)) n];
    l.sort((a, b) {
      final ra = focusRect(a)!, rb = focusRect(b)!;
      return (ra.top - rb.top).abs() > 12 ? ra.top.compareTo(rb.top) : ra.left.compareTo(rb.left);
    });
    return l;
  }

  /// round 147: a page / list just opened – the keyboard onto its main button (when it has one)
  static bool focusMain(BuildContext c) {
    if (!desktopApp || !c.mounted) return false;
    final route = ModalRoute.of(c);
    final scope = FocusScope.of(c);
    final m = _mains(scope).where((n) => n.context != null && ModalRoute.of(n.context!) == route).firstOrNull;
    if (m == null) return false;
    m.requestFocus();
    return true;
  }

  /// round 147: ↓ on a main button – the nearest list of entries below it
  static bool _toList(FocusNode from) {
    final r0 = focusRect(from);
    final scope = from.nearestScope;
    if (r0 == null || scope == null) return false;
    FocusNode? best;
    var top = double.infinity;
    for (final n in scope.traversalDescendants) {
      if (n.debugLabel != 'entry list' || !_usable(n)) continue;
      final r = focusRect(n)!;
      if (r.top >= r0.top && r.top < top) {
        top = r.top;
        best = n;
      }
    }
    if (best == null) return false;
    best.requestFocus();
    enterEntryList(best, true); // round 152: ↓ from the main button – the first entry is picked
    return true;
  }

  static bool _inZone(FocusNode n) => n.ancestors.any((a) => a.debugLabel == 'zone');

  static bool _current(FocusNode n) {
    final c = n.context;
    if (c == null || !c.mounted) return false;
    final r = ModalRoute.of(c);
    return r == null || r.isCurrent;
  }
}

/// round 141 (desktop app): the panel of a dropdown menu (the top bar's Create / user menu, Filters …). When it opens
/// while the keyboard is in use, its first item gets the keyboard; ↑ / ↓ (or Tab) move through the items, Enter picks
/// one, Esc closes the panel and the keyboard goes back to the button that opened it.
class KeyMenu extends StatefulWidget {
  final Widget child;
  final VoidCallback onClose;
  const KeyMenu({super.key, required this.child, required this.onClose});
  @override
  State<KeyMenu> createState() => _KeyMenuState();
}

class _KeyMenuState extends State<KeyMenu> {
  final node = FocusNode(debugLabel: 'keyMenu', canRequestFocus: false, skipTraversal: true);
  FocusNode? _from;

  @override
  void initState() {
    super.initState();
    if (!desktopApp) return;
    final p = FocusManager.instance.primaryFocus;
    _from = p is FocusScopeNode ? null : p;
    // opened from the keyboard (a button had it): the first item gets it
    if (_from != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final l = _items();
        if (l.isNotEmpty) l.first.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    final f = _from, p = FocusManager.instance.primaryFocus;
    // the panel closed while one of its items had the keyboard: back to the button
    if (f != null && f.context != null && (p == null || p is FocusScopeNode || p.ancestors.contains(node))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (f.context != null && f.canRequestFocus) f.requestFocus();
      });
    }
    node.dispose();
    super.dispose();
  }

  List<FocusNode> _items() {
    final l = [
      for (final n in node.descendants)
        if (n is! FocusScopeNode && n.canRequestFocus && focusRect(n) != null) n,
    ];
    l.sort((a, b) {
      final ra = focusRect(a)!, rb = focusRect(b)!;
      return (ra.top - rb.top).abs() > 4 ? ra.top.compareTo(rb.top) : ra.left.compareTo(rb.left);
    });
    return l;
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isMetaPressed || hw.isAltPressed) return KeyEventResult.ignored;
    final p = FocusManager.instance.primaryFocus;
    final c = p?.context;
    if (c != null && c.mounted && (c.widget is EditableText || c.findAncestorStateOfType<EditableTextState>() != null)) {
      if (e.logicalKey != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
    }
    final k = e.logicalKey, shift = hw.isShiftPressed;
    if (k == LogicalKeyboardKey.escape) {
      widget.onClose();
      return KeyEventResult.handled;
    }
    var step = 0;
    if (k == LogicalKeyboardKey.tab) step = shift ? -1 : 1;
    if (!shift && k == LogicalKeyboardKey.arrowDown) step = 1;
    if (!shift && k == LogicalKeyboardKey.arrowUp) step = -1;
    if (step == 0) return (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) ? KeyEventResult.handled : KeyEventResult.ignored;
    final l = _items();
    if (l.isEmpty) return KeyEventResult.handled;
    final at = p == null ? -1 : l.indexOf(p);
    l[(at < 0 ? 0 : at + step).clamp(0, l.length - 1)].requestFocus();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    if (!desktopApp) return widget.child;
    return Focus(focusNode: node, onKeyEvent: _key, child: FocusTraversalGroup(child: widget.child));
  }
}
