// Port of src/ui.jsx: Card, Stat, Tbl, Fld, Combo / Pick, Seg, Tabs, Modal (dialog or full page), Pager,
// FilterBar, toasts, confirm / prompt, status and bill tags, avatars, empty state, loaders, form sections.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import 'icons.dart';
import 'theme.dart';

final navKey = GlobalKey<NavigatorState>();

/// the navigator inside the app shell's main area (desktop): full-page forms open here so the header and sidebar stay visible
final shellNavKey = GlobalKey<NavigatorState>();
bool shellNavCanPop() => shellNavKey.currentState?.canPop() ?? false;
BuildContext get rootCtx => navKey.currentContext!;

// ───────── hover helper ─────────
class Hover extends StatefulWidget {
  final Widget Function(bool hover) builder;
  final VoidCallback? onTap;
  final MouseCursor? cursor;
  const Hover({super.key, required this.builder, this.onTap, this.cursor});
  @override
  State<Hover> createState() => _HoverState();
}

class _HoverState extends State<Hover> {
  bool h = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: widget.cursor ?? (widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer),
        onEnter: (_) => setState(() => h = true),
        onExit: (_) => setState(() => h = false),
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onTap, child: widget.builder(h)),
      );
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
  const T(this.text, {super.key, this.size, this.w = FontWeight.w400, this.color, this.lines, this.align, this.ls, this.height, this.ellipsis = false});
  @override
  Widget build(BuildContext context) => Text(text,
      style: ts(size: size, w: w, color: color, ls: ls, height: height), maxLines: lines ?? (ellipsis ? 1 : null), overflow: ellipsis ? TextOverflow.ellipsis : null, textAlign: align, softWrap: lines != 1);
}

Widget muted(String s, {double? size}) => T(s, size: size ?? Z.fsSm, color: C.mu);
Widget bold(String s, {double? size, Color? color}) => T(s, size: size, w: FontWeight.w600, color: color);
Widget gap([double w = 8]) => SizedBox(width: w, height: w);

/// "₹1,234.00" money text, coloured: tone 'bad' | 'ok' | null
Widget moneyT(dynamic v, {String? tone, FontWeight w = FontWeight.w400, String suffix = ''}) =>
    T(money(v) + suffix, w: w, color: tone == 'bad' ? C.bad : tone == 'ok' ? C.ok : null);

// ───────── tiles, tags, avatars ─────────
class Tile extends StatelessWidget {
  final String ic;
  final String c;
  final double box, icon, radius;
  const Tile(this.ic, {super.key, this.c = 'blue', this.box = 40, this.icon = 18, this.radius = 11});
  @override
  Widget build(BuildContext context) {
    final col = C.tc(c);
    return Container(width: box, height: box, decoration: BoxDecoration(color: col.withValues(alpha: .11), borderRadius: BorderRadius.circular(radius)), alignment: Alignment.center, child: Ic(ic, size: icon, color: col));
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
        decoration: BoxDecoration(color: bg ?? C.mutedBg, border: Border.all(color: border ?? C.bdIn), borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Ic(icon!, size: 11, color: fg ?? C.tx2), const SizedBox(width: 4)],
          Text(text, style: ts(size: Z.fsXs, w: FontWeight.w600, color: fg ?? C.tx2, height: 1.7)),
        ]),
      );
}

const _stIc = {'Pending': 'Clock', 'Approved': 'CheckCircle', 'Open': 'FileText', 'Converted': 'ArrowRight', 'Cancelled': 'Ban'};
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
  final label = {'GST': 'GST', 'ADV': 'Advance', 'OB': 'Opening'}[b] ?? 'Cash';
  final (fg, bg, bd) = switch (b) {
    'GST' => (c.info, c.infoBg, c.infoBd),
    'ADV' => (c.vio, c.vioBg, c.vioBd),
    'OB' => (c.tx2, c.mutedBg, c.bdIn),
    _ => (c.warn, c.warnBg, c.warnBd),
  };
  return Tag(label, icon: ic[b] ?? 'Banknote', fg: fg, bg: bg, border: bd);
}

String initials(dynamic n) {
  final w = str(n.toString().isEmpty ? '?' : n).split(RegExp(r'\s+')).where((x) => x.isNotEmpty).map((x) => x[0]).join();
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
  const Avatar(this.name, {super.key, this.size = 24, this.radius = 999, this.font = 9.5, this.brand = false, this.k = false});
  @override
  Widget build(BuildContext context) {
    final n = hashN(name) % 6;
    final g = brand || (k && n == 0) ? [C.logo, C.ac] : k ? _kGrad[n - 1] : _avGrad[n];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(math.min(radius, size / 2)), gradient: LinearGradient(colors: g, begin: Alignment.topLeft, end: Alignment.bottomRight)),
      child: Text(initials(name), style: ts(size: font, w: FontWeight.w700, color: Colors.white, ls: .2, height: 1)),
    );
  }
}

/// name with a coloured initials avatar (parties, users)
class Who extends StatelessWidget {
  final String n;
  final String? s;
  const Who(this.n, {super.key, this.s});
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Avatar(n),
        const SizedBox(width: 8),
        Flexible(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(n, style: ts(w: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
          if (s != null && s!.isNotEmpty) Text(s!, style: ts(size: Z.fsXs, color: C.mu, height: 1.1), maxLines: 1, overflow: TextOverflow.ellipsis),
        ])),
      ]);
}

// ───────── buttons ─────────
enum BtnKind { normal, primary, bad }

class Btn extends StatelessWidget {
  final String? label;
  final String? icon;
  final VoidCallback? onTap;
  final BtnKind kind;
  final bool sm, full;
  final String? tip;
  final double? height;
  const Btn(this.label, {super.key, this.icon, this.onTap, this.kind = BtnKind.normal, this.sm = false, this.full = false, this.tip, this.height});
  const Btn.primary(this.label, {super.key, this.icon, this.onTap, this.sm = false, this.full = false, this.tip, this.height}) : kind = BtnKind.primary;
  const Btn.bad(this.label, {super.key, this.icon, this.onTap, this.sm = false, this.full = false, this.tip, this.height}) : kind = BtnKind.bad;

  @override
  Widget build(BuildContext context) {
    final c = C;
    final dis = onTap == null;
    final w = Hover(
      onTap: onTap,
      cursor: dis ? SystemMouseCursors.forbidden : SystemMouseCursors.click,
      builder: (h) {
        final prim = kind == BtnKind.primary;
        final bg = prim ? (h && !dis ? c.acH : c.ac) : (h && !dis ? (kind == BtnKind.bad ? c.badBg : c.mutedBg) : c.card);
        final bd = prim ? (h && !dis ? c.acH : c.ac) : (h && !dis ? (kind == BtnKind.bad ? c.badBd : c.bdInH) : c.bdIn);
        final fg = prim ? Colors.white : kind == BtnKind.bad ? c.bad : c.tx;
        final icCol = prim ? Colors.white : kind == BtnKind.bad ? c.bad : c.mu;
        return Opacity(
          opacity: dis ? .5 : 1,
          child: Container(
            height: height ?? (full ? 40 : sm ? 26 : Z.hBtn),
            padding: EdgeInsets.symmetric(horizontal: sm ? 9 : (label == null || label!.isEmpty ? 8 : 14)),
            decoration: BoxDecoration(
              color: bg,
              border: Border.all(color: bd),
              borderRadius: BorderRadius.circular(sm ? 7 : 8),
              boxShadow: prim ? [BoxShadow(color: c.ac.withValues(alpha: .32), offset: const Offset(0, 2), blurRadius: 6)] : null,
            ),
            child: Row(mainAxisSize: full ? MainAxisSize.max : MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
              if (icon != null) Ic(icon!, size: sm ? 12 : 14, color: icCol),
              if (icon != null && label != null && label!.isNotEmpty) SizedBox(width: sm ? 4 : 7),
              if (label != null && label!.isNotEmpty) Text(label!, style: ts(size: full ? 13 : (sm ? Z.fsSm : Z.fs), w: FontWeight.w600, color: fg, ls: 0, height: 1.2)),
            ]),
          ),
        );
      },
    );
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
  const IconBtn(this.icon, {super.key, this.onTap, this.tip, this.size = 17, this.box = 30, this.badge, this.border = false});
  @override
  Widget build(BuildContext context) {
    final w = Hover(
        onTap: onTap,
        builder: (h) => Container(
              width: box,
              height: box,
              decoration: BoxDecoration(color: h ? C.mutedBg : Colors.transparent, borderRadius: BorderRadius.circular(8), border: Border.all(color: border ? C.bd : Colors.transparent)),
              child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [Ic(icon, size: size, color: h ? C.tx : C.mu), if (badge != null) Positioned(top: -2, right: -4, child: badge!)]),
            ));
    return tip != null ? Tooltip(message: tip!, child: w) : w;
  }
}

class LinkBtn extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  const LinkBtn(this.text, {super.key, this.onTap});
  @override
  Widget build(BuildContext context) => Hover(onTap: onTap, builder: (h) => Text(text, style: ts(color: C.acTx, w: FontWeight.w600, deco: h ? TextDecoration.underline : null)));
}

// ───────── cards ─────────
class AppCard extends StatelessWidget {
  final String? title;
  final String? ic;
  final Widget? action;
  final Widget child;
  final EdgeInsets? pad;
  const AppCard({super.key, this.title, this.ic, this.action, required this.child, this.pad});
  @override
  Widget build(BuildContext context) {
    final icon = ic ?? (title != null ? iconFor(title!)[0] : 'FileText');
    final p = isPhone(context) ? 12.0 : Z.pad; // phone: less padding, so nested cards do not waste width
    return Container(
      decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (title != null)
          Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: EdgeInsets.fromLTRB(p, 9, p, 10),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.bdCard))),
            child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 6, spacing: 8, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 28, height: 28, decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(8)), alignment: Alignment.center, child: Ic(icon, size: 14, color: C.acIc)),
                const SizedBox(width: 8),
                Text(title!, style: ts(size: Z.fs + 1.5, w: FontWeight.w600)),
              ]),
              if (action != null) action!,
            ]),
          ),
        Padding(padding: pad ?? EdgeInsets.fromLTRB(p, title != null ? 12 : p, p, p), child: child),
      ]),
    );
  }
}

/// KPI tile (.card.stat)
class Stat extends StatelessWidget {
  final String k;
  final String v;
  final String? sub, ic, c, tone;
  final VoidCallback? on;
  final bool loading;
  const Stat({super.key, required this.k, required this.v, this.sub, this.ic, this.c, this.tone, this.on, this.loading = false});
  static const _tint = {'IndianRupee': 'blue', 'FileText': 'teal', 'Banknote': 'green', 'Percent': 'amber', 'Clock': 'amber', 'Landmark': 'purple', 'Package': 'blue', 'TrendingDown': 'rose', 'TrendingUp': 'green', 'Users': 'teal', 'ShoppingCart': 'amber', 'Receipt': 'blue', 'Wallet': 'purple', 'Scale': 'purple', 'Calendar': 'teal', 'Truck': 'amber', 'ArrowDownLeft': 'green', 'ArrowUpRight': 'blue'};
  @override
  Widget build(BuildContext context) {
    final auto = iconFor(k);
    final icon = ic ?? auto[0];
    final col = c ?? (tone == 'bad' ? 'rose' : tone == 'ok' ? 'green' : _tint[icon] ?? auto[1]);
    final phone = isPhone(context);
    final size = phone ? (v.length > 13 ? 14.0 : v.length > 10 ? 15.5 : 18.0) : (v.length > 15 ? 13.5 : v.length > 12 ? 15.0 : Z.fsBig);
    if (phone) {
      // phone: a compact two-up card, icon on top, value can shrink to fit
      return Material(
        color: C.card,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: on,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            decoration: BoxDecoration(border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                if (!loading) Tile(icon, c: col, box: 30, icon: 15, radius: 9),
                const Spacer(),
                if (on != null) Ic('ChevronRight', size: 15, color: C.ph),
              ]),
              const SizedBox(height: 8),
              loading ? const Skel(70) : Text(k, style: ts(size: 12, w: FontWeight.w500, color: C.mu), maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              loading
                  ? const Skel(60, h: 16)
                  : FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(v, style: ts(size: size, w: FontWeight.w700, color: C.tx, ls: -.3, height: 1.25), maxLines: 1)),
              if (sub != null && sub!.isNotEmpty && !loading) Padding(padding: const EdgeInsets.only(top: 3), child: Text(sub!, style: ts(size: 11, color: C.mu, height: 1.3), maxLines: 2, overflow: TextOverflow.ellipsis)),
            ]),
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
          color: C.card,
          border: Border.all(color: h && on != null ? C.ac : (h ? C.bdIn : C.bdCard)),
          borderRadius: BorderRadius.circular(12),
          boxShadow: h ? const [BoxShadow(color: Color(0x2E101828), offset: Offset(0, 6), blurRadius: 18, spreadRadius: -8)] : C.sh,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              loading ? const Skel(90) : Text(k, style: ts(size: Z.fsSm, w: FontWeight.w500, color: C.mu, ls: -.05), maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              loading ? const Skel(70, h: 18) : Text(v, style: ts(size: size, w: FontWeight.w700, color: C.tx, ls: -.4, height: 1.25), maxLines: 1, overflow: TextOverflow.visible, softWrap: false),
            ])),
            const SizedBox(width: 12),
            if (!loading) AnimatedScale(scale: h ? 1.06 : 1, duration: const Duration(milliseconds: 200), child: Tile(icon, c: col)),
          ]),
          if (sub != null && sub!.isNotEmpty && !loading) Padding(padding: const EdgeInsets.only(top: 4), child: Text(sub!, style: ts(size: Z.fsXs, color: C.mu, height: 1.35))),
        ]),
      ),
    );
  }
}

/// shimmer-ish placeholder bar
class Skel extends StatelessWidget {
  final double w, h;
  const Skel(this.w, {super.key, this.h = 10});
  @override
  Widget build(BuildContext context) => Container(width: w, height: h, margin: const EdgeInsets.symmetric(vertical: 3), decoration: BoxDecoration(color: C.mutedBg, borderRadius: BorderRadius.circular(5)));
}

/// uppercase section label with a rule after it (.sec)
class Sec extends StatelessWidget {
  final String t;
  const Sec(this.t, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 6, 2, 10),
        child: Row(children: [Text(t.toUpperCase(), style: ts(size: Z.fsXs, w: FontWeight.w700, ls: .74)), const SizedBox(width: 7), Expanded(child: Container(height: 1, color: C.bd))]),
      );
}

// ───────── empty state, loaders ─────────
class EmptyArt extends StatelessWidget {
  final double w;
  const EmptyArt({super.key, this.w = 92});
  String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  @override
  Widget build(BuildContext context) {
    final cur = _hex(C.mu), card = _hex(C.card), acIc = _hex(C.acIc), hd = _hex(C.hd), c1 = _hex(C.tc('blue')), c2 = _hex(C.tc('green'));
    final svg = '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 84" fill="none">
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
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const EmptyArt(),
          const SizedBox(height: 8),
          Text(t, style: ts(w: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(s, style: ts(size: Z.fsXs, color: C.mu), textAlign: TextAlign.center),
        ]),
      );
}

class Spinner extends StatelessWidget {
  final double s;
  const Spinner({super.key, this.s = 22});
  @override
  Widget build(BuildContext context) => SizedBox(width: s, height: s, child: CircularProgressIndicator(strokeWidth: 3, color: C.ac, backgroundColor: C.acSoft2));
}

class Loader extends StatelessWidget {
  final String label;
  const Loader({super.key, this.label = 'Loading…'});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(30),
        child: Column(mainAxisSize: MainAxisSize.min, children: [const Spinner(s: 30), const SizedBox(height: 10), Text(label, style: ts(color: C.mu))]),
      );
}

// ───────── table ─────────
final _numRe = RegExp(r'^[-−]?₹');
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
  /// keep the grid on phones too (small fixed tables); otherwise phones show one card per row
  final bool phoneTable;
  const Tbl({super.key, required this.h, required this.rows, this.foot, this.empty, this.loading = false, this.minWidth, this.maxHeight, this.numCols, this.onRow, this.phoneTable = false});

  static bool _blank(dynamic v) => v == null || (v is String && (v.trim().isEmpty || v.trim() == '–' || v.trim() == '—'));
  static String _hs(dynamic x) => x is String ? x : (x is Text ? (x.data ?? '') : '');

  Widget _val(dynamic c, {bool strong = false, double size = 13.5, Color? color}) {
    if (c is Text) return c;
    if (c is Widget) return FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: c);
    return Text(c is double ? numStr(c) : str(c), style: ts(size: size, w: strong ? FontWeight.w700 : FontWeight.w500, color: color ?? C.tx), maxLines: 2, overflow: TextOverflow.ellipsis);
  }

  /// phone: every row as a card — title, the main amount on the right, the other columns as label / value pairs, actions at the bottom
  Widget _cards(List<bool> nc, bool skeleton) {
    final heads = [for (final x in h) _hs(x)];
    final skip = {for (var j = 0; j < heads.length; j++) if (RegExp(r'^(s\.? ?no|#|sr\.? ?no)$', caseSensitive: false).hasMatch(heads[j].trim())) j};
    // the amount shown top-right: the last number column that has a header
    int amt = -1;
    for (var j = heads.length - 1; j >= 0; j--) {
      if (nc[j] && heads[j].isNotEmpty && !skip.contains(j)) {
        amt = j;
        break;
      }
    }
    Widget card(List<dynamic> r, int i, {bool foot = false}) {
      final cols = [for (var j = 0; j < heads.length; j++) if (!skip.contains(j)) j];
      dynamic at(int j) => j < r.length ? r[j] : '';
      // title: the party / name / product column when there is one, else the first filled column
      var title = -1;
      for (final re in [RegExp(r'party|customer|supplier', caseSensitive: false), RegExp(r'name|product|item', caseSensitive: false), RegExp(r'account|user|godown|category|month', caseSensitive: false)]) {
        title = cols.firstWhere((j) => j != amt && !_blank(at(j)) && re.hasMatch(heads[j]), orElse: () => -1);
        if (title >= 0) break;
      }
      if (title < 0) title = cols.firstWhere((j) => j != amt && !_blank(at(j)) && heads[j].isNotEmpty, orElse: () => -1);
      final actions = [for (final j in cols) if (heads[j].isEmpty && at(j) is Widget) at(j)];
      final pairs = [for (final j in cols) if (j != title && j != amt && heads[j].isNotEmpty && !_blank(at(j))) j];
      final body = Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(color: foot ? C.hd : C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: title >= 0 ? DefaultTextStyle.merge(style: ts(size: 14.5, w: FontWeight.w700), child: _val(at(title), strong: true, size: 14.5)) : const SizedBox()),
            if (amt >= 0 && !_blank(at(amt))) ...[
              const SizedBox(width: 10),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                _val(at(amt), strong: true, size: 15),
                Text(heads[amt], style: ts(size: 10.5, color: C.mu)),
              ]),
            ],
          ]),
          if (pairs.isNotEmpty) ...[
            const SizedBox(height: 8),
            LayoutBuilder(builder: (_, cs) {
              final w = (cs.maxWidth - 12) / 2;
              return Wrap(spacing: 12, runSpacing: 8, children: [
                for (final j in pairs)
                  SizedBox(
                    width: w,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(heads[j], style: ts(size: 10.5, color: C.mu, w: FontWeight.w600, ls: .2), maxLines: 1, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 1),
                      at(j) is Widget && at(j) is! Text
                          ? Align(alignment: Alignment.centerLeft, child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: at(j) as Widget))
                          : _val(at(j), size: 13),
                    ]),
                  ),
              ]);
            }),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, children: [for (final a in actions) a as Widget]),
          ],
        ]),
      );
      if (onRow == null || foot) return body;
      return GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => onRow!(i), child: body);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (skeleton)
        for (var i = 0; i < 4; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Skel(140.0 - i * 12), const SizedBox(height: 10), Skel(90.0 + i * 9)]),
          )
      else
        for (var i = 0; i < rows.length; i++) Padding(padding: const EdgeInsets.only(bottom: 8), child: card(rows[i], i)),
      if (!loading && rows.isEmpty)
        Container(decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12)), child: Empty(t: empty ?? 'No records')),
      if (foot != null && rows.isNotEmpty) card(foot!, -1, foot: true),
    ]);
  }

  Widget _cell(dynamic c, bool num, {bool head = false, bool footCell = false}) {
    Widget w;
    if (c is Widget) {
      // a widget cell never shows the overflow stripes: if the column comes out a few pixels short it scales down instead
      w = c is Text ? c : FittedBox(fit: BoxFit.scaleDown, alignment: num ? Alignment.centerRight : Alignment.centerLeft, child: c);
    } else {
      final s = c is double ? numStr(c) : str(c);
      w = Text(s,
          softWrap: false,
          style: head
              ? ts(size: Z.fsXs + .5, w: FontWeight.w600, color: C.mu, ls: .44)
              : ts(w: footCell ? FontWeight.w600 : FontWeight.w400, color: C.tx));
    }
    if (head && c is String) w = Text(c.toUpperCase(), softWrap: false, style: ts(size: Z.fsXs + .5, w: FontWeight.w600, color: C.mu, ls: .44));
    return Container(
      padding: EdgeInsets.symmetric(vertical: head ? 9 : Z.tdV, horizontal: Z.tdH),
      alignment: num ? Alignment.centerRight : Alignment.centerLeft,
      child: w,
    );
  }

  @override
  Widget build(BuildContext context) {
    final nc = List<bool>.generate(h.length, (j) {
      if (numCols != null) return numCols!.contains(j);
      if (rows.isEmpty) return false;
      final n = rows.where((r) => j < r.length && _isNumCell(r[j])).length;
      return n >= math.max(1, rows.length * .6);
    });
    final skeleton = loading && rows.isEmpty;
    if (isPhone(context) && !phoneTable) return _cards(nc, skeleton);
    final trows = <TableRow>[
      TableRow(decoration: BoxDecoration(color: C.hd, border: Border(bottom: BorderSide(color: C.bd))), children: [for (var j = 0; j < h.length; j++) _cell(h[j], nc[j], head: true)]),
      if (skeleton)
        for (var i = 0; i < 6; i++)
          TableRow(decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.bdCard))), children: [
            for (var j = 0; j < h.length; j++) Padding(padding: EdgeInsets.symmetric(vertical: Z.tdV + 4, horizontal: Z.tdH), child: Align(alignment: Alignment.centerLeft, child: Skel(30.0 + ((i * 17 + j * 29) % 42))))
          ])
      else
        for (var i = 0; i < rows.length; i++)
          TableRow(decoration: BoxDecoration(border: Border(bottom: BorderSide(color: i == rows.length - 1 && foot == null ? Colors.transparent : C.bdCard))), children: [
            for (var j = 0; j < h.length; j++)
              onRow != null
                  ? GestureDetector(onTap: () => onRow!(i), child: _cell(j < rows[i].length ? rows[i][j] : '', nc[j]))
                  : _cell(j < rows[i].length ? rows[i][j] : '', nc[j])
          ]),
      if (foot != null && rows.isNotEmpty)
        TableRow(decoration: BoxDecoration(color: C.hd, border: Border(top: BorderSide(color: C.bdIn))), children: [
          for (var j = 0; j < h.length; j++) _cell(j < foot!.length ? foot![j] : '', nc[j] || (j < foot!.length && _isNumCell(foot![j])), footCell: true)
        ]),
    ];
    return LayoutBuilder(builder: (ctx, cons) {
      final avail = cons.maxWidth.isFinite ? cons.maxWidth : 800.0;
      Widget table = Table(defaultColumnWidth: const IntrinsicColumnWidth(flex: 1), defaultVerticalAlignment: TableCellVerticalAlignment.middle, children: trows);
      table = SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(constraints: BoxConstraints(minWidth: math.max(avail - 2, minWidth ?? 0)), child: IntrinsicWidth(child: table)),
      );
      if (maxHeight != null) table = ConstrainedBox(constraints: BoxConstraints(maxHeight: maxHeight!), child: SingleChildScrollView(child: table));
      return Container(
        decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(8)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          table,
          if (!loading && rows.isEmpty) Empty(t: empty ?? 'No records'),
        ]),
      );
    });
  }
}

// ───────── segmented control & tabs ─────────
class Seg extends StatelessWidget {
  final String v;
  final void Function(String) c;
  final List<List<String>> o; // [value, label, icon?]
  const Seg({super.key, required this.v, required this.c, required this.o});
  // phone: slides sideways instead of running off the screen
  @override
  Widget build(BuildContext context) => isPhone(context) ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: _seg()) : _seg();

  Widget _seg() => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: C.tabList, borderRadius: BorderRadius.circular(9)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final x in o)
            Padding(
              padding: const EdgeInsets.only(right: 2),
              child: Hover(
                onTap: () => c(x[0]),
                builder: (h) {
                  final on = v == x[0];
                  return Container(
                    height: 24,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                        color: on ? C.card : (h ? C.card.withValues(alpha: .5) : Colors.transparent),
                        border: Border.all(color: on ? C.bd : Colors.transparent),
                        borderRadius: BorderRadius.circular(7),
                        boxShadow: on ? C.sh : null),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (x.length > 2) ...[Ic(x[2], size: 13, color: on ? C.tx : C.mu), const SizedBox(width: 5)],
                      Text(x[1], style: ts(w: on ? FontWeight.w600 : FontWeight.w500, ls: 0, height: 1.2)),
                    ]),
                  );
                },
              ),
            ),
        ]),
      );
}

class TabsBar extends StatelessWidget {
  final String v;
  final void Function(String) c;
  final List<List<String>> o;
  const TabsBar({super.key, required this.v, required this.c, required this.o});
  @override
  Widget build(BuildContext context) => isPhone(context) ? _PhoneTabs(v: v, c: c, o: o) : Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.bd))),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (var i = 0; i < o.length; i++)
              Tooltip(
                message: 'Alt + ${i + 1}',
                waitDuration: const Duration(milliseconds: 600),
                child: Hover(
                  onTap: () => c(o[i][0]),
                  builder: (h) {
                    final on = v == o[i][0];
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                          color: h && !on ? C.ac.withValues(alpha: .06) : Colors.transparent, border: Border(bottom: BorderSide(color: on ? C.ac : Colors.transparent, width: 2))),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (o[i].length > 2) ...[Ic(o[i][2], size: 15, color: on ? C.acTx : C.mu), const SizedBox(width: 6)],
                        Text(o[i][1], style: ts(w: on ? FontWeight.w600 : FontWeight.w500, color: on ? C.acTx : C.tx2)),
                      ]),
                    );
                  },
                ),
              ),
          ]),
        ),
      );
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
        final sp = c != null && c.mounted ? Scrollable.maybeOf(c)?.position : null;
        if (ro != null && sp != null) sp.ensureVisible(ro, alignment: .5, duration: const Duration(milliseconds: 200));
      });
  @override
  void initState() {
    super.initState();
    _show();
  }

  @override
  void didUpdateWidget(_PhoneTabs old) {
    super.didUpdateWidget(old);
    if (old.v != widget.v) _show();
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SizedBox(
          height: 38,
          // a Row in a scroll view (not a ListView): the tabs often sit inside a Wrap, which gives no width limit
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (var i = 0; i < widget.o.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                () {
                  final x = widget.o[i], sel = widget.v == x[0];
                  return Material(
                    key: sel ? on : null,
                    color: sel ? C.ac : C.card,
                    shape: StadiumBorder(side: BorderSide(color: sel ? C.ac : C.bd)),
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () => widget.c(x[0]),
                      child: Container(
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        alignment: Alignment.center,
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (x.length > 2) ...[Ic(x[2], size: 15, color: sel ? Colors.white : C.tx2), const SizedBox(width: 6)],
                          Text(x[1], style: ts(size: 13.5, w: sel ? FontWeight.w700 : FontWeight.w500, color: sel ? Colors.white : C.tx2)),
                        ]),
                      ),
                    ),
                  );
                }(),
              ],
            ]),
          ),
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
  final r = RegExp(r'^(?:please\s+)?(?:enter|select|choose|pick|fill(?: in)?|type|give|add)\s+(?:the|a|an)?\s*(.+?)\.?$', caseSensitive: false).firstMatch(m);
  if (r == null || RegExp(r'valid|number|more|less|between|at least|first|before|after|correct|only|cannot|must|different|\bor\b|\.xls', caseSensitive: false).hasMatch(m)) return m;
  return '${_cap1(r.group(1)!.trim())} is missing';
}

final _okRe = RegExp(r'^(Saved|Done|Received|Approved|Created|Added|Updated|Deleted|Imported|Recorded|Transferred|Copied|Moved|Restored|Accepted|Paid|Sent|Logged in)\b|approved|success', caseSensitive: false);
final _infoRe = RegExp(r'^(please\s+)?(enter|select|choose|pick|fill|type|give|add at least)\b|is missing|is required|are missing', caseSensitive: false);

/// every successful action shows a green message; the same text goes into the activity log
void notify(String m, [String? t]) {
  final k = t ?? (_okRe.hasMatch(m) ? 'ok' : _infoRe.hasMatch(m) ? 'info' : 'bad');
  final msg = k == 'ok' ? m : friendly(m);
  Toasts.push(msg, k == 'bad' && _infoRe.hasMatch(msg) ? 'info' : k);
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
        child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final x in l) _ToastCard(x, key: ValueKey(x.id), maxW: phone ? (mq.size.width - 56).clamp(200, 340).toDouble() : 380),
        ]),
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
    final tone = x.t == 'ok' ? C.ok : x.t == 'info' ? C.warn : C.bad;
    final soft = x.t == 'ok' ? C.okBg : x.t == 'info' ? C.warnBg : C.badBg;
    final title = x.t == 'ok' ? 'Done' : x.t == 'info' ? 'Please check' : 'Something went wrong';
    final curve = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curve,
      child: SlideTransition(
        position: Tween(begin: const Offset(.25, 0), end: Offset.zero).animate(curve),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => Toasts.list.value = Toasts.list.value.where((y) => y.id != x.id).toList(),
              child: Container(
                constraints: BoxConstraints(maxWidth: widget.maxW, minWidth: 200),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: C.card,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: C.bd),
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: .14), blurRadius: 24, offset: const Offset(0, 8))],
                ),
                child: IntrinsicHeight(
                  child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Container(width: 4, color: tone),
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
                        child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Container(
                              width: 28,
                              height: 28,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(color: soft, shape: BoxShape.circle),
                              child: Ic(x.t == 'ok' ? 'Check' : x.t == 'info' ? 'Info' : 'AlertCircle', size: 15, color: tone)),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                              Text(title, style: ts(size: 12.5, w: FontWeight.w700, color: tone)),
                              const SizedBox(height: 1),
                              Text(x.m, style: ts(size: 13, w: FontWeight.w500)),
                            ]),
                          ),
                          const SizedBox(width: 6),
                          Ic('X', size: 14, color: C.mu),
                        ]),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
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
  @override
  void initState() {
    super.initState();
    Api.busy.addListener(_ch);
  }

  void _ch() {
    if (Api.busy.value > 0) {
      t ??= Timer(const Duration(milliseconds: 150), () {
        if (mounted && Api.busy.value > 0) setState(() => on = true);
      });
    } else {
      t?.cancel();
      t = null;
      if (on && mounted) setState(() => on = false);
    }
  }

  @override
  void dispose() {
    Api.busy.removeListener(_ch);
    t?.cancel();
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
                      decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14), border: Border.all(color: C.bd), boxShadow: C.shPop),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.6, color: C.ac, backgroundColor: C.acSoft)),
                        const SizedBox(width: 12),
                        Text('Saving, please wait…', style: ts(w: FontWeight.w600)),
                      ]),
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

String capitalizeWords(String s) => s.replaceAllMapped(RegExp(r'(^|[\s,.\-\/()#&_]+)([a-zA-Z])'), (m) => '${m.group(1)}${m.group(2)!.toUpperCase()}');

/// options for a select: [value, label, small text]
typedef Opt = List<String>;
List<Opt> opts(List<dynamic> o) => o.map((x) => x is List ? <String>[str(x[0]), str(x.length > 1 ? (x[1] ?? x[0]) : x[0]), x.length > 2 ? str(x[2]) : ''] : <String>[str(x), str(x), '']).toList();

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
  });
  @override
  State<Fld> createState() => _FldState();
}

class _FldState extends State<Fld> {
  late final TextEditingController ctl = TextEditingController(text: str(widget.v));
  final focus = FocusNode();
  bool showPw = false;
  @override
  void didUpdateWidget(Fld old) {
    super.didUpdateWidget(old);
    final nv = str(widget.v);
    if (ctl.text != nv && !(focus.hasFocus && _same(ctl.text, nv))) {
      ctl.value = TextEditingValue(text: nv, selection: TextSelection.collapsed(offset: nv.length));
    }
  }

  bool _same(String a, String b) => a.toLowerCase() == b.toLowerCase();

  bool get _excluded {
    final l = widget.l;
    return widget.noCaps || const ['password', 'number', 'date', 'time', 'email'].contains(widget.t) || RegExp(r'email|gst|phone|mobile|code|hsn|ifsc|account\s*no|pan|url|upi|website', caseSensitive: false).hasMatch(l);
  }

  @override
  void dispose() {
    ctl.dispose();
    focus.dispose();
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
          input = Combo(v: str(widget.v), c: widget.c, o: widget.o!, ns: widget.ns, dis: widget.dis, err: e.isNotEmpty, ph: widget.ph ?? 'Select', autoFocus: widget.autoFocus, remote: widget.remote, onNew: widget.onNew);
        } else {
          input = _input(e.isNotEmpty, good);
        }
        return SizedBox(
          width: widget.width,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: widget.l, style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2, ls: .1)),
                  if (widget.req) TextSpan(text: ' *', style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.bad)),
                ])),
              ),
              input,
              if (e.isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 3), child: Text(friendly(e), style: ts(size: Z.fsXs, w: FontWeight.w500, color: C.bad)))
              else if (good)
                Padding(padding: const EdgeInsets.only(top: 3), child: Row(children: [Ic('CheckCircle', size: 12, color: C.ok), const SizedBox(width: 4), Flexible(child: Text(widget.okm!, style: ts(size: Z.fsXs, color: C.ok)))]))
              else if (widget.hint != null && widget.hint!.isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 3), child: Text(widget.hint!, style: ts(size: Z.fsXs, color: C.mu))),
            ]),
          ),
        );
      },
    );
  }

  Widget _input(bool err, bool good) {
    final t = widget.t;
    if (t == 'date') {
      return DateBox(v: str(widget.v), c: widget.c, dis: widget.dis, err: err);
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
      keyboardType: t == 'number' ? const TextInputType.numberWithOptions(decimal: true) : multi ? TextInputType.multiline : TextInputType.text,
      inputFormatters: [if (t == 'number') FilteringTextInputFormatter.allow(RegExp(r'[0-9.\-]'))],
      textInputAction: multi ? TextInputAction.newline : TextInputAction.next,
      onSubmitted: (_) => FocusScope.of(context).nextFocus(),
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
      decoration: inputDeco(ph: widget.ph, err: err, good: good, dis: widget.dis, suffix: t == 'password' ? GestureDetector(onTap: () => setState(() => showPw = !showPw), child: Padding(padding: const EdgeInsets.all(8), child: Ic(showPw ? 'EyeOff' : 'Eye', size: 15, color: C.mu))) : null),
    );
    final box = multi ? field : SizedBox(height: Z.hIn, child: field);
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
              decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(10), boxShadow: C.shPop),
              child: ListView(padding: const EdgeInsets.all(4), shrinkWrap: true, children: [
                for (final x in list) Hover(onTap: () => onSel(x), builder: (h) => Container(color: h ? C.acSoft : null, padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7), child: Text(x, style: ts()))),
              ]),
            ),
          ),
        ),
      );
    }
    return box;
  }
}

InputDecoration inputDeco({String? ph, bool err = false, bool good = false, bool dis = false, Widget? suffix, Widget? prefix}) {
  OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: c, width: w));
  return InputDecoration(
    isDense: true,
    hintText: ph,
    counterText: '',
    hintStyle: ts(color: C.ph),
    filled: true,
    fillColor: dis ? C.mutedBg : C.card,
    contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
    enabledBorder: b(err ? C.bad : good ? C.okBd : C.bdIn),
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
class DateBox extends StatelessWidget {
  final String v;
  final void Function(String) c;
  final bool dis, err;
  final String? min, max;
  final double? width;
  const DateBox({super.key, required this.v, required this.c, this.dis = false, this.err = false, this.min, this.max, this.width});
  String _show(String d) => RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(d) ? '${d.substring(8, 10)}/${d.substring(5, 7)}/${d.substring(0, 4)}' : 'dd/mm/yyyy';
  @override
  Widget build(BuildContext context) => Hover(
        onTap: dis
            ? null
            : () async {
                final first = DateTime.tryParse(min ?? '') ?? DateTime(2000), last = DateTime.tryParse(max ?? '') ?? DateTime(2100);
                var init = DateTime.tryParse(v) ?? DateTime.now();
                if (init.isBefore(first)) init = first;
                if (init.isAfter(last)) init = last;
                final r = await showDatePicker(
                  context: context,
                  initialDate: init,
                  firstDate: first.isAfter(last) ? last : first,
                  lastDate: last,
                  builder: (ctx, child) => Theme(data: buildTheme(), child: child!),
                );
                if (r != null) c(ymd(r));
              },
        builder: (h) => Container(
          width: width,
          height: Z.hIn,
          padding: const EdgeInsets.only(left: 10, right: 8),
          decoration: BoxDecoration(color: dis ? C.mutedBg : C.card, border: Border.all(color: err ? C.bad : (h ? C.bdInH : C.bdIn)), borderRadius: BorderRadius.circular(8)),
          child: Row(mainAxisSize: width == null ? MainAxisSize.max : MainAxisSize.min, children: [
            Expanded(child: Text(_show(v), style: ts(size: Z.fsSm, color: v.isEmpty ? C.ph : C.tx), maxLines: 1)),
            const SizedBox(width: 6),
            Ic('Calendar', size: 14, color: C.tx2),
          ]),
        ),
      );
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
  const Combo({super.key, required this.v, required this.c, required this.o, this.ns = false, this.dis = false, this.err = false, this.ph = 'Select', this.blank = 'Select', this.minWidth, this.width, this.remote, this.onNew, this.openOnFocus = false, this.autoFocus = false});
  @override
  State<Combo> createState() => _ComboState();
}

class _ComboState extends State<Combo> {
  final link = LayerLink();
  final ctl = OverlayPortalController();
  final q = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();
  int hi = 0, lim = 10;
  bool up = false;
  // remote
  List<Opt> remRows = [];
  int remPage = 0, remTotal = 0, remKey = 0;
  bool remBusy = false, remErr = false;
  Timer? deb;

  List<Opt> get all => [if (!widget.ns) ['', widget.blank, ''], ...opts(widget.o)];
  Opt? get cur => all.where((x) => x[0] == widget.v).firstOrNull;
  List<Opt> get list {
    if (widget.remote != null) {
      final pinned = all.where((x) => x[0].startsWith('__') || (x[0] == '' && q.text.isEmpty)).toList();
      return [...pinned, ...remRows];
    }
    final words = q.text.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return all;
    return all.where((x) => x[0] != '' && words.every((w) => '${x[1]} ${x[2]}'.toLowerCase().contains(w))).toList();
  }

  @override
  void initState() {
    super.initState();
    focus.addListener(() {
      if (!focus.hasFocus) {
        Future.delayed(const Duration(milliseconds: 160), () {
          if (mounted && !focus.hasFocus) _close();
        });
      } else if (widget.openOnFocus) {
        _show();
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
    final byId = {for (final x in all) x[0]: x};
    return byId[str(r['id'])] ?? [str(r['id']), str(r['name']), [r['code'], r['mobile'], r['unit']].where((x) => truthy(x)).map(str).join(' · ')];
  }

  void _fetch(int page) {
    final src = remoteSources[widget.remote];
    if (src == null) return;
    final k = ++remKey;
    setState(() => remBusy = true);
    src(q.text, page).then((d) {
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
    }).catchError((_) {
      if (k == remKey && mounted) setState(() { remBusy = false; remErr = true; });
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
      final below = scr.height - pos.dy - box.size.height;
      up = below < 240 && pos.dy > below;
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
  Future<void> _sheet() async {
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
      builder: (_) => _PickSheet(all: all, v: widget.v, remote: widget.remote, hasNew: widget.onNew != null),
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
      if (ctl.isShowing && hi < l.length) {
        _pick(l[hi]);
      } else {
        _close();
      }
      FocusScope.of(context).nextFocus();
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.escape && ctl.isShowing) {
      _close();
      return KeyEventResult.handled;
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
          height: Z.hIn,
          child: Focus(
            onKeyEvent: _key,
            child: GestureDetector(
              onTap: () => open ? null : _show(),
              child: TextField(
                controller: open ? q : TextEditingController(text: label),
                focusNode: focus,
                enabled: !widget.dis,
                autofocus: widget.autoFocus,
                readOnly: !open,
                showCursor: open,
                textAlignVertical: TextAlignVertical.center,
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
                decoration: inputDeco(
                  ph: open ? (label.isNotEmpty ? label : 'Type to search…') : (label.isNotEmpty ? '' : widget.ph),
                  err: widget.err,
                  dis: widget.dis,
                  suffix: AnimatedRotation(turns: open ? .5 : 0, duration: const Duration(milliseconds: 150), child: Ic('ChevronDown', size: 14, color: open ? C.acTx : C.mu)),
                ).copyWith(contentPadding: const EdgeInsets.fromLTRB(11, 0, 4, 0), constraints: BoxConstraints.tightFor(height: Z.hIn)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _overlay() {
    final l = list;
    final shown = widget.remote != null ? l : l.take(lim).toList();
    final box = context.findRenderObject() as RenderBox?;
    final w0 = box?.size.width ?? 220;
    final rich = opts(widget.o).any((x) => x[2].isNotEmpty) || widget.remote != null;
    final w = math.max(w0, rich ? 420.0 : 220.0).clamp(0.0, MediaQuery.of(context).size.width - 16);
    return Positioned(
      width: w,
      child: CompositedTransformFollower(
        link: link,
        showWhenUnlinked: false,
        targetAnchor: up ? Alignment.topLeft : Alignment.bottomLeft,
        followerAnchor: up ? Alignment.bottomLeft : Alignment.topLeft,
        offset: Offset(0, up ? -2 : 2),
        child: TextFieldTapRegion(
          child: Material(
            color: Colors.transparent,
            child: Container(
              constraints: const BoxConstraints(maxHeight: 280),
              decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(10), boxShadow: C.shPop),
              child: ListView(controller: scroll, padding: const EdgeInsets.all(4), shrinkWrap: true, children: [
                for (var n = 0; n < shown.length; n++)
                  MouseRegion(
                    onEnter: (_) => setState(() => hi = n),
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: () => _pick(shown[n]),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(10, 7, 28, 7),
                        decoration: BoxDecoration(color: n == hi ? C.acSoft : Colors.transparent, borderRadius: BorderRadius.circular(7)),
                        child: Stack(children: [
                          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(shown[n][1],
                                style: ts(
                                    color: shown[n][0] == '' ? C.mu : (shown[n][0] == widget.v ? C.acTx : C.tx),
                                    w: shown[n][0] == widget.v && shown[n][0] != '' ? FontWeight.w600 : FontWeight.w400)),
                            if (shown[n][2].isNotEmpty) Text(shown[n][2], style: ts(size: Z.fsXs, color: C.mu)),
                          ]),
                          if (shown[n][0] == widget.v && shown[n][0] != '') Positioned(right: -18, top: 2, child: Ic('Check', size: 13, color: C.acTx)),
                        ]),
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
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _note(String s) => Padding(padding: const EdgeInsets.all(8), child: Text(s, style: ts(size: Z.fsXs, color: C.mu), textAlign: TextAlign.center));
}

class _PickSheet extends StatefulWidget {
  final List<Opt> all;
  final String v;
  final String? remote;
  final bool hasNew;
  const _PickSheet({required this.all, required this.v, this.remote, this.hasNew = false});
  @override
  State<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<_PickSheet> {
  final q = TextEditingController();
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
    src(q.text, p).then((d) {
      if (k != key || !mounted) return;
      final byId = {for (final x in widget.all) x[0]: x};
      final rows = (d is Map ? maps(d['rows']) : maps(d))
          .map((r) => byId[str(r['id'])] ?? <String>[str(r['id']), str(r['name']), [r['code'], r['mobile'], r['unit']].where((x) => truthy(x)).map(str).join(' · ')])
          .toList();
      setState(() {
        rem = p == 1 ? rows : [...rem, ...rows];
        page = p;
        total = d is Map && d['total'] != null ? n0(d['total']).toInt() : rows.length;
        busy = false;
        err = false;
      });
    }).catchError((_) {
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
    final words = q.text.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return widget.all;
    return widget.all.where((x) => x[0] != '' && words.every((w) => '${x[1]} ${x[2]}'.toLowerCase().contains(w))).toList();
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final l = _list;
    final shown = widget.remote != null ? l : l.take(lim).toList();
    final search = widget.remote != null || widget.all.length > 7;
    return Padding(
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom), // stays above the keyboard
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: (mq.size.height - mq.viewInsets.bottom) * (search ? .86 : .7)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 36, height: 4, margin: const EdgeInsets.only(top: 10, bottom: 8), decoration: BoxDecoration(color: C.bd, borderRadius: BorderRadius.circular(2)))),
          if (search)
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
                  prefixIcon: Icon(Icons.search, color: C.mu),
                  suffixIcon: q.text.isEmpty
                      ? null
                      : IconButton(
                          icon: Icon(Icons.close, color: C.mu, size: 20),
                          onPressed: () {
                            q.clear();
                            if (widget.remote != null) _fetch(1);
                            setState(() {});
                          }),
                  filled: true,
                  fillColor: C.hd,
                  contentPadding: const EdgeInsets.symmetric(vertical: 12),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: C.bdIn)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: C.bdIn)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: C.ac, width: 1.5)),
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
                  return msg.isEmpty ? const SizedBox(height: 4) : Padding(padding: const EdgeInsets.all(14), child: Text(msg, textAlign: TextAlign.center, style: ts(size: 13, color: C.mu)));
                }
                final x = shown[n], sel = x[0] == widget.v && x[0] != '';
                return Material(
                  color: sel ? C.acSoft : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => Navigator.of(context).pop(x),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        child: Row(children: [
                          if (x[0] == '__new') ...[Icon(Icons.add_circle_outline, size: 20, color: C.acTx), const SizedBox(width: 10)],
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                              Text(x[1], style: ts(size: 15, w: sel ? FontWeight.w700 : FontWeight.w500, color: x[0] == '' ? C.mu : (sel || x[0] == '__new' ? C.acTx : C.tx))),
                              if (x[2].isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(x[2], style: ts(size: 12.5, color: C.mu))),
                            ]),
                          ),
                          if (sel) Icon(Icons.check_circle, size: 20, color: C.acTx),
                        ]),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ]),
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
  const Select({super.key, required this.v, required this.c, required this.o, this.ph, this.blank, this.ns = false, this.width = 180, this.remote});
  @override
  Widget build(BuildContext context) => Combo(v: v, c: c, o: o, ph: ph ?? blank ?? 'Select', blank: blank ?? 'Select', ns: ns, width: width, remote: remote);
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
  const Pick({super.key, required this.l, required this.v, required this.c, required this.o, this.e, this.hint, this.req = false, this.autoFocus = false, this.remote, this.onNew});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: l, style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2)),
                if (req) TextSpan(text: ' *', style: ts(size: Z.fsSm, color: C.bad)),
              ]))),
          Combo(v: v, c: c, o: o, ph: 'Type to search…', ns: true, openOnFocus: true, err: e != null && e!.isNotEmpty, autoFocus: autoFocus, remote: remote, onNew: onNew),
          if (e != null && e!.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(e!, style: ts(size: Z.fsXs, color: C.bad, w: FontWeight.w500))),
          if ((e == null || e!.isEmpty) && hint != null && hint!.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(hint!, style: ts(size: Z.fsXs, color: C.mu))),
        ]),
      );
}

/// search box with debounce (SearchIn)
class SearchIn extends StatefulWidget {
  final String v;
  final void Function(String) c;
  final String ph;
  final double maxWidth;
  final int ms;
  const SearchIn({super.key, required this.v, required this.c, this.ph = 'Search', this.maxWidth = 300, this.ms = 350});
  @override
  State<SearchIn> createState() => _SearchInState();
}

class _SearchInState extends State<SearchIn> {
  late final ctl = TextEditingController(text: widget.v);
  Timer? t;
  String last = '';
  @override
  void initState() {
    super.initState();
    last = widget.v;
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
    t?.cancel();
    ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(maxWidth: isPhone(context) ? double.infinity : widget.maxWidth),
        child: SizedBox(
          height: Z.hIn,
          child: TextField(
            controller: ctl,
            style: ts(),
            onChanged: (v) {
              t?.cancel();
              t = Timer(Duration(milliseconds: widget.ms), () {
                last = v;
                widget.c(v);
              });
            },
            onSubmitted: (v) {
              t?.cancel();
              last = v;
              widget.c(v);
            },
            decoration: inputDeco(ph: widget.ph, prefix: Padding(padding: const EdgeInsets.only(left: 6), child: Ic('Search', size: 14, color: C.mu))),
          ),
        ),
      );
}

// ───────── modal & full-page form ─────────
Future<R?> openModal<R>(Widget Function(BuildContext ctx) build, {String? title, bool wide = false, bool page = false, double? maxWidth, bool barrier = true}) {
  if (page) {
    final inShell = shellNavKey.currentState != null && MediaQuery.sizeOf(rootCtx).width > 900;
    return (inShell ? shellNavKey.currentState! : Navigator.of(rootCtx)).push<R>(PageRouteBuilder(
      opaque: true,
      pageBuilder: (ctx, _, __) => ModalPage(title: title ?? '', wide: wide, maxWidth: maxWidth, child: Builder(builder: build)),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
      transitionDuration: const Duration(milliseconds: 150),
    ));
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
      builder: (ctx) => Padding(padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom), child: ModalSheet(title: title, child: Builder(builder: build))),
    );
  }
  return showDialog<R>(
    context: rootCtx,
    barrierColor: C.overlay,
    barrierDismissible: barrier,
    builder: (ctx) => ModalBox(title: title, wide: wide, maxWidth: maxWidth, child: Builder(builder: build)),
  );
}

/// phone bottom-sheet body for openModal
class ModalSheet extends StatelessWidget {
  final String? title;
  final Widget child;
  const ModalSheet({super.key, this.title, required this.child});
  @override
  Widget build(BuildContext context) => FormScope(
        id: context,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 8, 6),
              child: Row(children: [
                Expanded(child: Text(title!, style: ts(size: 17, w: FontWeight.w700), maxLines: 2, overflow: TextOverflow.ellipsis)),
                IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).pop(), icon: Icon(Icons.close, color: C.mu)),
              ]),
            ),
          Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), child: child)),
        ]),
      );
}

void closeModal<R>(BuildContext ctx, [R? result]) => Navigator.of(ctx).pop(result);

class ModalBox extends StatelessWidget {
  final String? title;
  final bool wide;
  final double? maxWidth;
  final Widget child;
  const ModalBox({super.key, this.title, this.wide = false, this.maxWidth, required this.child});
  @override
  Widget build(BuildContext context) {
    final ic = iconFor(title ?? '')[0];
    return Dialog(
      backgroundColor: C.card,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: C.bd)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth ?? (wide ? 880 : 520)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
          child: FormScope(
            id: context,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(children: [
                    Container(width: 28, height: 28, decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(8)), alignment: Alignment.center, child: Ic(ic, size: 14, color: C.acIc)),
                    const SizedBox(width: 8),
                    Expanded(child: Text(title!, style: ts(size: Z.fs + 2, w: FontWeight.w600))),
                    Btn(null, icon: 'X', onTap: () => Navigator.of(context).pop(), tip: 'Close'),
                  ]),
                ),
              Flexible(child: SingleChildScrollView(child: child)),
            ]),
          ),
        ),
      ),
    );
  }
}

class ModalPage extends StatelessWidget {
  final String title;
  final bool wide;
  final double? maxWidth;
  final Widget child;
  const ModalPage({super.key, required this.title, this.wide = false, this.maxWidth, required this.child});
  @override
  Widget build(BuildContext context) {
    final ic = iconFor(title)[0];
    if (isPhone(context)) {
      // phone: a native full-screen page with a back arrow and the title
      return Scaffold(
        backgroundColor: C.bg,
        appBar: AppBar(
          backgroundColor: C.card,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          shape: Border(bottom: BorderSide(color: C.bd)),
          leading: IconButton(tooltip: 'Back', icon: Icon(Icons.arrow_back, color: C.tx), onPressed: () => Navigator.of(context).maybePop()),
          titleSpacing: 0,
          title: Text(title, style: ts(size: 18, w: FontWeight.w700), overflow: TextOverflow.ellipsis),
        ),
        body: FormScope(id: context, child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 40), child: child)),
      );
    }
    return Scaffold(
      backgroundColor: C.bg,
      body: FormScope(
        id: context,
        child: Stack(children: [
          Column(children: [
            Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              decoration: BoxDecoration(color: C.card, border: Border(bottom: BorderSide(color: C.bd))),
              child: Row(children: [
                BackPill(onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 12),
                Container(width: 28, height: 28, decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(8)), alignment: Alignment.center, child: Ic(ic, size: 14, color: C.acIc)),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: ts(size: Z.fs + 2.5, w: FontWeight.w600), overflow: TextOverflow.ellipsis)),
              ]),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
                child: Center(child: ConstrainedBox(constraints: BoxConstraints(maxWidth: maxWidth ?? (wide ? 1260 : 880)), child: child)),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// the round "← Back" pill used on full-page forms and the page header
class BackPill extends StatelessWidget {
  final VoidCallback onTap;
  final String label;
  const BackPill({super.key, required this.onTap, this.label = 'Back'});
  @override
  Widget build(BuildContext context) => Hover(
        onTap: onTap,
        builder: (h) => Container(
          height: 32,
          padding: const EdgeInsets.fromLTRB(4, 0, 14, 0),
          decoration: BoxDecoration(
            color: Color.alphaBlend(C.ac.withValues(alpha: h ? .13 : .07), C.card),
            border: Border.all(color: C.ac.withValues(alpha: h ? .4 : .22)),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(color: C.card, shape: BoxShape.circle, boxShadow: const [BoxShadow(color: Color(0x1F101828), blurRadius: 2, offset: Offset(0, 1))]),
              alignment: Alignment.center,
              child: Ic('ArrowLeft', size: 14, color: C.ac),
            ),
            const SizedBox(width: 8),
            Text(label, style: ts(w: FontWeight.w600, color: C.acTx)),
          ]),
        ),
      );
}

// ───────── confirm / prompt ─────────
Future<bool> askConfirm(String msg, {String title = 'Confirm', String okText = 'OK', String cancelText = 'Cancel', bool danger = true}) async {
  final r = await showDialog<bool>(
    context: rootCtx,
    barrierColor: C.overlay,
    builder: (ctx) => ModalBox(
      title: title,
      maxWidth: 420,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final l in msg.split('\n')) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(l, style: ts(size: 14, height: 1.5)))]),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          Btn(cancelText, onTap: () => Navigator.of(ctx).pop(false)),
          const SizedBox(width: 10),
          danger ? Btn.bad(okText, onTap: () => Navigator.of(ctx).pop(true)) : Btn.primary(okText, onTap: () => Navigator.of(ctx).pop(true)),
        ]),
      ]),
    ),
  );
  return r == true;
}

Future<String?> askPrompt(String msg, {String title = 'Input required', String placeholder = '', String defaultValue = '', String okText = 'Save', String cancelText = 'Cancel'}) {
  final ctl = TextEditingController(text: defaultValue);
  return showDialog<String>(
    context: rootCtx,
    barrierColor: C.overlay,
    builder: (ctx) => ModalBox(
      title: title,
      maxWidth: 420,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.fromLTRB(0, 8, 0, 10), child: Text(msg, style: ts(size: 14, height: 1.5))),
        SizedBox(
            height: Z.hIn + 4,
            child: TextField(controller: ctl, autofocus: true, style: ts(), decoration: inputDeco(ph: placeholder), onSubmitted: (v) => Navigator.of(ctx).pop(v))),
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          Btn(cancelText, onTap: () => Navigator.of(ctx).pop(null)),
          const SizedBox(width: 10),
          Btn.primary(okText, onTap: () => Navigator.of(ctx).pop(ctl.text)),
        ]),
      ]),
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
  const FormSec({super.key, this.ic, required this.t, this.d, this.cols = 3, required this.children, this.action, this.fullRow});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 14),
        decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.bdCard))),
            child: Row(children: [
              if (ic != null) ...[
                Container(width: 30, height: 30, decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(8)), alignment: Alignment.center, child: Ic(ic!, size: 15, color: C.acIc)),
                const SizedBox(width: 10),
              ],
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(t, style: ts(size: Z.fs + 1, w: FontWeight.w600)),
                if (d != null) Text(d!, style: ts(size: Z.fsXs, color: C.mu)),
              ])),
              if (action != null) action!,
            ]),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 12), child: Grid(cols: cols, fullRow: fullRow, children: children)),
        ]),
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
  Widget build(BuildContext context) => LayoutBuilder(builder: (ctx, cons) {
        final w = cons.maxWidth;
        final n = w < 520 ? 1 : (w < 760 ? math.min(2, cols) : cols);
        final cw = (w - gapX * (n - 1)) / n;
        return Wrap(spacing: gapX, runSpacing: 2, children: [
          for (var i = 0; i < children.length; i++) SizedBox(width: (fullRow?.contains(i) ?? false) ? w : cw, child: children[i]),
        ]);
      });
}

class FormFoot extends StatelessWidget {
  final Widget? note;
  final List<Widget> children;
  const FormFoot({super.key, this.note, required this.children});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 4),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
        child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 8, children: [
          note ?? const SizedBox(),
          Row(mainAxisSize: MainAxisSize.min, children: [for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(width: 8), children[i]]]),
        ]),
      );
}

/// a keyboard key label
class Kbd extends StatelessWidget {
  final String k;
  const Kbd(this.k, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(color: C.hd, border: Border(top: BorderSide(color: C.bdIn), left: BorderSide(color: C.bdIn), right: BorderSide(color: C.bdIn), bottom: BorderSide(color: C.bdIn, width: 2)), borderRadius: BorderRadius.circular(4)),
        child: Text(k, style: ts(size: 9.5, w: FontWeight.w600, color: C.mu, height: 1)),
      );
}

// ───────── pager ─────────
const PAGE_SIZES = [10, 25, 50, 100];
int getPageSize(dynamic prefs) => 0;

class Pager extends StatelessWidget {
  final int page, pages, total;
  final void Function(int) onPage;
  final bool noLen;
  final int? size;
  final void Function(int)? onSize;
  const Pager({super.key, required this.page, required this.pages, required this.total, required this.onPage, this.noLen = false, this.size, this.onSize});
  // app-wide "Show N" (ui.jsx setPageSize): set by main.dart
  static int Function() globalSize = () => 10;
  static void Function(int) setGlobalSize = (_) {};
  @override
  Widget build(BuildContext context) {
    if (total == 0) return const SizedBox();
    final size = this.size ?? globalSize();
    final onSize = this.onSize ?? setGlobalSize;
    final P = math.max(1, pages);
    final cur = math.max(1, math.min(P, page));
    final from = math.max(1, math.min(cur - 2, P - 4)), to = math.min(P, from + 4);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 8, children: [
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text('$total records · page $cur / $P', style: ts(size: Z.fsSm, color: C.mu)),
          if (!noLen) ...[
            const SizedBox(width: 12),
            Text('Show ', style: ts(size: Z.fsSm, color: C.mu)),
            SizedBox(width: 74, child: Combo(v: str(size), c: (v) => onSize(int.parse(v)), o: PAGE_SIZES.map((n) => [str(n), str(n)]).toList(), ns: true)),
          ],
        ]),
        Wrap(spacing: 6, runSpacing: 6, children: [
          Btn('«', onTap: cur <= 1 ? null : () => onPage(1), tip: 'First page'),
          Btn('‹ Prev', onTap: cur <= 1 ? null : () => onPage(cur - 1)),
          for (var n = from; n <= to; n++) n == cur ? Btn.primary('$n', onTap: () {}) : Btn('$n', onTap: () => onPage(n)),
          Btn('Next ›', onTap: cur >= P ? null : () => onPage(cur + 1)),
          Btn('»', onTap: cur >= P ? null : () => onPage(P), tip: 'Last page'),
        ]),
      ]),
    );
  }
}

/// date-range (+ optional party) filter used on Dashboard, Reports and others.  v = {from, to, party}
class FilterBar extends StatelessWidget {
  final M v;
  final void Function(M) c;
  final List<M>? parties;
  final List<Widget> children;
  const FilterBar({super.key, required this.v, required this.c, this.parties, this.children = const []});
  @override
  Widget build(BuildContext context) {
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
      // phone: presets scroll sideways, dates share one row, party below
      Widget lbl(String t) => Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(t, style: ts(size: Z.fsXs, color: C.mu, w: FontWeight.w600)));
      return Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(14), boxShadow: C.sh),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SingleChildScrollView(scrollDirection: Axis.horizontal, child: seg),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [lbl('From'), DateBox(v: str(v['from']), c: (x) => c({...v, 'from': x}), max: truthy(v['to']) ? str(v['to']) : null)])),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [lbl('To'), DateBox(v: str(v['to']), c: (x) => c({...v, 'to': x}), min: truthy(v['from']) ? str(v['from']) : null)])),
          ]),
          if (parties != null) ...[
            const SizedBox(height: 10),
            lbl('Party'),
            Combo(
              v: str(v['party']),
              c: (x) => c({...v, 'party': x}),
              o: parties!.map((p) => [p['id'], p['name'], [p['code'], p['mobile'], p['group'] ?? p['area']].where(truthy).map(str).join(' · ')]).toList(),
              blank: 'All parties',
              ph: 'All parties',
              remote: 'parties',
            ),
          ],
          if (children.isNotEmpty) ...[const SizedBox(height: 10), Wrap(spacing: 8, runSpacing: 8, children: children)],
        ]),
      );
    }
    Widget partyBox(double w) => Row(mainAxisSize: MainAxisSize.min, children: [
          Ic('Users', size: 14, color: C.mu),
          const SizedBox(width: 6),
          Text('Party', style: ts(size: Z.fsSm, color: C.mu)),
          const SizedBox(width: 6),
          Combo(
            v: str(v['party']),
            c: (x) => c({...v, 'party': x}),
            o: parties!.map((p) => [p['id'], p['name'], [p['code'], p['mobile'], p['group'] ?? p['area']].where(truthy).map(str).join(' · ')]).toList(),
            blank: 'All parties',
            ph: 'Search party by name, code or mobile',
            width: w,
            remote: 'parties',
          ),
        ]);
    // dates on the first row; party search with the page's buttons (Refresh, New Challan) on the second
    final second = parties != null && children.isNotEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
      child: second
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 6, children: [
                seg,
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Ic('Calendar', size: 14, color: C.mu),
                  const SizedBox(width: 6),
                  Text('From', style: ts(size: Z.fsSm, color: C.mu)),
                  const SizedBox(width: 6),
                  DateBox(v: str(v['from']), c: (x) => c({...v, 'from': x}), width: 128, max: truthy(v['to']) ? str(v['to']) : null),
                ]),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('To', style: ts(size: Z.fsSm, color: C.mu)),
                  const SizedBox(width: 6),
                  DateBox(v: str(v['to']), c: (x) => c({...v, 'to': x}), width: 128, min: truthy(v['from']) ? str(v['from']) : null),
                ]),
              ]),
              Container(height: 1, color: C.bdCard, margin: const EdgeInsets.symmetric(vertical: 6)),
              LayoutBuilder(
                builder: (_, bc) => Row(children: [
                  partyBox((bc.maxWidth - 340).clamp(180, 380).toDouble()),
                  const Spacer(),
                  Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: children),
                ]),
              ),
            ])
          : _withTrail(Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 6, children: [
        seg,
        Row(mainAxisSize: MainAxisSize.min, children: [
          Ic('Calendar', size: 14, color: C.mu),
          const SizedBox(width: 6),
          Text('From', style: ts(size: Z.fsSm, color: C.mu)),
          const SizedBox(width: 6),
          DateBox(v: str(v['from']), c: (x) => c({...v, 'from': x}), width: 128, max: truthy(v['to']) ? str(v['to']) : null),
        ]),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Text('To', style: ts(size: Z.fsSm, color: C.mu)),
          const SizedBox(width: 6),
          DateBox(v: str(v['to']), c: (x) => c({...v, 'to': x}), width: 128, min: truthy(v['from']) ? str(v['from']) : null),
        ]),
        if (parties != null && children.isEmpty) partyBox(220),
      ])),
    );
  }

  // desktop: the page's own buttons (Refresh, New Challan, Export…) stay on the filter row, at the right
  Widget _withTrail(Widget w) => children.isEmpty
      ? w
      : Row(children: [
          Expanded(child: w),
          const SizedBox(width: 8),
          Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: children),
        ]);
}

/// totals box (.totals)
class Totals extends StatelessWidget {
  final List<List<dynamic>> rows; // [label, value, grand?]
  const Totals(this.rows, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: C.hd, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(12)),
        child: Column(children: [
          for (final r in rows)
            Container(
              padding: EdgeInsets.only(top: r.length > 2 && r[2] == true ? 7 : 3, bottom: 3),
              margin: EdgeInsets.only(top: r.length > 2 && r[2] == true ? 4 : 0),
              decoration: r.length > 2 && r[2] == true ? BoxDecoration(border: Border(top: BorderSide(color: C.bd))) : null,
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                Text(str(r[0]), style: ts(size: r.length > 2 && r[2] == true ? 14 : Z.fs)),
                r[1] is Widget ? r[1] as Widget : Text(str(r[1]), style: ts(w: FontWeight.w600, size: r.length > 2 && r[2] == true ? 14 : Z.fs)),
              ]),
            ),
        ]),
      );
}

/// a row of children with wrapping (React's `.row.wrap`)
Widget rowWrap(List<Widget> children, {double spacing = 10, double run = 6, WrapCrossAlignment cross = WrapCrossAlignment.center}) =>
    Wrap(spacing: spacing, runSpacing: run, crossAxisAlignment: cross, children: children);

/// show a long text cut with an ellipsis (table cells)
Widget cut(String s, double maxW, {FontWeight w = FontWeight.w400, Color? color}) => ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxW),
      child: Tooltip(message: s, waitDuration: const Duration(milliseconds: 600), child: Text(s.isEmpty ? '–' : s, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(w: w, color: color))),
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
  const CheckTile({super.key, this.value, this.onChanged, this.title, this.subtitle, this.dense = false, this.contentPadding, this.controlAffinity = ListTileControlAffinity.leading});
  @override
  Widget build(BuildContext context) => Material(
        type: MaterialType.transparency,
        child: CheckboxListTile(value: value, onChanged: onChanged, title: title, subtitle: subtitle, dense: dense, contentPadding: contentPadding, controlAffinity: controlAffinity, activeColor: C.ac),
      );
}
