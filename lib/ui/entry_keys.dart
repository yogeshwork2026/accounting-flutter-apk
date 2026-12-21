// Round 102 (Windows / Linux / Mac desktop app only): the keyboard layer of the entry forms – General Entry,
// Receipt, Payment, Challan and Purchase. Inside an [EntryKeys] form:
//  • the first input gets the cursor when the form opens;
//  • Enter / Tab go to the next input, Shift + Enter / Shift + Tab to the one before (in screen order);
//  • round 103: Enter on the last input goes to the Save button (no "Accept?" box); ← / → / Tab switch Save ⇄ Cancel,
//    Enter presses it, Backspace goes back. Backspace on an empty input goes to the one before (Tally);
//  • Ctrl + Enter or Ctrl + S saves (only once – see [saveOnce]), Alt + N adds a line where the form has lines;
//  • a dropdown opens by itself when it gets the cursor, and the date box takes a typed date.
// On the phone app (Android APK) [EntryKeys] only returns its child, so nothing changes there.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

class EntryKeys extends StatefulWidget {
  final Widget child;
  final FutureOr<void> Function()? onSave;
  final void Function()? onAdd;
  /// round 103: Cancel (Esc / the Cancel button). Null → the page or pop-up the form is on closes.
  final void Function()? onCancel;
  /// kept for older callers; round 103 has no "Accept?" box any more (Enter on the last input goes to Save)
  final String accept;
  final bool autoFocus;
  /// round 149: the form opens with the keyboard on Save (a filled-in form: Enter saves it)
  final bool startOnSave;
  const EntryKeys({super.key, required this.child, this.onSave, this.onAdd, this.onCancel, this.accept = 'Accept?', this.autoFocus = true, this.startOnSave = false});

  /// the form this input is in – null on the phone app or outside an entry form
  static EntryKeysState? of(BuildContext c) => desktopApp ? c.dependOnInheritedWidgetOfExactType<_EntryScope>()?.s : null;
  static EntryKeysState? maybe(BuildContext c) => desktopApp ? c.getInheritedWidgetOfExactType<_EntryScope>()?.s : null;

  /// round 103: the Save / Cancel button that has the keyboard now (drawn with a ring by [EntryBtn])
  static final btn = ValueNotifier<(EntryKeysState, String)?>(null);

  @override
  State<EntryKeys> createState() => EntryKeysState();
}

class _EntryScope extends InheritedWidget {
  final EntryKeysState s;
  const _EntryScope({required this.s, required super.child});
  @override
  bool updateShouldNotify(_EntryScope old) => old.s != s;
}

/// round 103 (desktop): a column of an entry form (General Entry: Credit on the left, Debit on the right). Enter goes
/// through all the inputs of one column before the next column (not across the row).
class EntryCol extends StatefulWidget {
  final Widget child;
  const EntryCol({super.key, required this.child});
  @override
  State<EntryCol> createState() => _EntryColState();
}

class _EntryColState extends State<EntryCol> {
  @override
  Widget build(BuildContext context) => widget.child;
}

/// round 103 (desktop): one save at a time. A second click / Enter / Ctrl + S while the first save is still running
/// does nothing, so an entry is never saved twice. [owner] is the form (its State).
final _saving = Expando<bool>('saving');
Future<void> saveOnce(Object owner, FutureOr<void> Function() f) async {
  if (!desktopApp) return f();
  if (_saving[owner] == true) return;
  _saving[owner] = true;
  _running++;
  try {
    await f();
  } finally {
    _running--;
    // a short pause after the save ends: a double click / key repeat that arrives just after it is not a second save
    Future.delayed(const Duration(milliseconds: 600), () => _saving[owner] = null);
  }
}

bool saveRunning(Object owner) => _saving[owner] == true;

/// round 104: a save of an entry form is running now (a message it shows puts the cursor on the input it names)
int _running = 0;
bool get anySaveRunning => _running > 0;

class EntryKeysState extends State<EntryKeys> {
  final _nodes = <FocusNode>{};
  /// round 103: nodes that are buttons / boxes opening a page (the product box): not where the cursor goes after a
  /// line is added
  final _taps = <FocusNode>{};
  FocusNode? _first;
  /// a node that wants the cursor next (e.g. the Amount of a line just added from the search)
  FocusNode? _want;
  /// round 103: the form itself takes the keyboard while Save or Cancel is chosen
  late final FocusNode _self = FocusNode(debugLabel: 'entryButtons', skipTraversal: true);

  /// round 104: the input states (label, required and empty) – to put the cursor on what is missing after Save
  final _info = <FocusNode, EntryNode>{};
  /// round 104: the input that had the cursor last (the keyboard goes back there when it got lost)
  FocusNode? _last;

  void register(FocusNode n, {bool tap = false, bool first = false, EntryNode? info}) {
    _nodes.add(n);
    if (tap) _taps.add(n);
    if (first) _first = n;
    if (info != null) _info[n] = info;
    n.addListener(() {
      if (n.hasFocus && _nodes.contains(n)) _last = n;
    });
  }

  void unregister(FocusNode n) {
    _nodes.remove(n);
    _taps.remove(n);
    _info.remove(n);
    if (_first == n) _first = null;
    if (_last == n) _last = null;
  }

  bool get _isTop {
    if (!mounted) return false;
    final r = ModalRoute.of(context);
    if (r != null && !r.isCurrent) return false;
    final ro = context.findRenderObject();
    return ro is RenderBox && ro.attached && ro.hasSize && !ro.size.isEmpty;
  }

  /// round 104: the keyboard got lost (a click on an empty part of the page, a pop-up closed): back to the input used
  /// last, else the first one
  void restoreFocus() {
    if (!mounted || onButtons) return;
    final o = order;
    if (o.isEmpty) return;
    (_last != null && o.contains(_last) ? _last! : (_first != null && o.contains(_first) ? _first! : o.first)).requestFocus();
  }

  /// round 104: after a Save that stopped with a message ("Select the party", "Enter quantity for line 2"): the cursor
  /// goes to that input – the input the message names (the Nth one for "line N"), else the first required input that
  /// is empty. Returns true when an input was found.
  bool focusMissing(String msg) {
    if (!mounted) return false;
    final o = order;
    if (o.isEmpty) return false;
    final m = msg.toLowerCase();
    final line = int.tryParse(RegExp(r'\b(?:line|row)\s*(\d+)').firstMatch(m)?.group(1) ?? '');
    String norm(String l) => l.toLowerCase().replaceAll(RegExp(r'\(.*?\)|[*:₹]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    const alias = {'qty': ['quantity', 'qty'], 'quantity': ['quantity', 'qty'], 'customer': ['customer', 'party'], 'supplier': ['supplier', 'party'], 'party': ['party', 'customer', 'supplier'], 'product': ['product'], 'rate': ['rate'], 'per rate': ['rate'], 'amount': ['amount'], 'date': ['date'], 'bill type': ['bill type'], 'bill no': ['bill no', 'bill number']};
    bool names(String l) {
      final n = norm(l);
      if (n.isEmpty) return false;
      final words = alias[n] ?? alias[n.split(' ').first] ?? [n];
      return words.any((w) => RegExp('\\b${RegExp.escape(w)}\\b').hasMatch(m));
    }
    FocusNode? hit;
    final named = [for (final n in o) if (_info[n] != null && names(_info[n]!.entryLabel)) n];
    if (named.isNotEmpty) hit = line != null && line >= 1 && line <= named.length ? named[line - 1] : named.first;
    hit ??= o.where((n) => _info[n]?.entryMissing ?? false).firstOrNull;
    if (hit == null) return false;
    final h = hit;
    EntryKeys.btn.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (h.context != null && h.canRequestFocus) {
        h.requestFocus();
        final c = h.context;
        if (c != null && c.mounted) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 150), alignment: .3);
      }
    });
    return true;
  }

  /// round 104: the form a message during its save belongs to (the open one on top)
  static EntryKeysState? get saving {
    for (final f in _forms.reversed) {
      if (f._isTop) return f;
    }
    return null;
  }

  Rect? _rectOf(BuildContext? c) {
    final r = c?.findRenderObject();
    if (r is! RenderBox || !r.attached || !r.hasSize) return null;
    return r.localToGlobal(Offset.zero) & r.size;
  }

  static int _reading(Rect a, Rect b) {
    final dy = a.center.dy - b.center.dy;
    if (dy.abs() > 14) return dy.sign.toInt();
    return a.left.compareTo(b.left);
  }

  /// the inputs that can take the cursor now, in reading order (top to bottom, then left to right); the inputs of an
  /// [EntryCol] stay together
  List<FocusNode> get order {
    final l = <(Rect, Rect, Object?, FocusNode)>[];
    for (final n in _nodes) {
      final c = n.context;
      if (c == null || !c.mounted || !n.canRequestFocus || n.skipTraversal) continue;
      final r = c.findRenderObject();
      if (r is! RenderBox || !r.attached || !r.hasSize || r.size.isEmpty) continue;
      final own = r.localToGlobal(Offset.zero) & r.size;
      final col = c.findAncestorStateOfType<_EntryColState>();
      final cr = col == null ? null : _rectOf(col.context);
      l.add((cr ?? own, own, cr == null ? null : col, n));
    }
    l.sort((a, b) {
      if (a.$3 != null && a.$3 == b.$3) return _reading(a.$2, b.$2);
      final g = _reading(a.$1, b.$1);
      return g != 0 ? g : _reading(a.$2, b.$2);
    });
    return [for (final x in l) x.$4];
  }

  FocusNode? _cur(List<FocusNode> o) {
    final p = FocusManager.instance.primaryFocus;
    if (p == null) return null;
    for (final n in o) {
      if (n == p || p.ancestors.contains(n)) return n;
    }
    return null;
  }

  /// moves on from [from] (or the input that has the cursor). [enter]: on the last input the Save button is chosen.
  /// Returns false when there is nothing to move to (the caller may then do its own thing).
  bool next({FocusNode? from, bool back = false, bool enter = false}) {
    final o = order;
    if (o.isEmpty) return false;
    final c = from != null && o.contains(from) ? from : _cur(o);
    final i = c == null ? -1 : o.indexOf(c);
    if (!back && i == o.length - 1) {
      if (widget.onSave != null) {
        toButtons();
        return true;
      }
      return false;
    }
    if (back && i <= 0) return i == 0;
    final t = o[i < 0 ? 0 : i + (back ? -1 : 1)];
    t.requestFocus();
    return true;
  }

  void focusFirst() {
    final o = order;
    if (o.isEmpty) return;
    (_first != null && o.contains(_first) ? _first! : o.first).requestFocus();
  }

  /// the inputs there are now (see [focusNewSince])
  Set<FocusNode> snap() => {..._nodes};

  /// after lines were added: the cursor goes to the first input that was not there before (e.g. the new line's Qty)
  void focusNewSince(Set<FocusNode> before) {
    void go() {
      if (!mounted) return;
      final n = order.where((x) => !before.contains(x) && !_taps.contains(x)).firstOrNull;
      n?.requestFocus();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => WidgetsBinding.instance.addPostFrameCallback((_) => go()));
  }

  /// the first input inside [area] (e.g. a line of the challan) gets the cursor – the product box is skipped, so the
  /// cursor lands on the Qty
  void focusInside(BuildContext area) {
    final ab = area.findRenderObject();
    if (ab is! RenderBox || !ab.attached) return;
    final ar = ab.localToGlobal(Offset.zero) & ab.size;
    for (final n in order) {
      if (_taps.contains(n)) continue;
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

  // ───── round 103: Save / Cancel by keyboard (no "Accept?" box) ─────
  bool get onButtons => EntryKeys.btn.value?.$1 == this && _self.hasPrimaryFocus;

  /// the Save button gets the keyboard: Enter saves, ← / → / Tab go to Cancel, Backspace back to the last input
  void toButtons([String which = 'save']) {
    if (widget.onSave == null) return;
    _self.requestFocus();
    EntryKeys.btn.value = (this, which);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = EntryBtn._ctx[which];
      if (c != null && c.mounted) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 150), alignment: .9);
    });
  }

  void _selfFocus() {
    if (!_self.hasPrimaryFocus && EntryKeys.btn.value?.$1 == this) EntryKeys.btn.value = null;
  }

  Future<void> save() async {
    if (widget.onSave == null) return;
    await saveOnce(this, widget.onSave!);
  }

  void cancel() {
    if (widget.onCancel != null) return widget.onCancel!();
    Navigator.of(context).maybePop();
  }

  /// kept for older callers: saves straight away (round 103 has no "Accept?" question)
  Future<void> ask() => save();

  @override
  void initState() {
    super.initState();
    _forms.add(this);
    FocusKeeper.install();
    _self.addListener(_selfFocus);
    if (!desktopApp || !widget.autoFocus) return;
    // after the page is laid out (and once more after the opening animation) the first input gets the cursor,
    // unless an input of the form already has it
    void go() {
      if (!mounted) return;
      if (widget.startOnSave && widget.onSave != null) {
        if (!onButtons) toButtons();
        return;
      }
      if (_cur(order) == null && !onButtons) focusFirst();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => WidgetsBinding.instance.addPostFrameCallback((_) => go()));
    Future.delayed(const Duration(milliseconds: 320), go);
  }

  @override
  void dispose() {
    _forms.remove(this);
    if (EntryKeys.btn.value?.$1 == this) EntryKeys.btn.value = null;
    _self.removeListener(_selfFocus);
    _self.dispose();
    super.dispose();
  }

  /// round 103: Backspace goes back to the input before (Tally) when the input is empty, its text is all selected
  /// (just came in) or the cursor is at its start. Otherwise it deletes as usual.
  bool _backOk() {
    final p = FocusManager.instance.primaryFocus;
    final c = p?.context;
    if (c == null) return true;
    final et = c.findAncestorStateOfType<EditableTextState>();
    if (et == null) return true; // a choice / box / button
    if (et.widget.maxLines != 1) {
      final v = et.textEditingValue;
      return v.text.isEmpty;
    }
    final v = et.textEditingValue, s = v.selection;
    if (v.text.isEmpty) return true;
    if (et.widget.readOnly) return true;
    if (!s.isValid) return false;
    if (s.isCollapsed) return s.baseOffset == 0;
    return s.start == 0 && s.end == v.text.length;
  }

  KeyEventResult _btnKey(KeyEvent e) {
    final hw = HardwareKeyboard.instance;
    final k = e.logicalKey;
    final which = EntryKeys.btn.value?.$2 ?? 'save';
    final enterKey = k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter || k == LogicalKeyboardKey.space;
    if (enterKey && !hw.isShiftPressed) {
      if (e is KeyRepeatEvent) return KeyEventResult.handled;
      if (which == 'cancel') {
        cancel();
      } else {
        save();
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.tab || k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
      EntryKeys.btn.value = (this, which == 'save' ? 'cancel' : 'save');
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.backspace || (enterKey && hw.isShiftPressed)) {
      EntryKeys.btn.value = null;
      final o = order;
      if (o.isNotEmpty) o.last.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    final ctrl = hw.isControlPressed || hw.isMetaPressed;
    final k = e.logicalKey;
    final enterKey = k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter;
    if (ctrl && enterKey && widget.onSave != null) {
      if (e is KeyDownEvent) save();
      return KeyEventResult.handled;
    }
    // round 148 (Tally): Ctrl + A accepts (saves) the voucher, like Ctrl + S
    if (ctrl && (k == LogicalKeyboardKey.keyS || k == LogicalKeyboardKey.keyA) && widget.onSave != null) {
      if (e is KeyDownEvent) save();
      return KeyEventResult.handled;
    }
    if (onButtons && !ctrl && !hw.isAltPressed) return _btnKey(e);
    if (e is! KeyDownEvent) {
      // a held Backspace deletes letters as usual; it does not run back through the form
      return KeyEventResult.ignored;
    }
    if (hw.isAltPressed && !ctrl && k == LogicalKeyboardKey.keyN && widget.onAdd != null) {
      widget.onAdd!();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.tab && !ctrl && !hw.isAltPressed) {
      // Tab / Shift + Tab go through the inputs only (the line's delete buttons and icons are skipped); Tab on the
      // last input → Save
      final o = order;
      if (_cur(o) != null && next(back: hw.isShiftPressed)) return KeyEventResult.handled;
      return KeyEventResult.ignored;
    }
    if (enterKey && hw.isShiftPressed && !ctrl) {
      if (_cur(order) != null && next(back: true)) return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.backspace && !ctrl && !hw.isAltPressed && !hw.isShiftPressed) {
      final o = order, c = _cur(o);
      if (c != null && o.indexOf(c) > 0 && _backOk()) {
        next(back: true);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    if (!desktopApp) return widget.child;
    return _EntryScope(
      s: this,
      child: Focus(focusNode: _self, onKeyEvent: _key, child: widget.child),
    );
  }
}

/// round 103 (desktop): the Save or Cancel button of an entry form. It shows a ring while the keyboard is on it (Enter
/// on the last input → Save; ← / → or Tab → Cancel). On the phone app it is just [child].
class EntryBtn extends StatefulWidget {
  /// 'save' or 'cancel'
  final String role;
  final Widget child;
  const EntryBtn.save({super.key, required this.child}) : role = 'save';
  const EntryBtn.cancel({super.key, required this.child}) : role = 'cancel';
  static final _ctx = <String, BuildContext>{};
  @override
  State<EntryBtn> createState() => _EntryBtnState();
}

class _EntryBtnState extends State<EntryBtn> {
  @override
  void dispose() {
    if (EntryBtn._ctx[widget.role] == context) EntryBtn._ctx.remove(widget.role);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!desktopApp) return widget.child;
    EntryBtn._ctx[widget.role] = context;
    return ValueListenableBuilder(
      valueListenable: EntryKeys.btn,
      builder: (_, v, child) {
        final on = v?.$2 == widget.role;
        return Container(
          key: ValueKey('entryBtn-${widget.role}${on ? '-on' : ''}'),
          foregroundDecoration: on
              ? BoxDecoration(
                  border: Border.all(color: C.tx, width: 2.5, strokeAlign: BorderSide.strokeAlignOutside),
                  borderRadius: BorderRadius.circular(9),
                )
              : null,
          child: child,
        );
      },
      child: widget.child,
    );
  }
}

/// round 103 (desktop): a box or button of an entry form that the keyboard can reach (the Product box of a line, Add
/// product). Enter opens it ([onOpen]); when nothing came of it (the page was closed with Esc) and [skipIfNone], the
/// cursor goes on to the next input. With [filled], Enter goes on and F2 / Space open it (change the product).
class KeyTap extends StatefulWidget {
  final Widget child;
  final FutureOr<void> Function()? onOpen;
  final bool filled, skipIfNone;
  /// round 104: the first time the keyboard reaches this (empty) box it opens by itself (the Product box of a Challan /
  /// Purchase line → the Select Product list), without Enter or a click
  final bool autoOpen;
  final String? hint;
  const KeyTap({super.key, required this.child, required this.onOpen, this.filled = false, this.skipIfNone = false, this.autoOpen = false, this.hint});

  /// round 104: turns [autoOpen] off everywhere (tests of the older keys)
  static bool autoOpenOff = false;
  @override
  State<KeyTap> createState() => _KeyTapState();
}

class _KeyTapState extends State<KeyTap> with EntryNode<KeyTap> {
  final focus = FocusNode(debugLabel: 'keyTap');
  @override
  FocusNode get entryFocus => focus;
  @override
  bool get entryTap => true;
  bool _busy = false, _autoDone = false;

  @override
  void initState() {
    super.initState();
    focus.addListener(() {
      if (mounted) setState(() {});
      // round 104: reached by the keyboard for the first time and still empty → open the list by itself
      if (focus.hasFocus && widget.autoOpen && !widget.filled && !_autoDone && !KeyTap.autoOpenOff && entry != null) {
        _autoDone = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && focus.hasFocus && !widget.filled) _open();
        });
      }
    });
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_busy || widget.onOpen == null) return;
    _busy = true;
    try {
      await widget.onOpen!();
    } finally {
      _busy = false;
    }
    if (!mounted || !widget.skipIfNone) return;
    // nothing was added (the cursor is still here a moment later): go on to the next input
    WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(milliseconds: 420), () {
          if (mounted && focus.hasFocus) entryEnter();
        }));
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isMetaPressed || hw.isAltPressed) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final enter = k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter;
    if (enter && !hw.isShiftPressed) {
      if (widget.filled) {
        entryEnter();
      } else {
        _open();
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.f2 || k == LogicalKeyboardKey.f4) {
      _open();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    if (entry == null) return widget.child;
    final on = focus.hasFocus;
    final box = Focus(
      focusNode: focus,
      onKeyEvent: _key,
      child: Container(
        foregroundDecoration: on
            ? BoxDecoration(
                border: Border.all(color: C.ac, width: 2, strokeAlign: BorderSide.strokeAlignOutside),
                borderRadius: BorderRadius.circular(9),
              )
            : null,
        child: widget.child,
      ),
    );
    final tip = widget.hint ?? (widget.filled ? 'Enter → next · F2 / Space change' : 'Enter opens');
    return Tooltip(message: on ? tip : '', waitDuration: const Duration(milliseconds: 500), child: box);
  }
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
  /// round 103: a box / button that opens a page (not where the cursor lands after a line is added)
  bool get entryTap => false;
  /// round 103: the input the cursor starts on when the form opens (e.g. the Bill type)
  bool get entryFirst => false;
  /// round 104: the input's label and whether it is required and still empty (see [EntryKeysState.focusMissing])
  String get entryLabel => '';
  bool get entryMissing => false;
  EntryKeysState? entry;
  /// round 104: the pop-up this input is in (when it is not in an entry form)
  ModalKeysState? modal;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final s = EntryKeys.of(context);
    if (!identical(s, entry)) {
      entry?.unregister(entryFocus);
      entry = s;
      s?.register(entryFocus, tap: entryTap, first: entryFirst, info: this);
    }
    final m = s == null ? ModalKeys.maybe(context) : null;
    if (!identical(m, modal)) {
      modal?.unregister(entryFocus);
      modal = m;
      m?.register(entryFocus);
    }
  }

  @override
  void dispose() {
    entry?.unregister(entryFocus);
    modal?.unregister(entryFocus);
    super.dispose();
  }

  /// Enter: the next input of the form (or the Save button after the last one); in a pop-up the next input, then its
  /// OK / Save (round 104); elsewhere the usual next focus
  void entryEnter() {
    if (entry != null && entry!.next(from: entryFocus, enter: true)) return;
    if (modal != null && modal!.next(from: entryFocus)) return;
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
  /// round 103: the cursor starts here when the form opens (the Bill type)
  final bool first;
  const KeyChoice({super.key, required this.v, required this.opts, required this.c, required this.child, this.first = false});
  @override
  State<KeyChoice> createState() => _KeyChoiceState();
}

class _KeyChoiceState extends State<KeyChoice> with EntryNode<KeyChoice> {
  final focus = FocusNode();
  @override
  FocusNode get entryFocus => focus;
  @override
  bool get entryFirst => widget.first;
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
    // round 103: nothing picked yet → ↓ / → picks the first choice, ↑ / ← the last
    if (i < 0) return widget.c(d > 0 ? o.first : o.last);
    widget.c(o[(i + d) % o.length]);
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
      // round 103: Enter with nothing picked takes the first choice (Tax Challan), then goes on
      if (!widget.opts.contains(widget.v) && widget.opts.isNotEmpty) widget.c(widget.opts.first);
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

// ───────────────────────── Round 104: pop-ups (modals) by keyboard ─────────────────────────
// Desktop app only. Every pop-up of the app (openModal, askConfirm, askPrompt, the GST + STP password, …) is a
// [ModalKeys] area:
//  • the first input gets the cursor when it opens; a pop-up with no input puts the keyboard on its OK / Save button
//    (drawn with a ring), so Enter presses it;
//  • Enter in an input goes to the next input; Enter in the LAST input goes to the OK / Save button (ring) – in a
//    pop-up with ONE input (a password, a name) Enter presses OK / Save at once;
//  • on the buttons: ← / → / Tab / ↑ / ↓ move between them, Enter / Space press, Backspace goes back to the last input;
//  • an entry form inside a pop-up (Receipt, Payment …) keeps its own keys ([EntryKeys]).
class ModalKeys extends StatefulWidget {
  final Widget child;
  const ModalKeys({super.key, required this.child});
  static ModalKeysState? maybe(BuildContext c) => desktopApp ? c.getInheritedWidgetOfExactType<_ModalScope>()?.s : null;
  @override
  State<ModalKeys> createState() => ModalKeysState();
}

class _ModalScope extends InheritedWidget {
  final ModalKeysState s;
  const _ModalScope({required this.s, required super.child});
  @override
  bool updateShouldNotify(_ModalScope old) => old.s != s;
}

class _MBtn {
  final VoidCallback onTap;
  final bool primary;
  final String label;
  _MBtn(this.onTap, this.primary, [this.label = '']);
}

class ModalKeysState extends State<ModalKeys> {
  final _nodes = <FocusNode>{};
  final _btns = <Element, _MBtn>{};
  /// the button the keyboard is on (ring), null = on the inputs
  final chosen = ValueNotifier<Element?>(null);
  late final FocusNode _self = FocusNode(debugLabel: 'modalKeys', skipTraversal: true);
  FocusNode? _last;

  void register(FocusNode n) {
    _nodes.add(n);
    n.addListener(() => _seen(n));
  }

  void _seen(FocusNode n) {
    if (n.hasFocus && _nodes.contains(n)) _last = n;
  }

  void unregister(FocusNode n) {
    _nodes.remove(n);
    if (_last == n) _last = null;
  }

  /// a Btn of this pop-up (called from its build); [onTap] null = disabled
  void button(BuildContext c, VoidCallback? onTap, bool primary, [String label = '']) {
    final e = c as Element;
    if (onTap == null) {
      _btns.remove(e);
      if (chosen.value == e) chosen.value = null;
    } else {
      _btns[e] = _MBtn(onTap, primary, label);
    }
  }

  void forget(BuildContext c) {
    _btns.remove(c);
    if (chosen.value == c) chosen.value = null;
  }

  static Rect? _rect(BuildContext? c) {
    if (c == null || !c.mounted) return null;
    final r = c.findRenderObject();
    if (r is! RenderBox || !r.attached || !r.hasSize || r.size.isEmpty) return null;
    return r.localToGlobal(Offset.zero) & r.size;
  }

  List<FocusNode> get order {
    final l = <(Rect, FocusNode)>[];
    for (final n in _nodes) {
      if (!n.canRequestFocus || n.skipTraversal) continue;
      final r = _rect(n.context);
      if (r != null) l.add((r, n));
    }
    l.sort((a, b) => EntryKeysState._reading(a.$1, b.$1));
    return [for (final x in l) x.$2];
  }

  List<Element> get buttons {
    final l = <(Rect, Element)>[];
    for (final e in _btns.keys.toList()) {
      if (!e.mounted) {
        _btns.remove(e);
        continue;
      }
      final r = _rect(e);
      if (r != null) l.add((r, e));
    }
    l.sort((a, b) => EntryKeysState._reading(a.$1, b.$1));
    return [for (final x in l) x.$2];
  }

  /// the OK / Save of the pop-up: its last primary button, else the last button of its bottom row
  Element? get defaultBtn {
    final b = buttons;
    if (b.isEmpty) return null;
    final p = b.where((e) => _btns[e]!.primary).toList();
    return p.isNotEmpty ? p.last : b.last;
  }

  bool get onButtons => chosen.value != null && _self.hasPrimaryFocus;

  void toButtons([Element? e]) {
    final t = e ?? defaultBtn;
    if (t == null) return;
    chosen.value = t;
    _self.requestFocus();
  }

  /// round 149: the keyboard onto the pop-up's button named [label] (the filter's Reset); false when there is none
  bool chooseButton(String label) {
    final e = buttons.where((x) => _btns[x]?.label.toLowerCase() == label.toLowerCase()).firstOrNull;
    if (e == null) return false;
    toButtons(e);
    return true;
  }

  void press([Element? e]) {
    final t = e ?? defaultBtn;
    final b = t == null ? null : _btns[t];
    chosen.value = null;
    b?.onTap();
  }

  /// Enter in an input of the pop-up
  bool next({FocusNode? from, bool back = false}) {
    final o = order;
    final p = FocusManager.instance.primaryFocus;
    final c = from != null && o.contains(from) ? from : o.where((n) => n == p || (p != null && p.ancestors.contains(n))).firstOrNull;
    final i = c == null ? -1 : o.indexOf(c);
    if (back) {
      if (i > 0) {
        o[i - 1].requestFocus();
        return true;
      }
      return false;
    }
    if (i >= 0 && i < o.length - 1) {
      o[i + 1].requestFocus();
      return true;
    }
    if (defaultBtn == null) return false;
    if (o.length <= 1) {
      press();
    } else {
      toButtons();
    }
    return true;
  }

  /// nothing of the pop-up has the keyboard: the first input (or the last one used), else its OK button
  void focusStart({bool restore = false}) {
    if (!mounted) return;
    final p = FocusManager.instance.primaryFocus;
    if (p != null && (p == _self || p.ancestors.contains(_self))) return;
    final o = order;
    if (o.isNotEmpty) {
      (restore && _last != null && o.contains(_last) ? _last! : o.first).requestFocus();
    } else if (defaultBtn != null) {
      toButtons();
    } else {
      _self.requestFocus();
    }
  }

  bool get _isTop {
    if (!mounted) return false;
    final r = ModalRoute.of(context);
    return r == null || r.isCurrent;
  }

  @override
  void initState() {
    super.initState();
    _scopes.add(this);
    FocusKeeper.install();
    _self.addListener(() {
      if (!_self.hasPrimaryFocus && chosen.value != null) chosen.value = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => WidgetsBinding.instance.addPostFrameCallback((_) => focusStart()));
    _t = Timer(const Duration(milliseconds: 260), focusStart); // once more after the opening animation
  }

  Timer? _t;

  @override
  void dispose() {
    _t?.cancel();
    _scopes.remove(this);
    _self.dispose();
    chosen.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isMetaPressed || hw.isAltPressed) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final enter = k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter;
    if (onButtons) {
      if ((enter || k == LogicalKeyboardKey.space) && !hw.isShiftPressed) {
        if (e is KeyDownEvent) press(chosen.value);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.tab || k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
        final b = buttons;
        if (b.isNotEmpty) {
          final i = b.indexOf(chosen.value!);
          final back = k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowUp || (k == LogicalKeyboardKey.tab && hw.isShiftPressed);
          chosen.value = b[((i < 0 ? 0 : i) + (back ? -1 : 1)) % b.length];
        }
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.backspace || (enter && hw.isShiftPressed)) {
        final o = order;
        if (o.isNotEmpty) {
          chosen.value = null;
          (_last != null && o.contains(_last) ? _last! : o.last).requestFocus();
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    }
    if (!enter || hw.isShiftPressed || e is! KeyDownEvent) return KeyEventResult.ignored;
    // Enter with nothing of the pop-up's own inputs / buttons under the keyboard (the pop-up itself): OK / Save
    final p = FocusManager.instance.primaryFocus;
    if (p == null || p == _self || p is FocusScopeNode) {
      if (defaultBtn == null) return KeyEventResult.ignored;
      press();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    if (!desktopApp) return widget.child;
    return _ModalScope(s: this, child: Focus(focusNode: _self, onKeyEvent: _key, child: widget.child));
  }
}

final _scopes = <ModalKeysState>[];
final _forms = <EntryKeysState>[];

/// round 104 (desktop): the ring of a pop-up's button while the keyboard is on it (wraps [Btn])
class ModalBtnRing extends StatelessWidget {
  final Widget child;
  final BuildContext owner;
  final ModalKeysState s;
  const ModalBtnRing({super.key, required this.child, required this.owner, required this.s});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Element?>(
        valueListenable: s.chosen,
        builder: (_, v, ch) => Container(
          key: v == owner ? const ValueKey('modalBtn-on') : null,
          foregroundDecoration: v == owner
              ? BoxDecoration(border: Border.all(color: C.tx, width: 2.5, strokeAlign: BorderSide.strokeAlignOutside), borderRadius: BorderRadius.circular(9))
              : null,
          child: ch,
        ),
        child: child,
      );
}

/// round 104 (desktop): the keyboard is never left nowhere. When nothing has it any more (a click on an empty part of
/// the window, a button that was clicked went away, a pop-up closed) it goes back to the input last used in the open
/// pop-up, else in the entry form of the page, else to that form's first input.
class FocusKeeper {
  static FocusManager? _on;
  static void install() {
    if (!desktopApp || identical(_on, FocusManager.instance)) return;
    _on = FocusManager.instance;
    FocusManager.instance.addListener(_changed);
  }

  static bool get _lost {
    final p = FocusManager.instance.primaryFocus;
    if (p == null || p is FocusScopeNode) return true;
    // the form itself (not on its Save / Cancel) or the pop-up itself (not on a button): nothing to type into
    if (_forms.any((f) => f._self == p && EntryKeys.btn.value?.$1 != f)) return true;
    if (_scopes.any((m) => m._self == p && m.chosen.value == null)) return true;
    return false;
  }

  static void _changed() {
    if (!_lost) return;
    // two frames later (no timer): a pop-up that is opening, or a click that is moving the keyboard, wins
    WidgetsBinding.instance.addPostFrameCallback((_) => WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_lost) restore();
        }));
    WidgetsBinding.instance.scheduleFrame();
  }

  /// gives the keyboard back; returns true when something took it
  static bool restore() {
    for (final m in _scopes.reversed) {
      if (m._isTop) {
        m.focusStart(restore: true);
        return true;
      }
    }
    if (_scopes.any((m) => m.mounted)) return false; // a pop-up is open but not on top (e.g. a menu over it)
    for (final f in _forms.reversed) {
      if (f._isTop) {
        f.restoreFocus();
        return true;
      }
    }
    return false;
  }
}
