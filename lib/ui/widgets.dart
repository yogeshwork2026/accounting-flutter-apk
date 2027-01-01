// Port of src/ui.jsx: Card, Stat, Tbl, Fld, Combo / Pick, Seg, Tabs, Modal (dialog or full page), Pager,
// FilterBar, toasts, confirm / prompt, status and bill tags, avatars, empty state, loaders, form sections.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/gestures.dart' show PointerScrollEvent, PointerSignalEvent, PointerEvent, GestureBinding, DeviceGestureSettings, HorizontalDragGestureRecognizer, kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox, RenderTable, TableCellParentData;
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../core/api.dart';
import '../core/search.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/voice.dart';
import 'icons.dart';
import '../pages/party_picker.dart' show PartyFilterBox;
import 'entry_keys.dart';
import 'keep_place.dart';
import 'theme.dart';
import 'voice_dialog.dart';

export 'entry_keys.dart';
export 'keep_place.dart';

final navKey = GlobalKey<NavigatorState>();

/// the navigator inside the app shell's main area (desktop): full-page forms open here so the header and sidebar stay visible
final shellNavKey = GlobalKey<NavigatorState>();
bool shellNavCanPop() => shellNavKey.currentState?.canPop() ?? false;
BuildContext get rootCtx => navKey.currentContext!;

// ───────── hover helper ─────────
/// round 147: set by FocusGuard – ↓ on a page's main button puts the keyboard on the page's list (true when it did)
bool Function(FocusNode from)? mainToList;
/// round 147: set by FocusGuard – the keyboard onto the main button of the page / pop-up of [c] (true when it did)
bool Function(BuildContext c)? focusMainHook;
/// round 148: opens the Keyboard shortcuts list (set by the shell; Settings › Keyboard Shortcuts)
void Function()? openKeyHelpHook;

class Hover extends StatefulWidget {
  final Widget Function(bool hover) builder;
  final VoidCallback? onTap;
  final MouseCursor? cursor;
  /// round 141 (desktop app): the keyboard can reach it (Tab, the arrows) and Enter / Space press it, with a purple
  /// ring while it has the keyboard. False for things that have their own keys (a card, a choice row, a dropdown).
  final bool focusable;
  /// round 141: the corner radius of the keyboard ring
  final double ring;
  /// round 147 (desktop app): the page's main button (e.g. "+ New Challan") – the keyboard starts on it when a page opens
  final bool main;
  /// round 149: a keyboard node given from outside (kept by its owner)
  final FocusNode? focusNode;
  const Hover({super.key, required this.builder, this.onTap, this.cursor, this.focusable = true, this.ring = 8, this.main = false, this.focusNode});
  @override
  State<Hover> createState() => _HoverState();
}

class _HoverState extends State<Hover> {
  bool h = false;
  /// round 141: has the keyboard
  bool f = false;
  /// round 146: it got the keyboard from a mouse click – no ring until a key is pressed on it
  bool _quiet = false;
  FocusNode? _fn;
  _TblKeysState? _tbl;
  FocusNode get fn => widget.focusNode ?? (_fn ??= FocusNode(debugLabel: 'button'));

  /// round 151: the pages' main buttons ("+ New …") – Alt + A (Tally: Add voucher) presses the one in front
  static final _mains = <_HoverState>{};

  @override
  void dispose() {
    _mains.remove(this);
    _tbl?.acts.remove(_fn);
    _tbl?.acts.remove(widget.focusNode);
    _fn?.dispose();
    super.dispose();
  }

  /// round 141: is it inside something that already takes the keyboard (a Dashboard card, an entry form, a pop-up
  /// with its own keys, a dropdown)? Then that one keeps the keys and this is not a stop of its own. Inside an entry
  /// list the buttons of a row are reached with → from the row (not with Tab).
  bool _owned() {
    final p = Focus.maybeOf(context, createDependency: false);
    if (p == null || p is FocusScopeNode || !p.canRequestFocus) return false;
    final t = context.findAncestorStateOfType<_TblKeysState>();
    return t == null || !identical(t.focus, p);
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return e is KeyRepeatEvent && _isEnter(e.logicalKey) ? KeyEventResult.handled : KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isMetaPressed || hw.isAltPressed || hw.isShiftPressed) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (_quiet) setState(() => _quiet = false); // the keyboard is used here now: the ring shows
    // round 147: ↓ on the page's main button goes down into the page's list of entries
    if (k == LogicalKeyboardKey.arrowDown && fn.debugLabel == 'main button' && mainToList != null && mainToList!(fn)) return KeyEventResult.handled;
    if (_isEnter(k) || k == LogicalKeyboardKey.space) {
      widget.onTap?.call();
      return KeyEventResult.handled;
    }
    // a button of an entry list's row: ← / → the next button of the row, ↑ / ↓ / Esc back to the rows
    final t = _tbl;
    if (t != null && t.mounted) return t.actKey(fn, k);
    return KeyEventResult.ignored;
  }

  static bool _isEnter(LogicalKeyboardKey k) => k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter;

  @override
  Widget build(BuildContext context) {
    final keys = desktopApp && widget.onTap != null && widget.focusable && !_owned();
    final t = keys ? context.findAncestorStateOfType<_TblKeysState>() : null;
    if (keys) fn.debugLabel = widget.main && t == null ? 'main button' : 'button';
    if (keys && widget.main && t == null) {
      _mains.add(this);
    } else {
      _mains.remove(this);
    }
    if (!identical(t, _tbl)) {
      _tbl?.acts.remove(fn);
      _tbl = t;
      if (t != null) t.acts.add(fn);
    }
    final ring = keys && f && !_quiet;
    Widget child = widget.builder(h || ring);
    if (ring) {
      child = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(widget.ring), border: Border.all(color: C.ac, width: 2)),
        child: child,
      );
    }
    final w = MouseRegion(
      cursor: widget.cursor ?? (widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer),
      onEnter: (_) => setState(() => h = true),
      onExit: (_) => setState(() => h = false),
      // round 146 (desktop app): a click also gives this button the keyboard, so Tab / the arrows go on from what was
      // clicked (they used to go on from wherever the keyboard had been, or from the top of the page)
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap == null
            ? null
            : () {
                if (keys && !fn.hasFocus && fn.canRequestFocus) {
                  _quiet = true;
                  fn.requestFocus();
                }
                widget.onTap!();
              },
        child: child,
      ),
    );
    if (!keys) {
      if (f) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? setState(() => f = false) : null);
      return w;
    }
    return Focus(
      focusNode: fn,
      // the buttons of a list's rows are not Tab stops (Tab goes from row to row); → reaches them
      skipTraversal: t != null,
      onKeyEvent: _key,
      onFocusChange: (v) {
        setState(() {
          f = v;
          if (!v) _quiet = false;
        });
        if (v) keepInView(context);
      },
      child: w,
    );
  }
}

/// round 141: brings what has the keyboard into view (the page scrolls to it when it is off the screen)
void keepInView(BuildContext c) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!c.mounted) return;
    final r = c.findRenderObject();
    if (r is! RenderBox || !r.attached) return;
    Scrollable.ensureVisible(c, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd, duration: const Duration(milliseconds: 90));
    Scrollable.ensureVisible(c, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart, duration: const Duration(milliseconds: 90));
  });
}

// ───────── text helpers ─────────
class T extends StatelessWidget {
  final String text;
  final double? size;
  final FontWeight w;
  final Color? color;
  final int? lines;
  final TextAlign? align;
  final double? ls, height;
  final bool ellipsis;
  const T(
    this.text, {
    super.key,
    this.size,
    this.w = FontWeight.w400,
    this.color,
    this.lines,
    this.align,
    this.ls,
    this.height,
    this.ellipsis = false,
  });
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: ts(size: size, w: w, color: color, ls: ls, height: height),
    maxLines: lines ?? (ellipsis ? 1 : null),
    overflow: ellipsis ? TextOverflow.ellipsis : null,
    textAlign: align,
    softWrap: lines != 1,
  );
}

Widget muted(String s, {double? size}) => T(s, size: size ?? Z.fsSm, color: C.mu);
Widget bold(String s, {double? size, Color? color}) => T(s, size: size, w: FontWeight.w600, color: color);
Widget gap([double w = 8]) => SizedBox(width: w, height: w);

/// "₹1,234.00" money text, coloured: tone 'bad' | 'ok' | null
Widget moneyT(dynamic v, {String? tone, FontWeight w = FontWeight.w400, String suffix = ''}) => T(
  money(v) + suffix,
  w: w,
  color: tone == 'bad'
      ? C.bad
      : tone == 'ok'
      ? C.ok
      : null,
);

// ───────── tiles, tags, avatars ─────────
class Tile extends StatelessWidget {
  final String ic;
  final String c;
  final double box, icon, radius;
  const Tile(this.ic, {super.key, this.c = 'blue', this.box = 40, this.icon = 18, this.radius = 11});
  @override
  Widget build(BuildContext context) {
    final col = C.tc(c);
    return Container(
      width: box,
      height: box,
      decoration: BoxDecoration(color: col.withValues(alpha: .11), borderRadius: BorderRadius.circular(radius)),
      alignment: Alignment.center,
      child: Ic(ic, size: icon, color: col),
    );
  }
}

class Tag extends StatelessWidget {
  final String text;
  final String? icon;
  final Color? fg, bg, border;
  const Tag(this.text, {super.key, this.icon, this.fg, this.bg, this.border});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 1),
    decoration: BoxDecoration(
      color: bg ?? C.mutedBg,
      border: Border.all(color: border ?? C.bdIn),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[Ic(icon!, size: 11, color: fg ?? C.tx2), const SizedBox(width: 4)],
        Text(
          text,
          style: ts(size: Z.fsXs, w: FontWeight.w600, color: fg ?? C.tx2, height: 1.7),
        ),
      ],
    ),
  );
}

const _stIc = {
  'Pending': 'Clock',
  'Approved': 'CheckCircle',
  'Open': 'FileText',
  'Converted': 'ArrowRight',
  'Cancelled': 'Ban',
};
Widget statusTag(String s) {
  final c = C;
  final (fg, bg, bd) = switch (s) {
    'Pending' || 'Open' => (c.warn, c.warnBg, c.warnBd),
    'Dispatched' => (c.info, c.infoBg, c.infoBd),
    'Approved' || 'Converted' => (c.ok, c.okBg, c.okBd),
    'Cancelled' => (c.bad, c.badBg, c.badBd),
    _ => (c.tx2, c.mutedBg, c.bdIn),
  };
  return Tag(s, icon: _stIc[s] ?? 'Clock', fg: fg, bg: bg, border: bd);
}

Widget billTag(String? b) {
  final c = C;
  const ic = {'GST': 'FileText', 'CASH': 'Banknote', 'ADV': 'Wallet', 'OB': 'Scale'};
  final label = {'GST': 'GST', 'ADV': 'Advance', 'OB': 'Opening'}[b] ?? 'STP';
  final (fg, bg, bd) = switch (b) {
    'GST' => (c.info, c.infoBg, c.infoBd),
    'ADV' => (c.vio, c.vioBg, c.vioBd),
    'OB' => (c.tx2, c.mutedBg, c.bdIn),
    _ => (c.warn, c.warnBg, c.warnBd),
  };
  return Tag(label, icon: ic[b] ?? 'Banknote', fg: fg, bg: bg, border: bd);
}

String initials(dynamic n) {
  final w = str(n.toString().isEmpty ? '?' : n)
      .split(RegExp(r'\s+'))
      .where((x) => x.isNotEmpty)
      .map((x) => x[0])
      .join();
  return (w.length > 2 ? w.substring(0, 2) : w).toUpperCase();
}

int hashN(String s) => s.codeUnits.fold(0, (a, c) => a + c);
const _avGrad = [
  [Color(0xFF76A7F7), Color(0xFF3870E3)],
  [Color(0xFF6AD3B5), Color(0xFF238C6E)],
  [Color(0xFFB49CF0), Color(0xFF7C5CC4)],
  [Color(0xFFF3C27A), Color(0xFFBE8228)],
  [Color(0xFF7FD3E0), Color(0xFF288CA0)],
  [Color(0xFFF5A3B0), Color(0xFFC83C50)],
];

const _kGrad = [
  [Color(0xFF28C76F), Color(0xFF48DA89)],
  [Color(0xFFFF9F43), Color(0xFFFFB269)],
  [Color(0xFF00BAD1), Color(0xFF33C8DA)],
  [Color(0xFFEA5455), Color(0xFFF08182)],
  [Color(0xFF808390), Color(0xFFA8AAB4)],
];

class Avatar extends StatelessWidget {
  final String name;
  final double size, radius, font;
  final bool brand; // brand gradient (user avatar) instead of the name colour
  final bool k; // dashboard list palette (.k-li-av)
  const Avatar(
    this.name, {
    super.key,
    this.size = 24,
    this.radius = 999,
    this.font = 9.5,
    this.brand = false,
    this.k = false,
  });
  @override
  Widget build(BuildContext context) {
    final n = hashN(name) % 6;
    final g = brand || (k && n == 0)
        ? [C.logo, C.ac]
        : k
        ? _kGrad[n - 1]
        : _avGrad[n];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(math.min(radius, size / 2)),
        gradient: LinearGradient(colors: g, begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      child: Text(
        initials(name),
        style: ts(size: font, w: FontWeight.w700, color: Colors.white, ls: .2, height: 1),
      ),
    );
  }
}

/// name with a coloured initials avatar (parties, users)
class Who extends StatelessWidget {
  final String n;
  final String? s;

  /// round 21: the name in red (payment due), with [tip] on hover / long press
  final bool red;
  final String? tip;

  /// round 131: the due step – 'orange' (30 days), 'red' (more than 40), 'blink' (more than 50, the name blinks),
  /// 'lock' (60 days: account locked, a lock after the name). Wins over [red] when given.
  final String level;
  const Who(this.n, {super.key, this.s, this.red = false, this.tip, this.level = ''});
  @override
  Widget build(BuildContext context) {
    final lv = level.isNotEmpty ? level : (red ? 'red' : '');
    final col = dueTone(lv);
    Widget name = Text(
      n,
      style: ts(w: FontWeight.w600, color: col),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    if (lv == 'blink' || lv == 'lock') name = Blink(child: name);
    final w = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Avatar(n),
        const SizedBox(width: 8),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: name),
                if (lv == 'lock') ...[const SizedBox(width: 4), const LockedTag()],
              ]),
              if (s != null && s!.isNotEmpty)
                Text(
                  s!,
                  style: ts(size: Z.fsXs, color: col != null ? col.withValues(alpha: .8) : C.mu, height: 1.1),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
        ),
      ],
    );
    return tip == null || tip!.isEmpty ? w : Tooltip(message: tip!, child: w);
  }
}

/// round 136: "🔒 Locked" after the name of a party whose oldest unpaid entry is 60 days old or more
class LockedTag extends StatelessWidget {
  const LockedTag({super.key});
  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('lockedTag'),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(color: C.bad.withValues(alpha: .12), borderRadius: BorderRadius.circular(5), border: Border.all(color: C.bad.withValues(alpha: .5))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Ic('Lock', size: 10.5, color: C.bad),
          const SizedBox(width: 3),
          Text('Locked', style: ts(size: 10.5, w: FontWeight.w700, color: C.bad, height: 1.1)),
        ]),
      );
}

/// round 136: a party's name as plain text in the colour of its due step – orange at 30 days, red after 40, blinking
/// after 50, and "Locked" after it at 60 (Debtor Aging, Debtors & Creditors)
class DueName extends StatelessWidget {
  final String n, level;
  final String? tip;
  final TextStyle? style;
  final int maxLines;
  const DueName(this.n, {super.key, this.level = '', this.tip, this.style, this.maxLines = 1});
  @override
  Widget build(BuildContext context) {
    final col = dueTone(level);
    final base = style ?? ts(w: FontWeight.w700);
    Widget name = Text(n, maxLines: maxLines, overflow: TextOverflow.ellipsis, style: col == null ? base : base.copyWith(color: col));
    if (level == 'blink' || level == 'lock') name = Blink(child: name);
    final w = level == 'lock'
        ? Wrap(spacing: 5, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [name, const LockedTag()])
        : name;
    return tip == null || tip!.isEmpty ? w : Tooltip(message: tip!, child: w);
  }
}

/// round 131: the colour of a due step ('' → none)
Color? dueTone(String level) => switch (level) {
      'orange' => C.warn,
      'red' || 'blink' || 'lock' => C.bad,
      _ => null,
    };

/// round 131: a party more than 50 days due – its name blinks (fades in and out)
class Blink extends StatefulWidget {
  final Widget child;
  /// round 178: how far it fades (a whole Dashboard card fades less than a name)
  final double low;
  const Blink({super.key, required this.child, this.low = .2});
  @override
  State<Blink> createState() => _BlinkState();
}

class _BlinkState extends State<Blink> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 700))..repeat(reverse: true);
  late final Animation<double> _a = Tween(begin: 1.0, end: widget.low).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut));
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _a, child: widget.child);
}

// ───────── buttons ─────────
enum BtnKind { normal, primary, bad }

/// round 65 (desktop app): the buttons inside show as square icons; the button's name (and its tip) shows on hover.
/// Put around the Action column of a desktop table by [Tbl]; a button with no icon gets one from its name.
class IconActs extends InheritedWidget {
  const IconActs({super.key, required super.child});
  static bool on(BuildContext c) => c.dependOnInheritedWidgetOfExactType<IconActs>() != null;
  @override
  bool updateShouldNotify(IconActs old) => false;
}

/// the icon for a button that has none, from its name (Approve → Check …); null keeps the text
String? actIconOf(String label) {
  final l = label.toLowerCase().trim();
  const m = [
    ['approve', 'Check'], ['accept', 'Check'], ['edit', 'Pencil'], ['change', 'Pencil'], ['delete', 'Trash'], ['remove', 'Trash'],
    ['detail', 'Eye'], ['view', 'Eye'], ['open', 'Eye'], ['show', 'Eye'], ['print', 'Printer'], ['pdf', 'Download'], ['download', 'Download'],
    ['share', 'Share2'], ['ledger', 'BookMarked'], ['restore', 'RotateCcw'], ['return', 'RotateCcw'], ['cancel', 'Ban'], ['reject', 'X'],
    ['decline', 'X'], ['convert', 'Repeat'], ['receipt', 'ArrowDownLeft'], ['pay', 'Wallet'], ['collect', 'Wallet'], ['copy', 'FileText'],
    ['duplicate', 'FileText'], ['bilty', 'Truck'], ['stock', 'Layers'], ['history', 'Clock'], ['statement', 'FileText'], ['send', 'Send'],
  ];
  for (final x in m) {
    if (l.startsWith(x[0]) || l.contains(' ${x[0]}')) return x[1];
  }
  return null;
}

class Btn extends StatelessWidget {
  final String? label;
  final String? icon;
  final VoidCallback? onTap;
  final BtnKind kind;
  final bool sm, full;
  final String? tip;
  final double? height;
  /// round 141 (desktop app): false → the keyboard does not stop here (a button that has a key of its own)
  final bool focusable;
  /// round 149: the button's keyboard node, so a key elsewhere can send the keyboard here (the filter's Reset)
  final FocusNode? focusNode;
  const Btn(
    this.label, {
    super.key,
    this.icon,
    this.onTap,
    this.kind = BtnKind.normal,
    this.sm = false,
    this.full = false,
    this.tip,
    this.height,
    this.focusable = true,
    this.focusNode,
  });
  const Btn.primary(
    this.label, {
    super.key,
    this.icon,
    this.onTap,
    this.sm = false,
    this.full = false,
    this.tip,
    this.height,
    this.focusable = true,
    this.focusNode,
  }) : kind = BtnKind.primary;
  const Btn.bad(
    this.label, {
    super.key,
    this.icon,
    this.onTap,
    this.sm = false,
    this.full = false,
    this.tip,
    this.height,
    this.focusable = true,
    this.focusNode,
  }) : kind = BtnKind.bad;

  /// round 65: the square icon of a desktop Action column (name on hover)
  Widget _iconOnly(String ic) {
    final c = C, dis = onTap == null;
    final name = (label ?? '').trim();
    final msg = [if (name.isNotEmpty) name, if (tip != null && tip!.trim().isNotEmpty && tip!.trim() != name) tip!.trim()].join(' – ');
    final w = Hover(
      onTap: onTap,
      focusable: focusable,
      ring: 7,
      cursor: dis ? SystemMouseCursors.forbidden : SystemMouseCursors.click,
      builder: (h) {
        final prim = kind == BtnKind.primary, bad = kind == BtnKind.bad;
        return Opacity(
          opacity: dis ? .45 : 1,
          child: Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: prim ? (h && !dis ? c.acH : c.ac) : (h && !dis ? (bad ? c.badBg : c.mutedBg) : c.card),
              border: Border.all(color: prim ? (h && !dis ? c.acH : c.ac) : (h && !dis ? (bad ? c.badBd : c.bdInH) : c.bdIn)),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Ic(ic, size: 14, color: prim ? Colors.white : (bad ? c.bad : (h && !dis ? c.tx : c.tx2))),
          ),
        );
      },
    );
    return msg.isEmpty ? w : Tooltip(message: msg, waitDuration: const Duration(milliseconds: 250), child: w);
  }

  @override
  Widget build(BuildContext context) {
    final c = C;
    final dis = onTap == null;
    if (!full && IconActs.on(context)) {
      final ic = icon ?? actIconOf(label ?? '');
      if (ic != null) return _iconOnly(ic);
    }
    // round 104 (desktop): a button with a name in a pop-up – Enter / the arrows can reach it (ModalKeys)
    final mk = ModalKeys.maybe(context);
    final inModal = mk != null && label != null && label!.trim().isNotEmpty;
    if (inModal) mk.button(context, onTap, kind == BtnKind.primary, label!.trim());
    final w0 = Hover(
      onTap: onTap,
      focusNode: focusNode,
      focusable: focusable && !inModal,
      // round 147: a primary button with a name and an icon ("+ New Challan", "Dispatch" …) is the page's main button
      main: kind == BtnKind.primary && icon != null && (label ?? '').trim().isNotEmpty && !RegExp(r'^\d+$').hasMatch(label!.trim()),
      cursor: dis ? SystemMouseCursors.forbidden : SystemMouseCursors.click,
      builder: (h) {
        final prim = kind == BtnKind.primary;
        final bg = prim
            ? (h && !dis ? c.acH : c.ac)
            : (h && !dis ? (kind == BtnKind.bad ? c.badBg : c.mutedBg) : c.card);
        final bd = prim ? (h && !dis ? c.acH : c.ac) : (h && !dis ? (kind == BtnKind.bad ? c.badBd : c.bdInH) : c.bdIn);
        final fg = prim
            ? Colors.white
            : kind == BtnKind.bad
            ? c.bad
            : c.tx;
        final icCol = prim
            ? Colors.white
            : kind == BtnKind.bad
            ? c.bad
            : c.mu;
        return Opacity(
          opacity: dis ? .5 : 1,
          child: Container(
            height:
                height ??
                (full
                    ? 40
                    : sm
                    ? 26
                    : Z.hBtn),
            padding: EdgeInsets.symmetric(horizontal: sm ? 9 : (label == null || label!.isEmpty ? 8 : 14)),
            decoration: BoxDecoration(
              color: bg,
              border: Border.all(color: bd),
              borderRadius: BorderRadius.circular(sm ? 7 : 8),
              boxShadow: prim
                  ? [BoxShadow(color: c.ac.withValues(alpha: .32), offset: const Offset(0, 2), blurRadius: 6)]
                  : null,
            ),
            child: Row(
              mainAxisSize: full ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) Ic(icon!, size: sm ? 12 : 14, color: icCol),
                if (icon != null && label != null && label!.isNotEmpty) SizedBox(width: sm ? 4 : 7),
                if (label != null && label!.isNotEmpty)
                  Text(
                    label!,
                    style: ts(
                      size: full ? 13 : (sm ? Z.fsSm : Z.fs),
                      w: FontWeight.w600,
                      color: fg,
                      ls: 0,
                      height: 1.2,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
    final w = inModal ? ModalBtnRing(owner: context, s: mk, child: w0) : w0;
    return tip != null ? Tooltip(message: tip!, child: w) : w;
  }
}

/// icon-only button (.ib)
class IconBtn extends StatelessWidget {
  final String icon;
  final VoidCallback? onTap;
  final String? tip;
  final double size, box;
  final Widget? badge;
  final bool border;
  const IconBtn(
    this.icon, {
    super.key,
    this.onTap,
    this.tip,
    this.size = 17,
    this.box = 30,
    this.badge,
    this.border = false,
  });
  @override
  Widget build(BuildContext context) {
    final w = Hover(
      onTap: onTap,
      builder: (h) => Container(
        width: box,
        height: box,
        decoration: BoxDecoration(
          color: h ? C.mutedBg : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border ? C.bd : Colors.transparent),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Ic(icon, size: size, color: h ? C.tx : C.mu),
            if (badge != null) Positioned(top: -2, right: -4, child: badge!),
          ],
        ),
      ),
    );
    return tip != null ? Tooltip(message: tip!, child: w) : w;
  }
}

class LinkBtn extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  const LinkBtn(this.text, {super.key, this.onTap});
  @override
  Widget build(BuildContext context) => Hover(
    onTap: onTap,
    builder: (h) => Text(
      text,
      style: ts(color: C.acTx, w: FontWeight.w600, deco: h ? TextDecoration.underline : null),
    ),
  );
}

// ───────── cards ─────────
class AppCard extends StatelessWidget {
  final String? title;
  final String? ic;
  final Widget? action;
  final Widget child;
  final EdgeInsets? pad;

  /// round 30: phone – the card's own box is dropped (the rows inside are cards already, so no card inside a card);
  /// [box] true keeps it
  final bool box;
  const AppCard({super.key, this.title, this.ic, this.action, required this.child, this.pad, this.box = false, this.oneLine = false});
  /// round 42: title and action on one line – a long title is cut with "…" so the action never drops to the next line
  final bool oneLine;
  @override
  Widget build(BuildContext context) {
    final icon = ic ?? (title != null ? iconFor(title!)[0] : 'FileText');
    final flat = isPhone(context) && !box;
    final p = flat ? 2.0 : (isPhone(context) ? 10.0 : Z.pad); // phone: less padding, so nested cards do not waste width (round 22: 10)
    return Container(
      decoration: flat
          ? null
          : BoxDecoration(
              color: C.card,
              border: Border.all(color: C.bdCard),
              borderRadius: BorderRadius.circular(14),
              boxShadow: C.sh,
            ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Container(
              constraints: const BoxConstraints(minHeight: 46),
              padding: EdgeInsets.fromLTRB(p, flat ? 4 : 9, p, flat ? 2 : 10),
              decoration: flat ? null : BoxDecoration(border: Border(bottom: BorderSide(color: C.bdCard))),
              child: oneLine
                  ? Row(children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(8)),
                        alignment: Alignment.center,
                        child: Ic(icon, size: 14, color: C.acIc),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(title!, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: Z.fs + 1.5, w: FontWeight.w600)),
                      ),
                      if (action != null) ...[const SizedBox(width: 8), action!],
                    ])
                  : Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: 6,
                spacing: 8,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(8)),
                        alignment: Alignment.center,
                        child: Ic(icon, size: 14, color: C.acIc),
                      ),
                      const SizedBox(width: 8),
                      // round 167: a long title wraps on a narrow screen (it ran past the edge)
                      Flexible(
                        child: Text(
                          title!,
                          style: ts(size: Z.fs + 1.5, w: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                  if (action != null) action!,
                ],
              ),
            ),
          Padding(padding: flat ? EdgeInsets.fromLTRB(p, title != null ? 10 : 0, p, 0) : (pad ?? EdgeInsets.fromLTRB(p, title != null ? 12 : p, p, p)), child: child),
        ],
      ),
    );
  }
}

/// small KPI cards: phones lay these out two to a row
mixin TwoUp on Widget {}

/// KPI tile (.card.stat)
class Stat extends StatelessWidget with TwoUp {
  final String k;
  final String v;
  final String? sub, ic, c, tone;
  /// round 178: the whole card in a tone – 'warn' (orange) or 'bad' (red); null = the usual white card
  final String? fill;
  final VoidCallback? on;
  final bool loading;
  /// round 46: a "Pending N · Completed N" line under the card's text (Sales, Purchase, Challan, Receipt, Payment)
  final (int, int)? pc;
  /// round 133: the desktop app's Dashboard card – icon pinned top-right, the full title (two lines), the amount
  /// shrinks to fit (never under the icon), the same height on every card
  final bool desk;
  const Stat({
    super.key,
    required this.k,
    required this.v,
    this.sub,
    this.ic,
    this.c,
    this.tone,
    this.on,
    this.loading = false,
    this.pc,
    this.desk = false,
    this.fill,
  });
  Color get _bg => fill == 'warn' ? C.warnBg : fill == 'bad' ? C.badBg : C.card;
  Color get _bd => fill == 'warn' ? C.warnBd : fill == 'bad' ? C.badBd : C.bdCard;

  // [lines]: a small window (narrow cards) gives the title three lines, so the full name still shows
  Widget _deskCard(String icon, String col, int lines) => Hover(
        onTap: on,
        builder: (h) => AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          transform: Matrix4.translationValues(0, h && on != null ? -2 : (h ? -1 : 0), 0),
          constraints: const BoxConstraints(minHeight: 160),
          padding: const EdgeInsets.fromLTRB(14, 13, 12, 12),
          decoration: BoxDecoration(
            color: _bg,
            border: Border.all(color: h && on != null ? C.ac : (h ? C.bdIn : _bd)),
            borderRadius: BorderRadius.circular(12),
            boxShadow: h ? const [BoxShadow(color: Color(0x2E101828), offset: Offset(0, 6), blurRadius: 18, spreadRadius: -8)] : C.sh,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              // title on the left (up to two / three lines), icon fixed at the top-right
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: SizedBox(
                    height: lines * 16.5,
                    child: loading
                        ? const Align(alignment: Alignment.topLeft, child: Skel(90))
                        : Text(k, maxLines: lines, overflow: TextOverflow.ellipsis, style: ts(size: 12.5, w: FontWeight.w600, color: C.mu, height: 1.3)),
                  ),
                ),
                const SizedBox(width: 8),
                if (!loading) AnimatedScale(scale: h ? 1.06 : 1, duration: const Duration(milliseconds: 200), child: Tile(icon, c: col, box: 34, icon: 16, radius: 10)),
              ]),
              const SizedBox(height: 6),
              // the amount uses the full width of the card and gets smaller when it is long
              SizedBox(
                height: 26,
                child: loading
                    ? const Align(alignment: Alignment.centerLeft, child: Skel(70, h: 18))
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(v, maxLines: 1, softWrap: false, style: ts(size: 19, w: FontWeight.w700, color: C.tx, ls: -.4, height: 1.25)),
                      ),
              ),
              if (sub != null && sub!.isNotEmpty && !loading)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(sub!, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: 11, color: C.mu, height: 1.3)),
                ),
              // one line always (shrinks on a narrow card), so every card keeps the same height
              if (pc != null && !loading) FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: _pcLine(10.5, row: true)),
            ],
          ),
        ),
      );

  /// round 46: the Pending / Completed line, the same on every card that has one
  Widget _pcLine(double size, {bool row = false}) {
    Widget one(String l, int n, Color fg, Color bg) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(99)),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '$l ', style: ts(size: size, color: fg, w: FontWeight.w500)),
            TextSpan(text: '$n', style: ts(size: size, color: fg, w: FontWeight.w800)),
          ])),
        );
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: row
          ? Row(mainAxisSize: MainAxisSize.min, children: [
              one('Pending', pc!.$1, pc!.$1 > 0 ? C.bad : C.mu, pc!.$1 > 0 ? C.badBg : C.mutedBg),
              const SizedBox(width: 6),
              one('Completed', pc!.$2, C.ok, C.okBg),
            ])
          : Wrap(spacing: 6, runSpacing: 4, children: [
              one('Pending', pc!.$1, pc!.$1 > 0 ? C.bad : C.mu, pc!.$1 > 0 ? C.badBg : C.mutedBg),
              one('Completed', pc!.$2, C.ok, C.okBg),
            ]),
    );
  }
  static const _tint = {
    'IndianRupee': 'blue',
    'FileText': 'teal',
    'Banknote': 'green',
    'Percent': 'amber',
    'Clock': 'amber',
    'Landmark': 'purple',
    'Package': 'blue',
    'TrendingDown': 'rose',
    'TrendingUp': 'green',
    'Users': 'teal',
    'ShoppingCart': 'amber',
    'Receipt': 'blue',
    'Wallet': 'purple',
    'Scale': 'purple',
    'Calendar': 'teal',
    'Truck': 'amber',
    'ArrowDownLeft': 'green',
    'ArrowUpRight': 'blue',
  };
  /// round 32: the small card of a [StatStrip] – icon on the left, text on the right
  Widget compact(BuildContext context) {
    final auto = iconFor(k);
    final icon = ic ?? auto[0];
    final col = c ?? (tone == 'bad' ? 'rose' : tone == 'ok' ? 'green' : _tint[icon] ?? auto[1]);
    return Container(
      decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
      child: Material(
      type: MaterialType.transparency,
      child: InkWell(mouseCursor: kClick, 
        borderRadius: BorderRadius.circular(12),
        onTap: on,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            border: Border.all(color: _bd),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              loading ? const Skel(30, h: 30) : Tile(icon, c: col, box: 32, icon: 16, radius: 9),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    loading
                        ? const Skel(70)
                        : Text(k, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 11.5, w: FontWeight.w500, color: C.mu)),
                    loading
                        ? const Skel(55, h: 14)
                        : FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(v, maxLines: 1, style: ts(size: 15.5, w: FontWeight.w700, color: C.tx, ls: -.3, height: 1.25)),
                          ),
                    if (sub != null && sub!.isNotEmpty && !loading)
                      Text(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 10.5, color: C.mu, height: 1.3)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auto = iconFor(k);
    final icon = ic ?? auto[0];
    final col =
        c ??
        (tone == 'bad'
            ? 'rose'
            : tone == 'ok'
            ? 'green'
            : _tint[icon] ?? auto[1]);
    final phone = isPhone(context);
    if (desk && !phone) return _deskCard(icon, col, MediaQuery.sizeOf(context).width < 1600 ? 3 : 2);
    final size = phone
        ? (v.length > 13
              ? 14.0
              : v.length > 10
              ? 15.5
              : 18.0)
        : (v.length > 15
              ? 13.5
              : v.length > 12
              ? 15.0
              : Z.fsBig);
    if (phone) {
      // phone: a compact two-up card, icon on top, value can shrink to fit
      return Material(
        color: _bg,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(mouseCursor: kClick, 
          borderRadius: BorderRadius.circular(14),
          onTap: on,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            decoration: BoxDecoration(
              border: Border.all(color: _bd),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (!loading) Tile(icon, c: col, box: 30, icon: 15, radius: 9),
                    const Spacer(),
                    if (on != null) Ic('ChevronRight', size: 15, color: C.ph),
                  ],
                ),
                const SizedBox(height: 8),
                loading
                    ? const Skel(70)
                    : Text(
                        k,
                        style: ts(size: 12, w: FontWeight.w500, color: C.mu),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                const SizedBox(height: 2),
                loading
                    ? const Skel(60, h: 16)
                    : FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          v,
                          style: ts(size: size, w: FontWeight.w700, color: C.tx, ls: -.3, height: 1.25),
                          maxLines: 1,
                        ),
                      ),
                if (sub != null && sub!.isNotEmpty && !loading)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      sub!,
                      style: ts(size: 11, color: C.mu, height: 1.3),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                if (pc != null && !loading) _pcLine(10.5),
              ],
            ),
          ),
        ),
      );
    }
    return Hover(
      onTap: on,
      builder: (h) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        transform: Matrix4.translationValues(0, h && on != null ? -2 : (h ? -1 : 0), 0),
        constraints: const BoxConstraints(minHeight: 96),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: _bg,
          border: Border.all(color: h && on != null ? C.ac : (h ? C.bdIn : _bd)),
          borderRadius: BorderRadius.circular(12),
          boxShadow: h
              ? const [BoxShadow(color: Color(0x2E101828), offset: Offset(0, 6), blurRadius: 18, spreadRadius: -8)]
              : C.sh,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      loading
                          ? const Skel(90)
                          : Text(
                              k,
                              style: ts(size: Z.fsSm, w: FontWeight.w500, color: C.mu, ls: -.05),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                      const SizedBox(height: 2),
                      loading
                          ? const Skel(70, h: 18)
                          : Text(
                              v,
                              style: ts(size: size, w: FontWeight.w700, color: C.tx, ls: -.4, height: 1.25),
                              maxLines: 1,
                              overflow: TextOverflow.visible,
                              softWrap: false,
                            ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                if (!loading)
                  AnimatedScale(
                    scale: h ? 1.06 : 1,
                    duration: const Duration(milliseconds: 200),
                    child: Tile(icon, c: col),
                  ),
              ],
            ),
            if (sub != null && sub!.isNotEmpty && !loading)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  sub!,
                  style: ts(size: Z.fsXs, color: C.mu, height: 1.35),
                ),
              ),
            if (pc != null && !loading) _pcLine(11.5),
          ],
        ),
      ),
    );
  }
}

/// round 32: small cards in ONE row (Receipt, Day Book, Purchases, Debtors & Creditors). When they do not all fit
/// (phone), the row moves to the left by itself, round and round; touching it stops the movement for a while.
class StatStrip extends StatefulWidget {
  final List<Stat> stats;
  final double cardW;
  const StatStrip(this.stats, {super.key, this.cardW = 196});
  @override
  State<StatStrip> createState() => _StatStripState();
}

class _StatStripState extends State<StatStrip> {
  final sc = ScrollController();
  Timer? t;
  DateTime hold = DateTime(2000);
  static const gap = 10.0;

  @override
  void initState() {
    super.initState();
    t = Timer.periodic(const Duration(milliseconds: 33), (_) => _tick());
  }

  void _tick() {
    if (!mounted || !sc.hasClients || DateTime.now().isBefore(hold)) return;
    final p = sc.position;
    if (!p.hasContentDimensions || p.maxScrollExtent <= 0) return;
    final one = widget.stats.length * (widget.cardW + gap); // one full set of cards
    var x = p.pixels + 1.0;
    if (x >= one) x -= one; // the second set looks the same as the first: jump back without a visible step
    sc.jumpTo(x.clamp(0, p.maxScrollExtent));
  }

  @override
  void dispose() {
    t?.cancel();
    sc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (ctx, cons) {
      final n = widget.stats.length;
      final fits = cons.maxWidth >= n * (widget.cardW + gap) - gap;
      if (fits) {
        return Row(
          children: [
            for (var i = 0; i < n; i++) ...[
              if (i > 0) const SizedBox(width: gap),
              Expanded(child: widget.stats[i].compact(ctx)),
            ],
          ],
        );
      }
      return SizedBox(
        height: 80,
        child: NotificationListener<ScrollNotification>(
          onNotification: (e) {
            if (e is ScrollStartNotification && e.dragDetails != null || e is UserScrollNotification) {
              hold = DateTime.now().add(const Duration(seconds: 4));
            }
            return false;
          },
          child: VFirst(child: ListView.separated(
            controller: sc,
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            padding: const EdgeInsets.only(bottom: 4),
            itemCount: n * 3,
            separatorBuilder: (_, _) => const SizedBox(width: gap),
            itemBuilder: (_, i) => SizedBox(width: widget.cardW, child: widget.stats[i % n].compact(ctx)),
          )),
        ),
      );
    },
  );
}

/// shimmer-ish placeholder bar
class Skel extends StatefulWidget {
  final double w, h;
  const Skel(this.w, {super.key, this.h = 10});
  @override
  State<Skel> createState() => _SkelState();
}

/// round 22: the grey bars gently pulse while data loads (a real skeleton loader, not a still box)
class _SkelState extends State<Skel> with SingleTickerProviderStateMixin {
  late final AnimationController a = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);
  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: .45, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeInOut)),
    child: Container(
      width: widget.w,
      height: widget.h,
      margin: const EdgeInsets.symmetric(vertical: 3),
      decoration: BoxDecoration(color: C.mutedBg, borderRadius: BorderRadius.circular(5)),
    ),
  );
}

/// uppercase section label with a rule after it (.sec)
class Sec extends StatelessWidget {
  final String t;
  const Sec(this.t, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 6, 2, 10),
    child: Row(
      children: [
        Text(
          t.toUpperCase(),
          style: ts(size: Z.fsXs, w: FontWeight.w700, ls: .74),
        ),
        const SizedBox(width: 7),
        Expanded(child: Container(height: 1, color: C.bd)),
      ],
    ),
  );
}

// ───────── empty state, loaders ─────────
class EmptyArt extends StatelessWidget {
  final double w;
  const EmptyArt({super.key, this.w = 92});
  String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  @override
  Widget build(BuildContext context) {
    final cur = _hex(C.mu),
        card = _hex(C.card),
        acIc = _hex(C.acIc),
        hd = _hex(C.hd),
        c1 = _hex(C.tc('blue')),
        c2 = _hex(C.tc('green'));
    final svg =
        '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 84" fill="none">
<ellipse cx="60" cy="76" rx="44" ry="5" fill="$cur" opacity=".08"/>
<rect x="38" y="8" width="44" height="54" rx="5" fill="$card" stroke="$cur" stroke-opacity=".25"/>
<rect x="45" y="17" width="22" height="4" rx="2" fill="$acIc" opacity=".55"/><rect x="45" y="26" width="30" height="3" rx="1.5" fill="$cur" opacity=".15"/>
<rect x="45" y="33" width="26" height="3" rx="1.5" fill="$cur" opacity=".15"/><rect x="45" y="40" width="30" height="3" rx="1.5" fill="$cur" opacity=".15"/>
<path d="M18 50h22l5 9h30l5-9h22v16a6 6 0 0 1-6 6H24a6 6 0 0 1-6-6z" fill="$hd" stroke="$cur" stroke-opacity=".3"/>
<circle cx="92" cy="20" r="3" fill="$c2" opacity=".5"/><circle cx="26" cy="30" r="2" fill="$c1" opacity=".5"/><path d="M98 34l3 3m0-3l-3 3" stroke="$cur" stroke-opacity=".3" stroke-linecap="round"/></svg>''';
    return SvgPicture.string(svg, width: w, height: w * .7);
  }
}

class Empty extends StatelessWidget {
  final String t, s;
  const Empty({super.key, this.t = 'No records', this.s = 'Nothing to show for the current filter.'});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 22, 10, 20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const EmptyArt(),
        const SizedBox(height: 8),
        Text(t, style: ts(w: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(
          s,
          style: ts(size: Z.fsXs, color: C.mu),
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}

class Spinner extends StatelessWidget {
  final double s;
  const Spinner({super.key, this.s = 22});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: s,
    height: s,
    child: CircularProgressIndicator(strokeWidth: 3, color: C.ac, backgroundColor: C.acSoft2),
  );
}

class Loader extends StatelessWidget {
  final String label;
  const Loader({super.key, this.label = 'Loading…'});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(30),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Spinner(s: 30),
        const SizedBox(height: 10),
        Text(label, style: ts(color: C.mu)),
      ],
    ),
  );
}

// ───────── table ─────────
final _numRe = RegExp(r'^[-−]?₹');
final _longDec = RegExp(r'^-?\d+\.\d{3,}$');

/// a table value as text: numbers (and long decimal strings from the server) show at most 2 digits after the dot
String _cellText(dynamic c) =>
    c is double ? numStr(c) : (c is String && _longDec.hasMatch(c.trim()) ? numStr(c) : str(c));
bool _isNumCell(dynamic c) {
  if (c is num) return true;
  if (c is String) return _numRe.hasMatch(c.trim());
  if (c is Text) return c.data != null && _numRe.hasMatch(c.data!.trim());
  if (c is T) return _numRe.hasMatch(c.text.trim());
  if (c is NumCell) return true;
  return false;
}

/// marks a widget cell as a number column (right aligned)
class NumCell extends StatelessWidget {
  final Widget child;
  const NumCell(this.child, {super.key});
  @override
  Widget build(BuildContext context) => child;
}

/// round 24: goes up by one every time a tab is switched (TabsBar on phone and desktop, Seg), with the time of it
int tabGen = 0;
DateTime tabAt = DateTime(2000);

/// round 24: true while a list shows the skeleton over the old tab's rows. The old rows' page count must not
/// ask for "page 2" of the new tab then (that kept the old rows on top of the new tab's page 2).
bool tabSkel = false;
void tabSwitched() {
  tabGen++;
  tabAt = DateTime.now();
}

/// round 24: a load that starts right after a tab switch is for the new tab – the rows still on screen belong to the
/// old tab, so [builder] gets stale = true and the table shows its skeleton until the new rows are in. (A load that
/// starts later, e.g. the next page while scrolling, keeps the rows and adds skeleton rows under them as before.)
/// round 138: the entry of a list that the keyboard is on
/// round 150 (desktop app): the entry list of the page / pop-up in front that [from] is on (null: none). ↑ / ↓ pressed
/// anywhere on a list page (a button, the period choice, nothing) go to its entries instead of scrolling the page.
FocusNode? pageEntryList(FocusNode? from) {
  final fc = from?.context;
  final route = fc != null && fc.mounted ? ModalRoute.of(fc) : null;
  for (final st in _TblKeysState._on.reversed) {
    if (!st.mounted || st.widget.count == 0 || !st.focus.canRequestFocus) continue;
    final r = ModalRoute.of(st.context);
    if (r != null && !r.isCurrent) continue;
    if (route != null && r != null && r != route) continue;
    final ro = st.context.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize || ro.size.isEmpty) continue;
    return st.focus;
  }
  return null;
}

/// round 150 (desktop app, Tally: Page Up / Page Down on a voucher): on an entry's details page – that page closes and
/// the entry above (-1) / below (+1) in the list it was opened from opens instead. False: not opened from a list.
bool stepOpenEntry(int d, Future<bool> Function() closeTop) {
  final st = _TblKeysState._opener;
  if (st == null || !st.mounted || st.widget.count == 0) return false;
  final n = st.i + d;
  if (n < 0 || n >= st.widget.count) {
    notify(d < 0 ? 'This is the first entry of the list' : 'This is the last entry of the list');
    return true;
  }
  closeTop().then((closed) {
    if (!closed || !st.mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!st.mounted) return;
      st._to(n);
      _TblKeysState._opener = st;
      st.widget.onRow(n);
    });
  });
  return true;
}

/// round 151 (desktop app, Tally Alt + A – Add voucher): on a ledger the new entry of the picked entry's kind (as
/// Alt + I); on another list page its main button ("+ New challan", "+ New receipt" …). False: none on the page in front.
bool addVoucherKey() {
  final from = FocusManager.instance.primaryFocus;
  final l = pageEntryList(from is FocusScopeNode ? null : from);
  final st = l == null ? null : _TblKeysState._on.where((x) => x.focus == l).firstOrNull;
  if (st != null && st.widget.onInsert != null) {
    st.widget.onInsert!(st.widget.count == 0 || st.i < 0 ? -1 : st.i.clamp(0, st.widget.count - 1));
    return true;
  }
  for (final h in _HoverState._mains.toList().reversed) {
    if (!h.mounted || h.widget.onTap == null) continue;
    final r = ModalRoute.of(h.context);
    if (r != null && !r.isCurrent) continue;
    final ro = h.context.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) continue;
    h.widget.onTap!();
    return true;
  }
  return false;
}

/// round 151 (desktop app, Tally Alt + X – Cancel voucher): on an entry list, the picked entry opens and its Delete is
/// asked (the same as Alt + D on its details page; a deleted entry can be restored from its Deleted tab). False: the
/// keyboard is not on an entry list.
bool cancelVoucherKey(bool Function() onTop, bool Function() delete) {
  final from = FocusManager.instance.primaryFocus;
  final l = pageEntryList(from is FocusScopeNode ? null : from);
  if (l == null || !(from == l || (from != null && from.ancestors.contains(l)))) return false;
  final st = _TblKeysState._on.where((x) => x.focus == l).firstOrNull;
  if (st == null || st.widget.count == 0 || st.i < 0) return false;
  _TblKeysState._opener = st;
  st.widget.onRow(st.i.clamp(0, st.widget.count - 1));
  var n = 0;
  void wait() {
    if (n++ > 40) return; // about 4 s for the details page to come
    if (onTop()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!delete()) notify('This entry cannot be deleted here');
      });
      return;
    }
    Timer(const Duration(milliseconds: 100), wait);
  }

  Timer(const Duration(milliseconds: 100), wait);
  return true;
}

/// round 150 (desktop app): Ctrl + R / Ctrl + U from the app's key handler (it runs before the list). Ctrl + R hides the
/// picked entry only while the keyboard is on an entry list (elsewhere Ctrl + R is still New Receipt); Ctrl + U brings
/// back the last entry hidden on the list of the page in front. False: no such list.
bool listHideKey(bool hide) {
  final from = FocusManager.instance.primaryFocus;
  final l = pageEntryList(from is FocusScopeNode ? null : from);
  if (l == null) {
    if (!hide) {
      // every entry of the list hidden: the list has no rows, but Ctrl + U still brings one back
      for (final st in _TblKeysState._on.reversed) {
        final r = st.mounted ? ModalRoute.of(st.context) : null;
        if (st.mounted && st.widget.onUnhide != null && (r == null || r.isCurrent)) return st.widget.onUnhide!() || true;
      }
    }
    return false;
  }
  final st = _TblKeysState._on.where((x) => x.focus == l).firstOrNull;
  if (st == null) return false;
  if (hide) {
    // round 152: no entry picked yet – Ctrl + R is New Receipt
    if (st.widget.onHide == null || st.i < 0 || !(from == l || (from != null && from.ancestors.contains(l)))) return false;
    if (st.widget.count > 0) st.widget.onHide!(st.i.clamp(0, st.widget.count - 1));
    l.requestFocus();
    return true;
  }
  if (st.widget.onUnhide == null) return false;
  st.widget.onUnhide!();
  return true;
}

/// round 152: the keyboard comes onto a list from above (↓: its first entry is picked) or below (↑: its last) – only
/// when nothing is picked on it yet
void enterEntryList(FocusNode l, bool fromTop) {
  final st = _TblKeysState._on.where((x) => x.focus == l).firstOrNull;
  if (st != null && st.mounted && st.i < 0 && st.widget.count > 0) st._to(fromTop ? 0 : st.widget.count - 1);
}

/// round 150 (desktop app): entries hidden from a list with Ctrl + R (TallyPrime: Remove Line), per list (its columns and
/// view). Ctrl + U brings back the last one hidden. Only the view changes – nothing is deleted or changed in the books,
/// and every entry is shown again when the app starts. Round 156: Ctrl + R hides at once (no question), and the hidden
/// entries are shown again as soon as the page / ledger is left (they stay hidden only while it is open).
class HideRows {
  static final rev = ValueNotifier<int>(0);
  static final _hid = <String, List<String>>{};
  static List<String> of(String scope) => _hid[scope] ?? const [];
  static int get count => _hid.values.fold(0, (a, l) => a + l.length);
  static void hide(String scope, String id) {
    final l = _hid.putIfAbsent(scope, () => []);
    if (l.contains(id)) return;
    l.add(id);
    rev.value++;
    notify('Entry hidden – totals and balances are worked out without it. Ctrl + U brings it back.');
  }

  /// round 151: Ctrl + R asks first – Enter hides the entry, Esc keeps it. The keyboard comes back to the list.
  static bool _asking = false;
  static Future<void> ask(String scope, String id) async {
    if (_asking) return;
    _asking = true;
    final back = FocusManager.instance.primaryFocus;
    try {
      final ok = await askConfirm('Hide this entry from the list?\nTotals and balances are worked out without it. Nothing is deleted – Ctrl + U brings it back.\n\nEnter = Hide · Esc = Cancel', title: 'Hide entry (Ctrl + R)', okText: 'Hide', danger: false);
      if (ok) hide(scope, id);
    } finally {
      _asking = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (back != null && back.context != null && back.canRequestFocus) back.requestFocus();
      });
    }
  }

  static bool unhide(String scope) {
    final l = _hid[scope];
    if (l == null || l.isEmpty) {
      notify('No hidden entry on this list');
      return false;
    }
    l.removeLast();
    if (l.isEmpty) _hid.remove(scope);
    rev.value++;
    notify('Hidden entry shown again${l.isNotEmpty ? ' · ${l.length} still hidden' : ''}');
    return true;
  }

  static void clear() {
    _hid.clear();
    rev.value++;
  }

  /// round 156: the hidden entries of one list are shown again (its page / ledger was left)
  static void clearScope(String scope) {
    if (_hid.remove(scope) != null) rev.value++;
  }

  /// the text of a cell: a string, a Text, or a number cell around one
  static String? textOf(dynamic c) => c is String
      ? c
      : c is Text
      ? c.data
      : c is NumCell
      ? textOf(c.child)
      : c is num
      ? '$c'
      : null;

  /// the amount in a cell (₹1,250.50 · -₹20 · ₹300.00 Dr / Cr – Cr is minus); null when it holds no amount
  static double? numOf(dynamic c) {
    final s0 = textOf(c)?.trim();
    if (s0 == null) return null;
    if (s0.isEmpty || s0 == '–' || s0 == '—' || s0 == '-') return 0;
    final m = RegExp(r'-?₹?\s*-?[0-9][0-9,]*(\.[0-9]+)?').firstMatch(s0);
    if (m == null) return null;
    final neg = m.group(0)!.contains('-');
    final v = double.tryParse(m.group(0)!.replaceAll(RegExp(r'[^0-9.]'), ''));
    if (v == null) return null;
    final cr = RegExp(r'\bCr\b').hasMatch(s0);
    return (neg || cr) ? -v : v;
  }

  /// a running balance: ₹… Dr (red) / ₹… Cr (green)
  static Widget balCell(double r) => NumCell(Text(
        '${money(r.abs())} ${r > 0.005 ? 'Dr' : r < -0.005 ? 'Cr' : ''}'.trim(),
        style: ts(w: FontWeight.w600, color: r > 0.005 ? C.bad : r < -0.005 ? C.ok : C.tx),
      ));
}

class _RowCur {
  final int i;
  final bool on; // the list has the cursor
  /// round 141: one key per row that stays on its row (a key that moved from row to row broke the table: "a
  /// GlobalKey was used multiple times")
  final GlobalKey Function(int i) keyOf;
  final void Function(int i) tap;
  /// round 149: the column the keyboard is on in the picked entry (← / →), -1 none
  final int col;
  /// round 151: a double click – opens the entry (and remembers the list for Page Up / Page Down)
  final void Function(int i) open;
  const _RowCur(this.i, this.on, this.keyOf, this.tap, this.open, [this.col = -1]);
}

/// round 138 (desktop app): keyboard use of a list whose rows open an entry
///  • the first entry is picked when the list first shows its rows (unless the cursor is in a text box or another
///    list already has it)
///  • ↑ / ↓ move to the entry above / below, Tab / Shift + Tab too (past the end Tab goes on to the next control)
///  • Enter opens the entry – the same as a click; Home / End the first / last entry
class _TblKeys extends StatefulWidget {
  final int count;
  final void Function(int i) onRow;
  final void Function(int i)? onInsert; // round 139: Alt + I
  final Widget Function(_RowCur cur) builder;
  final List<String>? ids; // round 142: the row the keyboard is on stays the same row when the rows change
  /// round 150: Ctrl + R hides the entry the keyboard is on, Ctrl + U brings back the last one hidden
  final void Function(int i)? onHide;
  final bool Function()? onUnhide;
  /// round 156: the list's hide scope – its hidden entries are shown again once the list leaves the screen
  final String? hideScope;
  const _TblKeys({required this.count, required this.onRow, required this.builder, this.onInsert, this.ids, this.onHide, this.onUnhide, this.hideScope});
  @override
  State<_TblKeys> createState() => _TblKeysState();
}

class _TblKeysState extends State<_TblKeys> {
  final focus = FocusNode(debugLabel: 'entry list');
  final _rowKeys = <int, GlobalKey>{};
  GlobalKey keyOf(int n) => _rowKeys.putIfAbsent(n, () => GlobalKey());
  GlobalKey get rowKey => keyOf(i);
  /// round 152: no entry is picked when the page opens (-1): ↓ starts on the first entry, ↑ on the last
  int i = -1;
  bool on = false, claimed = false;
  /// round 141: the buttons in the rows (Approve, Edit, Delete, Print …) – → from a row goes to that row's buttons
  final acts = <FocusNode>{};

  static Rect? _rectOf(BuildContext? c) {
    final r = c?.findRenderObject();
    if (r is! RenderBox || !r.attached || !r.hasSize) return null;
    return r.localToGlobal(Offset.zero) & r.size;
  }

  /// the buttons of the row the keyboard is on, left to right
  List<FocusNode> rowActs() {
    final row = _rectOf(rowKey.currentContext);
    if (row == null) return const [];
    final l = <(FocusNode, Rect)>[];
    for (final n in acts) {
      final r = _rectOf(n.context);
      if (r == null || !n.canRequestFocus) continue;
      // in the same row: its middle is within the row's height (the first cell may be lower than the row)
      if ((r.center.dy - row.center.dy).abs() <= math.max(row.height / 2, 14) + 6) l.add((n, r));
    }
    l.sort((a, b) => a.$2.left.compareTo(b.$2.left));
    return [for (final x in l) x.$1];
  }

  /// round 149: the column of the picked entry that ← / → are on (-1: none yet)
  int col = -1;

  /// the cell [c] of the picked entry (its render box), from the table the entry is drawn in
  RenderBox? _cellBox(int c) {
    final ctx = rowKey.currentContext;
    if (ctx == null || !ctx.mounted) return null;
    RenderObject? ro = ctx.findRenderObject();
    while (ro != null && ro.parent is! RenderTable) {
      ro = ro.parent;
    }
    final rt = ro?.parent;
    if (ro is! RenderBox || rt is! RenderTable) return null;
    for (var y = 0; y < rt.rows; y++) {
      final cells = rt.row(y).toList();
      if (cells.contains(ro)) return c >= 0 && c < cells.length ? cells[c] : null;
    }
    return null;
  }

  int get _cols {
    final ctx = rowKey.currentContext;
    RenderObject? ro = ctx?.findRenderObject();
    while (ro != null && ro is! RenderTable) {
      ro = ro.parent;
    }
    return ro is RenderTable ? ro.columns : 0;
  }

  /// ← / →: the column beside in the picked entry; the list scrolls sideways so the whole cell can be seen
  void _col(int d) {
    final n = _cols;
    if (n == 0) return;
    final to = (col < 0 ? (d > 0 ? 0 : 0) : col + d).clamp(0, n - 1);
    setState(() => col = to);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cell = _cellBox(col), sc = _hScrollable();
      if (cell == null || sc == null || !cell.attached) return;
      final vb = sc.context.findRenderObject();
      if (vb is! RenderBox || !vb.attached) return;
      final r = cell.localToGlobal(Offset.zero) & cell.size, v = vb.localToGlobal(Offset.zero) & vb.size;
      final p = sc.position;
      double by = 0;
      if (r.right > v.right) by = r.right - v.right + 12;
      if (r.left - by < v.left) by = r.left - v.left - 12;
      if (col == 0) by = -p.pixels;
      if (by.abs() < .5) return;
      p.animateTo((p.pixels + by).clamp(p.minScrollExtent, p.maxScrollExtent).toDouble(), duration: const Duration(milliseconds: 100), curve: Curves.easeOut);
    });
  }

  /// the buttons in the column the keyboard is on (the Action column), left first
  List<FocusNode> _actsInCol() {
    final cell = _cellBox(col);
    if (cell == null || !cell.attached) return const [];
    final r = cell.localToGlobal(Offset.zero) & cell.size;
    return [for (final n in rowActs()) if (_rectOf(n.context) case final x? when r.inflate(1).contains(x.center)) n];
  }

  ScrollableState? _hScrollable() {
    ScrollableState? found;
    void visit(Element e) {
      if (found != null) return;
      if (e is StatefulElement && e.state is ScrollableState && axisDirectionToAxis((e.state as ScrollableState).axisDirection) == Axis.horizontal) {
        found = e.state as ScrollableState;
        return;
      }
      e.visitChildren(visit);
    }

    if (!mounted) return null;
    (context as Element).visitChildren(visit);
    return found;
  }

  /// round 148: the sideways scroll of the table (the first horizontal Scrollable inside the list)
  ScrollPosition? _hPos() {
    ScrollableState? found;
    void visit(Element e) {
      if (found != null) return;
      if (e is StatefulElement && e.state is ScrollableState && axisDirectionToAxis((e.state as ScrollableState).axisDirection) == Axis.horizontal) {
        found = e.state as ScrollableState;
        return;
      }
      e.visitChildren(visit);
    }

    if (!mounted) return null;
    (context as Element).visitChildren(visit);
    final p = found?.position;
    return p != null && p.hasContentDimensions ? p : null;
  }

  /// ← / → (or Shift + ← / →): the list moves sideways by about two columns
  void hScroll(int dir) {
    final p = _hPos();
    if (p == null || p.maxScrollExtent <= 0) return;
    final to = (p.pixels + dir * 160).clamp(p.minScrollExtent, p.maxScrollExtent).toDouble();
    if (to != p.pixels) p.animateTo(to, duration: const Duration(milliseconds: 110), curve: Curves.easeOut);
  }

  /// a row button gets the keyboard and is scrolled into view (also sideways)
  void _focusAct(FocusNode n) {
    n.requestFocus();
    final c = n.context;
    if (c != null && c.mounted) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 90));
  }

  /// a key on one of the row's buttons: ← / → the button before / after (← on the first one back to the row),
  /// ↑ / ↓ the row above / below, Esc / Tab back to the row
  KeyEventResult actKey(FocusNode n, LogicalKeyboardKey k) {
    final l = rowActs();
    final at = l.indexOf(n);
    if (k == LogicalKeyboardKey.arrowRight) {
      if (at >= 0 && at < l.length - 1) {
        _focusAct(l[at + 1]);
      } else {
        hScroll(1); // round 148: past the last button the list scrolls sideways
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft) {
      if (at > 0) {
        _focusAct(l[at - 1]);
      } else {
        focus.requestFocus();
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.tab) {
      focus.requestFocus();
      setState(() => col = -1); // round 149: back on the whole entry – Enter opens it
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowUp) {
      focus.requestFocus();
      _to(i + (k == LogicalKeyboardKey.arrowDown ? 1 : -1));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  static bool _typing() {
    final c = FocusManager.instance.primaryFocus?.context;
    if (c == null || !c.mounted) return false;
    return c.widget is EditableText || c.findAncestorStateOfType<EditableTextState>() != null;
  }

  static bool _otherList() {
    final c = FocusManager.instance.primaryFocus?.context;
    return c != null && c.mounted && c.findAncestorStateOfType<_TblKeysState>() != null;
  }

  void _claim() {
    if (claimed || widget.count == 0) return;
    claimed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _typing() || _otherList()) return;
      // only on the page / pop-up the user is looking at
      final r = ModalRoute.of(context);
      if (r != null && !r.isCurrent) return;
      // round 147: a page that has a main button ("+ New …") starts on it; ↓ from it comes to this list
      if (focusMainHook != null && focusMainHook!(context)) return;
      focus.requestFocus();
    });
  }

  /// round 150: the entry lists on screen (newest last) – ↑ / ↓ from elsewhere on the page come to one of them
  static final _on = <_TblKeysState>[];
  /// round 150: the list whose entry was opened last (Page Up / Page Down on its details page: the entry above / below)
  static _TblKeysState? _opener;

  @override
  void initState() {
    super.initState();
    _on.add(this);
    _claim();
    HardwareKeyboard.instance.addHandler(_altI);
  }

  /// round 139: Alt + I – Insert Voucher on the entry the cursor is on (the first / latest entry when the list has not
  /// been used yet). It works while the cursor is anywhere on the ledger page (also in its date boxes), not on a pop-up
  /// or a form opened above it.
  bool _altI(KeyEvent e) {
    final f = widget.onInsert;
    if (f == null || e is! KeyDownEvent || !mounted) return false;
    final hw = HardwareKeyboard.instance;
    if (!hw.isAltPressed || hw.isControlPressed || hw.isMetaPressed || e.logicalKey != LogicalKeyboardKey.keyI) return false;
    final r = ModalRoute.of(context);
    if (r != null && !r.isCurrent) return false;
    f(widget.count == 0 || i < 0 ? -1 : i.clamp(0, widget.count - 1));
    return true;
  }

  @override
  void didUpdateWidget(_TblKeys old) {
    super.didUpdateWidget(old);
    // round 142: new rows (a refresh, a row added at the top, one approved): the keyboard stays on the same entry
    final o = old.ids, n = widget.ids;
    if (o != null && n != null && i >= 0 && i < o.length) {
      final at = n.indexOf(o[i]);
      if (at >= 0) {
        i = at;
      } else if (n.isNotEmpty) {
        // that entry is gone (approved, deleted): the one after it, as it was on the screen
        for (var k = i + 1; k < o.length; k++) {
          final j = n.indexOf(o[k]);
          if (j >= 0) {
            i = j;
            break;
          }
        }
      }
    }
    if (i >= widget.count) i = widget.count == 0 ? -1 : widget.count - 1;
    _claim();
  }

  /// round 142: the list got the keyboard back by itself (the app came back to the front, a pop-up closed, nothing had
  /// the keyboard) – the page is never scrolled for it. When the picked entry is not on the screen (the list was
  /// scrolled with the mouse / finger), the first entry on the screen is picked instead.
  void _pickOnScreen() {
    if (i < 0) return; // round 152: nothing picked – the arrows start from the first / last entry
    final h = MediaQuery.maybeSizeOf(context)?.height ?? 2000;
    bool seen(int n) {
      final r = _rectOf(_rowKeys[n]?.currentContext);
      return r != null && r.bottom > 0 && r.top < h;
    }

    if (seen(i)) return;
    final keys = _rowKeys.keys.toList()..sort();
    for (final n in keys) {
      if (n < widget.count && seen(n)) {
        final r = _rectOf(_rowKeys[n]?.currentContext)!;
        if (r.top < 0 && seen(n + 1)) continue; // half above the screen: the next one
        setState(() => i = n);
        return;
      }
    }
  }

  @override
  void dispose() {
    _on.remove(this);
    // round 156: the page / ledger with this list was left – its hidden entries come back (the hide lasts only while the
    // list stays on the screen). Checked after the frame, so a list that is only rebuilt keeps them.
    final sc = widget.hideScope;
    if (sc != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_on.any((x) => x.mounted && x.widget.hideScope == sc)) HideRows.clearScope(sc);
      });
    }
    HardwareKeyboard.instance.removeHandler(_altI);
    focus.dispose();
    super.dispose();
  }

  /// round 150: the page around the list moves a little (↑ on the first entry, ↓ on the last) – the keyboard stays on
  /// the entry, so the tabs / filters above and the totals / pages under can still be seen
  void _pageScroll(int dir) {
    final p = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (p == null || !p.hasContentDimensions) return;
    final t = (p.pixels + dir * 80).clamp(p.minScrollExtent, p.maxScrollExtent).toDouble();
    if ((t - p.pixels).abs() > .5) p.jumpTo(t);
  }

  void _show([int dir = 0, int tries = 0]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final c = rowKey.currentContext;
      // round 150: the entry is in a block of rows that is not drawn yet (far down a long ledger) – the page moves
      // towards it until it is drawn, so the picked entry never goes out of sight
      if ((c == null || !c.mounted) && dir != 0 && tries < 40) {
        final p = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
        if (p == null || !p.hasContentDimensions) return;
        final t = (p.pixels + dir * 300).clamp(p.minScrollExtent, p.maxScrollExtent).toDouble();
        if ((t - p.pixels).abs() < .5) return;
        p.jumpTo(t);
        _show(dir, tries + 1);
        return;
      }
      if (c == null || !c.mounted) return;
      Scrollable.ensureVisible(c, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd, duration: const Duration(milliseconds: 90));
      Scrollable.ensureVisible(c, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart, duration: const Duration(milliseconds: 90));
    });
  }

  void _to(int n) {
    if (widget.count == 0) return;
    final was = i;
    setState(() => i = n.clamp(0, widget.count - 1));
    _show((i - was).sign);
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    // round 150: Ctrl + R / Ctrl + U (TallyPrime) – hide the picked entry / bring back the last one hidden
    if ((hw.isControlPressed || hw.isMetaPressed) && !hw.isAltPressed && !hw.isShiftPressed) {
      if (e.logicalKey == LogicalKeyboardKey.keyR && widget.onHide != null) {
        if (e is KeyDownEvent && widget.count > 0 && i >= 0) widget.onHide!(i.clamp(0, widget.count - 1));
        return KeyEventResult.handled;
      }
      if (e.logicalKey == LogicalKeyboardKey.keyU && widget.onUnhide != null) {
        if (e is KeyDownEvent) widget.onUnhide!();
        return KeyEventResult.handled;
      }
    }
    if (hw.isControlPressed || hw.isMetaPressed || hw.isAltPressed || widget.count == 0) return KeyEventResult.ignored;
    final k = e.logicalKey, shift = hw.isShiftPressed;
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      if (e is KeyRepeatEvent) return KeyEventResult.handled;
      // round 149: on the Action column – the keyboard goes onto its first button (← / → there, Enter presses)
      final a = col >= 0 ? _actsInCol() : const <FocusNode>[];
      if (a.isNotEmpty) {
        _focusAct(a.first);
        return KeyEventResult.handled;
      }
      if (i < 0) {
        _to(0); // round 152: nothing picked yet – Enter picks the first entry
      } else if (i < widget.count) {
        _opener = this; // round 150: Page Up / Page Down on the details page that opens
        widget.onRow(i);
      }
      return KeyEventResult.handled;
    }
    // round 148: Shift + ← / → scroll a wide list sideways (the columns past the right edge)
    if (shift && (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight)) {
      hScroll(k == LogicalKeyboardKey.arrowRight ? 1 : -1);
      return KeyEventResult.handled;
    }
    // round 149: Tab / Shift + Tab switch the page's tabs (Pending → Approved → All → Deleted); a page without tabs:
    // Tab goes on to the next control. The entries are moved with ↑ / ↓ only.
    if (k == LogicalKeyboardKey.tab) {
      if (e is KeyDownEvent && TabsBar.keyStep(shift ? -1 : 1)) return KeyEventResult.handled;
      return e is KeyRepeatEvent ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    if (shift) return KeyEventResult.ignored;
    // round 150: ↓ on the last entry / ↑ on the first – the page scrolls on (the rows under / the tabs above) and the
    // keyboard stays on that entry (it used to leave the list for the Search box or nothing)
    if (k == LogicalKeyboardKey.arrowDown) {
      if (i >= widget.count - 1) {
        _pageScroll(1);
      } else {
        _to(i + 1);
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp) {
      if (i < 0) {
        _to(widget.count - 1); // round 152: nothing picked yet – ↑ starts on the last entry
      } else if (i == 0) {
        _pageScroll(-1);
      } else {
        _to(i - 1);
      }
      return KeyEventResult.handled;
    }
    // round 149: ← / → move through the columns of the picked entry (the list scrolls sideways to show it); Enter on
    // the Action column goes to its buttons
    if (k == LogicalKeyboardKey.arrowRight || k == LogicalKeyboardKey.arrowLeft) {
      if (i < 0) _to(0);
      _col(k == LogicalKeyboardKey.arrowRight ? 1 : -1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.home) {
      _to(0);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.end) {
      _to(widget.count - 1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => Focus(
        focusNode: focus,
        onKeyEvent: _key,
        onFocusChange: (v) {
          setState(() => on = v);
          // round 142: getting the keyboard never moves the page (it did: the page went back to the first entry)
          if (v) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _pickOnScreen() : null);
        },
        child: widget.builder(_RowCur(i, on, keyOf, (n) {
          if (n != i) setState(() => i = n);
          // round 146 (desktop app): a click on a row puts the keyboard on the list at that row (↑ / ↓ go on from it,
          // and it is back on that row when the entry that opened is closed)
          if (desktopApp && !focus.hasFocus && focus.canRequestFocus) focus.requestFocus();
        }, (n) {
          _opener = this;
          widget.onRow(n);
        }, col)),
      );
}

class _TabFresh extends StatefulWidget {
  final bool loading;
  final Widget Function(bool stale) builder;
  const _TabFresh({required this.loading, required this.builder});
  @override
  State<_TabFresh> createState() => _TabFreshState();
}

class _TabFreshState extends State<_TabFresh> {
  bool was = false, stale = false;
  @override
  Widget build(BuildContext context) {
    if (widget.loading && !was) stale = DateTime.now().difference(tabAt) < const Duration(milliseconds: 1500);
    if (!widget.loading) stale = false;
    was = widget.loading;
    tabSkel = stale;
    return widget.builder(stale);
  }

  @override
  void dispose() {
    if (stale) tabSkel = false;
    super.dispose();
  }
}


// ───────── round 36: smooth scrolling of long lists ─────────
// Every page scrolls as one column, so a list that keeps loading more rows (Products, Debtors, Creditors…) used to
// build and lay out EVERY row again on each new page – near the bottom of a long list the app hung. Now the rows are
// drawn in blocks: a block far above or below the screen is replaced by an empty box of the same height (no build,
// no layout, no paint), so only the blocks around the screen cost anything, however long the list gets.

/// reports the height of its child after each layout
class _SizeTap extends SingleChildRenderObjectWidget {
  final void Function(Size) onSize;
  const _SizeTap({required this.onSize, required Widget child}) : super(child: child);
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSizeTap(onSize);
  @override
  void updateRenderObject(BuildContext context, _RenderSizeTap r) => r.onSize = onSize;
}

class _RenderSizeTap extends RenderProxyBox {
  void Function(Size) onSize;
  _RenderSizeTap(this.onSize);
  Size? _last;
  @override
  void performLayout() {
    super.performLayout();
    if (_last != size) {
      _last = size;
      final s = size;
      WidgetsBinding.instance.addPostFrameCallback((_) => onSize(s));
    }
  }
}

/// one block of rows: built while near the screen, an empty box of its last height while far away
class LazyChunk extends StatefulWidget {
  final WidgetBuilder builder;
  const LazyChunk({super.key, required this.builder});
  @override
  State<LazyChunk> createState() => _LazyChunkState();
}

class _LazyChunkState extends State<LazyChunk> {
  double? h;
  bool show = true;
  ScrollPosition? pos;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (p != pos) {
      pos?.removeListener(_check);
      pos = p;
      pos?.addListener(_check);
    }
  }

  void _check() {
    if (!mounted || h == null) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return;
    final y = box.localToGlobal(Offset.zero).dy, screen = MediaQuery.sizeOf(context).height;
    // drawn while within one screen above or below what is visible
    final near = y < screen * 2 && y + box.size.height > -screen;
    if (near != show) setState(() => show = near);
  }

  @override
  void dispose() {
    pos?.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!show && h != null) return SizedBox(height: h);
    return _SizeTap(
      onSize: (s) {
        h = s.height;
        _check();
      },
      child: RepaintBoundary(child: widget.builder(context)),
    );
  }
}

/// a long list of rows inside the page's scroll, drawn in blocks of [chunk] (see [LazyChunk])
class LazyRows extends StatelessWidget {
  final int count, chunk;
  final Widget Function(BuildContext context, int i) item;
  const LazyRows({super.key, required this.count, required this.item, this.chunk = 12});
  @override
  Widget build(BuildContext context) {
    if (count <= chunk * 2) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [for (var i = 0; i < count; i++) item(context, i)]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      for (var c = 0; c * chunk < count; c++)
        LazyChunk(
          key: ValueKey('lz$c'),
          builder: (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            for (var i = c * chunk; i < math.min(count, (c + 1) * chunk); i++) item(ctx, i),
          ]),
        ),
    ]);
  }
}

/// round 113 (speed): a long list inside the page's scroll that is drawn [step] rows at a time. Only the first rows are
/// built when the page opens; the next ones are added as the user scrolls near the end (one scroll listener for the
/// whole list – LazyChunk keeps one per block). Each row is its own RepaintBoundary, so scrolling repaints nothing.
/// Used by Pending Actions on phones, where a list of hundreds of incomplete products made the app hang.
class GrowList extends StatefulWidget {
  final int count, step;
  final Widget Function(BuildContext context, int i) item;
  /// round 182: keep the rows already drawn when the count goes down (a new search / tab gets a new key instead)
  final bool keep;
  const GrowList({super.key, required this.count, required this.item, this.step = 30, this.keep = false});
  @override
  State<GrowList> createState() => _GrowListState();
}

class _GrowListState extends State<GrowList> {
  late int shown = widget.step;
  ScrollPosition? pos;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (p != pos) {
      pos?.removeListener(_check);
      pos = p;
      pos?.addListener(_check);
    }
  }

  @override
  void didUpdateWidget(GrowList old) {
    super.didUpdateWidget(old);
    // a new search / tab: start again from the top rows
    if (!widget.keep && widget.count < old.count && shown > widget.step) shown = widget.step;
  }

  void _check() {
    final p = pos;
    if (!mounted || p == null || !p.hasContentDimensions || shown >= widget.count) return;
    if (p.extentAfter < 900) setState(() => shown += widget.step);
  }

  @override
  void dispose() {
    pos?.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = math.min(shown, widget.count);
    // the page is shorter than the screen → add the next rows after this frame
    if (n < widget.count) WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < n; i++) RepaintBoundary(key: ValueKey('gr$i'), child: widget.item(context, i)),
      if (n < widget.count)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Center(child: Text('Showing $n of ${widget.count} · scroll for more', style: ts(size: 11.5, color: C.mu))),
        ),
    ]);
  }
}

class Tbl extends StatelessWidget {
  final List<dynamic> h;
  final List<List<dynamic>> rows;
  final List<dynamic>? foot;
  final String? empty;
  final bool loading;
  final double? minWidth;
  final double? maxHeight;
  final Set<int>? numCols;
  final void Function(int i)? onRow;

  /// round 139 (desktop app): Alt + I – Insert Voucher on the row the keyboard is on (ledgers)
  final void Function(int i)? onInsert;

  /// keep the grid on phones too (small fixed tables); otherwise phones show one card per row
  final bool phoneTable;

  /// phone cards: the columns shown up front (the rest open with "More details"); default the first four
  final List<String>? cardKeys;

  /// round 66 (desktop app): a list that comes whole from the book is shown a page at a time, with page numbers and
  /// the "Show N" limit under it. The S No a page gives its rows is kept (it goes on across pages); the footer
  /// (totals) is the whole list's. The phone shows every row, as before.
  final bool pageRows;

  /// round 142: the id of each row (a challan id, a ledger line …). With them the list keeps its place: when its rows
  /// change (a refresh, an approval, a new row at the top) the row on the screen stays where it is ([KeepPlace]), and
  /// the row the keyboard is on stays the same row. [view]: the tab / filters (a new view is a new list).
  final List<String>? ids;
  final String? view;
  const Tbl({
    super.key,
    required this.h,
    required this.rows,
    this.foot,
    this.empty,
    this.loading = false,
    this.minWidth,
    this.maxHeight,
    this.numCols,
    this.onRow,
    this.phoneTable = false,
    this.cardKeys,
    this.pageRows = false,
    this.onInsert,
    this.ids,
    this.view,
  }) : _desk = false;
  const Tbl._desk({
    required this.h,
    required this.rows,
    this.foot,
    this.empty,
    this.loading = false,
    this.minWidth,
    this.maxHeight,
    this.numCols,
    this.onRow,
    this.phoneTable = false,
    this.cardKeys,
    this.onInsert,
    this.ids,
    this.view,
  }) : _desk = true, pageRows = false;
  final bool _desk;

  static final _sNoHead = RegExp(r'^(s\.? ?no\.?|#|sr\.? ?no\.?)$', caseSensitive: false);

  /// round 65 (desktop app only): the Action column moves from the end to the front (after S No), its buttons show as
  /// icons with the name on hover (see [IconActs]). Null when the table has no action column.
  Tbl _deskArranged() {
    Tbl same() => Tbl._desk(h: h, rows: rows, foot: foot, empty: empty, loading: loading, minWidth: minWidth, maxHeight: maxHeight, numCols: numCols, onRow: onRow, phoneTable: phoneTable, cardKeys: cardKeys, onInsert: onInsert, ids: ids, view: view);
    if (h.length < 2) return same();
    final last = h.length - 1;
    final lh = _hs(h[last]).trim();
    if (!(lh.isEmpty || RegExp(r'^actions?$', caseSensitive: false).hasMatch(lh))) return same();
    // the last column must hold buttons (Details, Print, Edit, Delete …) on at least one row; while the first rows load
    // a blank last heading is taken as the action column, so the columns do not jump when the rows come
    var any = rows.isEmpty;
    for (final r in rows) {
      if (r.length <= last) continue;
      final c = r[last];
      if (c is Widget && c is! Text) {
        final a = _acts(c);
        if (a != null && a.isNotEmpty) {
          any = true;
          break;
        }
      }
    }
    if (!any) return same();
    final to = _sNoHead.hasMatch(_hs(h[0]).trim()) ? 1 : 0;
    if (to >= last) return same();
    List<X> move<X>(List<X> l, X Function(X) wrap) {
      if (l.length <= last) return l;
      final out = [...l];
      final x = out.removeAt(last);
      out.insert(to, wrap(x));
      return out;
    }

    int map(int j) => j == last ? to : (j >= to && j < last ? j + 1 : j);
    return Tbl._desk(
      h: move<dynamic>(h, (_) => 'Action'),
      rows: [for (final r in rows) move<dynamic>(r, (c) => c is Widget ? IconActs(child: c) : c)],
      foot: foot == null ? null : move<dynamic>(foot!, (c) => c),
      empty: empty,
      loading: loading,
      minWidth: minWidth,
      maxHeight: maxHeight,
      numCols: numCols == null ? null : {for (final j in numCols!) map(j)},
      onRow: onRow,
      phoneTable: phoneTable,
      cardKeys: cardKeys,
      onInsert: onInsert,
      ids: ids,
      view: view,
    );
  }

  static bool _blank(dynamic v) {
    if (v is Text) return _blank(v.data ?? 'x');
    return v == null || (v is String && (v.trim().isEmpty || v.trim() == '–' || v.trim() == '—'));
  }

  static String _hs(dynamic x) => x is String ? x : (x is Text ? (x.data ?? '') : '');

  Widget _val(dynamic c, {bool strong = false, double size = 13.5, Color? color}) {
    if (c is Text) return c;
    if (c is Widget) return FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: c);
    return Text(
      _cellText(c),
      style: ts(size: size, w: strong ? FontWeight.w700 : FontWeight.w500, color: color ?? C.tx),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }

  /// phone: every row as a card — title, the main amount on the right, the other columns as label / value pairs, actions at the bottom
  Widget _cards(List<bool> nc, bool skeleton) {
    final heads = [for (final x in h) _hs(x)];
    final skip = {
      for (var j = 0; j < heads.length; j++)
        if (RegExp(r'^(s\.? ?no|#|sr\.? ?no)$', caseSensitive: false).hasMatch(heads[j].trim())) j,
    };
    // the amount shown top-right: the last number column that has a header
    int amt = -1;
    final pref = RegExp(r'^(grand )?total|^amount|^net|^balance', caseSensitive: false);
    for (var j = 0; j < heads.length && amt < 0; j++) {
      if (nc[j] && pref.hasMatch(heads[j].trim()) && !skip.contains(j)) amt = j;
    }
    for (var j = heads.length - 1; j >= 0 && amt < 0; j--) {
      if (nc[j] && heads[j].isNotEmpty && !skip.contains(j)) {
        amt = j;
        break;
      }
    }
    Widget card(List<dynamic> r, int i) => _RowCard(
      heads: heads,
      skip: skip,
      amt: amt,
      r: r,
      val: _val,
      keys: cardKeys,
      onTap: onRow == null ? null : () => onRow!(i),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (skeleton)
          for (var i = 0; i < 6; i++) // round 30: 6, like the desktop table – about a screen of cards, so less jumping
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: C.card,
                border: Border.all(color: C.bdCard),
                borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Skel(140.0 - i * 12), const SizedBox(height: 10), Skel(90.0 + i * 9)],
              ),
            )
        else
          // round 36: drawn in blocks, so a long list scrolls smoothly to the end
          LazyRows(count: rows.length, item: (_, i) => _mark(i, Padding(padding: const EdgeInsets.only(bottom: 8), child: card(rows[i], i)))),
        // round 7: while the next page loads, skeleton cards follow the rows already shown
        if (loading && rows.isNotEmpty && !skeleton)
          for (var i = 0; i < 2; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: C.card,
                border: Border.all(color: C.bdCard),
                borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Skel(140.0 - i * 12), const SizedBox(height: 10), Skel(90.0 + i * 9)],
              ),
            ),
        if (!loading && rows.isEmpty)
          Container(
            decoration: BoxDecoration(
              color: C.card,
              border: Border.all(color: C.bdCard),
              borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
            child: Empty(t: empty ?? 'No records'),
          ),
        // phones show no total card at the foot of a list
      ],
    );
  }

  Widget _cell(dynamic c, bool num, {bool head = false, bool footCell = false}) {
    Widget w;
    if (c is Widget) {
      // a widget cell never shows the overflow stripes: if the column comes out a few pixels short it scales down instead
      w = c is Text
          ? c
          : FittedBox(fit: BoxFit.scaleDown, alignment: num ? Alignment.centerRight : Alignment.centerLeft, child: c);
      // round 148: the Action column (icons) keeps the full size of its buttons – a wide column next to it (Transfer's
      // "From → To") squeezed the icons to a few pixels and they could not be clicked
      if (c is IconActs) {
        final n = _acts(c.child)?.length ?? 0;
        if (n > 0) w = ConstrainedBox(constraints: BoxConstraints(minWidth: n * 34.0), child: w);
      }
    } else {
      final s = _cellText(c);
      w = Text(
        s,
        softWrap: false,
        style: head
            ? ts(size: Z.fsXs + .5, w: FontWeight.w600, color: C.mu, ls: .44)
            : ts(w: footCell ? FontWeight.w600 : FontWeight.w400, color: C.tx),
      );
    }
    if (head && c is String)
      w = Text(
        c.toUpperCase(),
        softWrap: false,
        style: ts(size: Z.fsXs + .5, w: FontWeight.w600, color: C.mu, ls: .44),
      );
    return Container(
      padding: EdgeInsets.symmetric(vertical: head ? 9 : Z.tdV, horizontal: Z.tdH),
      alignment: num ? Alignment.centerRight : Alignment.centerLeft,
      child: w,
    );
  }

  /// round 24: after a tab is switched, the rows still on screen belong to the old tab – while the new tab loads the
  /// table shows its skeleton instead of them (see [TabsBar] / [tabGen])
  @override
  // round 31: no size / fade animation – the new tab's rows (kept in memory) replace the old ones in the same frame,
  // so nothing slides or jumps up and down while switching tabs
  Widget build(BuildContext context) {
    final w = _build(context);
    // round 142: the list keeps its place when its rows change
    final i = ids;
    if (i == null || _desk || (pageRows && deskUi(context))) return w;
    return KeepPlace(view: view ?? '', ids: loading && rows.isEmpty ? const [] : i, child: w);
  }

  /// round 142: the id of row [i] (null: the rows have no ids)
  String? _idOf(int i) {
    final l = ids;
    return l != null && i >= 0 && i < l.length ? l[i] : null;
  }

  Widget _mark(int i, Widget w) {
    final id = _idOf(i);
    return id == null ? w : RowMark(id: id, child: w);
  }

  Widget _build(BuildContext context) {
    if (pageRows && deskUi(context)) return _TblPages(t: this);
    if (!_desk && deskUi(context)) return _deskArranged();
    // round 138 (desktop app): a list whose rows open something can be used with the keyboard alone
    if (desktopApp && onRow != null && !isPhone(context)) {
      // round 150: Ctrl + R / Ctrl + U hide / bring back entries of a list whose rows have ids
      if (ids != null && ids!.length == rows.length) return ValueListenableBuilder<int>(valueListenable: HideRows.rev, builder: (c, _, _) => _hidden(c));
      return _keys(context);
    }
    return _TabFresh(loading: loading, builder: (stale) => _body(context, stale));
  }

  Widget _keys(BuildContext context, {String? scope}) => _TblKeys(
        count: rows.length,
        ids: ids,
        onRow: onRow!,
        onInsert: onInsert,
        // round 156: Ctrl + R hides the entry at once (no question any more); Ctrl + U still brings it back
        onHide: scope == null ? null : (i) => HideRows.hide(scope, ids![i]),
        onUnhide: scope == null ? null : () => HideRows.unhide(scope),
        hideScope: scope,
        builder: (cur) => _TabFresh(loading: loading, builder: (stale) => _body(context, stale, cur)),
      );

  /// round 150: the list without the entries hidden with Ctrl + R. Its Debit / Credit totals and the running Balance are
  /// worked out again without them (a hidden entry is never deleted: Ctrl + U brings it back, and every entry is shown
  /// again when the app starts).
  Widget _hidden(BuildContext context) {
    final scope = '${[for (final x in h) _hs(x)].join('|')}#${view ?? ''}';
    final hid = HideRows.of(scope).toSet();
    final keep = [for (var i = 0; i < rows.length; i++) if (!hid.contains(ids![i])) i];
    // the list keeps its state (and the keyboard) when the note above it comes and goes
    Widget wrap(Widget note, Widget list) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [note, KeyedSubtree(key: const ValueKey('tblKeys'), child: list)]);
    if (hid.isEmpty || keep.length == rows.length) return wrap(const SizedBox.shrink(), _keys(context, scope: scope));
    final gone = [for (var i = 0; i < rows.length; i++) if (hid.contains(ids![i])) i];
    int col(String name) => h.indexWhere((x) => _hs(x).trim().toLowerCase() == name);
    final dc = col('debit'), cc = col('credit'), bc = col('balance'), dt = col('date');
    double amt(List<dynamic> r, int j) => j >= 0 && j < r.length ? (HideRows.numOf(r[j]) ?? 0) : 0;
    double eff(int i) => amt(rows[i], dc) - amt(rows[i], cc);
    // the latest entry first (as the app shows ledgers) unless the dates go the other way
    final newestFirst = dt < 0 || rows.length < 2 || _hs(rows.first[dt]).compareTo(_hs(rows.last[dt])) >= 0 || rows.first[dt] is! String;
    final out = <List<dynamic>>[];
    for (final i in keep) {
      final r = [...rows[i]];
      if (bc >= 0 && dc >= 0 && cc >= 0 && bc < r.length) {
        final b = HideRows.numOf(r[bc]);
        if (b != null) {
          final delta = gone.where((j) => newestFirst ? j > i : j < i).fold<double>(0, (a, j) => a + eff(j));
          if (delta.abs() > 0.004) r[bc] = HideRows.balCell(r2(b - delta));
        }
      }
      out.add(r);
    }
    List<dynamic>? f;
    if (foot != null) {
      f = [...foot!];
      for (var j = 0; j < f.length; j++) {
        final v = HideRows.numOf(f[j]);
        if (v == null) continue;
        final less = j == bc ? gone.fold<double>(0, (a, i) => a + eff(i)) : (j == dc || j == cc ? gone.fold<double>(0, (a, i) => a + amt(rows[i], j)) : null);
        if (less != null && less.abs() > 0.004) f[j] = j == bc ? HideRows.balCell(r2(v - less)) : money(r2(v - less));
      }
    }
    final t = Tbl._desk(
      h: h,
      rows: out,
      foot: f,
      empty: empty,
      loading: loading,
      minWidth: minWidth,
      maxHeight: maxHeight,
      numCols: numCols,
      onRow: (i) => onRow!(keep[i]),
      phoneTable: phoneTable,
      cardKeys: cardKeys,
      onInsert: onInsert == null ? null : (i) => onInsert!(i >= 0 && i < keep.length ? keep[i] : i),
      ids: [for (final i in keep) ids![i]],
      view: view,
    );
    final n = gone.length;
    return wrap(
      Container(
        key: const ValueKey('hiddenNote'),
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: C.warnBg, borderRadius: BorderRadius.circular(8)),
        child: Text(
          '$n entr${n == 1 ? 'y' : 'ies'} hidden (Ctrl + R) – totals and balances below are without ${n == 1 ? 'it' : 'them'} · Ctrl + U brings back the last one hidden · nothing is deleted',
          style: ts(size: Z.fsXs, w: FontWeight.w600, color: C.warn),
        ),
      ),
      t._keys(context, scope: scope),
    );
  }

  Widget _body(BuildContext context, bool stale, [_RowCur? cur]) {
    final nc = List<bool>.generate(h.length, (j) {
      if (numCols != null) return numCols!.contains(j);
      if (rows.isEmpty) return false;
      final n = rows.where((r) => j < r.length && _isNumCell(r[j])).length;
      return n >= math.max(1, rows.length * .6);
    });
    final skeleton = loading && (rows.isEmpty || stale);
    if (isPhone(context) && !phoneTable) return _cards(nc, skeleton);
    final trows = <TableRow>[
      TableRow(
        decoration: BoxDecoration(
          color: C.hd,
          border: Border(bottom: BorderSide(color: C.bd)),
        ),
        children: [for (var j = 0; j < h.length; j++) _cell(h[j], nc[j], head: true)],
      ),
      if (skeleton)
        for (var i = 0; i < 6; i++)
          TableRow(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: C.bdCard)),
            ),
            children: [
              for (var j = 0; j < h.length; j++)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: Z.tdV + 4, horizontal: Z.tdH),
                  child: Align(alignment: Alignment.centerLeft, child: Skel(30.0 + ((i * 17 + j * 29) % 42))),
                ),
            ],
          )
      else
        for (var i = 0; i < rows.length; i++)
          TableRow(
            decoration: BoxDecoration(
              // round 138: the entry the keyboard is on
              color: cur != null && cur.on && cur.i == i ? C.acSoft : null,
              border: Border(
                bottom: BorderSide(color: i == rows.length - 1 && foot == null ? Colors.transparent : C.bdCard),
              ),
            ),
            children: [
              for (var j = 0; j < h.length; j++)
                KeyedSubtree(
                  key: j == 0 && cur != null ? cur.keyOf(i) : null,
                  child: _colMark(cur != null && cur.on && cur.i == i && cur.col == j, j == 0 ? _mark(i, _rowCell(i, j, nc, cur)) : _rowCell(i, j, nc, cur)),
                ),
            ],
          ),
      if (foot != null && rows.isNotEmpty)
        TableRow(
          decoration: BoxDecoration(
            color: C.hd,
            border: Border(top: BorderSide(color: C.bdIn)),
          ),
          children: [
            for (var j = 0; j < h.length; j++)
              _cell(
                j < foot!.length ? foot![j] : '',
                nc[j] || (j < foot!.length && _isNumCell(foot![j])),
                footCell: true,
              ),
          ],
        ),
    ];
    return _layout(trows, skeleton);
  }

  /// round 149: the cell the keyboard is on (← / → in the picked entry) – a purple frame
  static Widget _colMark(bool on, Widget w) => on
      ? DecoratedBox(
          key: const ValueKey('tblColOn'),
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(border: Border.all(color: C.ac, width: 2), borderRadius: BorderRadius.circular(4)),
          child: w,
        )
      : w;

  Widget _rowCell(int i, int j, List<bool> nc, _RowCur? cur) {
    return onRow != null
                      ? MouseRegion(
                          cursor: SystemMouseCursors.click,
                          // round 151 (desktop app): one click picks the entry (the keyboard goes onto it), a double
                          // click opens it; the phone opens on one tap as before
                          child: GestureDetector(
                            onTap: cur != null
                                ? () => cur.tap(i)
                                : () => onRow!(i),
                            onDoubleTap: cur != null
                                ? () {
                                    cur.tap(i);
                                    cur.open(i);
                                  }
                                : null,
                            child: j == 0 && cur != null && cur.on && cur.i == i
                                ? DecoratedBox(
                                    decoration: BoxDecoration(border: Border(left: BorderSide(color: C.ac, width: 3))),
                                    child: _cell(j < rows[i].length ? rows[i][j] : '', nc[j]),
                                  )
                                : _cell(j < rows[i].length ? rows[i][j] : '', nc[j]),
                          ),
                        )
                      : _cell(j < rows[i].length ? rows[i][j] : '', nc[j]);
  }

  Widget _layout(List<TableRow> trows, bool skeleton) {
    return LayoutBuilder(
      builder: (ctx, cons) {
        final avail = cons.maxWidth.isFinite ? cons.maxWidth : 800.0;
        // round 36: a long list (more rows loaded while scrolling) – columns measured once, rows drawn in blocks
        if (!skeleton && maxHeight == null && rows.length > _BigTable.minRows) {
          return Container(
            decoration: BoxDecoration(
              color: C.card,
              border: Border.all(color: C.bdCard),
              borderRadius: BorderRadius.circular(8), boxShadow: C.sh),
            clipBehavior: Clip.antiAlias,
            child: _BigTable(
              head: trows.first,
              body: trows.sublist(1, foot != null ? trows.length - 1 : trows.length),
              foot: foot != null ? trows.last : null,
              minWidth: math.max(avail - 2, minWidth ?? 0),
              sig: '${[for (final x in h) _hs(x)].join('|')}|${h.length}',
            ),
          );
        }
        Widget table = Table(
          defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          children: trows,
        );
        table = HScroll(
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: math.max(avail - 2, minWidth ?? 0)),
            child: IntrinsicWidth(child: table),
          ),
        );
        if (maxHeight != null)
          table = ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight!),
            child: SingleChildScrollView(child: table),
          );
        return Container(
          decoration: BoxDecoration(
            color: C.card,
            border: Border.all(color: C.bdCard),
            borderRadius: BorderRadius.circular(8), boxShadow: C.sh),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              table,
              if (!loading && rows.isEmpty) Empty(t: empty ?? 'No records'),
            ],
          ),
        );
      },
    );
  }
}

/// round 36: the desktop table of a long list. The column widths are measured once on the first rows (laid out as a
/// normal table), then every block of rows uses those fixed widths – so a block can be skipped while it is off screen
/// and the columns still line up. Measured again when the window width or the columns change.
class _BigTable extends StatefulWidget {
  static const minRows = 40;
  final TableRow head;
  final List<TableRow> body;
  final TableRow? foot;
  final double minWidth;
  final String sig;
  const _BigTable({required this.head, required this.body, this.foot, required this.minWidth, required this.sig});
  @override
  State<_BigTable> createState() => _BigTableState();
}

class _BigTableState extends State<_BigTable> {
  final _k = GlobalKey();
  List<double>? widths;
  String measuredFor = '';
  int rowsWas = 0;

  String get _key => '${widget.sig}|${widget.minWidth.round()}';

  RenderTable? _find(RenderObject? r) {
    if (r == null) return null;
    if (r is RenderTable) return r;
    RenderTable? out;
    r.visitChildren((c) => out ??= _find(c));
    return out;
  }

  void _measure() {
    if (!mounted) return;
    final rt = _find(_k.currentContext?.findRenderObject());
    if (rt == null || !rt.hasSize || rt.columns == 0) return;
    final lefts = <double>[];
    for (var x = 0; x < rt.columns; x++) {
      final cell = rt.column(x).firstOrNull;
      if (cell == null || cell.parentData is! TableCellParentData) return;
      lefts.add((cell.parentData as TableCellParentData).offset.dx);
    }
    final w = [for (var x = 0; x < lefts.length; x++) (x + 1 < lefts.length ? lefts[x + 1] : rt.size.width) - lefts[x]];
    if (w.any((v) => !(v > 0))) return;
    setState(() {
      widths = w;
      measuredFor = _key;
    });
  }

  @override
  Widget build(BuildContext context) {
    // a new list (filter / tab) or another width: measure again
    if (widget.body.length < rowsWas || measuredFor != _key) widths = null;
    rowsWas = widget.body.length;
    final w = widths;
    if (w == null || w.length != widget.head.children.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
      return HScroll(
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: widget.minWidth),
          child: IntrinsicWidth(
            child: Table(
              key: _k,
              defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [widget.head, ...widget.body.take(_BigTable.minRows)],
            ),
          ),
        ),
      );
    }
    final cols = {for (var x = 0; x < w.length; x++) x: FixedColumnWidth(w[x])};
    Widget t(List<TableRow> r) => Table(columnWidths: cols, defaultVerticalAlignment: TableCellVerticalAlignment.middle, children: r);
    final total = w.fold<double>(0, (a, b) => a + b);
    const chunk = 15;
    final body = widget.body;
    return HScroll(
      child: SizedBox(
        width: math.max(total, widget.minWidth),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          t([widget.head]),
          for (var c = 0; c * chunk < body.length; c++)
            LazyChunk(key: ValueKey('bt$c'), builder: (_) => t(body.sublist(c * chunk, math.min(body.length, (c + 1) * chunk)))),
          if (widget.foot != null) t([widget.foot!]),
        ]),
      ),
    );
  }
}

/// round 164: a sideways scroll takes a finger's move only when it is clearly sideways – a page scrolled up or down
/// with a slightly slanted finger no longer moves a card strip / tab row / table left or right. The page's own
/// up-down scroll keeps the normal start distance, the sideways one inside needs twice as much sideways movement.
///
/// round 170 (tab bars did not scroll): two fixes here.
///  1. The sideways start distance is 1.5 × the phone's own (it was a fixed 2 × 18 px while the page's up-down scroll
///     uses the phone's own, about 8 px on Android, so a sideways drag had to be almost perfectly flat to move a strip).
///  2. A finger that comes down on a strip that can scroll sideways belongs to that strip: the app-wide swipe that
///     changes tabs ([SwipeTabs]) no longer takes it. Before, that swipe started sooner than the strip's own scroll,
///     so a tab row could not be scrolled – the swipe changed the tab instead (Day Book: All, Payment, Receipt …).
class VFirst extends StatefulWidget {
  final Widget child;
  const VFirst({super.key, required this.child});
  @override
  State<VFirst> createState() => _VFirstState();
}

class _VFirstState extends State<VFirst> {
  bool can = false; // the sideways scroll inside has more to show than its width

  @override
  Widget build(BuildContext context) {
    Widget c = NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) {
        if (n.depth == 0 && n.metrics.axis == Axis.horizontal) can = n.metrics.maxScrollExtent > 0.5;
        return false;
      },
      child: widget.child,
    );
    c = Listener(behavior: HitTestBehavior.deferToChild, onPointerDown: (e) => can ? SwipeTabs.hold(e.pointer) : null, child: c);
    final mq = MediaQuery.maybeOf(context);
    if (mq == null) return c;
    final base = mq.gestureSettings.touchSlop ?? kTouchSlop;
    return MediaQuery(data: mq.copyWith(gestureSettings: DeviceGestureSettings(touchSlop: base * 1.5)), child: c);
  }
}

/// round 65: a sideways scroll. In the Windows / Linux app its scrollbar is always shown while the content is wider
/// than the space (it was hidden before, so wide tables looked cut off); a little room is kept under the content so the
/// bar never covers the last row. Elsewhere (Android) it is the plain sideways scroll as before.
class HScroll extends StatefulWidget {
  final Widget child;
  final bool thin;
  const HScroll({super.key, required this.child, this.thin = false});
  @override
  State<HScroll> createState() => _HScrollState();
}

class _HScrollState extends State<HScroll> {
  final sc = ScrollController();
  bool over = false;

  void _check() {
    if (!mounted || !sc.hasClients || !sc.position.hasContentDimensions) return;
    final o = sc.position.maxScrollExtent > 0.5;
    if (o != over) setState(() => over = o);
  }

  @override
  void dispose() {
    sc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!desktopApp) return VFirst(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: widget.child));
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    final room = widget.thin ? 8.0 : 12.0;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        _check();
        return false;
      },
      child: Scrollbar(
        controller: sc,
        thumbVisibility: over,
        trackVisibility: over && !widget.thin,
        thickness: widget.thin ? 5 : 9,
        radius: const Radius.circular(8),
        notificationPredicate: (n) => n.depth == 0 && n.metrics.axis == Axis.horizontal,
        child: VFirst(
          child: SingleChildScrollView(
            controller: sc,
            scrollDirection: Axis.horizontal,
            child: Padding(padding: EdgeInsets.only(bottom: over ? room : 0), child: widget.child),
          ),
        ),
      ),
    );
  }
}

// ───────── segmented control & tabs ─────────
class Seg extends StatelessWidget {
  final String v;
  final void Function(String) c;
  final List<List<String>> o; // [value, label, icon?]
  /// round 10: options shown greyed out that cannot be picked
  final Set<String> off;
  final String? offTip;
  /// round 66: the options share the whole width evenly (the phone's Approvals tabs); no empty space at the right
  final bool fill;
  /// round 103 (desktop entry form): the cursor starts here (Bill type)
  final bool first;
  const Seg({super.key, required this.v, required this.c, required this.o, this.off = const {}, this.offTip, this.fill = false, this.first = false});
  // phone: slides sideways instead of running off the screen
  @override
  Widget build(BuildContext context) => KeyChoice(
    v: v,
    first: first,
    c: (x) {
      if (v != x) tabSwitched();
      c(x);
    },
    opts: [for (final x in o) if (!off.contains(x[0])) x[0]],
    child: fill ? _seg() : (isPhone(context) ? VFirst(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: _seg())) : _seg()),
  );

  Widget _seg() => Container(
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(color: C.tabList, borderRadius: BorderRadius.circular(9)),
    child: Row(
      mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
      children: [
        for (final (i, x) in o.indexed)
          _wrapFill(Padding(
            padding: fill ? const EdgeInsets.symmetric(horizontal: 1) : const EdgeInsets.only(right: 2),
            child: Tooltip(
              message: off.contains(x[0]) ? (offTip ?? '') : '',
              child: Hover(
                onTap: off.contains(x[0])
                    ? null
                    : () {
                        if (v != x[0]) tabSwitched();
                        c(x[0]);
                      },
                builder: (h0) {
                  final on = v == x[0], dis = off.contains(x[0]), h = h0 && !dis;
                  return Container(
                    height: Z.hIn - 6, // round 34: the whole switch is as high as a search box
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: on ? C.card : (h ? C.card.withValues(alpha: .5) : Colors.transparent),
                      border: Border.all(color: on ? C.bd : Colors.transparent),
                      borderRadius: BorderRadius.circular(7),
                      boxShadow: on ? C.sh : null,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (x.length > 2) ...[
                          Ic(x[2], size: 13, color: dis ? C.ph : (on ? C.tx : C.mu)),
                          const SizedBox(width: 5),
                        ],
                        _shrink(Text(
                          x[1],
                          maxLines: 1,
                          style: ts(
                            w: on ? FontWeight.w600 : FontWeight.w500,
                            ls: 0,
                            height: 1.2,
                            color: dis ? C.ph : null,
                          ),
                        )),
                      ],
                    ),
                  );
                },
              ),
            ),
          )),
      ],
    ),
  );

  Widget _wrapFill(Widget w) => fill ? Expanded(child: w) : w;
  // a label too long for a very narrow screen gets a little smaller instead of being cut
  Widget _shrink(Widget w) => fill ? Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: w)) : w;
}

class TabsBar extends StatelessWidget {
  final String v;
  final void Function(String) c;
  final List<List<String>> o;
  const TabsBar({super.key, required this.v, required this.c, required this.o});
  /// dev only: the tab bars on screen (screenshots / API call checks press their tabs)
  static final dev = <TabsBar>[];
  /// round 148 (desktop app): the tab bars on screen, for Ctrl + Tab / Ctrl + Shift + Tab (next / previous tab)
  static final _on = <(TabsBar, BuildContext)>[];

  /// the tab bar of the page in front moves [step] tabs (round: the last wraps to the first); false when none is shown
  static bool keyStep(int step) {
    _on.removeWhere((x) => !x.$2.mounted);
    for (final x in _on.reversed) {
      final c = x.$2, t = x.$1;
      if (!_SwipeTabsState._onTop(c)) continue;
      final ro = c.findRenderObject();
      if (ro is! RenderBox || !ro.attached || !ro.hasSize || t.o.length < 2) continue;
      final at = t.o.indexWhere((o) => o[0] == t.v);
      final to = ((at < 0 ? 0 : at) + step) % t.o.length;
      tabSwitched();
      t.c(t.o[to < 0 ? to + t.o.length : to][0]);
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    if (kDebugMode) {
      dev.removeWhere((t) => t.o.length == o.length && t.o.first.first == o.first.first);
      dev.add(this);
    }
    if (desktopApp) {
      _on.removeWhere((x) => identical(x.$2, context) || !x.$2.mounted);
      _on.add((this, context));
    }
    return _build(context);
  }

  Widget _build(BuildContext context) => isPhone(context)
      ? _PhoneTabs(v: v, c: c, o: o)
      : Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: C.bd)),
          ),
          // round 170: HScroll (was a bare sideways scroll) – a scrollbar in the desktop app when the tabs do not fit,
          // and on a tablet the same finger rules as the phone's tab rows
          child: HScroll(
            thin: true,
            child: Row(
              children: [
                for (var i = 0; i < o.length; i++)
                  Tooltip(
                    message: 'Ctrl + Tab: next tab · Ctrl + Shift + Tab: previous tab',
                    waitDuration: const Duration(milliseconds: 600),
                    child: Hover(
                      onTap: () {
                        if (v != o[i][0]) tabSwitched();
                        c(o[i][0]);
                      },
                      builder: (h) {
                        final on = v == o[i][0];
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: h && !on ? C.ac.withValues(alpha: .06) : Colors.transparent,
                            border: Border(bottom: BorderSide(color: on ? C.ac : Colors.transparent, width: 2)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (o[i].length > 2) ...[
                                Ic(o[i][2], size: 15, color: on ? C.acTx : C.mu),
                                const SizedBox(width: 6),
                              ],
                              Text(
                                o[i][1],
                                style: ts(w: on ? FontWeight.w600 : FontWeight.w500, color: on ? C.acTx : C.tx2),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
}

final _swipeTabs = <_PhoneTabsState>[];

/// round 24 (dev): switch the phone tabs of the open page to the next one, as a tap would
bool devTabStep(int d) => _swipeTabs.isNotEmpty && _swipeTabs.last.mounted && _swipeTabs.last.step(d);

/// round 19 (phone): wraps the whole app. A quick swipe left / right anywhere on a page with tabs opens the next /
/// previous tab. Lists and tables that scroll sideways keep their own swipe (they win the gesture).
class SwipeTabs extends StatefulWidget {
  final Widget child;
  const SwipeTabs({super.key, required this.child});
  @override
  State<SwipeTabs> createState() => _SwipeTabsState();

  /// round 170: fingers that came down on a strip that scrolls sideways ([VFirst]) – the swipe leaves them to the strip
  static final _held = <int>{};
  static void hold(int pointer) => _held.add(pointer);
}

/// round 170: the tab swipe's drag, which never takes a finger that came down on a sideways strip
class _SwipeDrag extends HorizontalDragGestureRecognizer {
  _SwipeDrag({super.debugOwner});
  @override
  bool isPointerAllowed(PointerEvent event) => !SwipeTabs._held.contains(event.pointer) && super.isPointerAllowed(event);
}

class _SwipeTabsState extends State<SwipeTabs> {
  double dx = 0, dy = 0;

  _PhoneTabsState? get _front {
    for (final t in _swipeTabs.reversed) {
      if (t.mounted && _onTop(t.context)) return t;
    }
    return null;
  }

  /// the tabs are on the page in front: their route, and every route around it (nested navigators), is the top one
  /// (not under a pop-up, a sheet or another page)
  static bool _onTop(BuildContext c) {
    BuildContext? x = c;
    for (var n = 0; x != null && n < 6; n++) {
      final r = ModalRoute.of(x);
      if (r != null && !r.isCurrent) return false;
      final nav = Navigator.maybeOf(x);
      if (nav == null) return true;
      x = nav.context;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (!isPhone(context)) return widget.child;
    final gs = MediaQuery.maybeGestureSettingsOf(context);
    // round 170: a RawGestureDetector with [_SwipeDrag] (was a GestureDetector), so a finger on a sideways strip is the
    // strip's; the Listener forgets each finger when it is lifted
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerUp: (e) => SwipeTabs._held.remove(e.pointer),
      onPointerCancel: (e) => SwipeTabs._held.remove(e.pointer),
      child: RawGestureDetector(
        behavior: HitTestBehavior.translucent,
        gestures: {
          _SwipeDrag: GestureRecognizerFactoryWithHandlers<_SwipeDrag>(
            () => _SwipeDrag(debugOwner: this),
            (r) => r
              ..gestureSettings = gs
              ..onStart = (_) {
                dx = dy = 0;
              }
              ..onUpdate = (d) {
                dx += d.delta.dx;
                dy += d.delta.dy;
              }
              ..onEnd = (d) {
                final v = d.primaryVelocity ?? 0;
                // a clear sideways swipe: far enough or fast enough, and more sideways than up / down
                if (dx.abs() < dy.abs() * 1.5) return;
                if (dx.abs() < 70 && v.abs() < 400) return;
                final t = _front;
                if (t == null) return;
                if (t.step(dx < 0 ? 1 : -1)) HapticFeedback.selectionClick();
              },
          ),
        },
        child: widget.child,
      ),
    );
  }
}

/// phone tabs: scrollable pills with the full label, no overlap; the open tab is scrolled into view
class _PhoneTabs extends StatefulWidget {
  final String v;
  final void Function(String) c;
  final List<List<String>> o;
  const _PhoneTabs({required this.v, required this.c, required this.o});
  @override
  State<_PhoneTabs> createState() => _PhoneTabsState();
}

class _PhoneTabsState extends State<_PhoneTabs> {
  final on = GlobalKey();
  void _show() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final c = on.currentContext;
    // only the tab strip scrolls, never the page around it
    final ro = c != null && c.mounted ? c.findRenderObject() : null;
    // round 170: the nearest SIDEWAYS scroll that can move (a tab row inside another sideways scroll used to ask its
    // own one, which had nothing to scroll, so the open tab could stay out of sight)
    ScrollPosition? sp;
    var s = c != null && c.mounted ? Scrollable.maybeOf(c) : null;
    for (var n = 0; s != null && n < 4; n++) {
      final p = s.position;
      if (p.axis == Axis.vertical) break;
      if (p.hasContentDimensions && p.maxScrollExtent > 0.5) {
        sp = p;
        break;
      }
      s = Scrollable.maybeOf(s.context);
    }
    if (ro != null && sp != null) sp.ensureVisible(ro, alignment: .5, duration: const Duration(milliseconds: 200));
  });
  @override
  void initState() {
    super.initState();
    _swipeTabs.add(this);
    _show();
  }

  @override
  void dispose() {
    _swipeTabs.remove(this);
    super.dispose();
  }

  /// round 19: the next (+1) or previous (-1) tab
  bool step(int d) {
    final i = widget.o.indexWhere((x) => x[0] == widget.v), j = i + d;
    if (i < 0 || j < 0 || j >= widget.o.length) return false;
    tabSwitched();
    widget.c(widget.o[j][0]);
    return true;
  }

  @override
  void didUpdateWidget(_PhoneTabs old) {
    super.didUpdateWidget(old);
    if (old.v != widget.v) _show();
  }

  /// round 22 (phone): real tabs, not buttons – text on one line, the open tab in the accent colour with a bar under it,
  /// all on a thin line. Up to three tabs share the width; more tabs scroll sideways.
  Widget _tab(List<String> x, {bool fill = false}) {
    final sel = widget.v == x[0];
    return InkWell(mouseCursor: kClick, 
      key: sel ? on : null,
      onTap: () {
        if (widget.v != x[0]) tabSwitched();
        widget.c(x[0]);
      },
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: sel ? C.ac : Colors.transparent, width: 2.5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (x.length > 2) ...[Ic(x[2], size: 15, color: sel ? C.acTx : C.mu), const SizedBox(width: 6)],
            Flexible(
              child: Text(
                x[1],
                maxLines: 1,
                overflow: fill ? TextOverflow.ellipsis : TextOverflow.visible,
                softWrap: false,
                style: ts(size: 13.5, w: sel ? FontWeight.w600 : FontWeight.w500, color: sel ? C.acTx : C.tx2),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: LayoutBuilder(
      builder: (_, cs) {
        // tabs share the width only when every label fits whole; otherwise they scroll sideways (no cut labels)
        double need = 0;
        for (final x in widget.o) {
          final tp = TextPainter(
            text: TextSpan(
              text: x[1],
              style: ts(size: 13.5, w: FontWeight.w600),
            ),
            textDirection: TextDirection.ltr,
            maxLines: 1,
          )..layout();
          need += tp.width + 24 + (x.length > 2 ? 21 : 0);
        }
        final fill = cs.maxWidth.isFinite && need <= cs.maxWidth;
        return Container(
          height: 43,
          width: cs.maxWidth.isFinite ? cs.maxWidth : null,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: C.bd)),
          ),
          alignment: Alignment.centerLeft,
          child: fill
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [for (final x in widget.o) Expanded(child: _tab(x, fill: true))],
                )
              // a Row in a scroll view (not a ListView): the tabs often sit inside a Wrap, which gives no width limit
              : HScroll(
                  thin: true,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [for (final x in widget.o) _tab(x)],
                  ),
                ),
        );
      },
    ),
  );
}

// ───────── toasts ─────────
class _Toast {
  final int id;
  final String m, t;
  _Toast(this.id, this.m, this.t);
}

class Toasts {
  static final list = ValueNotifier<List<_Toast>>([]);
  static int _n = 0;
  static void Function(String msg) logHook = (_) {};
  static void push(String m, String t) {
    final x = _Toast(++_n, m, t);
    list.value = [...list.value, x];
    Timer(const Duration(seconds: 4), () => list.value = list.value.where((y) => y.id != x.id).toList());
  }
}

String _cap1(String x) => x.isEmpty ? x : x[0].toUpperCase() + x.substring(1);
String friendly(dynamic m0) {
  final m = str(m0);
  final r = RegExp(
    r'^(?:please\s+)?(?:enter|select|choose|pick|fill(?: in)?|type|give|add)\s+(?:the|a|an)?\s*(.+?)\.?$',
    caseSensitive: false,
  ).firstMatch(m);
  if (r == null ||
      RegExp(
        r'valid|number|more|less|between|at least|first|before|after|correct|only|cannot|must|different|\bor\b|\.xls',
        caseSensitive: false,
      ).hasMatch(m))
    return m;
  return '${_cap1(r.group(1)!.trim())} is missing';
}

final _okRe = RegExp(
  r'^(Saved|Done|Received|Approved|Created|Added|Updated|Deleted|Imported|Recorded|Transferred|Copied|Moved|Restored|Accepted|Paid|Sent|Logged in)\b|approved|success',
  caseSensitive: false,
);
final _infoRe = RegExp(
  r'^(please\s+)?(enter|select|choose|pick|fill|type|give|add at least)\b|is missing|is required|are missing',
  caseSensitive: false,
);

/// every successful action shows a green message; the same text goes into the activity log
/// round 91: in GST only view the STP ('CASH') choice of a bill / account picker or filter is not offered ([keep]: the
/// value the field already has stays offered, so an existing entry still shows what it is)
List<List<String>> billOpts(List<List<String>> o, [String? keep]) => Api.gstOnly ? o.where((x) => x.first != 'CASH' || x.first == keep).toList() : o;

void notify(String m, [String? t]) {
  final k =
      t ??
      (_okRe.hasMatch(m)
          ? 'ok'
          : _infoRe.hasMatch(m)
          ? 'info'
          : 'bad');
  final msg = k == 'ok' ? m : friendly(m);
  Toasts.push(msg, k == 'bad' && _infoRe.hasMatch(msg) ? 'info' : k);
  // round 104 (desktop): a Save stopped by a missing / wrong input → the cursor goes to that input
  if (desktopApp && k != 'ok' && anySaveRunning) EntryKeysState.saving?.focusMissing(m);
  if (k == 'ok') {
    Toasts.logHook(m);
    Tried.clear();
  }
}

class ToastHost extends StatelessWidget {
  const ToastHost({super.key});
  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context), phone = mq.size.width < 700;
    // phone: a little lower than the app bar and close to the right edge; desktop: under the top bar, right
    return ValueListenableBuilder<List<_Toast>>(
      valueListenable: Toasts.list,
      builder: (_, l, __) => Positioned(
        right: phone ? 10 : 20,
        top: phone ? mq.padding.top + 72 : 64,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final x in l)
              _ToastCard(x, key: ValueKey(x.id), maxW: phone ? (mq.size.width - 56).clamp(200, 340).toDouble() : 380),
          ],
        ),
      ),
    );
  }
}

class _ToastCard extends StatefulWidget {
  final _Toast x;
  final double maxW;
  const _ToastCard(this.x, {super.key, required this.maxW});
  @override
  State<_ToastCard> createState() => _ToastCardState();
}

class _ToastCardState extends State<_ToastCard> with SingleTickerProviderStateMixin {
  late final a = AnimationController(vsync: this, duration: const Duration(milliseconds: 260))..forward();
  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final x = widget.x;
    final tone = x.t == 'ok'
        ? C.ok
        : x.t == 'info'
        ? C.warn
        : C.bad;
    final soft = x.t == 'ok'
        ? C.okBg
        : x.t == 'info'
        ? C.warnBg
        : C.badBg;
    final title = x.t == 'ok' ? 'Done' : ''; // round 24: an error shows only its own message (the one from the server), no "Something went wrong" title
    final curve = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween(begin: const Offset(.25, 0), end: Offset.zero).animate(curve),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: Colors.transparent,
            child: InkWell(mouseCursor: kClick, 
              borderRadius: BorderRadius.circular(14),
              onTap: () => Toasts.list.value = Toasts.list.value.where((y) => y.id != x.id).toList(),
              child: Container(
                constraints: BoxConstraints(maxWidth: widget.maxW, minWidth: 200),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: C.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: C.bd),
                  boxShadow: [
                    BoxShadow(color: Colors.black.withValues(alpha: .14), blurRadius: 24, offset: const Offset(0, 8)),
                  ],
                ),
                child: IntrinsicHeight(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(width: 4, color: tone),
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 28,
                                height: 28,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(color: soft, shape: BoxShape.circle),
                                child: Ic(
                                  x.t == 'ok'
                                      ? 'Check'
                                      : x.t == 'info'
                                      ? 'Info'
                                      : 'AlertCircle',
                                  size: 15,
                                  color: tone,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (title.isNotEmpty) ...[
                                      Text(
                                        title,
                                        style: ts(size: 12.5, w: FontWeight.w700, color: tone),
                                      ),
                                      const SizedBox(height: 1),
                                    ],
                                    Padding(
                                      padding: EdgeInsets.only(top: title.isEmpty ? 4 : 0),
                                      child: Text(
                                        x.m,
                                        style: ts(size: 13, w: title.isEmpty ? FontWeight.w600 : FontWeight.w500),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              Ic('X', size: 14, color: C.mu),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// thin bar under the top bar while any request is with the server (shown after a short moment, so quick calls do not flicker)
class ApiProgress extends StatefulWidget {
  const ApiProgress({super.key});
  @override
  State<ApiProgress> createState() => _ApiProgressState();
}

class _ApiProgressState extends State<ApiProgress> {
  bool on = false;
  Timer? t;
  @override
  void initState() {
    super.initState();
    Api.active.addListener(_ch);
    Api.busy.addListener(_ch);
    _ch();
  }

  Timer? off;
  // round 42: calls made one after another keep the bar on (it goes off a moment after the last one ends)
  bool get _any => Api.active.value > 0 || Api.busy.value > 0;
  void _ch() {
    if (_any) {
      off?.cancel();
      off = null;
      if (!on) {
        t ??= Timer(const Duration(milliseconds: 120), () {
          t = null;
          if (mounted && _any) setState(() => on = true);
        });
      }
    } else {
      t?.cancel();
      t = null;
      if (on) {
        off ??= Timer(const Duration(milliseconds: 300), () {
          off = null;
          if (mounted && !_any) setState(() => on = false);
        });
      }
    }
  }

  @override
  void dispose() {
    off?.cancel();
    Api.busy.removeListener(_ch);
    Api.active.removeListener(_ch);
    t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 3,
    child: on ? LinearProgressIndicator(minHeight: 3, color: C.ac, backgroundColor: C.acSoft) : null,
  );
}

/// round 150 (loaders): the rows an entry's page needs are fetched before it opens (details, edit form, print). While
/// that runs a small "Opening …" note shows at the top (after a moment, so quick opens do not flash; the app is not
/// blocked), a second click on the same or another entry is ignored, and a failure shows its message.
class Opening {
  static final now = ValueNotifier<String?>(null);
  static int _n = 0;
  static bool get busy => _n > 0;

  /// runs [prep]; false when it failed, said no, or another open was still running (that click is ignored)
  static Future<bool> run(String what, Future<bool> Function() prep) async {
    if (_n > 0) return false;
    _n++;
    final t = Timer(const Duration(milliseconds: 180), () {
      if (_n > 0) now.value = what;
    });
    try {
      return await prep();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not open it. Check the connection and try again.', 'bad');
      return false;
    } finally {
      t.cancel();
      _n--;
      if (_n == 0) now.value = null;
    }
  }
}

/// the "Opening …" note of [Opening] (top of the window, never in the way of a click)
class OpeningNote extends StatelessWidget {
  const OpeningNote({super.key});
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: ValueListenableBuilder<String?>(
          valueListenable: Opening.now,
          builder: (_, w, _) => w == null
              ? const SizedBox.shrink()
              : Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 64),
                    child: Material(
                      key: const ValueKey('openingNote'),
                      color: Colors.transparent,
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
                        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(20), border: Border.all(color: C.bd), boxShadow: C.shPop),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2.2, color: C.ac, backgroundColor: C.acSoft)),
                          const SizedBox(width: 10),
                          Text('Opening $w…', style: ts(size: Z.fsSm, w: FontWeight.w600)),
                        ]),
                      ),
                    ),
                  ),
                ),
        ),
      );
}

/// app-wide "working…" feedback while a create / update / delete / submit is with the server (Api.busy).
/// It waits a moment so quick saves do not flash, blocks double taps, and leaves the page's own GET skeletons alone.
class BusyOverlay extends StatefulWidget {
  const BusyOverlay({super.key});
  @override
  State<BusyOverlay> createState() => _BusyOverlayState();
}

class _BusyOverlayState extends State<BusyOverlay> {
  bool on = false;
  Timer? t;
  Timer? off;
  @override
  void initState() {
    super.initState();
    Api.busy.addListener(_ch);
    Api.active.addListener(_ch);
  }

  // round 42: one continuous loader. It comes on with a write and stays on through every call of the action – the
  // writes one after another, the reload of the book and the page's own refresh (GET) after it. It goes off only when
  // nothing has been with the server for a short moment, so a gap between two calls never makes it blink.
  void _ch() {
    if (Api.busy.value > 0) {
      off?.cancel();
      off = null;
      if (!on) {
        t ??= Timer(const Duration(milliseconds: 150), () {
          t = null;
          if (mounted && Api.busy.value > 0) setState(() => on = true);
        });
      }
      return;
    }
    if (!on) {
      t?.cancel();
      t = null;
      return;
    }
    if (Api.active.value > 0) {
      off?.cancel();
      off = null;
      return;
    }
    off ??= Timer(const Duration(milliseconds: 350), () {
      off = null;
      if (mounted && Api.busy.value == 0 && Api.active.value == 0) setState(() => on = false);
    });
  }

  @override
  void dispose() {
    Api.busy.removeListener(_ch);
    Api.active.removeListener(_ch);
    t?.cancel();
    off?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    ignoring: !on,
    child: AnimatedOpacity(
      opacity: on ? 1 : 0,
      duration: const Duration(milliseconds: 160),
      child: Container(
        color: Colors.black.withValues(alpha: .18),
        alignment: Alignment.center,
        child: on
            ? Material(
                color: Colors.transparent,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(18, 14, 22, 14),
                  decoration: BoxDecoration(
                    color: C.card,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: C.bd),
                    boxShadow: C.shPop,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.6, color: C.ac, backgroundColor: C.acSoft),
                      ),
                      const SizedBox(width: 12),
                      Text('Saving, please wait…', style: ts(w: FontWeight.w600)),
                    ],
                  ),
                ),
              )
            : const SizedBox.shrink(),
      ),
    ),
  );
}

// ───────── "tried" validation (errors show after the first save attempt) ─────────
class Tried {
  static final v = ValueNotifier<int>(0);
  static final _set = <Object>{};
  static void mark(Object form) {
    _set.add(form);
    v.value++;
  }

  static bool isTried(Object? form) => form != null && _set.contains(form);
  static void clear() {
    if (_set.isEmpty) return;
    _set.clear();
    v.value++;
  }
}

/// provides the form identity to the fields inside it
class FormScope extends InheritedWidget {
  final Object id;
  const FormScope({super.key, required this.id, required super.child});
  static Object? of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<FormScope>()?.id;
  @override
  bool updateShouldNotify(FormScope old) => old.id != id;
}

// ───────── form field ─────────
final _rx = {
  'ifsc': RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$'),
  'pan': RegExp(r'^[A-Z]{5}\d{4}[A-Z]$'),
  'pin': RegExp(r'^\d{6}$'),
  'upi': RegExp(r'^[\w.\-]{2,}@[a-z]{2,}$', caseSensitive: false),
  'url': RegExp(r'^(https?:\/\/)?[\w-]+(\.[\w-]+)+(\/\S*)?$', caseSensitive: false),
};
String autoCheck(String l, String? t, dynamic v, bool req, [dynamic mx]) {
  final s = str(v).trim();
  if (s.isEmpty) {
    if (!req) return '';
    final lab = l.replaceAll(RegExp(r'\s*\(.*?\)\s*'), ' ').trim();
    return '${lab.isEmpty ? 'This field' : lab} is missing';
  }
  if (t == 'number') {
    final n = num0(s);
    if (n.isNaN) return 'Enter a number';
    if (n < 0) return 'Cannot be negative';
    if (l.contains('%') && n > 100) return 'Must be 100 or less';
    if (mx != null && n > n0(mx)) return 'Must be ${str(mx)} or less';
    return '';
  }
  if (t == 'date') return DateTime.tryParse(s) == null ? 'Enter a valid date' : '';
  bool m(String p) => RegExp(p, caseSensitive: false).hasMatch(l);
  if (m(r'mobile')) return vMobile(s);
  if (m(r'e-?mail')) return vEmail(s);
  if (m(r'\b(gstin|gst no)\b')) return vGst(s);
  if (m(r'\bhsn\b')) return vHsn(s);
  if (m(r'\bphone\b')) return vPhone(s);
  if (m(r'\bifsc\b')) return _rx['ifsc']!.hasMatch(s.toUpperCase()) ? '' : 'IFSC is 11 characters, e.g. SBIN0001234';
  if (m(r'\bpan\b')) return _rx['pan']!.hasMatch(s.toUpperCase()) ? '' : 'PAN is 10 characters, e.g. ABCDE1234F';
  if (m(r'pin\s*code|pincode')) return _rx['pin']!.hasMatch(s) ? '' : 'Pincode must be 6 digits';
  if (m(r'\bupi\b') && m(r'id')) return _rx['upi']!.hasMatch(s) ? '' : 'UPI id looks like name@bank';
  if (m(r'website|url')) return _rx['url']!.hasMatch(s) ? '' : 'Enter a valid website, e.g. www.example.com';
  if (m(r'account no')) return RegExp(r'^\d{6,20}$').hasMatch(s) ? '' : 'Account number must be 6 to 20 digits';
  return '';
}

String capitalizeWords(String s) =>
    s.replaceAllMapped(RegExp(r'(^|[\s,.\-\/()#&_]+)([a-zA-Z])'), (m) => '${m.group(1)}${m.group(2)!.toUpperCase()}');

/// options for a select: [value, label, small text]
typedef Opt = List<String>;
List<Opt> opts(List<dynamic> o) => o
    .map(
      (x) => x is List
          ? <String>[str(x[0]), str(x.length > 1 ? (x[1] ?? x[0]) : x[0]), x.length > 2 ? str(x[2]) : '']
          : <String>[str(x), str(x), ''],
    )
    .toList();

/// round 105: the value after one mouse-wheel step (+1 / −1), never below 0; decimals are kept (2.5 → 3.5)
String wheelStep(String cur, int dir) {
  final n = double.tryParse(cur.trim()) ?? 0;
  final v = math.max(0.0, n + dir);
  final r = (v * 10000).roundToDouble() / 10000;
  return r == r.roundToDouble() ? r.toInt().toString() : r.toString();
}

class Fld extends StatefulWidget {
  final String l;
  final dynamic v;
  final void Function(String) c;
  final String? t; // text | number | password | date | textarea
  final List<dynamic>? o; // options → searchable dropdown
  final String? ph, e, hint, okm;
  final bool req, dis, ns, noCaps, noCheck, autoFocus;
  final int? ml;
  final dynamic mx;
  final List<String>? dl; // suggestions
  final double? width;
  final TextStyle? inputStyle;
  final String? remote;
  final void Function()? onNew;
  /// round 36: optional box height (payment-method rows use Z.hPay)
  final double? height;
  /// round 82: for t: 'date' – the earliest date the calendar offers (e.g. a date of birth) and a clear (×) button
  final String? minDate, maxDate;
  final bool clearable;
  /// round 102: a focus node of the caller (to put the cursor here) and what Enter does instead of the next field
  final FocusNode? fn;
  final void Function()? onEnter;
  /// round 105: a number box whose value goes up / down by 1 with the mouse wheel while the cursor is in it
  /// (Challan / Purchase Qty)
  final bool wheel;
  /// round 150 (date box): goes up → the box takes the keyboard with its calendar open; Enter after a date → [dateEnter]
  final int openNow;
  final VoidCallback? dateEnter;
  const Fld({
    super.key,
    required this.l,
    required this.v,
    required this.c,
    this.t,
    this.o,
    this.ph,
    this.e,
    this.hint,
    this.okm,
    this.req = false,
    this.dis = false,
    this.ns = false,
    this.noCaps = false,
    this.noCheck = false,
    this.autoFocus = false,
    this.ml,
    this.mx,
    this.dl,
    this.width,
    this.inputStyle,
    this.remote,
    this.onNew,
    this.height,
    this.minDate,
    this.maxDate,
    this.clearable = false,
    this.fn,
    this.onEnter,
    this.wheel = false,
    this.openNow = 0,
    this.dateEnter,
  });
  @override
  State<Fld> createState() => _FldState();
}

class _FldState extends State<Fld> with EntryNode<Fld> {
  late final TextEditingController ctl = TextEditingController(text: str(widget.v));
  late final FocusNode focus = widget.fn ?? FocusNode();
  @override
  FocusNode get entryFocus => focus;
  @override
  String get entryLabel => widget.l;
  @override
  bool get entryMissing => widget.req && !widget.dis && str(widget.v).trim().isEmpty;
  @override
  void initState() {
    super.initState();
    // round 102 (desktop entry forms): the text is selected when the cursor comes in, so typing replaces it (Tally)
    // round 154: not when the cursor only comes back because the app / window was left and opened again – then the text
    // stays as it was, with the cursor where it was (nothing is selected)
    focus.addListener(() {
      if (!focus.hasFocus) {
        _awayByApp = WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed;
        _awaySel = ctl.selection;
        return;
      }
      if (_awayByApp) {
        _awayByApp = false;
        _keepSel();
        return;
      }
      if (entry != null && widget.t != 'textarea' && ctl.text.isNotEmpty) {
        ctl.selection = TextSelection(baseOffset: 0, extentOffset: ctl.text.length);
      }
    });
  }

  /// round 154: the focus left because the app went to the background (or the window lost focus)
  bool _awayByApp = false;
  TextSelection? _awaySel;
  void _keepSel() {
    final n = ctl.text.length;
    final s0 = _awaySel;
    final sel = s0 != null && s0.isValid && s0.isCollapsed && s0.baseOffset <= n ? s0 : TextSelection.collapsed(offset: n);
    ctl.selection = sel;
    // the text field may set its own selection while it takes the focus back: the cursor is put back once more
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && focus.hasFocus && !ctl.selection.isCollapsed) ctl.selection = sel;
    });
  }
  bool showPw = false;
  @override
  void didUpdateWidget(Fld old) {
    super.didUpdateWidget(old);
    final nv = str(widget.v);
    if (ctl.text != nv && !(focus.hasFocus && _same(ctl.text, nv))) {
      ctl.value = TextEditingValue(
        text: nv,
        selection: TextSelection.collapsed(offset: nv.length),
      );
    }
  }

  bool _same(String a, String b) => a.toLowerCase() == b.toLowerCase();

  /// round 105: mouse wheel up → +1, down → −1 (never below 0) while the cursor is in this box; the page does not
  /// scroll then. With the cursor elsewhere the wheel scrolls the page as before.
  void _onWheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || !focus.hasFocus || e.scrollDelta.dy == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (ev) {
      if (!mounted) return;
      final next = wheelStep(ctl.text, (ev as PointerScrollEvent).scrollDelta.dy < 0 ? 1 : -1);
      ctl.value = TextEditingValue(text: next, selection: TextSelection.collapsed(offset: next.length));
      widget.c(next);
    });
  }

  /// round 5: GSTIN / PAN / IFSC / vehicle no take capital letters only, and the keyboard opens in capitals
  bool get _upper =>
      (widget.t == null || widget.t == 'text') &&
      RegExp(
        r'^(gstin|gst\s*(no|number)|pan(\s*no)?|ifsc(\s*code)?|vehicle\s*no)\b',
        caseSensitive: false,
      ).hasMatch(widget.l.trim());

  /// round 9: what was said, typed into this field (numbers for number fields; a note is added to, others replaced)
  void _spoken(String said) {
    if (!mounted) return;
    var v = voiceText(said, label: widget.l, type: widget.t);
    if (v.isEmpty)
      return notify(widget.t == 'number' ? 'No number heard for ${widget.l}. Try again.' : 'Nothing heard. Try again.');
    if (widget.t == 'textarea' && ctl.text.trim().isNotEmpty) v = '${ctl.text.trimRight()} $v';
    if (!_excluded) v = capitalizeWords(v);
    if (_upper) v = v.toUpperCase();
    if (widget.ml != null && v.length > widget.ml!) v = v.substring(0, widget.ml!);
    ctl.value = TextEditingValue(
      text: v,
      selection: TextSelection.collapsed(offset: v.length),
    );
    widget.c(v);
  }

  bool get _excluded {
    final l = widget.l;
    return widget.noCaps ||
        const ['password', 'number', 'date', 'time', 'email'].contains(widget.t) ||
        RegExp(
          r'email|gst|phone|mobile|code|hsn|ifsc|account\s*no|pan|url|upi|website',
          caseSensitive: false,
        ).hasMatch(l);
  }

  @override
  void dispose() {
    ctl.dispose();
    if (widget.fn == null) focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final formId = FormScope.of(context);
    return ValueListenableBuilder(
      valueListenable: Tried.v,
      builder: (_, __, ___) {
        final tried = Tried.isTried(formId);
        var e = tried ? (widget.e ?? '') : '';
        if (tried && !widget.noCheck && e.isEmpty && !widget.dis) {
          e = autoCheck(widget.l, widget.t, widget.v, widget.req && widget.o == null, widget.mx);
          if (e.isEmpty && widget.req && widget.o != null && (widget.v == null || widget.v == '')) {
            final lab = widget.l.replaceAll(RegExp(r'\s*\(.*?\)\s*'), ' ').trim();
            e = '${lab.isEmpty ? 'This field' : lab} is missing';
          }
        }
        // page-level errors given explicitly show live (like React's partyErr which computes on every key press)
        if (!tried && widget.e != null && widget.e!.isNotEmpty) e = widget.e!;
        final good = e.isEmpty && widget.okm != null && widget.okm!.isNotEmpty;
        Widget input;
        if (widget.o != null) {
          input = Combo(
            v: str(widget.v),
            c: widget.c,
            o: widget.o!,
            ns: widget.ns,
            dis: widget.dis,
            err: e.isNotEmpty,
            ph: widget.ph ?? 'Select',
            autoFocus: widget.autoFocus,
            remote: widget.remote,
            onNew: widget.onNew,
            height: widget.height,
          );
        } else {
          input = _input(e.isNotEmpty, good);
        }
        return SizedBox(
          width: widget.width,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: widget.l,
                          style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2, ls: .1),
                        ),
                        if (widget.req)
                          TextSpan(
                            text: ' *',
                            style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.bad),
                          ),
                      ],
                    ),
                  ),
                ),
                input,
                if (e.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      friendly(e),
                      style: ts(size: Z.fsXs, w: FontWeight.w500, color: C.bad),
                    ),
                  )
                else if (good)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      children: [
                        Ic('CheckCircle', size: 12, color: C.ok),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            widget.okm!,
                            style: ts(size: Z.fsXs, color: C.ok),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (widget.hint != null && widget.hint!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      widget.hint!,
                      style: ts(size: Z.fsXs, color: C.mu),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _input(bool err, bool good) {
    final t = widget.t;
    if (t == 'date') {
      return DateBox(v: str(widget.v), c: widget.c, dis: widget.dis, err: err, min: widget.minDate, max: widget.maxDate, clearable: widget.clearable, openNow: widget.openNow, onEnter: widget.dateEnter);
    }
    final multi = t == 'textarea';
    final field = TextField(
      controller: ctl,
      focusNode: focus,
      enabled: !widget.dis,
      autofocus: widget.autoFocus,
      obscureText: t == 'password' && !showPw,
      maxLines: multi ? 4 : 1,
      minLines: multi ? 3 : 1,
      maxLength: widget.ml,
      keyboardType: t == 'number'
          ? const TextInputType.numberWithOptions(decimal: true)
          : multi
          ? TextInputType.multiline
          : TextInputType.text,
      textCapitalization: _upper ? TextCapitalization.characters : TextCapitalization.none,
      inputFormatters: [
        if (t == 'number') FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]')),
        if (_upper) TextInputFormatter.withFunction((o, n) => n.copyWith(text: n.text.toUpperCase())),
      ],
      textInputAction: multi ? TextInputAction.newline : TextInputAction.next,
      onSubmitted: (_) => widget.onEnter != null ? widget.onEnter!() : entryEnter(),
      style: widget.inputStyle ?? ts(color: widget.dis ? C.mu : C.tx),
      onChanged: (val) {
        var v = val;
        if (!_excluded) {
          final cap = capitalizeWords(v);
          if (cap != v) {
            final sel = ctl.selection;
            ctl.value = TextEditingValue(text: cap, selection: sel);
            v = cap;
          }
        }
        widget.c(v);
      },
      decoration: inputDeco(
        ph: widget.ph,
        err: err,
        good: good,
        dis: widget.dis,
        suffix: t == 'password'
            ? MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: () => setState(() => showPw = !showPw),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Ic(showPw ? 'EyeOff' : 'Eye', size: 15, color: C.mu),
                  ),
                ),
              )
            : micBtn(
                _spoken,
                prompt: widget.l,
                dis: widget.dis,
                fit: (x) => voiceText(x, label: widget.l, type: widget.t),
              ),
      ).copyWith(constraints: multi ? null : BoxConstraints.tightFor(height: widget.height ?? Z.hIn)), // round 40: same height everywhere
    );
    final box0 = multi ? field : SizedBox(height: widget.height ?? Z.hIn, child: stdDensity(context, field));
    final box = widget.wheel && t == 'number' && !widget.dis ? Listener(onPointerSignal: _onWheel, child: box0) : box0;
    if (widget.dl != null && widget.dl!.isNotEmpty) {
      return RawAutocomplete<String>(
        textEditingController: ctl,
        focusNode: focus,
        optionsBuilder: (v) => widget.dl!.where((x) => x.toLowerCase().contains(v.text.toLowerCase()) && x != v.text),
        onSelected: (x) => widget.c(x),
        fieldViewBuilder: (_, __, ___, ____) => box,
        optionsViewBuilder: (ctx, onSel, list) => Align(
          alignment: Alignment.topLeft,
          child: Material(
            color: Colors.transparent,
            child: Container(
              constraints: const BoxConstraints(maxHeight: 220, maxWidth: 320),
              decoration: BoxDecoration(
                color: C.card,
                border: Border.all(color: C.bd),
                borderRadius: BorderRadius.circular(10),
                boxShadow: C.shPop,
              ),
              child: ListView(
                padding: const EdgeInsets.all(4),
                shrinkWrap: true,
                children: [
                  for (final x in list)
                    Hover(
                      onTap: () => onSel(x),
                      builder: (h) => Container(
                        color: h ? C.acSoft : null,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        child: Text(x, style: ts()),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return box;
  }
}

/// round 9: the mic button inside an input. Tap → speak → [onText] gets what was heard.
/// round 13: on Windows / Linux too, through the app's own "Speak now" box.
Widget? micBtn(
  void Function(String said) onText, {
  String? prompt,
  bool dis = false,
  double size = 16,
  String Function(String said)? fit,
  /// round 107: Tab stops on it on the desktop app too (the AI Assistant: input → microphone → Send)
  bool tabStop = false,
}) {
  if (!Voice.available || dis) return null;
  return Tooltip(
    message: 'Speak to type',
    child: FocusRing(
      radius: 16,
      key: tabStop ? const ValueKey('micTabStop') : null,
      // round 102: on the desktop app Tab / Enter skip the microphone (a click still works)
      canFocus: !desktopApp || tabStop,
      onTap: () async {
        try {
          Voice.lastAlternatives = const [];
          var said = Voice.isDesktop ? await listenDesktop(prompt: prompt) : await Voice.listen(prompt: prompt);
          // round 14: of the phone's guesses, use the first that suits this field
          if (said != null && fit != null && Voice.lastAlternatives.length > 1)
            said = Voice.best(Voice.lastAlternatives, fit);
          if (said != null) onText(said);
        } on VoiceError catch (e) {
          notify(e.message);
        }
      },
      child: Padding(
        padding: const EdgeInsets.all(7),
        child: Ic('Mic', size: size, color: C.acTx),
      ),
    ),
  );
}

/// round 107: a round clickable thing that shows a ring while it has the keyboard focus (Tab), so the user sees where
/// Enter / Space will act. The hand cursor over it (round 106).
class FocusRing extends StatefulWidget {
  final VoidCallback? onTap;
  final Widget child;
  final double radius;
  final bool canFocus;
  const FocusRing({super.key, required this.onTap, required this.child, this.radius = 20, this.canFocus = true});
  @override
  State<FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<FocusRing> {
  bool on = false;
  @override
  Widget build(BuildContext context) => InkWell(
    mouseCursor: kClick,
    borderRadius: BorderRadius.circular(widget.radius),
    canRequestFocus: widget.canFocus,
    focusColor: Colors.transparent,
    onFocusChange: (f) => setState(() => on = f),
    onTap: widget.onTap,
    child: DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.radius),
        border: on ? Border.all(color: C.ac, width: 2) : null,
      ),
      child: widget.child,
    ),
  );
}

/// round 40: inputs keep the standard density on desktop too. Flutter makes text boxes 8 px lower on Windows / Linux
/// / Mac ("compact" density), so the search bar and dropdowns were lower than the date boxes and square buttons.
Widget stdDensity(BuildContext context, Widget child) => Theme(data: Theme.of(context).copyWith(visualDensity: VisualDensity.standard), child: child);

/// round 40: the top / bottom padding of a one-line input so that its border is Z.hIn high
double inputPadV() => ((Z.hIn - Z.fs * 1.21 - 2) / 2).clamp(4, 20).toDouble();

InputDecoration inputDeco({
  String? ph,
  bool err = false,
  bool good = false,
  bool dis = false,
  Widget? suffix,
  Widget? prefix,
}) {
  OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(8),
    borderSide: BorderSide(color: c, width: w),
  );
  return InputDecoration(
    isDense: true,
    hintText: ph,
    counterText: '',
    hintStyle: ts(color: C.ph),
    filled: true,
    fillColor: dis ? C.mutedBg : C.card,
    // round 40: the padding makes a one-line box exactly Z.hIn high (the same as the search bar, the date box and the
    // square buttons); it used to hug the text and looked smaller on phones
    contentPadding: EdgeInsets.symmetric(horizontal: 11, vertical: inputPadV()),
    enabledBorder: b(
      err
          ? C.bad
          : good
          ? C.okBd
          : C.bdIn,
    ),
    disabledBorder: b(C.bdIn),
    focusedBorder: b(err ? C.bad : C.ac, 1.5),
    border: b(C.bdIn),
    suffixIcon: suffix == null ? null : Center(widthFactor: 1, heightFactor: 1, child: suffix),
    suffixIconConstraints: const BoxConstraints(minWidth: 30, minHeight: 28),
    prefixIcon: prefix == null ? null : Center(widthFactor: 1, heightFactor: 1, child: prefix),
    prefixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 28),
  );
}

/// date input (yyyy-mm-dd) with a calendar picker
/// round 102 (desktop entry forms): the box takes the cursor; type the date (5, 5/3, 5/3/26, 05032026) and press
/// Enter, ↑ / ↓ change it by a day, F4 / Alt + ↓ / Space open the calendar
/// round 149 (desktop app): a calendar that works from the keyboard. Returns null (Esc / closed), (date, false) when a
/// date was taken (Enter / click), or (null, true) for Tab (go on without changing the date).
Future<(String?, bool)?> showKeyCalendar(BuildContext context, {String v = '', String? min, String? max}) => showDialog<(String?, bool)>(
      context: context,
      barrierColor: Colors.black26,
      builder: (ctx) => Dialog(
        backgroundColor: C.card,
        insetPadding: const EdgeInsets.all(24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: KeyCalendar(v: v, min: min, max: max),
      ),
    );

class KeyCalendar extends StatefulWidget {
  final String v;
  final String? min, max;
  const KeyCalendar({super.key, this.v = '', this.min, this.max});
  @override
  State<KeyCalendar> createState() => _KeyCalendarState();
}

class _KeyCalendarState extends State<KeyCalendar> {
  late DateTime d = _fit(DateTime.tryParse(widget.v) ?? DateTime.parse(today()));
  final focus = FocusNode(debugLabel: 'calendar');
  DateTime? get _min => DateTime.tryParse(widget.min ?? '');
  DateTime? get _max => DateTime.tryParse(widget.max ?? '');

  DateTime _fit(DateTime x) {
    final a = _min, b = _max;
    if (a != null && x.isBefore(a)) return a;
    if (b != null && x.isAfter(b)) return b;
    return x;
  }

  bool _ok(DateTime x) => (_min == null || !x.isBefore(_min!)) && (_max == null || !x.isAfter(_max!));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? focus.requestFocus() : null);
  }

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  void _move(DateTime x) => setState(() => d = _fit(x));
  DateTime _month(int by) {
    final m = DateTime(d.year, d.month + by, 1);
    final last = DateTime(m.year, m.month + 1, 0).day;
    return DateTime(m.year, m.month, d.day > last ? last : d.day);
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final hw = HardwareKeyboard.instance;
    if (k == LogicalKeyboardKey.arrowLeft) _move(d.subtract(const Duration(days: 1)));
    else if (k == LogicalKeyboardKey.arrowRight) _move(d.add(const Duration(days: 1)));
    else if (k == LogicalKeyboardKey.arrowUp) _move(d.subtract(const Duration(days: 7)));
    else if (k == LogicalKeyboardKey.arrowDown) _move(d.add(const Duration(days: 7)));
    else if (k == LogicalKeyboardKey.pageUp) _move(_month(-1));
    else if (k == LogicalKeyboardKey.pageDown) _move(_month(1));
    else if (k == LogicalKeyboardKey.home) _move(DateTime(d.year, d.month, 1));
    else if (k == LogicalKeyboardKey.end) _move(DateTime(d.year, d.month + 1, 0));
    else if (k == LogicalKeyboardKey.keyT && !hw.isControlPressed && !hw.isAltPressed) _move(DateTime.parse(today()));
    else if (e is KeyDownEvent && (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter || k == LogicalKeyboardKey.space)) {
      Navigator.of(context).pop((ymd(d), false));
    } else if (e is KeyDownEvent && k == LogicalKeyboardKey.tab) {
      Navigator.of(context).pop((null, true));
    } else if (e is KeyDownEvent && k == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    const names = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
    final first = DateTime(d.year, d.month, 1);
    final lead = first.weekday - 1; // Monday first
    final days = DateTime(d.year, d.month + 1, 0).day;
    final now = DateTime.parse(today());
    Widget cell(int day) {
      final x = DateTime(d.year, d.month, day), on = day == d.day, ok = _ok(x);
      final isToday = x == now;
      return GestureDetector(
        onTap: ok ? () => Navigator.of(context).pop((ymd(x), false)) : null,
        child: MouseRegion(
          cursor: ok ? SystemMouseCursors.click : SystemMouseCursors.basic,
          child: Container(
            key: on ? const ValueKey('calOn') : null,
            margin: const EdgeInsets.all(2),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? C.ac : null,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: on ? C.ac : (isToday ? C.acIc : Colors.transparent), width: 1.5),
            ),
            child: Text('$day', style: ts(size: 13, w: on ? FontWeight.w700 : FontWeight.w500, color: on ? Colors.white : (ok ? C.tx : C.ph))),
          ),
        ),
      );
    }

    return Focus(
      focusNode: focus,
      onKeyEvent: _key,
      child: SizedBox(
        width: 320,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              IconBtn('ChevronLeft', tip: 'Previous month (Page Up)', box: 30, onTap: () => _move(_month(-1))),
              Expanded(child: Text('${names[d.month - 1]} ${d.year}', textAlign: TextAlign.center, style: ts(w: FontWeight.w700))),
              IconBtn('ChevronRight', tip: 'Next month (Page Down)', box: 30, onTap: () => _move(_month(1))),
            ]),
            const SizedBox(height: 8),
            Row(children: [for (final w in const ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su']) Expanded(child: Text(w, textAlign: TextAlign.center, style: ts(size: 11.5, color: C.mu, w: FontWeight.w600)))]),
            const SizedBox(height: 4),
            for (var row = 0; row * 7 < lead + days; row++)
              SizedBox(
                height: 36,
                child: Row(children: [
                  for (var c = 0; c < 7; c++)
                    Expanded(
                      child: () {
                        final day = row * 7 + c - lead + 1;
                        return day < 1 || day > days ? const SizedBox() : cell(day);
                      }(),
                    ),
                ]),
              ),
            const SizedBox(height: 8),
            Text('← → ↑ ↓ day · Page Up / Down month · T today · Enter pick · Tab next · Esc close', textAlign: TextAlign.center, style: ts(size: 11, color: C.mu)),
          ]),
        ),
      ),
    );
  }
}

class DateBox extends StatefulWidget {
  final String v;
  final void Function(String) c;
  final bool dis, err;
  final String? min, max;
  final double? width;
  /// round 66: a slightly smaller box (the Dashboard's From / To on the desktop app)
  final bool compact;
  /// round 82: shows a small × that empties an optional date
  final bool clearable;
  /// round 146 (desktop app): the keyboard goes onto this box when it appears (a Custom period was just picked)
  final bool autoFocus;
  /// round 148: Enter (after the typed date is taken) runs this instead of going to the next box (the filter's Apply)
  final VoidCallback? onEnter;
  /// round 149 (desktop app): the calendar opens by itself when the keyboard comes onto the box (the filter's dates)
  final bool openOnFocus;
  /// round 149: Tab on the box or in its calendar runs this (the filter: the keyboard onto Reset)
  final VoidCallback? onTab;
  /// round 150 (desktop app): each time this number goes up the box takes the keyboard and opens its calendar (the
  /// page's filter key)
  final int openNow;
  const DateBox({
    super.key,
    required this.v,
    required this.c,
    this.dis = false,
    this.err = false,
    this.min,
    this.max,
    this.width,
    this.compact = false,
    this.clearable = false,
    this.autoFocus = false,
    this.onEnter,
    this.openOnFocus = false,
    this.onTab,
    this.openNow = 0,
  });
  @override
  State<DateBox> createState() => _DateBoxState();
}

class _DateBoxState extends State<DateBox> with EntryNode<DateBox> {
  final focus = FocusNode();
  @override
  FocusNode get entryFocus => focus;
  String typed = '';

  @override
  void initState() {
    super.initState();
    focus.addListener(() {
      if (!focus.hasFocus && typed.isNotEmpty) _commit();
      if (mounted) setState(() {});
      // round 149: the filter's date box opens its calendar when the keyboard comes onto it
      if (focus.hasFocus && widget.openOnFocus && desktopApp && !_noAuto && !_calOpen) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && focus.hasFocus && !_calOpen) openCalendar();
        });
      }
      if (!focus.hasFocus) _noAuto = false;
    });
    if (widget.autoFocus && desktopApp && !widget.dis) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && focus.canRequestFocus) focus.requestFocus();
      });
    }
    if (widget.openNow > 0) _openNow();
  }

  /// round 150: the page's filter key – onto this box with its calendar open
  void _openNow() {
    if (!desktopApp || widget.dis) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (focus.canRequestFocus) focus.requestFocus();
      openCalendar();
    });
  }

  @override
  void didUpdateWidget(DateBox old) {
    super.didUpdateWidget(old);
    if (widget.openNow > old.openNow) _openNow();
  }

  /// round 146 (desktop app): the box takes the keyboard everywhere (Tab reaches it, the date can be typed), not only
  /// in an entry form
  bool get _keys => (entry != null || desktopApp) && !widget.dis;

  @override
  void dispose() {
    focus.dispose();
    super.dispose();
  }

  String _show(String d) => RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(d)
      ? '${d.substring(8, 10)}/${d.substring(5, 7)}/${d.substring(0, 4)}'
      : 'dd/mm/yyyy';

  bool _inRange(String d) =>
      (widget.min == null || widget.min!.isEmpty || d.compareTo(widget.min!) >= 0) &&
      (widget.max == null || widget.max!.isEmpty || d.compareTo(widget.max!) <= 0);

  /// the typed date → the value; false when it is not a date or outside the allowed range
  bool _commit() {
    final t = typed;
    typed = '';
    if (t.trim().isEmpty) return true;
    final d = typedDate(t);
    if (d == null) {
      notify('“$t” is not a date. Type it like 5, 5/3 or 05/03/2026.');
      return false;
    }
    if (!_inRange(d)) {
      notify('${_show(d)} is outside the allowed dates.');
      return false;
    }
    widget.c(d);
    return true;
  }

  bool _noAuto = false, _calOpen = false;

  /// round 149 (desktop app): the keyboard calendar – ← → ↑ ↓ a day / a week, Page Up / Down a month, Enter takes the
  /// date (then Enter's action: the next box, or the filter's Apply), Tab goes on (the filter's Reset), Esc closes
  Future<void> openCalendar() async {
    if (widget.dis || _calOpen || !mounted) return;
    if (!desktopApp) return _pick();
    _calOpen = true;
    final r = await showKeyCalendar(context, v: widget.v, min: widget.min, max: widget.max);
    _calOpen = false;
    if (!mounted) return;
    if (r != null && r.$1 != null) widget.c(r.$1!);
    _noAuto = true; // back on the box: the calendar does not open again by itself
    if (focus.canRequestFocus) focus.requestFocus();
    setState(() {});
    if (r == null) return; // Esc
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (r.$2) {
        // Tab
        if (widget.onTab != null) {
          widget.onTab!();
        } else {
          FocusScope.of(context).nextFocus();
        }
      } else if (r.$1 != null) {
        if (widget.onEnter != null) {
          widget.onEnter!();
        } else {
          entryEnter();
        }
      }
    });
  }

  Future<void> _pick() async {
    if (desktopApp && !_calOpen) return openCalendar();
    final first = DateTime.tryParse(widget.min ?? '') ?? DateTime(2000), last = DateTime.tryParse(widget.max ?? '') ?? DateTime(2100);
    var init = DateTime.tryParse(widget.v) ?? DateTime.parse(today());
    if (init.isBefore(first)) init = first;
    if (init.isAfter(last)) init = last;
    final r = await showDatePicker(
      context: context,
      initialDate: init,
      firstDate: first.isAfter(last) ? last : first,
      lastDate: last,
      builder: (ctx, child) => Theme(data: buildTheme(), child: child!),
    );
    if (r != null) widget.c(ymd(r));
    if (_keys && mounted) focus.requestFocus();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isMetaPressed) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      if (hw.isShiftPressed) return KeyEventResult.ignored;
      if (!_commit()) {
        setState(() {});
        return KeyEventResult.handled;
      }
      setState(() {});
      if (widget.onEnter != null) {
        // the new date reaches the form first (a frame later), then Enter's action
        WidgetsBinding.instance.addPostFrameCallback((_) => widget.onEnter!());
        return KeyEventResult.handled;
      }
      entryEnter();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.f4 || k == LogicalKeyboardKey.space || (hw.isAltPressed && k == LogicalKeyboardKey.arrowDown)) {
      _pick();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.tab && !hw.isShiftPressed && widget.onTab != null) {
      if (typed.isNotEmpty && !_commit()) {
        setState(() {});
        return KeyEventResult.handled;
      }
      widget.onTab!();
      return KeyEventResult.handled;
    }
    // round 149: ↑ / ↓ change the day only inside an entry form – on a page (the Dashboard's / a list's period) they move
    // on to the card or entry above / below, so the keyboard never gets stuck on a date box
    if ((k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) && typed.isEmpty && entry != null) {
      final d = DateTime.tryParse(widget.v) ?? DateTime.parse(today());
      final n = ymd(d.add(Duration(days: k == LogicalKeyboardKey.arrowUp ? 1 : -1)));
      if (_inRange(n)) widget.c(n);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.backspace) {
      if (typed.isNotEmpty) {
        setState(() => typed = typed.substring(0, typed.length - 1));
      } else if (widget.clearable && widget.v.isNotEmpty) {
        widget.c('');
      } else {
        return KeyEventResult.ignored; // round 103: the entry form goes back to the input before (Tally)
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape && typed.isNotEmpty) {
      setState(() => typed = '');
      return KeyEventResult.handled;
    }
    final ch = e.character;
    if (ch != null && RegExp(r'^[0-9/\-.]$').hasMatch(ch) && typed.length < 10) {
      setState(() => typed += ch);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final keys = _keys;
    final on = keys && focus.hasFocus;
    final box = Hover(
      onTap: widget.dis
          ? null
          : () {
              _noAuto = true; // round 149: the click opens the calendar itself
              if (keys) focus.requestFocus();
              _pick();
            },
      builder: (h) => Container(
        width: widget.width,
        height: widget.compact ? Z.hIn - 4 : Z.hIn,
        padding: widget.compact ? const EdgeInsets.only(left: 8, right: 6) : const EdgeInsets.only(left: 10, right: 8),
        decoration: BoxDecoration(
          color: widget.dis ? C.mutedBg : C.card,
          border: on
              ? Border.all(color: C.ac, width: 1.5)
              : Border.all(color: widget.err ? C.bad : (h ? C.bdInH : C.bdIn)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: widget.width == null ? MainAxisSize.max : MainAxisSize.min,
          children: [
            Expanded(
              child: Text(
                on && typed.isNotEmpty ? '$typed▏' : _show(widget.v),
                style: ts(size: widget.compact ? Z.fsXs : Z.fsSm, color: widget.v.isEmpty && typed.isEmpty ? C.ph : C.tx),
                maxLines: 1,
                overflow: TextOverflow.clip,
                softWrap: false,
              ),
            ),
            if (widget.clearable && !widget.dis && widget.v.isNotEmpty) ...[
              GestureDetector(onTap: () => widget.c(''), child: Ic('X', size: widget.compact ? 12 : 14, color: C.tx2)),
              const SizedBox(width: 6),
            ],
            SizedBox(width: widget.compact ? 4 : 6),
            Ic('Calendar', size: widget.compact ? 12 : 14, color: C.tx2),
          ],
        ),
      ),
    );
    if (!keys) return box;
    return Tooltip(
      message: on ? 'Type the date (5, 5/3, 05/03/2026) · F4 or Space: calendar' : '',
      waitDuration: const Duration(milliseconds: 600),
      child: Focus(focusNode: focus, onKeyEvent: _key, child: box),
    );
  }
}

// ───────── Combo: one searchable dropdown used everywhere ─────────
typedef RemoteFetch = Future<dynamic> Function(String q, int page);
final Map<String, RemoteFetch> remoteSources = {}; // filled by the app (products / customers / suppliers / parties)

class Combo extends StatefulWidget {
  final String v;
  final void Function(String) c;
  final List<dynamic> o;
  final bool ns, dis, err, openOnFocus, autoFocus;
  final String ph, blank;
  final double? minWidth, width;
  final String? remote;
  final void Function()? onNew;

  /// round 18: a taller box (e.g. 40, to match the square buttons of a phone search row)
  final double? height;

  /// round 30: the open list may be taller than the usual 280
  final double listH;
  /// round 141 (desktop entry form): the cursor starts here when the form opens (the Party ledger of a Challan)
  final bool first;
  const Combo({
    super.key,
    required this.v,
    required this.c,
    required this.o,
    this.ns = false,
    this.dis = false,
    this.err = false,
    this.ph = 'Select',
    this.blank = 'Select',
    this.minWidth,
    this.width,
    this.remote,
    this.onNew,
    this.openOnFocus = false,
    this.autoFocus = false,
    this.height,
    this.listH = 280,
    this.first = false,
  });
  @override
  State<Combo> createState() => _ComboState();
}

class _ComboState extends State<Combo> with EntryNode<Combo> {
  @override
  FocusNode get entryFocus => focus;
  @override
  bool get entryFirst => widget.first;
  final link = LayerLink();
  final ctl = OverlayPortalController();
  final q = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();
  int hi = 0, lim = 10;
  bool up = false;
  double maxH = 280, dx = 0; // round 11: list height and side shift so the open list always fits in the window
  // remote
  List<Opt> remRows = [];
  int remPage = 0, remTotal = 0, remKey = 0;
  bool remBusy = false, remErr = false;
  Timer? deb;

  // round 11 (speed): the option list is converted once per list given, not on every read (1,700 products made each
  // remote row and each key press convert the whole list again)
  List<dynamic>? _oSrc;
  bool? _oNs;
  String? _oBlank;
  List<Opt> _all = const [];
  Map<String, Opt> _byId = const {};
  List<Opt> get all {
    if (!identical(_oSrc, widget.o) || _oNs != widget.ns || _oBlank != widget.blank) {
      _oSrc = widget.o;
      _oNs = widget.ns;
      _oBlank = widget.blank;
      _all = [
        if (!widget.ns) ['', widget.blank, ''],
        ...opts(widget.o),
      ];
      _byId = {};
      for (final x in _all) {
        _byId.putIfAbsent(x[0], () => x);
      }
    }
    return _all;
  }

  Opt? get cur {
    all;
    return _byId[widget.v];
  }

  List<Opt> get list {
    if (widget.remote != null) {
      final pinned = all.where((x) => x[0].startsWith('__') || (x[0] == '' && q.text.isEmpty)).toList();
      return [...pinned, ...remRows];
    }
    // round 14: smarter search – extra spaces ignored, related options when nothing matches exactly
    if (searchWords(q.text).isEmpty) return all;
    return smartFilter(all.where((x) => x[0] != ''), q.text, (Opt x) => '${x[1]} ${x[2]}');
  }

  @override
  void initState() {
    super.initState();
    focus.addListener(() {
      if (!focus.hasFocus) {
        Future.delayed(const Duration(milliseconds: 160), () {
          if (mounted && !focus.hasFocus) _close();
        });
      } else if (widget.openOnFocus || (entry != null && !isPhone(context))) {
        // round 102: in a desktop entry form the list opens as soon as the cursor comes in (keyboard work)
        if (!ctl.isShowing) _show();
      }
    });
    scroll.addListener(() {
      if (scroll.position.pixels > scroll.position.maxScrollExtent - 30) {
        if (widget.remote != null) {
          _more();
        } else if (lim < list.length) {
          setState(() => lim += 10);
        }
      }
    });
  }

  @override
  void dispose() {
    deb?.cancel();
    q.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  Opt _toOpt(M r) {
    all;
    final byId = _byId;
    return byId[str(r['id'])] ??
        [
          str(r['id']),
          str(r['name']),
          [r['code'], r['mobile'], r['unit']].where((x) => truthy(x)).map(str).join(' · '),
        ];
  }

  void _fetch(int page) {
    final src = remoteSources[widget.remote];
    if (src == null) return;
    final k = ++remKey;
    setState(() => remBusy = true);
    src(q.text, page)
        .then((d) {
          if (k != remKey || !mounted) return;
          final rows = (d is Map ? maps(d['rows']) : maps(d)).map(_toOpt).toList();
          final tot = d is Map && d['total'] != null ? n0(d['total']).toInt() : rows.length;
          setState(() {
            remRows = page == 1 ? rows : [...remRows, ...rows];
            remPage = page;
            remTotal = tot;
            remBusy = false;
            remErr = false;
          });
          // small pages: when the rows do not fill the list yet, ask for the next page straight away
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && ctl.isShowing && scroll.hasClients && scroll.position.maxScrollExtent <= 0) _more();
          });
        })
        .catchError((_) {
          if (k == remKey && mounted)
            setState(() {
              remBusy = false;
              remErr = true;
            });
        });
  }

  void _more() {
    if (widget.remote != null && !remBusy && remRows.length < remTotal) _fetch(remPage + 1);
  }

  void _show() {
    if (widget.dis) return;
    if (isPhone(context)) {
      _sheet();
      return;
    }
    final box = context.findRenderObject() as RenderBox?;
    if (box != null) {
      final pos = box.localToGlobal(Offset.zero);
      final scr = MediaQuery.of(context).size;
      final below = scr.height - pos.dy - box.size.height - MediaQuery.of(context).viewInsets.bottom - 12;
      final above = pos.dy - 12;
      // round 11: open upwards when the room below is smaller than the list and there is more room above; the list
      // height is cut to the room it has, so it is never clipped by the bottom (or top) of the window
      up = below < 280 && above > below;
      maxH = math.max(120.0, math.min(widget.listH, up ? above : below));
      final rich = all.any((x) => x[2].isNotEmpty) || widget.remote != null;
      final w = math.max(box.size.width, rich ? 420.0 : 220.0).clamp(0.0, scr.width - 16);
      final over = pos.dx + w - (scr.width - 8);
      dx = over > 0 ? -over : 0;
    }
    lim = 10;
    final i = list.indexWhere((x) => x[0] == widget.v);
    hi = i < 0 ? 0 : i;
    ctl.show();
    setState(() {});
    if (widget.remote != null) _fetch(1);
  }

  bool _sheetOpen = false;

  /// phone: a full-width picker sheet with its own search box. It sits above the keyboard, so options near the
  /// bottom of a form are never hidden, and a tap always selects (no focus race with the field underneath).
  Future<void> _sheet([String q0 = '']) async {
    if (_sheetOpen) return;
    _sheetOpen = true;
    focus.unfocus();
    final x = await showModalBottomSheet<Opt>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (c) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewPaddingOf(c).bottom),
        child: _PickSheet(all: all, v: widget.v, remote: widget.remote, hasNew: widget.onNew != null, q0: q0),
      ),
    );
    _sheetOpen = false;
    if (!mounted || x == null) return;
    _pick(x);
  }

  void _close() {
    if (ctl.isShowing) ctl.hide();
    if (q.text.isNotEmpty) q.clear();
    if (mounted) setState(() {});
  }

  void _pick(Opt x) {
    if (x[0] == '__new' && widget.onNew != null) {
      _close();
      widget.onNew!();
      return;
    }
    widget.c(x[0]);
    _close();
  }

  void _move(int d) {
    if (!ctl.isShowing) {
      if (all.length <= 60 && widget.remote == null) {
        final i = all.indexWhere((x) => x[0] == widget.v);
        final n = math.max(0, math.min(all.length - 1, (i < 0 ? (d > 0 ? -1 : 0) : i) + d));
        widget.c(all[n][0]);
        return;
      }
      _show();
      return;
    }
    final l = list;
    setState(() {
      hi = math.max(0, math.min(l.length - 1, hi + d));
      if (hi >= lim - 1) lim += 10;
    });
    if (widget.remote != null && hi >= l.length - 3) _more();
  }

  KeyEventResult _key(FocusNode n, KeyEvent ev) {
    if (ev is! KeyDownEvent && ev is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = ev.logicalKey;
    // round 148 (Tally): Alt + C – create a new one (party, product …) from this box, as its "+ New"
    if (k == LogicalKeyboardKey.keyC && HardwareKeyboard.instance.isAltPressed && widget.onNew != null) {
      if (ev is KeyDownEvent) {
        if (ctl.isShowing) _close();
        widget.onNew!();
      }
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown) {
      _move(1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp) {
      _move(-1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.f4) {
      ctl.isShowing ? _close() : _show();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      final l = list;
      var picked = ctl.isShowing && hi < l.length ? l[hi] : null;
      // round 103 (desktop entry form): Enter with nothing typed never opens "+ New …" by itself – it goes on
      if (picked != null && picked[0] == '__new' && entry != null && q.text.trim().isEmpty) picked = null;
      if (picked != null) {
        _pick(picked);
      } else {
        _close();
      }
      if (picked != null && picked[0] == '__new' && widget.onNew != null) return KeyEventResult.handled; // "+ New" opened its own form
      entryEnter();
      return KeyEventResult.handled;
    }
    // round 102: Tab in an open list where something was typed takes the highlighted option, then moves on
    if (k == LogicalKeyboardKey.tab && entry != null && ctl.isShowing && q.text.trim().isNotEmpty) {
      final l = list;
      if (hi < l.length && l[hi][0] != '__new') _pick(l[hi]);
      return KeyEventResult.ignored;
    }
    if (k == LogicalKeyboardKey.escape && ctl.isShowing) {
      _close();
      return KeyEventResult.handled;
    }
    // round 103 (desktop entry form): Backspace with nothing typed closes the list and goes back to the input before
    if (k == LogicalKeyboardKey.backspace && entry != null && q.text.isEmpty) {
      if (ctl.isShowing) _close();
      return KeyEventResult.ignored;
    }
    if (k == LogicalKeyboardKey.backspace && !ctl.isShowing && !widget.ns && widget.v.isNotEmpty && q.text.isEmpty) {
      widget.c('');
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final open = ctl.isShowing;
    // an option the caller gave for '' (e.g. "All accounts") shows as the value; the automatic blank row does not
    final own = widget.v == '' ? opts(widget.o).where((x) => x[0] == '').firstOrNull : null;
    final c = own ?? cur;
    final label = c != null && (c[0] != '' || own != null) ? c[1] : '';
    return CompositedTransformTarget(
      link: link,
      child: OverlayPortal(
        controller: ctl,
        overlayChildBuilder: (_) => _overlay(),
        child: SizedBox(
          width: widget.width,
          height: widget.height ?? Z.hIn,
          child: stdDensity(context, Focus(
            onKeyEvent: _key,
            child: GestureDetector(
              onTap: () => open ? null : _show(),
              child: TextField(
                // round 61: the closed box shows the start of a long choice ("Capital – no bank change …"); it used to
                // scroll to the end and cut the first letter off
                controller: open
                    ? q
                    : TextEditingController.fromValue(
                        TextEditingValue(text: label, selection: const TextSelection.collapsed(offset: 0)),
                      ),
                focusNode: focus,
                enabled: !widget.dis,
                autofocus: widget.autoFocus,
                readOnly: !open,
                mouseCursor: open
                    ? SystemMouseCursors.text
                    : (widget.dis ? SystemMouseCursors.forbidden : SystemMouseCursors.click), // round 19
                showCursor: open,
                textAlignVertical: TextAlignVertical.center,
                // round 18: a taller box fills its height (the border is drawn around the whole box)
                expands: widget.height != null,
                maxLines: widget.height != null ? null : 1,
                onTap: () => open ? null : _show(),
                onChanged: (_) {
                  hi = 0;
                  lim = 10;
                  if (!ctl.isShowing) _show();
                  if (widget.remote != null) {
                    deb?.cancel();
                    deb = Timer(const Duration(milliseconds: 250), () => _fetch(1));
                  }
                  setState(() {});
                },
                style: ts(color: widget.dis ? C.mu : C.tx),
                decoration:
                    inputDeco(
                      ph: open ? (label.isNotEmpty ? label : 'Type to search…') : (label.isNotEmpty ? '' : widget.ph),
                      err: widget.err,
                      dis: widget.dis,
                      // round 51: no microphone in a dropdown (typing still searches the list)
                      suffix: Row(mainAxisSize: MainAxisSize.min, children: [
                        AnimatedRotation(
                          turns: open ? .5 : 0,
                          duration: const Duration(milliseconds: 150),
                          child: Ic('ChevronDown', size: 14, color: open ? C.acTx : C.mu),
                        ),
                      ]),
                    ).copyWith(
                      contentPadding: widget.height != null ? const EdgeInsets.fromLTRB(11, 0, 4, 0) : EdgeInsets.fromLTRB(11, inputPadV(), 4, inputPadV()),
                      constraints: BoxConstraints.tightFor(height: widget.height ?? Z.hIn),
                    ),
              ),
            ),
          )),
        ),
      ),
    );
  }

  Widget _overlay() {
    final l = list;
    final shown = widget.remote != null ? l : l.take(lim).toList();
    final box = context.findRenderObject() as RenderBox?;
    final w0 = box?.size.width ?? 220;
    final rich = all.any((x) => x[2].isNotEmpty) || widget.remote != null;
    final w = math.max(w0, rich ? 420.0 : 220.0).clamp(0.0, MediaQuery.of(context).size.width - 16);
    return Positioned(
      width: w,
      child: CompositedTransformFollower(
        link: link,
        showWhenUnlinked: false,
        targetAnchor: up ? Alignment.topLeft : Alignment.bottomLeft,
        followerAnchor: up ? Alignment.bottomLeft : Alignment.topLeft,
        offset: Offset(dx, up ? -2 : 2),
        child: TextFieldTapRegion(
          child: Material(
            color: Colors.transparent,
            child: Container(
              constraints: BoxConstraints(maxHeight: maxH),
              decoration: BoxDecoration(
                color: C.card,
                border: Border.all(color: C.bd),
                borderRadius: BorderRadius.circular(10),
                boxShadow: C.shPop,
              ),
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.all(4),
                shrinkWrap: true,
                children: [
                  for (var n = 0; n < shown.length; n++)
                    MouseRegion(
                      onEnter: (_) => setState(() => hi = n),
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        onTap: () => _pick(shown[n]),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(10, 7, 28, 7),
                          decoration: BoxDecoration(
                            color: n == hi ? C.acSoft : Colors.transparent,
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Stack(
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    shown[n][1],
                                    style: ts(
                                      color: shown[n][0] == '' ? C.mu : (shown[n][0] == widget.v ? C.acTx : C.tx),
                                      w: shown[n][0] == widget.v && shown[n][0] != ''
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                                  if (shown[n][2].isNotEmpty)
                                    Text(
                                      shown[n][2],
                                      style: ts(size: Z.fsXs, color: C.mu),
                                    ),
                                ],
                              ),
                              if (shown[n][0] == widget.v && shown[n][0] != '')
                                Positioned(right: -18, top: 2, child: Ic('Check', size: 13, color: C.acTx)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (widget.remote != null && remBusy && remRows.isEmpty)
                    _note('Searching…')
                  else if (l.isEmpty)
                    _note(remErr ? 'Could not load – check the connection' : 'No match for “${q.text}”'),
                  if (widget.remote != null && remTotal > remRows.length)
                    _note(remBusy ? 'Loading more…' : 'Showing ${remRows.length} of $remTotal · scroll for more')
                  else if (widget.remote == null && l.length > shown.length)
                    _note('Showing ${shown.length} of ${l.length} · scroll or type to search'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _note(String s) => Padding(
    padding: const EdgeInsets.all(8),
    child: Text(
      s,
      style: ts(size: Z.fsXs, color: C.mu),
      textAlign: TextAlign.center,
    ),
  );
}

class _PickSheet extends StatefulWidget {
  final List<Opt> all;
  final String v;
  final String? remote;
  final bool hasNew;
  final String q0; // round 43: the search text it opens with (said into the dropdown's microphone)
  const _PickSheet({required this.all, required this.v, this.remote, this.hasNew = false, this.q0 = ''});
  @override
  State<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<_PickSheet> {
  late final q = TextEditingController(text: widget.q0);
  final scroll = ScrollController();
  List<Opt> rem = [];
  int page = 0, total = 0, key = 0, lim = 40;
  bool busy = false, err = false;
  Timer? deb;

  @override
  void initState() {
    super.initState();
    if (widget.remote != null) _fetch(1);
    scroll.addListener(() {
      if (scroll.position.pixels > scroll.position.maxScrollExtent - 60) {
        if (widget.remote != null) {
          if (!busy && rem.length < total) _fetch(page + 1);
        } else if (lim < _list.length) {
          setState(() => lim += 40);
        }
      }
    });
  }

  @override
  void dispose() {
    deb?.cancel();
    q.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _fetch(int p) {
    final src = remoteSources[widget.remote];
    if (src == null) return;
    final k = ++key;
    setState(() => busy = true);
    src(q.text, p)
        .then((d) {
          if (k != key || !mounted) return;
          final byId = {for (final x in widget.all) x[0]: x};
          final rows = (d is Map ? maps(d['rows']) : maps(d))
              .map(
                (r) =>
                    byId[str(r['id'])] ??
                    <String>[
                      str(r['id']),
                      str(r['name']),
                      [r['code'], r['mobile'], r['unit']].where((x) => truthy(x)).map(str).join(' · '),
                    ],
              )
              .toList();
          setState(() {
            rem = p == 1 ? rows : [...rem, ...rows];
            page = p;
            total = d is Map && d['total'] != null ? n0(d['total']).toInt() : rows.length;
            busy = false;
            err = false;
          });
          // small pages: when the rows do not fill the sheet yet, ask for the next page straight away
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !busy && rem.length < total && scroll.hasClients && scroll.position.maxScrollExtent <= 0)
              _fetch(page + 1);
          });
        })
        .catchError((_) {
          if (k == key && mounted) {
            setState(() {
              busy = false;
              err = true;
            });
          }
        });
  }

  List<Opt> get _list {
    if (widget.remote != null) {
      final pinned = widget.all.where((x) => x[0].startsWith('__') || (x[0] == '' && q.text.isEmpty)).toList();
      return [...pinned, ...rem];
    }
    if (searchWords(q.text).isEmpty) return widget.all;
    return smartFilter(widget.all.where((x) => x[0] != ''), q.text, (Opt x) => '${x[1]} ${x[2]}');
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final l = _list;
    final shown = widget.remote != null ? l : l.take(lim).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom), // stays above the keyboard
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: (mq.size.height - mq.viewInsets.bottom) * .86),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 8),
                decoration: BoxDecoration(color: C.bd, borderRadius: BorderRadius.circular(2)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
              child: TextField(
                controller: q,
                autofocus: false,
                style: ts(size: 15),
                textInputAction: TextInputAction.search,
                onChanged: (_) {
                  lim = 40;
                  if (widget.remote != null) {
                    deb?.cancel();
                    deb = Timer(const Duration(milliseconds: 250), () => _fetch(1));
                  }
                  setState(() {});
                },
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search…',
                  hintStyle: ts(size: 15, color: C.ph),
                  prefixIcon: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Ic('Search', size: 18, color: C.mu),
                  ),
                  // round 51: no microphone in a dropdown's list; the Search box and its X stay
                  suffixIcon: q.text.isEmpty
                      ? null
                      : IconButton(
                          icon: Ic('X', color: C.mu, size: 20),
                          onPressed: () {
                            q.clear();
                            if (widget.remote != null) _fetch(1);
                            setState(() {});
                          },
                        ),
                  filled: true,
                  fillColor: C.hd,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: C.bdIn),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: C.bdIn),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: C.ac, width: 1.5),
                  ),
                ),
              ),
            ),
            Flexible(
              child: ListView.builder(
                controller: scroll,
                shrinkWrap: true,
                padding: EdgeInsets.fromLTRB(8, 0, 8, 12 + (mq.viewInsets.bottom > 0 ? 0 : mq.padding.bottom)),
                itemCount: shown.length + 1,
                itemBuilder: (_, n) {
                  if (n == shown.length) {
                    final msg = widget.remote != null && busy && rem.isEmpty
                        ? 'Searching…'
                        : l.isEmpty
                        ? (err ? 'Could not load, check the connection' : 'No match for “${q.text}”')
                        : widget.remote != null && total > rem.length
                        ? (busy ? 'Loading more…' : 'Showing ${rem.length} of $total · scroll for more')
                        : '';
                    return msg.isEmpty
                        ? const SizedBox(height: 4)
                        : Padding(
                            padding: const EdgeInsets.all(14),
                            child: Text(
                              msg,
                              textAlign: TextAlign.center,
                              style: ts(size: 13, color: C.mu),
                            ),
                          );
                  }
                  final x = shown[n], sel = x[0] == widget.v && x[0] != '';
                  return Material(
                    color: sel ? C.acSoft : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(mouseCursor: kClick, 
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => Navigator.of(context).pop(x),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          child: Row(
                            children: [
                              if (x[0] == '__new') ...[
                                Ic('PlusCircle', size: 20, color: C.acTx),
                                const SizedBox(width: 10),
                              ],
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      x[1],
                                      style: ts(
                                        size: 15,
                                        w: sel ? FontWeight.w700 : FontWeight.w500,
                                        color: x[0] == '' ? C.mu : (sel || x[0] == '__new' ? C.acTx : C.tx),
                                      ),
                                    ),
                                    if (x[2].isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(x[2], style: ts(size: 12.5, color: C.mu)),
                                      ),
                                  ],
                                ),
                              ),
                              if (sel) Ic('CheckCircle', size: 20, color: C.acTx),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// dropdown without a label (filter bars)
class Select extends StatelessWidget {
  final String v;
  final void Function(String) c;
  final List<dynamic> o;
  final String? ph, blank;
  final bool ns;
  final double width;
  final String? remote;
  final double? height;
  final double listH;
  const Select({
    super.key,
    required this.v,
    required this.c,
    required this.o,
    this.ph,
    this.blank,
    this.ns = false,
    this.width = 180,
    this.remote,
    this.height,
    this.listH = 280,
  });
  @override
  Widget build(BuildContext context) => Combo(
    v: v,
    c: c,
    o: o,
    ph: ph ?? blank ?? 'Select',
    blank: blank ?? 'Select',
    ns: ns,
    width: width,
    remote: remote,
    height: height,
    listH: listH,
  );
}

/// searchable dropdown with label (products, parties)
class Pick extends StatelessWidget {
  final String l, v;
  final void Function(String) c;
  final List<dynamic> o;
  final String? e, hint;
  final bool req, autoFocus;
  final String? remote;
  final void Function()? onNew;
  const Pick({
    super.key,
    required this.l,
    required this.v,
    required this.c,
    required this.o,
    this.e,
    this.hint,
    this.req = false,
    this.autoFocus = false,
    this.remote,
    this.onNew,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: l,
                  style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2),
                ),
                if (req)
                  TextSpan(
                    text: ' *',
                    style: ts(size: Z.fsSm, color: C.bad),
                  ),
              ],
            ),
          ),
        ),
        Combo(
          v: v,
          c: c,
          o: o,
          ph: 'Type to search…',
          ns: true,
          openOnFocus: true,
          err: e != null && e!.isNotEmpty,
          autoFocus: autoFocus,
          remote: remote,
          onNew: onNew,
        ),
        if (e != null && e!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              e!,
              style: ts(size: Z.fsXs, color: C.bad, w: FontWeight.w500),
            ),
          ),
        if ((e == null || e!.isEmpty) && hint != null && hint!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              hint!,
              style: ts(size: Z.fsXs, color: C.mu),
            ),
          ),
      ],
    ),
  );
}

/// search box with debounce (SearchIn)
class SearchIn extends StatefulWidget {
  final String v;
  final void Function(String) c;
  final String ph;
  final double maxWidth;
  final int ms;

  /// round 30: a taller box (e.g. to match a dropdown under it)
  final double? height;
  /// round 102: the cursor starts here (desktop product selection)
  final bool autoFocus;
  const SearchIn({super.key, required this.v, required this.c, this.ph = 'Search', this.maxWidth = 300, this.ms = 350, this.height, this.autoFocus = false});
  @override
  State<SearchIn> createState() => _SearchInState();
}

/// round 149 (desktop app): a letter or number typed while a list / entry (not a box) has the keyboard goes into the
/// Search box of the page or pop-up in front – no click needed. False when there is none, or the keyboard is in a
/// box, a dropdown, a date or an entry form.
bool typeToSearch(String ch) {
  if (!desktopApp) return false;
  final p = FocusManager.instance.primaryFocus;
  final pc = p?.context;
  if (pc != null && pc.mounted) {
    if (pc.widget is EditableText || pc.findAncestorStateOfType<EditableTextState>() != null) return false;
    if (focusOwnsF4() || EntryKeys.maybe(pc) != null) return false;
  }
  final route = pc != null && pc.mounted ? ModalRoute.of(pc) : null;
  for (final st in _SearchInState._on.reversed) {
    if (!st.mounted) continue;
    final r = ModalRoute.of(st.context);
    if (r != null && !r.isCurrent) continue;
    if (route != null && r != null && r != route) continue;
    final ro = st.context.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize || !st.focus.canRequestFocus) continue;
    st._typed(ch);
    return true;
  }
  return false;
}

class _SearchInState extends State<SearchIn> {
  late final ctl = TextEditingController(text: widget.v);
  final focus = FocusNode(debugLabel: 'search');
  static final _on = <_SearchInState>[];
  Timer? t;
  String last = '';
  @override
  void initState() {
    super.initState();
    last = widget.v;
    _on.add(this);
  }

  void _typed(String ch) {
    final v = ctl.text + ch;
    ctl.value = TextEditingValue(text: v, selection: TextSelection.collapsed(offset: v.length));
    focus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ctl.selection = TextSelection.collapsed(offset: ctl.text.length);
    });
    _changed(v);
  }

  void _changed(String v) {
    t?.cancel();
    t = Timer(Duration(milliseconds: widget.ms), () {
      last = v;
      widget.c(v);
    });
  }

  @override
  void didUpdateWidget(SearchIn old) {
    super.didUpdateWidget(old);
    if (widget.v != last) {
      last = widget.v;
      ctl.text = widget.v;
    }
  }

  @override
  void dispose() {
    _on.remove(this);
    t?.cancel();
    ctl.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(maxWidth: isPhone(context) ? double.infinity : widget.maxWidth),
    child: SizedBox(
      height: widget.height ?? Z.hIn,
      child: stdDensity(context, TextField(
        controller: ctl,
        focusNode: focus,
        autofocus: widget.autoFocus,
        style: ts(),
        textAlignVertical: TextAlignVertical.center,
        onChanged: _changed,
        onSubmitted: (v) {
          t?.cancel();
          last = v;
          widget.c(v);
        },
        decoration: inputDeco(
          ph: widget.ph,
          prefix: Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Ic('Search', size: 14, color: C.mu),
          ),
          // round 34: an X to clear the search shows while there is text
          suffix: ValueListenableBuilder<TextEditingValue>(
            valueListenable: ctl,
            builder: (_, tv, mic) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (tv.text.isNotEmpty)
                  IconButton(
                    key: const ValueKey('search-clear'),
                    tooltip: 'Clear search',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    onPressed: () {
                      t?.cancel();
                      ctl.clear();
                      last = '';
                      widget.c('');
                    },
                    icon: Ic('X', size: 14, color: C.mu),
                  ),
                ?mic,
              ],
            ),
            // round 43: the microphone is back in every search box – speak, and the search runs at once
            child: micBtn((said) {
              final v = said.trim();
              t?.cancel();
              ctl.value = TextEditingValue(text: v, selection: TextSelection.collapsed(offset: v.length));
              last = v;
              widget.c(v);
            }, prompt: widget.ph, size: 15),
          ),
        ).copyWith(constraints: BoxConstraints.tightFor(height: widget.height ?? Z.hIn)), // round 40: as high as the buttons
      )),
    ),
  );
}

// ───────── modal & full-page form ─────────
/// round 22: [foot] = a bar fixed at the bottom (it stays in view while the content scrolls), e.g. Cancel / Add
/// round 164: true while the Back arrow in a page's header is closing it (see StepBack in pages/common.dart)
bool headerLeaving = false;

Future<R?> openModal<R>(
  Widget Function(BuildContext ctx) build, {
  String? title,
  bool wide = false,
  bool page = false,
  double? maxWidth,
  bool barrier = true,
  Widget Function(BuildContext ctx)? foot,
  Widget Function(Widget title)? titleWrap, // round 95: e.g. the Dashboard "Filters" title opens the GST / GST + STP choice
  bool ownScroll = false, // round 165: a page whose content scrolls by itself (see ModalPage.ownScroll)
}) {
  if (page) {
    // round 21: when a pop-up (dialog / sheet) is already open on top, the new page opens above it, not inside the
    // shell behind it (Ledger / PDF / Share from the Debtors and Creditors pop-ups)
    final overPopup = navKey.currentState?.canPop() ?? false;
    final inShell = !overPopup && shellNavKey.currentState != null && MediaQuery.sizeOf(rootCtx).width > 900;
    return (inShell ? shellNavKey.currentState! : Navigator.of(rootCtx)).push<R>(
      PageRouteBuilder(
        opaque: true,
        pageBuilder: (ctx, _, __) => ModalPage(
          title: title ?? '',
          wide: wide,
          maxWidth: maxWidth,
          foot: foot == null ? null : Builder(builder: foot),
          ownScroll: ownScroll,
          child: Builder(builder: build),
        ),
        transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
        transitionDuration: const Duration(milliseconds: 150),
      ),
    );
  }
  if (MediaQuery.sizeOf(rootCtx).width < 700) {
    // phone: pop-ups slide up from the bottom as a sheet
    return showModalBottomSheet<R>(
      context: rootCtx,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: barrier,
      enableDrag: barrier,
      showDragHandle: true,
      backgroundColor: C.card,
      barrierColor: C.overlay,
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(rootCtx).height * .92),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      // the sheet stays above the keyboard and above the phone's own navigation bar (back / home buttons)
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          bottom: math.max(MediaQuery.viewInsetsOf(ctx).bottom, MediaQuery.viewPaddingOf(ctx).bottom),
        ),
        child: ModalSheet(
          title: title,
          titleWrap: titleWrap,
          foot: foot == null ? null : Builder(builder: foot),
          child: Builder(builder: build),
        ),
      ),
    );
  }
  return showDialog<R>(
    context: rootCtx,
    barrierColor: C.overlay,
    barrierDismissible: barrier,
    builder: (ctx) => ModalBox(
      title: title,
      titleWrap: titleWrap,
      wide: wide,
      maxWidth: maxWidth,
      foot: foot == null ? null : Builder(builder: foot),
      child: Builder(builder: build),
    ),
  );
}

/// phone bottom-sheet body for openModal
class ModalSheet extends StatelessWidget {
  final String? title;
  final Widget child;
  final Widget? foot;
  final Widget Function(Widget title)? titleWrap;
  const ModalSheet({super.key, this.title, required this.child, this.foot, this.titleWrap});
  @override
  Widget build(BuildContext context) => FootHost(build: (_, bar) => FormScope(
    id: context,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: (titleWrap ?? (w) => w)(Text(
                    title!,
                    style: ts(size: 17, w: FontWeight.w700),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  )),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Ic('X', size: 22, color: C.mu),
                ),
              ],
            ),
          ),
        Flexible(
          child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 20), child: child),
        ),
        if (foot != null) _FootBar(safe: false, child: foot!),
        bar,
      ],
    ),
  ));
}

void closeModal<R>(BuildContext ctx, [R? result]) => Navigator.of(ctx).pop(result);

class ModalBox extends StatelessWidget {
  final String? title;
  final bool wide;
  final double? maxWidth;
  final Widget child;
  final Widget? foot;
  final Widget Function(Widget title)? titleWrap;
  const ModalBox({super.key, this.title, this.wide = false, this.maxWidth, required this.child, this.foot, this.titleWrap});
  @override
  Widget build(BuildContext context) {
    final ic = iconFor(title ?? '')[0];
    return Dialog(
      backgroundColor: C.card,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: C.bd),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth ?? (wide ? 880 : 520)),
        child: ModalKeys(child: FootHost(build: (_, bar) => Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          child: FormScope(
            id: context,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (title != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(8)),
                          alignment: Alignment.center,
                          child: Ic(ic, size: 14, color: C.acIc),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: (titleWrap ?? (w) => w)(Text(
                            title!,
                            style: ts(size: Z.fs + 2, w: FontWeight.w600),
                          )),
                        ),
                        Btn(null, icon: 'X', onTap: () => Navigator.of(context).pop(), tip: 'Close'),
                      ],
                    ),
                  ),
                Flexible(child: SingleChildScrollView(child: child)),
                if (foot != null) Padding(padding: const EdgeInsets.only(top: 12), child: foot!),
                Padding(padding: const EdgeInsets.only(top: 8), child: bar),
              ],
            ),
          ),
        ))),
      ),
    );
  }
}

class ModalPage extends StatelessWidget {
  final String title;
  final bool wide;
  final double? maxWidth;
  final Widget child;
  final Widget? foot;
  /// round 165: the child scrolls by itself (a list under a fixed header, e.g. the Product Ledger) – the page gives it
  /// the height that is left instead of wrapping it in a scroll
  final bool ownScroll;
  const ModalPage({super.key, required this.title, this.wide = false, this.maxWidth, required this.child, this.foot, this.ownScroll = false});
  @override
  Widget build(BuildContext context) {
    final ic = iconFor(title)[0];
    if (isPhone(context)) {
      // phone: a native full-screen page with a back arrow and the title
      return FootHost(safe: true, build: (_, bar) => Scaffold(
        backgroundColor: C.bg,
        appBar: AppBar(
          backgroundColor: C.card,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          shape: Border(bottom: BorderSide(color: C.bd)),
          leading: IconButton(
            tooltip: 'Back',
            icon: Ic('ArrowLeft', size: 22, color: C.tx),
            // round 164: the header's Back leaves the page at once (a page's own back steps are for the phone's Back /
            // Esc); a form's "keep your typing?" guard still asks
            onPressed: () {
              headerLeaving = true;
              Navigator.of(context).maybePop().whenComplete(() => headerLeaving = false);
            },
          ),
          titleSpacing: 0,
          title: Text(
            title,
            style: ts(size: 18, w: FontWeight.w700),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: FormScope(
          id: context,
          child: ownScroll
              ? Padding(padding: const EdgeInsets.fromLTRB(8, 10, 8, 0), child: child)
              : SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(8, 10, 8, foot != null ? 16 : 40 + MediaQuery.viewPaddingOf(context).bottom),
                  child: child,
                ),
        ),
        bottomNavigationBar: foot == null ? bar : _FootBar(child: foot!),
      ));
    }
    return FootHost(build: (_, bar) => Scaffold(
      backgroundColor: C.bg,
      body: FormScope(
        id: context,
        child: Stack(
          children: [
            Column(
              children: [
                Container(
                  height: 56,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    color: C.card,
                    border: Border(bottom: BorderSide(color: C.bd)),
                  ),
                  child: Row(
                    children: [
                      BackPill(onTap: () => Navigator.of(context).pop()),
                      const SizedBox(width: 12),
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(8)),
                        alignment: Alignment.center,
                        child: Ic(ic, size: 14, color: C.acIc),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          title,
                          style: ts(size: Z.fs + 2.5, w: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ownScroll
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: maxWidth ?? (wide ? 1260 : 880)),
                              child: child,
                            ),
                          ),
                        )
                      : SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: maxWidth ?? (wide ? 1260 : 880)),
                              child: child,
                            ),
                          ),
                        ),
                ),
                if (foot != null)
                  _FootBar(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: maxWidth ?? (wide ? 1260 : 880)),
                        child: foot!,
                      ),
                    ),
                  ),
                bar,
              ],
            ),
          ],
        ),
      ),
    ));
  }
}

/// round 22: the bar fixed under a page / sheet (Cancel · Add): white, a line on top, above the phone's own buttons
class _FootBar extends StatelessWidget {
  final Widget child;
  final bool safe;
  const _FootBar({required this.child, this.safe = true});
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: C.card,
      border: Border(top: BorderSide(color: C.bd)),
      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .06), blurRadius: 10, offset: const Offset(0, -2))],
    ),
    padding: EdgeInsets.fromLTRB(12, 10, 12, 10 + (safe ? MediaQuery.viewPaddingOf(context).bottom : 0)),
    child: child,
  );
}

/// the round "← Back" pill used on full-page forms and the page header
class BackPill extends StatelessWidget {
  final VoidCallback onTap;
  final String label;
  const BackPill({super.key, required this.onTap, this.label = 'Back'});
  @override
  Widget build(BuildContext context) => Hover(
    focusable: false, // round 141: Esc / Backspace go back; the keyboard starts on the page itself
    
    onTap: onTap,
    builder: (h) => Container(
      height: 32,
      padding: const EdgeInsets.fromLTRB(4, 0, 14, 0),
      decoration: BoxDecoration(
        color: Color.alphaBlend(C.ac.withValues(alpha: h ? .13 : .07), C.card),
        border: Border.all(color: C.ac.withValues(alpha: h ? .4 : .22)),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: C.card,
              shape: BoxShape.circle,
              boxShadow: const [BoxShadow(color: Color(0x1F101828), blurRadius: 2, offset: Offset(0, 1))],
            ),
            alignment: Alignment.center,
            child: Ic('ArrowLeft', size: 14, color: C.ac),
          ),
          const SizedBox(width: 8),
          Text(
            label,
            style: ts(w: FontWeight.w600, color: C.acTx),
          ),
        ],
      ),
    ),
  );
}

// ───────── confirm / prompt ─────────
Future<bool> askConfirm(
  String msg, {
  String title = 'Confirm',
  String okText = 'OK',
  String cancelText = 'Cancel',
  bool danger = true,
}) async {
  final r = await showDialog<bool>(
    context: rootCtx,
    barrierColor: C.overlay,
    builder: (ctx) => ModalBox(
      title: title,
      maxWidth: 420,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final l in msg.split('\n'))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(l, style: ts(size: 14, height: 1.5)),
                  ),
              ],
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Btn(cancelText, onTap: () => Navigator.of(ctx).pop(false)),
              const SizedBox(width: 10),
              danger
                  ? Btn.bad(okText, onTap: () => Navigator.of(ctx).pop(true))
                  : Btn.primary(okText, onTap: () => Navigator.of(ctx).pop(true)),
            ],
          ),
        ],
      ),
    ),
  );
  return r == true;
}

Future<String?> askPrompt(
  String msg, {
  String title = 'Input required',
  String placeholder = '',
  String defaultValue = '',
  String okText = 'Save',
  String cancelText = 'Cancel',
}) {
  final ctl = TextEditingController(text: defaultValue);
  return showDialog<String>(
    context: rootCtx,
    barrierColor: C.overlay,
    builder: (ctx) => ModalBox(
      title: title,
      maxWidth: 420,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 10),
            child: Text(msg, style: ts(size: 14, height: 1.5)),
          ),
          SizedBox(
            height: Z.hIn + 4,
            child: TextField(
              controller: ctl,
              autofocus: true,
              style: ts(),
              decoration: inputDeco(
                ph: placeholder,
                suffix: micBtn((said) => ctl.text = said, prompt: title),
              ),
              onSubmitted: (v) => Navigator.of(ctx).pop(v),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Btn(cancelText, onTap: () => Navigator.of(ctx).pop(null)),
              const SizedBox(width: 10),
              Btn.primary(okText, onTap: () => Navigator.of(ctx).pop(ctl.text)),
            ],
          ),
        ],
      ),
    ),
  );
}

// ───────── form layout ─────────
class FormSec extends StatelessWidget {
  final String? ic;
  final String t;
  final String? d;
  final int cols;
  final List<Widget> children;
  final Widget? action;
  final List<int>? fullRow; // child indexes that take the full row
  /// round 34: a section that opens / closes when its header is tapped ([folded] null = always open)
  final bool? folded;
  final VoidCallback? onToggle;
  const FormSec({
    super.key,
    this.ic,
    required this.t,
    this.d,
    this.cols = 3,
    required this.children,
    this.action,
    this.fullRow,
    this.folded,
    this.onToggle,
  });
  @override
  Widget build(BuildContext context) {
    final ph = isPhone(context) ? 12.0 : 16.0; // round 22: less side space on phones
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: C.card,
        border: Border.all(color: C.bdCard),
        borderRadius: BorderRadius.circular(12),
        boxShadow: C.sh,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _tapHead(Container(
            padding: EdgeInsets.fromLTRB(ph, 12, ph, 12),
            decoration: BoxDecoration(
              border: folded == true ? null : Border(bottom: BorderSide(color: C.bdCard)),
            ),
            child: Row(
              children: [
                if (ic != null) ...[
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(8)),
                    alignment: Alignment.center,
                    child: Ic(ic!, size: 15, color: C.acIc),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t,
                        style: ts(size: Z.fs + 1, w: FontWeight.w600),
                      ),
                      if (d != null)
                        Text(
                          d!,
                          style: ts(size: Z.fsXs, color: C.mu),
                        ),
                    ],
                  ),
                ),
                if (action != null) action!,
                if (folded != null) ...[
                  const SizedBox(width: 8),
                  AnimatedRotation(
                    turns: folded! ? 0 : .5,
                    duration: const Duration(milliseconds: 150),
                    child: Ic('ChevronDown', size: 18, color: C.mu),
                  ),
                ],
              ],
            ),
          )),
          if (folded != true)
            Padding(
              padding: EdgeInsets.fromLTRB(ph, 10, ph, 12),
              child: Grid(cols: cols, fullRow: fullRow, children: children),
            ),
        ],
      ),
    );
  }
}

extension on FormSec {
  Widget _tapHead(Widget head) => folded == null
      ? head
      : Material(
          type: MaterialType.transparency,
          child: InkWell(mouseCursor: kClick, borderRadius: BorderRadius.circular(12), onTap: onToggle, child: head),
        );
}

/// responsive grid of fields (fgrid c2 / c3): fewer columns on narrow screens
class Grid extends StatelessWidget {
  final int cols;
  final List<Widget> children;
  final List<int>? fullRow;
  final double gapX;
  const Grid({super.key, required this.cols, required this.children, this.fullRow, this.gapX = 14});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (ctx, cons) {
      final w = cons.maxWidth;
      final n = w < 520 ? 1 : (w < 760 ? math.min(2, cols) : cols);
      final cw = (w - gapX * (n - 1)) / n;
      // one column (phones): short inputs such as amounts, quantities, dates and codes take half the width, so two sit side by side
      bool short(Widget c) =>
          c is Fld && c.o == null && (c.t == 'number' || c.t == 'date' || (c.ml != null && c.ml! <= 12 && !c.l.toLowerCase().contains('mobile')));
      final half = (w - gapX) / 2;
      return Wrap(
        spacing: gapX,
        runSpacing: 2,
        children: [
          for (var i = 0; i < children.length; i++)
            SizedBox(
              width: (fullRow?.contains(i) ?? false) ? w : (n == 1 && w >= 300 && short(children[i]) ? half : cw),
              child: children[i],
            ),
        ],
      );
    },
  );
}

class FormFoot extends StatelessWidget {
  final Widget? note;
  final List<Widget> children;
  const FormFoot({super.key, this.note, required this.children});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 4),
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    decoration: BoxDecoration(
      color: C.card,
      border: Border.all(color: C.bdCard),
      borderRadius: BorderRadius.circular(12),
      boxShadow: C.sh,
    ),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 8,
      children: [
        note ?? const SizedBox(),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 8), children[i]],
          ],
        ),
      ],
    ),
  );
}

/// a keyboard key label
class Kbd extends StatelessWidget {
  final String k;
  const Kbd(this.k, {super.key});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
    decoration: BoxDecoration(
      color: C.hd,
      border: Border(
        top: BorderSide(color: C.bdIn),
        left: BorderSide(color: C.bdIn),
        right: BorderSide(color: C.bdIn),
        bottom: BorderSide(color: C.bdIn, width: 2),
      ),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      k,
      style: ts(size: 9.5, w: FontWeight.w600, color: C.mu, height: 1),
    ),
  );
}

/// round 66: one page of a whole-list [Tbl] on the desktop app (see [Tbl.pageRows])
class _TblPages extends StatefulWidget {
  final Tbl t;
  const _TblPages({required this.t});
  @override
  State<_TblPages> createState() => _TblPagesState();
}

class _TblPagesState extends State<_TblPages> {
  int page = 1;
  @override
  Widget build(BuildContext context) {
    final t = widget.t, n = t.rows.length, size = Pager.globalSize();
    final pages = math.max(1, (n / size).ceil());
    page = page.clamp(1, pages);
    final from = (page - 1) * size, to = math.min(n, from + size);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Tbl(
        h: t.h,
        rows: n == 0 ? t.rows : t.rows.sublist(from, to),
        foot: t.foot,
        empty: t.empty,
        loading: t.loading,
        minWidth: t.minWidth,
        maxHeight: t.maxHeight,
        numCols: t.numCols,
        onRow: t.onRow == null ? null : (i) => t.onRow!(from + i),
        phoneTable: t.phoneTable,
        cardKeys: t.cardKeys,
      ),
      if (!t.loading) Pager(page: page, pages: pages, total: n, onPage: (p) => setState(() => page = p)),
    ]);
  }
}

// ───────── pager ─────────
const PAGE_SIZES = [10, 25, 50, 100];

/// round 10: lists load the next page under the rows already shown when you scroll near the end, on phone and desktop
/// round 10: lists load more rows as you scroll (phone and, until round 64, desktop).
/// Round 65: the Windows / Linux app shows page numbers (1, 2, 3 · Previous · Next) instead; the phone keeps scrolling.
bool get scrollPaging => !deskLayout;
int getPageSize(dynamic prefs) => 0;

/// round 66: the rows one page of a list asks for – the "Show N" limit picked under any desktop list (10 by default);
/// the phone keeps its own step ([phone]) and loads more as you scroll
int listSize(int phone) => scrollPaging ? phone : Pager.globalSize();

class Pager extends StatelessWidget {
  final int page, pages, total;
  final void Function(int) onPage;
  final bool noLen;
  final int? size;
  final void Function(int)? onSize;
  const Pager({
    super.key,
    required this.page,
    required this.pages,
    required this.total,
    required this.onPage,
    this.noLen = false,
    this.size,
    this.onSize,
  });
  // app-wide "Show N" (ui.jsx setPageSize): set by main.dart
  static int Function() globalSize = () => 10;
  static void Function(int) setGlobalSize = (_) {};
  @override
  Widget build(BuildContext context) {
    if (total == 0) return const SizedBox();
    // round 10: desktop lists also load more rows as you scroll (no page buttons), like the phone
    if (scrollPaging || isPhone(context)) return MoreOnScroll(page: page, pages: pages, total: total, onPage: onPage);
    final size = this.size ?? globalSize();
    final onSize = this.onSize ?? setGlobalSize;
    final P = math.max(1, pages);
    final cur = math.max(1, math.min(P, page));
    final from = math.max(1, math.min(cur - 2, P - 4)), to = math.min(P, from + 4);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$total records · page $cur / $P',
                style: ts(size: Z.fsSm, color: C.mu),
              ),
              // round 66: every desktop list honours the limit, so "Show N" is always offered there
              if (!noLen || !scrollPaging) ...[
                const SizedBox(width: 12),
                Text(
                  'Show ',
                  style: ts(size: Z.fsSm, color: C.mu),
                ),
                SizedBox(
                  width: 74,
                  child: Combo(
                    v: str(size),
                    // round 66: a new limit starts again from page 1 (the old page number may not exist any more)
                    c: (v) {
                      final n = int.parse(v);
                      if (n == size) return;
                      onSize(n);
                      if (cur != 1) onPage(1);
                    },
                    o: PAGE_SIZES.map((n) => [str(n), str(n)]).toList(),
                    ns: true,
                  ),
                ),
              ],
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              Btn('«', onTap: cur <= 1 ? null : () => onPage(1), tip: 'First page'),
              Btn('‹ Previous', onTap: cur <= 1 ? null : () => onPage(cur - 1)),
              for (var n = from; n <= to; n++)
                n == cur ? Btn.primary('$n', onTap: () {}) : Btn('$n', onTap: () => onPage(n)),
              Btn('Next ›', onTap: cur >= P ? null : () => onPage(cur + 1)),
              Btn('»', onTap: cur >= P ? null : () => onPage(P), tip: 'Last page'),
            ],
          ),
        ],
      ),
    );
  }
}

/// phone: no page buttons. When the end of the list comes near the bottom of the screen the next page is loaded
/// and added below (the page merges the rows, see more() in pages/common.dart).
class MoreOnScroll extends StatefulWidget {
  final int page, pages, total;
  final void Function(int) onPage;
  const MoreOnScroll({required this.page, required this.pages, required this.total, required this.onPage});
  @override
  State<MoreOnScroll> createState() => _MoreOnScrollState();
}

class _MoreOnScrollState extends State<MoreOnScroll> {
  ScrollPosition? pos;
  int asked = 0;
  bool get hasMore => widget.page < widget.pages;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final p = Scrollable.maybeOf(context)?.position;
    if (p != pos) {
      pos?.removeListener(_check);
      pos = p;
      pos?.addListener(_check);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void didUpdateWidget(MoreOnScroll old) {
    super.didUpdateWidget(old);
    if (widget.page < asked) asked = 0; // the list started again (new filter)
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  void _check() {
    if (!mounted || !hasMore || asked > widget.page || tabSkel) return;
    if (!TickerMode.valuesOf(context).enabled) return; // round 162: a page kept for Back (not shown) loads nothing more
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.attached) return;
    final y = box.localToGlobal(Offset.zero).dy;
    if (y < MediaQuery.sizeOf(context).height + 400) {
      asked = widget.page + 1;
      widget.onPage(widget.page + 1);
    }
  }

  @override
  void dispose() {
    pos?.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Center(
      child: tabSkel
          ? const SizedBox(height: 16)
          : hasMore
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: C.ac)),
                const SizedBox(width: 10),
                Text('Loading more…', style: ts(size: 12.5, color: C.mu)),
              ],
            )
          : Text(
              widget.total == 1 ? '1 record' : 'All ${widget.total} records shown',
              style: ts(size: 12, color: C.mu),
            ),
    ),
  );
}

/// date-range (+ optional party) filter used on Dashboard, Reports and others.  v = {from, to, party}
/// round 5 (phone): the filter bottom sheet – presets, From / To and party, applied with one tap
/// round 6: open the phone filter sheet from any page; [extra] adds page-specific choices (bill type …) that read and write the same map
Future<void> openFilterSheet(
  M v,
  void Function(M) c, {
  List<M>? parties,
  List<Widget> Function(M f, void Function(M) set)? extra,
  M? reset,
}) => openModal(
  (ctx) => _FilterSheet(v: v, c: c, parties: parties, extra: extra, reset: reset),
  title: 'Filters',
);

class _FilterSheet extends StatefulWidget {
  final M v;
  final void Function(M) c;
  final List<M>? parties;
  final List<Widget> Function(M f, void Function(M) set)? extra;
  final M? reset;
  final VoidCallback? onReset;
  const _FilterSheet({required this.v, required this.c, this.parties, this.extra, this.reset, this.onReset});
  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late M f = {...widget.v};
  /// round 149: Tab on a date (or in its calendar) – the keyboard onto Reset (Enter resets)
  void _toReset() => ModalKeys.maybe(context)?.chooseButton('Reset');

  void _apply() {
    widget.c(f);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    Widget lbl(String t) => Padding(
      padding: const EdgeInsets.only(bottom: 6, top: 4),
      child: Text(
        t,
        style: ts(size: Z.fsXs, color: C.mu, w: FontWeight.w600),
      ),
    );
    bool on(String k) {
      final r = range(k);
      return f['from'] == r[0] && f['to'] == r[1];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        lbl('Period'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in PRESETS)
              ChoiceChip(
                mouseCursor: kClick, // round 106
                label: Text(
                  p[1],
                  style: ts(
                    size: Z.fsSm,
                    w: on(p[0]) ? FontWeight.w600 : FontWeight.w500,
                    color: on(p[0]) ? C.acTx : C.tx2,
                  ),
                ),
                selected: on(p[0]),
                showCheckmark: false,
                selectedColor: C.acSoft,
                backgroundColor: C.card,
                side: BorderSide(color: on(p[0]) ? C.ac : C.bdIn),
                onSelected: (_) {
                  final r = range(p[0]);
                  setState(() => f = {...f, 'from': r[0], 'to': r[1]});
                },
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  lbl('From'),
                  DateBox(
                    autoFocus: true, // round 148 (desktop app): F2 opens the filters with the keyboard on From
                    openOnFocus: true, // round 149: and its calendar open – Enter takes the date and goes to To
                    onTab: _toReset,
                    v: str(f['from']),
                    c: (x) => setState(() => f = {...f, 'from': x}),
                    max: truthy(f['to']) ? str(f['to']) : null,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  lbl('To'),
                  DateBox(
                    v: str(f['to']),
                    onEnter: _apply, // round 148: Enter on To applies the filter
                    openOnFocus: true, // round 149: the To calendar opens too; Enter there applies
                    onTab: _toReset,
                    c: (x) => setState(() => f = {...f, 'to': x}),
                    min: truthy(f['from']) ? str(f['from']) : null,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (widget.extra != null) ...[const SizedBox(height: 4), ...widget.extra!(f, (n) => setState(() => f = n))],
        if (widget.parties != null) ...[
          const SizedBox(height: 10),
          lbl('Party'),
          // round 34: the same party selection page as everywhere else
          PartyFilterBox(v: str(f['party']), c: (x) => setState(() => f = {...f, 'party': x})),
        ],
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Btn(
                'Reset',
                icon: 'RotateCcw',
                onTap: () {
                  final r = range('month');
                  if (widget.onReset != null) {
                    widget.onReset!();
                  } else {
                    widget.c(
                      widget.reset ?? {...widget.v, 'from': r[0], 'to': r[1], if (widget.parties != null) 'party': ''},
                    );
                  }
                  Navigator.of(context).pop();
                },
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Btn.primary(
                'Apply',
                icon: 'Check',
                onTap: _apply,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// round 95: wraps a widget so that a tap on it opens the GST / GST + STP choice (set by the shell at start-up).
/// Used only by the Dashboard filter: the "Filters" title of the phone sheet and the filter icon on the desktop bar.
/// No GST / GST + STP label is shown anywhere else.
Widget Function(Widget child, {bool beside}) bookModeMenu = (w, {beside = false}) => w;

/// round 34: the blue dot shown on a filter icon while a filter is applied
const filterDotColor = Color(0xFF2563EB);
Widget filterDot() => Container(
  key: const ValueKey('filterDot'),
  width: 9,
  height: 9,
  decoration: BoxDecoration(color: filterDotColor, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5)),
);

/// round 34: the filter icon with the blue dot while a filter is applied (desktop filter bars)
Widget filterIcon(bool active) => Tooltip(
  message: active ? 'Filters applied' : 'Filters',
  child: SizedBox(
    width: 22,
    height: 22,
    child: Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        Ic('Filter', size: 16, color: active ? filterDotColor : C.mu),
        if (active) Positioned(right: -1, top: -1, child: filterDot()),
      ],
    ),
  ),
);

/// round 34: remembers the page's first filter values as its defaults: a blue dot shows on the filter icon while the
/// filters differ from them (or [extraActive] is set, e.g. a Tax / Cash switch), and Reset goes back to them
class FilterBar extends StatefulWidget {
  final M v;
  final void Function(M) c;
  final List<M>? parties;
  final List<Widget> children;
  final bool extraActive;
  final VoidCallback? onResetExtra;
  /// the values Reset goes back to (default: the first values the bar was shown with)
  final M? defaults;
  /// round 40: a widget (e.g. All / GST / Cash) shown first; on a phone it takes the place of the period line and the
  /// period is picked from the filter icon
  final Widget? lead;
  /// round 47: the filter icon first on a phone (Filter · All / Tax / Cash · Share, or Filter · period · Share · PDF)
  final bool filterFirst;
  /// round 66 (desktop app, Dashboard): From and To kept together on ONE line, in slightly smaller boxes
  final bool compactDates;
  /// round 89 (desktop app, Dashboard): a widget at the right end of the row, after the Party box (the Search icon)
  final Widget? trail;
  /// round 95 (Dashboard): the "Filters" title (phone sheet) / the filter icon (desktop) opens the GST / GST + STP choice
  final bool modeMenu;
  const FilterBar({super.key, required this.v, required this.c, this.parties, this.children = const [], this.extraActive = false, this.onResetExtra, this.defaults, this.lead, this.filterFirst = false, this.compactDates = false, this.trail, this.modeMenu = false});
  @override
  State<FilterBar> createState() => _FilterBarState();
}

class _FilterBarState extends State<FilterBar> {
  late final M def = {for (final k in const ['from', 'to', 'party']) k: str((widget.defaults ?? widget.v)[k])};
  // round 148 (desktop app): F2 / Alt + F2 – the keyboard goes to the From date of the filter on the page (Tally's
  // "change period"); Enter → To, Enter → Reset, Enter on Reset resets
  static final _bars = <_FilterBarState>[];
  final fromKey = GlobalKey<_DateBoxState>();
  final toKey = GlobalKey<_DateBoxState>(); // round 149
  final resetNode = FocusNode(debugLabel: 'button');

  @override
  void initState() {
    super.initState();
    _bars.add(this);
  }

  @override
  void dispose() {
    _bars.remove(this);
    resetNode.dispose();
    super.dispose();
  }

  static bool focusPeriod() {
    for (final b in _bars.reversed) {
      if (!b.mounted || ModalRoute.of(b.context)?.isCurrent == false) continue;
      final d = b.fromKey.currentState;
      if (d == null || !d.mounted || !d.focus.canRequestFocus) continue;
      final ro = d.context.findRenderObject();
      if (ro is! RenderBox || !ro.attached || !ro.hasSize) continue;
      d.focus.requestFocus();
      Scrollable.ensureVisible(d.context, alignment: .1);
      d.openCalendar(); // round 149: the calendar opens at once
      return true;
    }
    return false;
  }

  bool get active => widget.extraActive || str(widget.v['from']) != def['from'] || str(widget.v['to']) != def['to'] || str(widget.v['party']) != def['party'];
  void reset() {
    widget.onResetExtra?.call();
    widget.c({...widget.v, ...def});
  }

  @override
  Widget build(BuildContext context) => _FilterBarView(v: widget.v, c: widget.c, parties: widget.parties, active: active, reset: reset, def: {...widget.v, ...def}, lead: widget.lead, filterFirst: widget.filterFirst, compactDates: widget.compactDates, trail: widget.trail, modeMenu: widget.modeMenu, fromKey: fromKey, toKey: toKey, resetNode: resetNode, children: widget.children);
}

/// round 148: true while the keyboard is on a date box or a dropdown (they keep F4 for their calendar / list)
bool focusOwnsF4() {
  final c = FocusManager.instance.primaryFocus?.context;
  if (c == null || !c.mounted) return false;
  return c.findAncestorStateOfType<_DateBoxState>() != null || c.findAncestorStateOfType<_ComboState>() != null;
}

/// round 148: F2 / Alt + F2 on a page with a period filter – see [_FilterBarState.focusPeriod]
bool focusPagePeriod() => desktopApp && (_pagePeriod() || _FilterBarState.focusPeriod() || _DeskBarState.openPeriod());

/// round 150: the period filter of a pop-up in front (the party ledger)
bool focusPopPeriod() => desktopApp && _pagePeriod();

/// round 150: pages with a period choice of their own (the party ledger's All / Till Today / Custom) – the filter key
/// picks Custom and opens the From calendar there. The page in front only.
final pagePeriodHooks = <State, VoidCallback>{};
bool _pagePeriod() {
  for (final e in pagePeriodHooks.entries.toList().reversed) {
    final st = e.key;
    if (!st.mounted) continue;
    final r = ModalRoute.of(st.context);
    if (r != null && !r.isCurrent) continue;
    e.value();
    return true;
  }
  return false;
}

class _FilterBarView extends StatelessWidget {
  final M v;
  final void Function(M) c;
  final List<M>? parties;
  final bool active;
  final VoidCallback reset;
  final M def;
  final Widget? lead;
  final bool filterFirst, compactDates;
  final Widget? trail;
  final bool modeMenu;
  final GlobalKey<_DateBoxState>? fromKey, toKey;
  final FocusNode? resetNode;
  const _FilterBarView({required this.v, required this.c, this.parties, List<Widget> children = const [], required this.active, required this.reset, required this.def, this.lead, this.filterFirst = false, this.compactDates = false, this.trail, this.modeMenu = false, this.fromKey, this.toKey, this.resetNode}) : _children = children;
  final List<Widget> _children;
  List<Widget> get children => [if (lead != null && !_phone) lead!, ..._children];
  static bool _phone = false;
  /// round 149: Enter on the From date – the keyboard onto To, its calendar open
  void _toTo() {
    final t = toKey?.currentState;
    if (t == null || !t.mounted) return;
    t.focus.requestFocus();
    t.openCalendar();
  }

  /// round 149: Tab on a date (or in its calendar) – the keyboard onto Reset when it shows, else the next control
  void _onTab() {
    final r = resetNode;
    if (r != null && r.context != null && r.canRequestFocus) {
      r.requestFocus();
    } else {
      FocusManager.instance.primaryFocus?.nextFocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    _phone = isPhone(context);
    bool on(String k) {
      final r = range(k);
      return v['from'] == r[0] && v['to'] == r[1];
    }

    final seg = Seg(
      v: PRESETS.map((p) => p[0]).firstWhere(on, orElse: () => ''),
      c: (k) {
        final r = range(k);
        c({...v, 'from': r[0], 'to': r[1]});
      },
      o: PRESETS.map((p) => [p[0], p[1]]).toList(),
    );
    if (isPhone(context)) {
      // round 5 (phone): one compact line with the period; the filter icon opens presets, dates and party in a bottom sheet
      final pk = PRESETS.map((p) => p[0]).firstWhere(on, orElse: () => '');
      final pl = pk.isEmpty ? 'Custom dates' : PRESETS.firstWhere((p) => p[0] == pk)[1];
      final dates = truthy(v['from']) || truthy(v['to'])
          ? '${truthy(v['from']) ? fmtD(v['from']) : '…'} – ${truthy(v['to']) ? fmtD(v['to']) : '…'}'
          : 'All dates';
      final pid = str(v['party']);
      final pn = pid.isEmpty || parties == null
          ? ''
          : str(parties!.where((p) => eqId(p['id'], pid)).firstOrNull?['name'] ?? '');
      final n = active ? 1 : 0;
      void open() => openModal(
        (ctx) => _FilterSheet(v: v, c: c, parties: parties, reset: def, onReset: reset),
        title: 'Filters',
        titleWrap: modeMenu ? (w) => bookModeMenu(w, beside: true) : null, // round 95: tap "Filters" → GST / GST + STP (round 99: opens beside the title)
      );
      final btns = <Widget>[];
      for (final ch in children) {
        final acts = _acts(ch);
        if (acts == null) {
          btns.add(ch);
          continue;
        }
        for (final a in acts) {
          btns.add(sqBtn(a.icon ?? 'Sliders', a.label, a.onTap, primary: a.kind == BtnKind.primary));
        }
      }
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            if (filterFirst) ...[sqBtn('Filter', 'Filters', open, badge: n), const SizedBox(width: 8)],
            if (lead != null)
              Expanded(child: VFirst(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: lead!)))
            else
            Expanded(
              child: Material(
                color: C.card,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(mouseCursor: kClick, 
                  borderRadius: BorderRadius.circular(10),
                  onTap: open,
                  child: Container(
                    height: Z.hIn, // round 40: as high as the search box
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      border: Border.all(color: C.bdIn),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Ic('Calendar', size: 15, color: C.mu),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: pl,
                                  style: ts(size: Z.fsSm, w: FontWeight.w600),
                                ),
                                TextSpan(
                                  text: '  $dates${pn.isNotEmpty ? ' · $pn' : ''}',
                                  style: ts(size: Z.fsXs, color: C.mu),
                                ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (!filterFirst) ...[const SizedBox(width: 8), sqBtn('Filter', 'Filters', open, badge: n)],
            if (trail != null) ...[const SizedBox(width: 8), trail!], // round 89: the Search icon (phone Dashboard)
            for (final b in btns) ...[const SizedBox(width: 8), b],
          ],
        ),
      );
    }
    Widget partyBox(double w) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Ic('Users', size: 14, color: C.mu),
        const SizedBox(width: 6),
        Text(
          'Party',
          style: ts(size: Z.fsSm, color: C.mu),
        ),
        const SizedBox(width: 6),
        PartyFilterBox(v: str(v['party']), c: (x) => c({...v, 'party': x}), width: w),
      ],
    );
    // dates on the first row; party search with the page's buttons (Refresh, New Challan) on the second
    final second = parties != null && children.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: C.card,
        border: Border.all(color: C.bdCard),
        borderRadius: BorderRadius.circular(12),
        boxShadow: C.sh,
      ),
      child: second
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    modeMenu ? bookModeMenu(filterIcon(active)) : filterIcon(active), // round 95: Dashboard – tap → GST / GST + STP
                    seg,
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Ic('Calendar', size: 14, color: C.mu),
                        const SizedBox(width: 6),
                        Text(
                          'From',
                          style: ts(size: Z.fsSm, color: C.mu),
                        ),
                        const SizedBox(width: 6),
                        DateBox(
                          key: fromKey,
                          onEnter: _toTo, // round 149: Enter on From → the To date with its calendar
                          onTab: _onTab,
                          v: str(v['from']),
                          c: (x) => c({...v, 'from': x}),
                          width: 128,
                          max: truthy(v['to']) ? str(v['to']) : null,
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'To',
                          style: ts(size: Z.fsSm, color: C.mu),
                        ),
                        const SizedBox(width: 6),
                        DateBox(
                          key: toKey,
                          onTab: _onTab,
                          v: str(v['to']),
                          c: (x) => c({...v, 'to': x}),
                          width: 128,
                          min: truthy(v['from']) ? str(v['from']) : null,
                        ),
                      ],
                    ),
                    // round 148: Reset after the dates, so Tab / Enter from the To date reaches it
                    if (active) Btn('Reset', icon: 'RotateCcw', sm: true, tip: 'Reset filters', focusNode: resetNode, onTap: reset),
                  ],
                ),
                Container(height: 1, color: C.bdCard, margin: const EdgeInsets.symmetric(vertical: 6)),
                LayoutBuilder(
                  builder: (_, bc) => Row(
                    children: [
                      partyBox((bc.maxWidth - 340).clamp(180, 380).toDouble()),
                      const Spacer(),
                      Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: children),
                    ],
                  ),
                ),
              ],
            )
          : _withTrail(
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  modeMenu ? bookModeMenu(filterIcon(active)) : filterIcon(active), // round 95: Dashboard – tap → GST / GST + STP
                  // round 66 (Dashboard): a narrow window scrolls the period buttons sideways instead of cutting them
                  if (compactDates && deskUi(context)) HScroll(thin: true, child: seg) else seg,
                  if (compactDates && deskUi(context))
                    _compactDates()
                  else ...[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Ic('Calendar', size: 14, color: C.mu),
                      const SizedBox(width: 6),
                      Text(
                        'From',
                        style: ts(size: Z.fsSm, color: C.mu),
                      ),
                      const SizedBox(width: 6),
                      DateBox(
                        key: fromKey,
                        onEnter: _toTo, // round 149: Enter on From → the To date with its calendar
                        onTab: _onTab,
                        v: str(v['from']),
                        c: (x) => c({...v, 'from': x}),
                        width: 128,
                        max: truthy(v['to']) ? str(v['to']) : null,
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'To',
                        style: ts(size: Z.fsSm, color: C.mu),
                      ),
                      const SizedBox(width: 6),
                      DateBox(
                        key: toKey,
                        onTab: _onTab,
                        v: str(v['to']),
                        c: (x) => c({...v, 'to': x}),
                        width: 128,
                        min: truthy(v['from']) ? str(v['from']) : null,
                      ),
                    ],
                  ),
                  ],
                  // round 148: Reset after the dates, so Tab / Enter from the To date reaches it
                  if (active) Btn('Reset', icon: 'RotateCcw', sm: true, tip: 'Reset filters', focusNode: resetNode, onTap: reset),
                  if (parties != null && children.isEmpty && !deskUi(context)) partyBox(220),
                ],
              ),
              // round 65 (desktop app): the Party box stays on the first row (it shrinks; a long name ends in … and the
              // full name shows on hover)
              party: parties != null && children.isEmpty && deskUi(context) ? partyBox : null,
            ),
    );
  }

  /// round 66 (desktop app, Dashboard): "From [date] To [date]" as one piece, so the two dates never go to separate lines
  Widget _compactDates() => Row(
    key: const ValueKey('dash-dates'),
    mainAxisSize: MainAxisSize.min,
    children: [
      Ic('Calendar', size: 13, color: C.mu),
      const SizedBox(width: 4),
      Text('From', style: ts(size: Z.fsXs, color: C.mu)),
      const SizedBox(width: 4),
      DateBox(key: fromKey, onEnter: _toTo, onTab: _onTab, v: str(v['from']), c: (x) => c({...v, 'from': x}), width: 104, compact: true, max: truthy(v['to']) ? str(v['to']) : null),
      const SizedBox(width: 8),
      Text('To', style: ts(size: Z.fsXs, color: C.mu)),
      const SizedBox(width: 4),
      DateBox(key: toKey, onTab: _onTab, v: str(v['to']), c: (x) => c({...v, 'to': x}), width: 104, compact: true, min: truthy(v['from']) ? str(v['from']) : null),
    ],
  );

  // desktop: the page's own buttons (Refresh, New Challan, Export…) stay on the filter row, at the right
  Widget _withTrail(Widget w, {Widget Function(double)? party}) => party != null
      ? LayoutBuilder(
          builder: (_, bc) => Row(
            children: [
              Expanded(child: w),
              const SizedBox(width: 8),
              // round 66: a little narrower on the Dashboard, so the period, From and To fit on the first row more often
              party(compactDates ? (bc.maxWidth * 0.24).clamp(150, 240).toDouble() : (bc.maxWidth * 0.3).clamp(150, 300).toDouble()),
              if (trail != null) ...[const SizedBox(width: 8), trail!], // round 89: the Search icon
            ],
          ),
        )
      : children.isEmpty
      ? w
      : Row(
          children: [
            Expanded(child: w),
            const SizedBox(width: 8),
            Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: children),
          ],
        );
}

/// round 65: the top of an entry list (Challan, Sales, Purchases, Quotations, Receipt, Payment …).
/// Desktop app: [DeskBar], two rows. Everywhere else (the phone, Android tablets, a narrow window): the FilterBar and the
/// search row exactly as before.
List<Widget> listTop(
  BuildContext context, {
  required FilterBar filter,
  required Widget search,
  List<Widget> buttons = const [],
  VoidCallback? onNew,
  String newLabel = 'New',
  bool showFilter = true,
  bool oneRow = false,
}) {
  if (!deskUi(context)) {
    return [
      if (showFilter) filter,
      phoneSearchRow(search: search, buttons: [...buttons, if (onNew != null) sqBtn('Plus', newLabel, onNew, primary: true)]),
    ];
  }
  return [
    DeskBar(
      v: filter.v,
      c: filter.c,
      parties: filter.parties,
      defaults: filter.defaults,
      extraActive: filter.extraActive,
      onResetExtra: filter.onResetExtra,
      tabs: filter.lead,
      actions: [...filter.children, ...buttons],
      search: search,
      onNew: onNew,
      newLabel: newLabel,
      oneRow: oneRow,
    ),
  ];
}

/// round 65 (desktop app): row 1 filter tabs (All / Tax / Cash) · Share (icon) · PDF;
/// row 2 Search · period dropdown · filters (dates / party) · + New
class DeskBar extends StatefulWidget {
  final M v;
  final void Function(M) c;
  final List<M>? parties;
  final M? defaults;
  final bool extraActive;
  final VoidCallback? onResetExtra;
  final Widget? tabs;
  final List<Widget> actions;
  final Widget search;
  final VoidCallback? onNew;
  final String newLabel;
  /// round 65: the Challan Report and others put their own choices on row 2 (before the period)
  final List<Widget> row2;
  /// round 138 (Challans, Sales, Purchases, Quotations): everything on ONE row – Search · Filter · All / Tax / STP ·
  /// period · Share · PDF · + New. A narrow window falls back to the two rows.
  final bool oneRow;
  const DeskBar({super.key, required this.v, required this.c, this.parties, this.defaults, this.extraActive = false, this.onResetExtra, this.tabs, this.actions = const [], required this.search, this.onNew, this.newLabel = 'New', this.row2 = const [], this.oneRow = false});
  @override
  State<DeskBar> createState() => _DeskBarState();
}

class _DeskBarState extends State<DeskBar> {
  late final M def = {for (final k in const ['from', 'to', 'party']) k: str((widget.defaults ?? widget.v)[k])};
  M get v => widget.v;
  bool get active => widget.extraActive || str(v['from']) != def['from'] || str(v['to']) != def['to'] || str(v['party']) != def['party'];
  bool get datesOrParty => str(v['from']) != def['from'] || str(v['to']) != def['to'] || str(v['party']) != def['party'];

  void _open() => openModal((ctx) => _FilterSheet(v: v, c: widget.c, parties: widget.parties, reset: {...v, ...def}, onReset: _reset), title: 'Filters');

  // round 148: F2 / Alt + F2 opens the filters with the keyboard on the From date (see [focusPagePeriod])
  static final _bars = <_DeskBarState>[];
  @override
  void initState() {
    super.initState();
    _bars.add(this);
  }

  @override
  void dispose() {
    _bars.remove(this);
    super.dispose();
  }

  static bool openPeriod() {
    for (final b in _bars.reversed) {
      if (!b.mounted || ModalRoute.of(b.context)?.isCurrent == false) continue;
      final ro = b.context.findRenderObject();
      if (ro is! RenderBox || !ro.attached || !ro.hasSize) continue;
      b._open();
      return true;
    }
    return false;
  }
  void _reset() {
    widget.onResetExtra?.call();
    widget.c({...v, ...def});
  }

  /// a Share / PDF button of the page as the desktop shows it: Share as an icon, PDF with its name
  Widget _act(Widget b) {
    if (b is SqAct) {
      final l = '${b.tip} ${b.icon}'.toLowerCase();
      if (l.contains('pdf') || l.contains('download')) return Btn('PDF', icon: 'Download', tip: b.tip, onTap: b.onTap);
      if (l.contains('share')) return IconActs(child: Btn('Share', icon: 'Share2', tip: b.tip, onTap: b.onTap));
      return b;
    }
    final acts = _acts(b);
    if (acts == null || acts.length != 1) return b;
    final a = acts.first, l = a.label.toLowerCase();
    if (l.contains('share')) return IconActs(child: Btn('Share', icon: 'Share2', tip: 'Share the filtered list as a PDF (WhatsApp)', onTap: a.onTap));
    if (a.icon == 'Download' || l.contains('pdf') || l.contains('download')) return Btn('PDF', icon: 'Download', tip: 'Download the filtered list as a PDF', onTap: a.onTap);
    return IconActs(child: Btn(a.label, icon: a.icon, kind: a.kind, onTap: a.onTap));
  }

  @override
  Widget build(BuildContext context) {
    bool on(String k) {
      final r = range(k);
      return str(v['from']) == r[0] && str(v['to']) == r[1];
    }

    final pk = PRESETS.map((p) => p[0]).firstWhere(on, orElse: () => '');
    final custom = pk.isEmpty;
    final dates = '${truthy(v['from']) ? fmtD(v['from']) : '…'} – ${truthy(v['to']) ? fmtD(v['to']) : '…'}';
    final pid = str(v['party']);
    final pn = pid.isEmpty || widget.parties == null ? '' : str(widget.parties!.where((p) => eqId(p['id'], pid)).firstOrNull?['name'] ?? '');
    final period = SizedBox(
      width: 190,
      child: Combo(
        v: custom ? 'custom' : pk,
        c: (k) {
          if (k == 'custom') return _open();
          final r = range(k);
          widget.c({...v, 'from': r[0], 'to': r[1]});
        },
        o: [
          for (final p in PRESETS) [p[0], p[1]],
          ['custom', custom ? 'Dates: $dates' : 'Custom dates…'],
        ],
        ns: true,
      ),
    );
    final acts = [for (final b in widget.actions) _act(b)];
    final row1 = Row(
      children: [
        if (widget.tabs != null) Flexible(child: HScroll(thin: true, child: widget.tabs!)),
        const Spacer(),
        for (var i = 0; i < acts.length; i++) ...[if (i > 0) const SizedBox(width: 8), acts[i]],
      ],
    );
    final row2 = Row(
      children: [
        Expanded(child: widget.search),
        const SizedBox(width: 10),
        ...widget.row2.expand((w) => [w, const SizedBox(width: 10)]),
        Tooltip(message: 'Period', child: period),
        const SizedBox(width: 8),
        Tooltip(
          message: pn.isNotEmpty ? 'Filters · Party: $pn' : 'Filters (dates, party)',
          child: sqBtn('Filter', 'Filters (dates, party)', _open, badge: datesOrParty ? 1 : 0),
        ),
        if (active) ...[const SizedBox(width: 8), Btn('Reset', icon: 'RotateCcw', tip: 'Reset filters', onTap: _reset)],
        if (widget.onNew != null) ...[const SizedBox(width: 10), Btn.primary(widget.newLabel, icon: 'Plus', onTap: widget.onNew)],
      ],
    );
    // round 138: the one-row bar – the same pieces, left to right, 8 px apart, all centred on one line
    Widget one() => Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: widget.search),
            const SizedBox(width: 8),
            Tooltip(
              message: pn.isNotEmpty ? 'Filters · Party: $pn' : 'Filters (dates, party)',
              child: sqBtn('Filter', 'Filters (dates, party)', _open, badge: datesOrParty ? 1 : 0),
            ),
            if (widget.tabs != null) ...[const SizedBox(width: 8), widget.tabs!],
            ...widget.row2.expand((w) => [const SizedBox(width: 8), w]),
            const SizedBox(width: 8),
            Tooltip(message: 'Period', child: SizedBox(width: 158, child: period.child)),
            for (final a in acts) ...[const SizedBox(width: 8), a],
            if (active) ...[const SizedBox(width: 8), IconActs(child: Btn('Reset', icon: 'RotateCcw', tip: 'Reset filters', onTap: _reset))],
            if (widget.onNew != null) ...[const SizedBox(width: 8), Btn.primary(widget.newLabel, icon: 'Plus', onTap: widget.onNew)],
          ],
        );
    Widget partyLine() => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [Ic('Users', size: 13, color: C.mu), const SizedBox(width: 6), Text('Party: $pn', style: ts(size: Z.fsXs, color: C.mu))]),
        );
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
      child: !widget.oneRow
          ? _twoRows(row1, row2, pn, partyLine)
          : LayoutBuilder(
              builder: (_, bc) => bc.maxWidth >= _oneRowMin(acts.length)
                  ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [one(), if (pn.isNotEmpty) partyLine()])
                  : _twoRows(row1, row2, pn, partyLine),
            ),
    );
  }

  /// the width the one-row bar needs (a narrower window gets the two rows)
  double _oneRowMin(int acts) =>
      220 + 44 + (widget.tabs != null ? 150 : 0) + 166 + acts * 72 + (active ? 44 : 0) + (widget.onNew != null ? 70 + widget.newLabel.length * 7.5 : 0) + widget.row2.length * 150;

  Widget _twoRows(Widget row1, Widget row2, String pn, Widget Function() partyLine) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          row1,
          Container(height: 1, color: C.bdCard, margin: const EdgeInsets.symmetric(vertical: 8)),
          row2,
          if (pn.isNotEmpty) partyLine(),
        ],
      );
}

/// totals box (.totals)
class Totals extends StatelessWidget {
  final List<List<dynamic>> rows; // [label, value, grand?]
  const Totals(this.rows, {super.key});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: BoxDecoration(
      color: C.hd,
      border: Border.all(color: C.bd),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      children: [
        for (final r in rows)
          Container(
            padding: EdgeInsets.only(top: r.length > 2 && r[2] == true ? 7 : 3, bottom: 3),
            margin: EdgeInsets.only(top: r.length > 2 && r[2] == true ? 4 : 0),
            decoration: r.length > 2 && r[2] == true
                ? BoxDecoration(
                    border: Border(top: BorderSide(color: C.bd)),
                  )
                : null,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // round 45: [label, value, 'bold'] – a bold row (Total Qty)
                Text(str(r[0]), style: ts(size: r.length > 2 && r[2] == true ? 14 : Z.fs, w: r.length > 2 && r[2] == 'bold' ? FontWeight.w700 : FontWeight.w400)),
                r[1] is Widget
                    ? r[1] as Widget
                    : Text(
                        str(r[1]),
                        style: ts(w: r.length > 2 && r[2] == 'bold' ? FontWeight.w800 : FontWeight.w600, size: r.length > 2 && r[2] == true ? 14 : Z.fs),
                      ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// a row of children with wrapping (React's `.row.wrap`)
Widget rowWrap(
  List<Widget> children, {
  double spacing = 10,
  double run = 6,
  WrapCrossAlignment cross = WrapCrossAlignment.center,
}) => Wrap(spacing: spacing, runSpacing: run, crossAxisAlignment: cross, children: children);

/// show a long text cut with an ellipsis (table cells)
Widget cut(String s, double maxW, {FontWeight w = FontWeight.w400, Color? color}) => ConstrainedBox(
  constraints: BoxConstraints(maxWidth: maxW),
  child: Tooltip(
    message: s,
    waitDuration: const Duration(milliseconds: 600),
    child: Text(
      s.isEmpty ? '–' : s,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: ts(w: w, color: color),
    ),
  ),
);

/// a coloured pill by tone: ok / warn / bad / info / vio (anything else = muted)
Widget toneTag(String text, String tone, {String? icon}) {
  final c = C;
  final (fg, bg, bd) = switch (tone) {
    'ok' => (c.ok, c.okBg, c.okBd),
    'warn' => (c.warn, c.warnBg, c.warnBd),
    'bad' => (c.bad, c.badBg, c.badBd),
    'info' => (c.info, c.infoBg, c.infoBd),
    'vio' => (c.vio, c.vioBg, c.vioBd),
    _ => (c.tx2, c.mutedBg, c.bdIn),
  };
  return Tag(text, icon: icon, fg: fg, bg: bg, border: bd);
}

/// CheckboxListTile that also works inside cards and dialogs (it brings its own Material)
class CheckTile extends StatelessWidget {
  final bool? value;
  final ValueChanged<bool?>? onChanged;
  final Widget? title, subtitle;
  final bool dense;
  final EdgeInsetsGeometry? contentPadding;
  final ListTileControlAffinity controlAffinity;
  /// round 133: only the box itself ticks / unticks – a click on the text does nothing (Settings)
  final bool boxOnly;
  const CheckTile({
    super.key,
    this.value,
    this.onChanged,
    this.title,
    this.subtitle,
    this.dense = false,
    this.contentPadding,
    this.controlAffinity = ListTileControlAffinity.leading,
    this.boxOnly = false,
  });
  @override
  Widget build(BuildContext context) => boxOnly
      ? Padding(
          padding: contentPadding ?? const EdgeInsets.symmetric(horizontal: 16),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Checkbox(value: value, onChanged: onChanged, activeColor: C.ac, mouseCursor: onChanged == null ? null : kClick),
              const SizedBox(width: 6),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [?title, if (subtitle != null) ...[const SizedBox(height: 2), subtitle!]]),
                ),
              ),
            ]),
          ),
        )
      : Material(
    type: MaterialType.transparency,
    child: CheckboxListTile(
      value: value,
      onChanged: onChanged,
      title: title,
      subtitle: subtitle,
      dense: dense,
      contentPadding: contentPadding,
      controlAffinity: controlAffinity,
      activeColor: C.ac,
    ),
  );
}

// ───────── phone list card ─────────
class _Act {
  final String label;
  final String? icon;
  final VoidCallback? onTap;
  final BtnKind kind;
  const _Act(this.label, this.icon, this.onTap, this.kind);
}

/// the buttons inside an action cell, so a card can offer them from its ⋮ menu; null when the cell holds something else
List<_Act>? _acts(dynamic w) {
  if (w is Btn) return [_Act(w.label?.isNotEmpty == true ? w.label! : (w.tip ?? ''), w.icon, w.onTap, w.kind)];
  if (w is IconBtn) return [_Act(w.tip ?? w.icon, w.icon, w.onTap, BtnKind.normal)];
  if (w is LinkBtn) return [_Act(w.text, null, w.onTap, BtnKind.normal)];
  if (w is Tooltip) return _acts(w.child);
  if (w is Padding) return _acts(w.child);
  if (w is SizedBox) return w.child == null ? [] : _acts(w.child);
  List<_Act>? all(List<Widget> ch) {
    final out = <_Act>[];
    for (final c in ch) {
      final a = _acts(c);
      if (a == null) return null;
      out.addAll(a);
    }
    return out;
  }

  if (w is Wrap) return all(w.children);
  if (w is Row) return all(w.children);
  if (w is Column) return all(w.children);
  return null;
}

Future<void> _actionSheet(String title, List<_Act> acts) => showModalBottomSheet<void>(
  context: rootCtx,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: C.card,
  barrierColor: C.overlay,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
  // round 36: the sheet grows with its actions (up to 90% of the screen) and scrolls, so the last ones (Delete) are
  // never cut off below the screen
  isScrollControlled: true,
  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(rootCtx).height * .9),
  builder: (ctx) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text(
                title,
                style: ts(size: 15, w: FontWeight.w700),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          for (final a in acts)
            InkWell(mouseCursor: kClick, 
              borderRadius: BorderRadius.circular(10),
              onTap: a.onTap == null
                  ? null
                  : () {
                      Navigator.of(ctx).pop();
                      a.onTap!();
                    },
              child: Opacity(
                opacity: a.onTap == null ? .45 : 1,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                  child: Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: a.kind == BtnKind.bad ? C.badBg : C.acSoft,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Ic(a.icon ?? 'ChevronRight', size: 16, color: a.kind == BtnKind.bad ? C.bad : C.acTx),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          a.label,
                          style: ts(size: 14.5, w: FontWeight.w600, color: a.kind == BtnKind.bad ? C.bad : C.tx),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  ),
);

String _plain(dynamic v) {
  if (v is String) return v;
  if (v is Text) return v.data ?? '';
  if (v is Tooltip) return v.message ?? '';
  if (v is Who) return v.n;
  if (v is Widget) return '';
  return str(v);
}

class _RowCard extends StatefulWidget {
  final List<String> heads;
  final Set<int> skip;
  final int amt;
  final List<dynamic> r;
  final Widget Function(dynamic c, {bool strong, double size, Color? color}) val;
  final List<String>? keys;
  final VoidCallback? onTap;
  const _RowCard({
    required this.heads,
    required this.skip,
    required this.amt,
    required this.r,
    required this.val,
    this.keys,
    this.onTap,
  });
  @override
  State<_RowCard> createState() => _RowCardState();
}

/// round 6: the app sets this to find a party's full address from its name (shown under the name on phone cards)
String Function(String name)? cardAddressOf;

class _RowCardState extends State<_RowCard> {
  bool open = false;
  static final _addrRe = RegExp(r'address', caseSensitive: false);

  @override
  Widget build(BuildContext context) {
    final heads = widget.heads, amt = widget.amt, r = widget.r, val = widget.val;
    final cols = [
      for (var j = 0; j < heads.length; j++)
        if (!widget.skip.contains(j)) j,
    ];
    dynamic at(int j) => j < r.length ? r[j] : '';
    // title: the party / name / product column when there is one, else the first filled column
    var title = -1;
    for (final re in [
      RegExp(r'party|customer|supplier', caseSensitive: false),
      RegExp(r'name|product|item', caseSensitive: false),
      RegExp(r'account|user|godown|category|month', caseSensitive: false),
    ]) {
      title = cols.firstWhere((j) => j != amt && !Tbl._blank(at(j)) && re.hasMatch(heads[j]), orElse: () => -1);
      if (title >= 0) break;
    }
    if (title < 0)
      title = cols.firstWhere((j) => j != amt && !Tbl._blank(at(j)) && heads[j].isNotEmpty, orElse: () => -1);
    final actCells = [
      for (final j in cols)
        if (heads[j].isEmpty && at(j) is Widget) at(j) as Widget,
    ];
    final menu = <_Act>[];
    final inline = <Widget>[];
    for (final w in actCells) {
      final a = _acts(w);
      a == null ? inline.add(w) : menu.addAll(a);
    }
    final addr = cols.where((j) => j != title && _addrRe.hasMatch(heads[j]) && !Tbl._blank(at(j))).toList();
    final pairs = [
      for (final j in cols)
        if (j != title && j != amt && heads[j].isNotEmpty && !Tbl._blank(at(j)) && !addr.contains(j)) j,
    ];
    // round 6: a party card without an address column gets the party's address from its name
    final partyAddr =
        addr.isEmpty &&
            title >= 0 &&
            cardAddressOf != null &&
            RegExp(r'party|customer|supplier|debtor|creditor|from|paid to', caseSensitive: false).hasMatch(heads[title])
        ? cardAddressOf!(_plain(at(title)))
        : '';
    List<int> main, rest;
    final k = widget.keys;
    if (k != null) {
      bool want(int j) => k.any((x) => x.toLowerCase() == heads[j].toLowerCase());
      main = pairs.where(want).toList();
      rest = pairs.where((j) => !want(j)).toList();
    } else {
      main = pairs.take(4).toList();
      rest = pairs.skip(4).toList();
    }
    // the action sheet's heading: the card's title, and the bill / document number when the row has one
    final noCol = cols.firstWhere(
      (j) =>
          RegExp(r'^(no|invoice|voucher|bill no|receipt)', caseSensitive: false).hasMatch(heads[j]) &&
          !Tbl._blank(at(j)),
      orElse: () => -1,
    );
    final titleText = [
      if (title >= 0) _plain(at(title)),
      if (noCol >= 0 && noCol != title) _plain(at(noCol)),
    ].where((x) => x.isNotEmpty).join(' · ');

    Widget grid(List<int> js) => LayoutBuilder(
      builder: (_, cs) {
        final w = (cs.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 6,
          children: [
            for (final j in js)
              SizedBox(
                width: w,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      heads[j].toUpperCase(),
                      style: ts(size: 9.5, color: C.mu, w: FontWeight.w600, ls: .5),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 1),
                    at(j) is Widget && at(j) is! Text
                        ? Align(
                            alignment: Alignment.centerLeft,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: at(j) as Widget,
                            ),
                          )
                        : val(at(j), size: 13, color: at(j) is String ? acctTone(heads[j], _cellText(at(j))) : null),
                  ],
                ),
              ),
          ],
        );
      },
    );

    final body = Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: C.card,
        border: Border.all(color: C.bdCard),
        borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: title >= 0
                    ? DefaultTextStyle.merge(
                        style: ts(size: 14.5, w: FontWeight.w700),
                        child: val(at(title), strong: true, size: 14.5),
                      )
                    : const SizedBox(),
              ),
              if (amt >= 0 && !Tbl._blank(at(amt))) ...[
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    val(
                      at(amt),
                      strong: true,
                      size: 14.5,
                      color: at(amt) is String ? acctTone(heads[amt], _cellText(at(amt))) : null,
                    ),
                    Text(
                      heads[amt].toUpperCase(),
                      style: ts(size: 9.5, color: C.mu, w: FontWeight.w600, ls: .5),
                    ),
                  ],
                ),
              ],
              if (menu.isNotEmpty)
                SizedBox(
                  width: 34,
                  height: 30,
                  child: IconButton(
                    padding: EdgeInsets.zero,
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Actions',
                    icon: Ic('MoreVertical', size: 20, color: C.mu),
                    onPressed: () => _actionSheet(titleText, menu),
                  ),
                )
              else
                const SizedBox(width: 8),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (partyAddr.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Ic('MapPin', size: 12, color: C.mu),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(partyAddr, style: ts(size: 12.5, color: C.mu)),
                        ),
                      ],
                    ),
                  ),
                for (final j in addr)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Ic('MapPin', size: 12, color: C.mu),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(_plain(at(j)), style: ts(size: 12.5, color: C.mu)),
                        ),
                      ],
                    ),
                  ),
                if (main.isNotEmpty) ...[
                  Container(height: 1, color: C.bdCard, margin: const EdgeInsets.only(top: 8, bottom: 7)),
                  grid(main),
                ],
                if (open && rest.isNotEmpty) ...[const SizedBox(height: 6), grid(rest)],
                if (rest.isNotEmpty)
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => setState(() => open = !open),
                      // round 19: pointer cursor on everything clickable (desktop)
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          children: [
                            Text(
                              open ? 'Less details' : 'More details',
                              style: ts(size: 12, w: FontWeight.w600, color: C.acTx),
                            ),
                            Ic(open ? 'ChevronUp' : 'ChevronDown', size: 15, color: C.acTx),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (inline.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, children: inline),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    if (widget.onTap == null) return body;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onTap, child: body),
    );
  }
}

/// round 5: the ⋮ button of a phone card — opens the given buttons (Btn / IconBtn …) as a bottom sheet
Widget moreBtn(String title, List<Widget> buttons) {
  final acts = <_Act>[];
  for (final b in buttons) {
    acts.addAll(_acts(b) ?? const []);
  }
  if (acts.isEmpty) return const SizedBox(width: 8);
  // round 65 (desktop app): no ⋮ menu – every action is its own icon, its name on hover
  if (deskLayout) {
    return IconActs(child: Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: buttons));
  }
  return SizedBox(
    width: 34,
    height: 30,
    child: IconButton(
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      tooltip: 'Actions',
      icon: Ic('MoreVertical', size: 20, color: C.mu),
      onPressed: () => _actionSheet(title, acts),
    ),
  );
}

/// round 5: a compact phone list card — code on top, title, amount on the right, one line of details, ⋮ actions
class PhoneCard extends StatelessWidget {
  final String? code;
  final Widget title;
  final Widget? tag;
  final String? amount, amountLbl;
  final Color? amountColor;
  final List<(String, String)> facts;
  final String menuTitle;
  final List<Widget> actions;
  final Widget? below;
  final VoidCallback? onTap;

  /// round 22: a ticked card (multi-select) – accent border and a light accent background
  final bool selected;
  const PhoneCard({
    super.key,
    this.code,
    required this.title,
    this.tag,
    this.amount,
    this.amountLbl,
    this.amountColor,
    this.facts = const [],
    this.menuTitle = '',
    this.actions = const [],
    this.below,
    this.onTap,
    this.selected = false,
  });
  @override
  Widget build(BuildContext context) {
    final body = Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: selected ? Color.alphaBlend(C.ac.withValues(alpha: .05), C.card) : C.card,
        border: Border.all(color: selected ? C.ac : C.bdCard, width: selected ? 1.5 : 1),
        borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (code != null && code!.isNotEmpty)
                  Text(
                    code!,
                    style: ts(size: 11, w: FontWeight.w600, color: C.acTx, ls: .3),
                  ),
                Row(
                  children: [
                    Flexible(
                      child: DefaultTextStyle.merge(
                        style: ts(size: 14.5, w: FontWeight.w700),
                        child: title,
                      ),
                    ),
                    if (tag != null) ...[const SizedBox(width: 6), tag!],
                  ],
                ),
                if (facts.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          for (var i = 0; i < facts.length; i++) ...[
                            if (i > 0)
                              TextSpan(
                                text: '   ·   ',
                                style: ts(size: 12, color: C.ph),
                              ),
                            TextSpan(
                              text: '${facts[i].$1} ',
                              style: ts(size: 12, color: C.mu),
                            ),
                            TextSpan(
                              text: facts[i].$2,
                              style: ts(size: 12.5, w: FontWeight.w600, color: C.tx),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                if (below != null) Padding(padding: const EdgeInsets.only(top: 4), child: below!),
              ],
            ),
          ),
          if (amount != null)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    amount!,
                    style: ts(size: 14.5, w: FontWeight.w700, color: amountColor ?? C.tx),
                  ),
                  if (amountLbl != null)
                    Text(
                      amountLbl!.toUpperCase(),
                      style: ts(size: 9.5, color: C.mu, w: FontWeight.w600, ls: .5),
                    ),
                ],
              ),
            ),
          moreBtn(menuTitle, actions),
        ],
      ),
    );
    return onTap == null
        ? body
        : MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: body),
          );
  }
}

/// round 5: a phone search row — search box, then small icon buttons (export, filter, add) on the same line
Widget phoneSearchRow({required Widget search, List<Widget> buttons = const []}) => Padding(
  padding: const EdgeInsets.only(bottom: 10),
  child: Row(
    children: [
      Expanded(child: search),
      for (final b in buttons) ...[const SizedBox(width: 8), b],
    ],
  ),
);

/// round 5: a square outlined icon button for the phone search row
Widget sqBtn(String icon, String tip, VoidCallback? onTap, {bool primary = false, int badge = 0}) => SqAct(icon: icon, tip: tip, onTap: onTap, primary: primary, badge: badge);

/// round 65: [sqBtn] as a widget that keeps what it does, so the desktop list top can show it its own way (PDF …)
class SqAct extends StatelessWidget {
  final String icon, tip;
  final VoidCallback? onTap;
  final bool primary;
  final int badge;
  const SqAct({super.key, required this.icon, required this.tip, this.onTap, this.primary = false, this.badge = 0});
  @override
  Widget build(BuildContext context) => _sqBtn(icon, tip, onTap, primary: primary, badge: badge);
}

Widget _sqBtn(String icon, String tip, VoidCallback? onTap, {bool primary = false, int badge = 0}) => Tooltip(
  message: tip,
  child: Material(
    color: primary ? C.ac : C.card,
    borderRadius: BorderRadius.circular(10),
    child: InkWell(mouseCursor: kClick, 
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        width: Z.hIn,
        height: Z.hIn,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border.all(color: primary ? C.ac : C.bdIn),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Ic(icon, size: 18, color: primary ? Colors.white : C.tx2),
            // round 34: a small blue dot while a filter is applied (no number)
            if (badge > 0) Positioned(right: -4, top: -4, child: filterDot()),
          ],
        ),
      ),
    ),
  ),
);

// ───────── round 5: accounting-style ledger lines (phone) ─────────
String _crdr(num r) =>
    money(r.abs()) +
    (r > 0.005
        ? ' Dr'
        : r < -0.005
        ? ' Cr'
        : '');
const _monthsAbbr = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
(String, String) _dayMon(dynamic d) {
  final s = str(d);
  if (s.length >= 10 && s[4] == '-')
    return (
      s.substring(8, 10),
      "${_monthsAbbr[((int.tryParse(s.substring(5, 7)) ?? 1) - 1).clamp(0, 11)]} '${s.substring(2, 4)}",
    );
  final m = RegExp(r'^(\d{1,2})[/-](\d{1,2})[/-](\d{2,4})').firstMatch(s);
  if (m != null)
    return (
      m.group(1)!.padLeft(2, '0'),
      "${_monthsAbbr[(int.parse(m.group(2)!) - 1).clamp(0, 11)]} '${m.group(3)!.substring(m.group(3)!.length - 2)}",
    );
  return (s, '');
}

/// one ledger entry: date block, type + bill tag + details, the amount as Dr (blue) or Cr (red) and the running balance under it
Widget ledgerLine({
  required dynamic date,
  required String type,
  String? bill,
  required String details,
  required double debit,
  required double credit,
  double? balance,
  Widget? billTag,
  VoidCallback? onTap,
  VoidCallback? onEdit, // round 87: the Admin's Edit (Party Ledger) – a pencil at the end of the line
  VoidCallback? onDelete, // round 131: Delete next to Edit (Party Ledger)
}) {
  final (day, mon) = _dayMon(date);
  final isDr = debit != 0;
  final line = _ledgerLine(day, mon, isDr, type, details, debit, credit, balance, billTag, onTap != null);
  // round 21: tap an entry to open its challan / receipt / voucher
  final Widget main = onTap == null
      ? line
      : Material(
          color: Colors.transparent,
          child: InkWell(mouseCursor: kClick, onTap: onTap, child: line),
        );
  if (onEdit == null && onDelete == null) return main;
  return IntrinsicHeight(
    child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(child: main),
      Container(
        padding: const EdgeInsets.only(top: 6, right: 4),
        alignment: Alignment.topCenter,
        decoration: BoxDecoration(border: Border(top: BorderSide(color: C.bdCard))),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (onEdit != null) IconBtn('Pencil', tip: 'Edit (goes to Approvals)', onTap: onEdit),
          if (onDelete != null) IconBtn('Trash', tip: 'Delete this entry', onTap: onDelete),
        ]),
      ),
    ]),
  );
}

Widget _ledgerLine(
  String day,
  String mon,
  bool isDr,
  String type,
  String details,
  double debit,
  double credit,
  double? balance,
  Widget? billTag,
  bool link,
) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: C.bdCard)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 46,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                day,
                style: ts(size: 15, w: FontWeight.w700, color: C.tx),
              ),
              Text(
                mon,
                style: ts(size: 10, color: C.mu, w: FontWeight.w600, ls: .4),
              ),
            ],
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // round 88: the whole name of the entry (Payment, Purchase, Receipt, Sale Return …) – never cut to "Pay…";
              // the GST / Cash tag goes under it when the line is narrow
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(type, style: ts(size: 13, w: FontWeight.w600)),
                  ?billTag,
                  if (link) Ic('ChevronRight', size: 13, color: C.mu),
                ],
              ),
              if (details.trim().isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  details,
                  style: ts(size: 11.5, color: C.mu),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (debit != 0 || credit != 0)
              Text(
                '${money(isDr ? debit : credit)} ${isDr ? 'Dr' : 'Cr'}',
                style: ts(size: 13.5, w: FontWeight.w700, color: isDr ? kDr : kCr),
              ),
            if (balance != null) ...[
              const SizedBox(height: 3),
              Text(
                'Bal ${_crdr(balance)}',
                style: ts(size: 11, color: balance < -0.005 ? kCr : kDr, w: FontWeight.w500),
              ),
            ],
          ],
        ),
      ],
    ),
  );
}

/// a shaded opening / closing balance row of a ledger
Widget ledgerBand(String label, double v, {bool strong = false}) => Container(
  color: C.hd,
  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
  child: Row(
    children: [
      Expanded(
        child: Text(
          label,
          style: ts(size: 12.5, w: FontWeight.w700, color: C.tx2),
        ),
      ),
      Text(
        _crdr(v),
        style: ts(size: strong ? 14.5 : 13, w: FontWeight.w700, color: v < -0.005 ? kCr : kDr),
      ),
    ],
  ),
);

/// the white box that holds ledger lines, with a skeleton while loading
Widget ledgerBox(List<Widget> lines, {bool loading = false, String empty = 'No entries'}) => Container(
  clipBehavior: Clip.antiAlias,
  decoration: BoxDecoration(
    color: C.card,
    border: Border.all(color: C.bdCard),
    borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
  child: loading
      ? Column(
          children: [
            for (var i = 0; i < 6; i++)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Row(
                  children: [
                    Skel(36, h: 30),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Skel(120), Skel(190)]),
                    ),
                    SizedBox(width: 12),
                    Skel(70, h: 14),
                  ],
                ),
              ),
          ],
        )
      : lines.isEmpty
      ? Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            empty,
            textAlign: TextAlign.center,
            style: ts(color: C.mu),
          ),
        )
      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: lines),
);

/// round 36: "Draft restored" strip on top of a New Challan / New Purchase form that was left without saving
class DraftBar extends StatelessWidget {
  final String ago;
  final VoidCallback onDiscard;
  const DraftBar({super.key, required this.ago, required this.onDiscard});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
    decoration: BoxDecoration(color: C.acSoft, border: Border.all(color: C.ac.withValues(alpha: .35)), borderRadius: BorderRadius.circular(10)),
    child: Row(children: [
      Icon(Icons.restore, size: 18, color: C.acTx),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          'Draft restored${ago.isEmpty ? '' : ' (saved $ago)'} – everything you entered last time is back. It is saved by itself until you save the form.',
          style: ts(size: Z.fsSm, color: C.acTx, w: FontWeight.w600),
        ),
      ),
      const SizedBox(width: 6),
      Btn('Discard draft', icon: 'Trash', sm: true, onTap: onDiscard),
    ]),
  );
}

/// round 40: the second row of a list page, as on the Challans page: the search box, then any extra square buttons,
/// then the New (+) button
Widget searchNewRow(Widget search, {VoidCallback? onNew, String tip = 'New', List<Widget> extra = const []}) =>
    phoneSearchRow(search: search, buttons: [...extra, if (onNew != null) sqBtn('Plus', tip, onNew, primary: true)]);

// ---------------------------------------------------------------------------------------------------------------
// round 41: the Save / Cancel row of a pop-up form is pinned under the form, so it is always in sight (no scrolling
// down to find it). A form wraps its button row in PinnedFoot; a pop-up (sheet, dialog, full page) that holds a
// FootHost shows that row in a bar at its bottom. Outside a pop-up the row stays where it is.
class _FootSlot extends InheritedWidget {
  final ValueNotifier<Widget?> n;
  const _FootSlot({required this.n, required super.child});
  @override
  bool updateShouldNotify(_FootSlot old) => old.n != n;
}

class PinnedFoot extends StatelessWidget {
  final Widget child;
  const PinnedFoot({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    final s = context.getInheritedWidgetOfExactType<_FootSlot>();
    if (s == null) return child;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted) s.n.value = child;
    });
    return const SizedBox.shrink();
  }
}

/// holds the pinned row of the form inside it; `build` gets the bar to place under the scrolling part (empty when
/// the form has no PinnedFoot)
class FootHost extends StatefulWidget {
  final Widget Function(BuildContext ctx, Widget bar) build;
  final bool safe;
  const FootHost({super.key, required this.build, this.safe = false});
  @override
  State<FootHost> createState() => _FootHostState();
}

class _FootHostState extends State<FootHost> {
  final n = ValueNotifier<Widget?>(null);
  @override
  void dispose() {
    n.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _FootSlot(
    n: n,
    child: widget.build(
      context,
      ValueListenableBuilder<Widget?>(
        valueListenable: n,
        builder: (_, w, __) => w == null ? const SizedBox.shrink() : _FootBar(safe: widget.safe, child: w),
      ),
    ),
  );
}
