import 'package:flutter/foundation.dart';
// Colour / size tokens taken from the React app's computed CSS variables (styles.css → ui-polish.css → theme.css),
// so the Flutter screens use the same palette. One place to re-brand, like the :root block in styles.css.
import 'package:flutter/material.dart';

class Tk {
  final bool dark;
  final Color bg, card, hd, mutedBg, tabList, navBg, authBg, overlay;
  final Color tx, tx2, mu, ph, navTx;
  final Color ac, acH, acTx, acIc, acSoft, acSoft2, logo, ring;
  final Color bd, bdCard, bdIn, bdInH;
  final Color ok, okBg, okBd, bad, badBg, badBd, warn, warnBg, warnBd, info, infoBg, infoBd, vio, vioBg, vioBd;
  final Map<String, Color> tint;
  const Tk({
    required this.dark,
    required this.bg,
    required this.card,
    required this.hd,
    required this.mutedBg,
    required this.tabList,
    required this.navBg,
    required this.authBg,
    required this.overlay,
    required this.tx,
    required this.tx2,
    required this.mu,
    required this.ph,
    required this.navTx,
    required this.ac,
    required this.acH,
    required this.acTx,
    required this.acIc,
    required this.acSoft,
    required this.acSoft2,
    required this.logo,
    required this.ring,
    required this.bd,
    required this.bdCard,
    required this.bdIn,
    required this.bdInH,
    required this.ok,
    required this.okBg,
    required this.okBd,
    required this.bad,
    required this.badBg,
    required this.badBd,
    required this.warn,
    required this.warnBg,
    required this.warnBd,
    required this.info,
    required this.infoBg,
    required this.infoBd,
    required this.vio,
    required this.vioBg,
    required this.vioBd,
    required this.tint,
  });

  static const light = Tk(
    dark: false,
    bg: Color(0xFFF7F8F9),
    card: Colors.white,
    hd: Color(0xFFF6F7FB),
    mutedBg: Color(0xFFF1F3F8),
    tabList: Color(0xFFF1F0F2),
    navBg: Colors.white,
    authBg: Color(0xFFECEAFD),
    overlay: Color(0x802F2B3D),
    tx: Color(0xFF1F2433),
    tx2: Color(0xFF3F4659),
    mu: Color(0xFF6B7385),
    ph: Color(0xFF9AA1B1),
    navTx: Color(0xFF3F4659),
    ac: Color(0xFF7367F0),
    acH: Color(0xFF675DD8),
    acTx: Color(0xFF7367F0),
    acIc: Color(0xFF7367F0),
    acSoft: Color(0x1A7367F0),
    acSoft2: Color(0x297367F0),
    logo: Color(0xFF7367F0),
    ring: Color(0x337367F0),
    bd: Color(0xFFE6E8EF),
    bdCard: Color(0xFFECEEF4),
    bdIn: Color(0xFFD5D9E3),
    bdInH: Color(0xFFB6BCCB),
    ok: Color(0xFF28C76F),
    okBg: Color(0x2928C76F),
    okBd: Color(0x6628C76F),
    bad: Color(0xFFEA5455),
    badBg: Color(0x29EA5455),
    badBd: Color(0x66EA5455),
    warn: Color(0xFFE8820C),
    warnBg: Color(0x29FF9F43),
    warnBd: Color(0x73FF9F43),
    info: Color(0xFF00B8CF),
    infoBg: Color(0x2900CFE8),
    infoBd: Color(0x6600CFE8),
    vio: Color(0xFF7367F0),
    vioBg: Color(0x297367F0),
    vioBd: Color(0x667367F0),
    tint: {
      'blue': Color(0xFF7367F0),
      'green': Color(0xFF28C76F),
      'purple': Color(0xFF9C8CFC),
      'amber': Color(0xFFFF9F43),
      'teal': Color(0xFF00CFE8),
      'rose': Color(0xFFEA5455),
    },
  );

  // Dark: the surface colours the stylesheet intends for dark mode (styles.css [data-theme=dark]) with theme.css text colours.
  static const darkTk = Tk(
    dark: true,
    bg: Color(0xFF141724),
    card: Color(0xFF2F3349),
    hd: Color(0xFF1D2133),
    mutedBg: Color(0xFF383D5A),
    tabList: Color(0xFF282C40),
    navBg: Color(0xFF2F3349),
    authBg: Color(0xFF1E2235),
    overlay: Color(0x9910131E),
    tx: Color(0xFFE8EAF3),
    tx2: Color(0xFFC3C7D6),
    mu: Color(0xFF9AA0B5),
    ph: Color(0xFF6F768C),
    navTx: Color(0xFFC3C7D6),
    ac: Color(0xFF7367F0),
    acH: Color(0xFF8075F2),
    acTx: Color(0xFF9D90FF),
    acIc: Color(0xFF9D90FF),
    acSoft: Color(0x2E7367F0),
    acSoft2: Color(0x477367F0),
    logo: Color(0xFF9D90FF),
    ring: Color(0x597367F0),
    bd: Color(0xFF3A3F58),
    bdCard: Color(0xFF363B53),
    bdIn: Color(0xFF454B66),
    bdInH: Color(0xFF5A6182),
    ok: Color(0xFF3DD67F),
    okBg: Color(0x2E28C76F),
    okBd: Color(0x6628C76F),
    bad: Color(0xFFF1706F),
    badBg: Color(0x2EEA5455),
    badBd: Color(0x66EA5455),
    warn: Color(0xFFFFB976),
    warnBg: Color(0x2EFF9F43),
    warnBd: Color(0x66FF9F43),
    info: Color(0xFF4DDEEF),
    infoBg: Color(0x2E00CFE8),
    infoBd: Color(0x6600CFE8),
    vio: Color(0xFF9D90FF),
    vioBg: Color(0x387367F0),
    vioBd: Color(0x667367F0),
    tint: {
      'blue': Color(0xFF9D90FF),
      'green': Color(0xFF3DD67F),
      'purple': Color(0xFFB9ADFF),
      'amber': Color(0xFFFFB976),
      'teal': Color(0xFF4DDEEF),
      'rose': Color(0xFFF1706F),
    },
  );

  Color tc(String? c) => tint[c] ?? tint['blue']!;

  // round 30: a clearer shadow under every card / box (native app look)
  List<BoxShadow> get sh => const [
        BoxShadow(color: Color(0x12101828), offset: Offset(0, 1), blurRadius: 3),
        BoxShadow(color: Color(0x1F101828), offset: Offset(0, 6), blurRadius: 16, spreadRadius: -4),
      ];
  List<BoxShadow> get shPop => const [
        BoxShadow(color: Color(0x38101828), offset: Offset(0, 12), blurRadius: 32, spreadRadius: -8),
        BoxShadow(color: Color(0x14101828), offset: Offset(0, 4), blurRadius: 10, spreadRadius: -4),
      ];
}

/// Density sizes (Appearance → Density). React default is "compact".
class Dz {
  final double fs, fsSm, fsXs, fsH, fsBig, hIn, hBtn, tdV, tdH, gap, pad;
  const Dz(this.fs, this.fsSm, this.fsXs, this.fsH, this.fsBig, this.hIn, this.hBtn, this.tdV, this.tdH, this.gap, this.pad);
  // round 34: hIn = the ONE height of every search box, dropdown, date box and input (same everywhere)
  static const compact = Dz(12.5, 11.5, 10.5, 20, 20, 36, 30, 8, 9, 12, 14);
  static const comfortable = Dz(13.5, 12.5, 11.5, 20, 20, 40, 36, 11, 14, 18, 20);
  /// phones: slightly larger text and touch-sized inputs, with tighter gaps
  static const phone = Dz(13.5, 12, 11, 18, 19, 44, 36, 8, 10, 10, 12);
  /// round 36: payment-method dropdowns (and the amount box beside them) are a little taller
  double get hPay => hIn + 6;
}

/// app-wide appearance, swapped when the user toggles theme / density / font
class Look {
  static Tk c = Tk.light;
  static Dz z = Dz.compact;
  static String font = 'Inter';
}

Tk get C => Look.c;

// round 5: accounting colours – debit blue, credit red, money received green, money due red (as in Tally / Busy)
Color get kDr => C.dark ? const Color(0xFF8AB4FF) : const Color(0xFF1F5FBF);
Color get kCr => C.dark ? const Color(0xFFFF9A9A) : const Color(0xFFC0392B);
Color get kGood => C.dark ? const Color(0xFF5FD38D) : const Color(0xFF15803D);
Color get kDue => C.dark ? const Color(0xFFFF8A80) : const Color(0xFFC62828);

/// the accounting colour for a money value, from its column name and text (Dr / Cr suffix, debit / credit, due, paid …)
Color? acctTone(String head, String text) {
  final t = text.trim(), h = head.toLowerCase();
  if (!t.contains('₹') && !RegExp(r'^-?[0-9][0-9,]*(\.[0-9]+)?( Dr| Cr)?$').hasMatch(t)) return null;
  final zero = RegExp(r'^₹?\s*0(\.0+)?$').hasMatch(t.replaceAll(RegExp(r' (Dr|Cr)$'), ''));
  if (t.endsWith(' Dr')) return kDr;
  if (t.endsWith(' Cr')) return kCr;
  if (RegExp(r'\bdebit|^dr\b').hasMatch(h)) return kDr;
  if (RegExp(r'\bcredit|^cr\b').hasMatch(h)) return kCr;
  if (zero || !RegExp(r'[1-9]').hasMatch(t)) return null;
  if (RegExp(r'due|outstanding|pending|payable|receivable|to receive|to pay|overdue').hasMatch(h)) return kDue;
  if (RegExp(r'paid|received|advance|profit').hasMatch(h)) return kGood;
  return null;
}
Dz get Z => phoneLayout ? Dz.phone : Look.z;

TextStyle ts({double? size, FontWeight w = FontWeight.w400, Color? color, double? height, double? ls, FontStyle? style, TextDecoration? deco}) => TextStyle(
      fontFamily: Look.font,
      fontSize: size ?? Z.fs,
      fontWeight: w,
      color: color ?? C.tx,
      height: height ?? 1.45,
      letterSpacing: ls ?? -0.04,
      fontStyle: style,
      decoration: deco,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

bool get _touch => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

/// round 65: the Windows / Linux (and macOS) desktop app. The round 65 desktop layout (page numbers, Action column first
/// with icons, two-row toolbars, visible horizontal scrollbars, Gmail share) is used only here and only in the wide
/// layout – the Android app (phones and tablets) and a narrow desktop window keep the mobile layout unchanged.
bool get desktopApp => defaultTargetPlatform == TargetPlatform.windows || defaultTargetPlatform == TargetPlatform.linux || defaultTargetPlatform == TargetPlatform.macOS;
bool deskUi(BuildContext c) => desktopApp && !isPhone(c);
bool get deskLayout => desktopApp && !phoneLayout;

/// round 103: the desktop app works out GST as CGST + SGST only (intra-state) – no Supply type choice and no IGST on
/// its forms, totals and reports. The phone app is unchanged.
bool get noIgst => desktopApp;

/// round 106: the hand cursor over a clickable thing, the arrow when it is disabled
const WidgetStateMouseCursor kClick = WidgetStateMouseCursor.clickable;
const WidgetStateProperty<MouseCursor?> kClickProp = WidgetStateMouseCursor.clickable;

ThemeData buildTheme() {
  final c = C;
  return ThemeData(
    useMaterial3: true,
    brightness: c.dark ? Brightness.dark : Brightness.light,
    fontFamily: Look.font,
    scaffoldBackgroundColor: c.bg,
    colorScheme: ColorScheme.fromSeed(seedColor: c.ac, brightness: c.dark ? Brightness.dark : Brightness.light).copyWith(primary: c.ac, surface: c.card),
    textSelectionTheme: TextSelectionThemeData(cursorColor: c.ac, selectionColor: c.acSoft2),
    scrollbarTheme: ScrollbarThemeData(thumbColor: WidgetStatePropertyAll(c.mu.withValues(alpha: .35)), radius: const Radius.circular(9), thickness: const WidgetStatePropertyAll(7)),
    tooltipTheme: TooltipThemeData(textStyle: ts(size: 11, color: Colors.white), decoration: BoxDecoration(color: const Color(0xE61F2433), borderRadius: BorderRadius.circular(6))),
    // round 30: on the phone a tap shows the native ripple and pages slide like a native app; desktop keeps no ripple
    splashFactory: _touch ? InkRipple.splashFactory : NoSplash.splashFactory,
    highlightColor: _touch ? c.ac.withValues(alpha: .06) : Colors.transparent,
    splashColor: c.ac.withValues(alpha: .12),
    hoverColor: c.mutedBg,
    // round 141 (desktop app): a list tile / icon button / check box that has the keyboard is tinted, so it is always
    // clear where Enter will act
    focusColor: c.ac.withValues(alpha: .16),
    // round 106: the pointer (hand) cursor over everything that can be clicked. Flutter shows the arrow over buttons on
    // Windows / Linux (it shows the hand on the web only), so the button themes ask for the hand – the arrow again when
    // the button is disabled. InkWells of the app set the same (see [kClick]).
    elevatedButtonTheme: const ElevatedButtonThemeData(style: ButtonStyle(mouseCursor: kClickProp)),
    textButtonTheme: const TextButtonThemeData(style: ButtonStyle(mouseCursor: kClickProp)),
    outlinedButtonTheme: const OutlinedButtonThemeData(style: ButtonStyle(mouseCursor: kClickProp)),
    filledButtonTheme: const FilledButtonThemeData(style: ButtonStyle(mouseCursor: kClickProp)),
    iconButtonTheme: const IconButtonThemeData(style: ButtonStyle(mouseCursor: kClickProp)),
    menuButtonTheme: const MenuButtonThemeData(style: ButtonStyle(mouseCursor: kClickProp)),
    listTileTheme: const ListTileThemeData(mouseCursor: kClick),
    checkboxTheme: const CheckboxThemeData(mouseCursor: kClick),
    radioTheme: const RadioThemeData(mouseCursor: kClick),
    switchTheme: const SwitchThemeData(mouseCursor: kClick),
    popupMenuTheme: const PopupMenuThemeData(mouseCursor: kClick),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: ZoomPageTransitionsBuilder(allowEnterRouteSnapshotting: false),
      },
    ),
  );
}

/// phone-sized screen (Android APK, or a narrow desktop window): pages switch to the mobile layout
bool isPhone(BuildContext c) => MediaQuery.sizeOf(c).width < 700;

/// the same test without a BuildContext (data code that must know whether lists load page by page or keep scrolling)
bool get phoneLayout {
  final views = WidgetsBinding.instance.platformDispatcher.views;
  if (views.isEmpty) return false;
  final v = views.first;
  if (v.physicalSize.width <= 0) return false;
  return v.physicalSize.width / v.devicePixelRatio < 700;
}
