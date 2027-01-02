// Port of the App.jsx layout: sidebar, top bar (search, Create, sync, date, theme, appearance, alerts, user menu),
// page header with breadcrumb, command palette (Ctrl+K), keyboard shortcut list (F1) and the "no access" card.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../core/api.dart';
import '../core/brand.dart'; // round 145: Accounting / SmartVyapari
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../ui/desk_keys.dart' show NoKeyScroll, deskBackHook, entryPageOnTop, closeEntryPage, popInnerBack;
import '../ui/focus_guard.dart';
import '../pages/registry.dart';
import '../pages/global_search.dart' show openGlobalSearch; // round 100: Ctrl + F
import '../pages/details.dart' show convertOpenMoneyVoucher, detailActKey; // round 148: F5 / F6 convert, Alt keys on details
import '../pages/print.dart' show openPrintSetup;
import '../pages/dashboard.dart' show openDashCard, DASH_QUICK_HELP; // round 150: Ctrl + 1 … 0, quick keys
import '../core/paper.dart';
import 'ctl.dart';
import '../core/store.dart' show DataLayer;
import '../core/insert_vch.dart';

const CREATE = [
  ['challan', 'Create Challan'], // round 40
  ['sale', 'Sale (without challan)'],
  ['purchase', 'Purchase'],
  ['receipt', 'Receipt'],
  ['payment', 'Payment'],
  ['general', 'Expense / income / transfer'],
  ['party', 'General entry'],
  ['fixed', 'Fixed asset'], // round 169: Create fixed asset (the admin; it adds to Capital)
  ['stockjournal', 'Stock Journal'], // round 169 (Alt + F7)
];
const _CREATE_IC = {
  'stockjournal': 'Layers',
  'sale': 'Receipt',
  'purchase': 'ShoppingCart',
  'receipt': 'ArrowDownLeft',
  'payment': 'ArrowUpRight',
  'general': 'Repeat',
  'party': 'Users',
  'challan': 'FileText',
  'quote': 'FileText',
  'fixed': 'Building', // round 169
};
const _FKEY = {'payment': 'F5', 'receipt': 'F6', 'party': 'F7', 'sale': 'F8', 'purchase': 'F9'};

/// round 100: Ctrl shortcuts (like Tally) – [letter, entry form, what it does]. They work on every page of the desktop
/// app (and on a tablet / phone with a keyboard) while no form or pop-up is open; F1 or Ctrl + / lists them.
const CTRL_CREATE = [
  ['N', 'challan', 'New Challan'],
  ['P', 'purchase', 'New Purchase'],
  ['R', 'receipt', 'New Receipt (from customer)'],
  ['M', 'payment', 'New Payment (to supplier)'],
  ['T', 'transfer', 'New Transfer (bank / STP account)'],
  ['G', 'party', 'New General Entry (party to party)'],
  ['E', 'general', 'New Expense / Income'],
  ['L', 'sale', 'New Sale (without challan)'],
  ['Q', 'quote', 'New Quotation'],
];

/// round 100: Ctrl + number → a page
const CTRL_PAGES = [
  ['1', 'Dashboard'],
  ['2', 'Challans'],
  ['3', 'Purchases'],
  ['4', 'Customer Payments'],
  ['5', 'Supplier Payments'],
  ['6', 'Day Book'],
  ['7', 'Ledger'],
  ['8', 'Products & Stocks'],
  ['9', 'Approvals'],
  ['0', 'Customers'],
];

/// the Ctrl key shown for an entry form (Create menu)
String? ctrlKeyOf(String create) => CTRL_CREATE.where((c) => c[1] == create).map((c) => 'Ctrl + ${c[0]}').firstOrNull;

/// round 100: may this login open that entry form (the Admin: every form; others: the Add tick of its module)
bool canCreateKey(String k) => _canCreateKeyOf(ctl.me, k);
bool _canCreateKeyOf(M? u, String k) {
  if (u == null) return false;
  if (u['role'] == 'admin' && !shopCustom(u)) return true; // round 140: with Custom module access the Admin follows the shop's modules
  bool c(String m) => can(u, m, 'a');
  return switch (k) {
    'challan' => c('challan'),
    'purchase' => c('purchase'),
    'receipt' => c('receipt'),
    'payment' => c('payment'),
    'transfer' => c('transfer'),
    'party' => c('general'),
    'general' => c('expense') || c('income') || c('transfer'),
    'sale' => c('sales'),
    'quote' => c('quote'),
    'fixed' => u['role'] == 'admin', // round 169: fixed assets change Capital, so only the admin creates them
    'stockjournal' => c('product'), // round 169: the Product module's Add tick
    _ => false,
  };
}

/// round 100: a Ctrl shortcut's entry form
void openCreateKey(String k) {
  if (!canCreateKey(k)) return notify(NO_ACCESS);
  final f = createForm(k);
  if (f == null) return notify('This entry form is not available in the app', 'info');
  f();
}

/// round 101: closes every open entry form, page form and pop-up (so a shortcut opens its page alone)
void closeAllOpen() {
  try {
    shellNavKey.currentState?.popUntil((r) => r.isFirst);
  } catch (_) {}
  try {
    navKey.currentState?.popUntil((r) => r.isFirst);
  } catch (_) {}
  FocusManager.instance.primaryFocus?.unfocus();
}

/// round 101: the letter / digit / sign of a key for the shortcuts. Taken from the key's place on the keyboard first
/// (works the same on Windows, Linux, Mac and with a Hindi / other keyboard layout), then from its label.
String? shortcutKeyOf(KeyEvent e) {
  final u = e.physicalKey.usbHidUsage;
  if (u >= 0x00070004 && u <= 0x0007001d) return String.fromCharCode(0x41 + u - 0x00070004); // A–Z
  if (u >= 0x0007001e && u <= 0x00070026) return String.fromCharCode(0x31 + u - 0x0007001e); // 1–9
  if (u == 0x00070027) return '0';
  if (u >= 0x00070059 && u <= 0x00070061) return String.fromCharCode(0x31 + u - 0x00070059); // numpad 1–9
  if (u == 0x00070062) return '0'; // numpad 0
  if (u == 0x00070038 || u == 0x00070054) return '/'; // slash, numpad /
  if (u == 0x00070031) return '\\';
  final l = e.logicalKey;
  if (l == LogicalKeyboardKey.slash || l == LogicalKeyboardKey.numpadDivide) return '/';
  if (l == LogicalKeyboardKey.backslash) return '\\';
  final lb = l.keyLabel.toUpperCase();
  final m = RegExp(r'^(?:NUMPAD )?([0-9A-Z/])$').firstMatch(lb);
  return m?.group(1);
}

List<List<String>> createList(M? u) {
  if (u == null) return [];
  if (u['role'] == 'admin') return CREATE.where((c) => _canCreateKeyOf(u, c[0])).toList(); // round 140: the shop's modules
  // round 45: the Add tick of each module (the server checks the same rights on every save)
  final c = (String m) => can(u, m, 'a');
  return [
    if (c('challan')) ['challan', 'Create Challan'],
    if (c('quote')) ['quote', 'Quotation'],
    if (c('sales')) ['sale', 'Sale (without challan)'],
    if (c('purchase')) ['purchase', 'Purchase'],
    if (c('receipt')) ['receipt', 'Receipt'],
    if (c('payment')) ['payment', 'Payment'],
    if (c('expense') || c('income') || c('transfer')) ['general', 'Expense / income / transfer'],
    if (c('general')) ['party', 'General entry'],
    if (c('product')) ['stockjournal', 'Stock Journal'], // round 169
  ];
}

void openCreate(String k) {
  if (!createList(ctl.me).any((c) => c[0] == k)) {
    notify(NO_ACCESS);
    return;
  }
  final f = createForm(k);
  if (f == null) {
    notify('This entry form is not available in the app', 'info');
    return;
  }
  f();
}

/// round 40 (dev / tests): opens the phone's Create sheet
VoidCallback? _createMenu;
void openCreateMenu() => _createMenu?.call();

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

/// round 162: one page in the Back history: the page, what it was opened with, its widget key and scroll position
class PageEntry {
  final String page;
  final M? nav;
  final GlobalKey key = GlobalKey();
  double offset = 0;
  PageEntry(this.page, this.nav);
}

class _ShellState extends State<Shell> {
  bool menuOpen = false; // mobile drawer
  bool payOpen = true;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_key);
    deskBackHook = _deskBack; // round 138: Backspace
    FocusGuard.shell = shellNavKey; // round 141: the keyboard is never lost
    FocusGuard.install();
    _createMenu = _createSheet;
    InsertVch.open = _insertVch; // round 139: Alt + I in a ledger
    openKeyHelpHook = _keyHelp; // round 148: Settings › Keyboard Shortcuts
    ctl.addListener(_r);
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    if (deskBackHook == _deskBack) deskBackHook = null;
    if (openKeyHelpHook == _keyHelp) openKeyHelpHook = null;
    FocusGuard.uninstall();
    ctl.removeListener(_r);
    _clock?.cancel();
    super.dispose();
  }

  String? _lastCur;
  int _lastKey = -1;
  bool _goingBack = false;
  // round 162: the pages visited, newest last – Back goes through them one at a time (phone and desktop). The last few
  // stay alive off screen (their tab, filters, loaded rows), and each keeps its scroll position, so Back shows the page
  // exactly as it was left.
  final List<PageEntry> _hist = [];
  PageEntry? _curE;
  PageEntry? _restore; // the page Back is going to
  static const _alive = 4;
  final ScrollController _sc = ScrollController();
  void _r() {
    final c = ctl.cur(), k = ctl.pageKey;
    if (_curE == null) {
      _curE = PageEntry(c, ctl.nav);
    } else if (c != _curE!.page || k != _lastKey) {
      // moving to another page closes any full-page form open inside the shell
      if (c != _lastCur) shellNavKey.currentState?.popUntil((r) => r.isFirst);
      final r = _restore;
      _restore = null;
      if (r != null && r.page == c) {
        _curE = r;
      } else {
        if (!_goingBack && c != _curE!.page && _curE!.page.isNotEmpty) {
          _curE!.offset = _sc.hasClients ? _sc.offset : 0;
          _hist.add(_curE!);
          if (_hist.length > 40) _hist.removeAt(0);
        }
        _curE = PageEntry(c, ctl.nav);
      }
      final off = _curE!.offset;
      void jump() {
        if (_sc.hasClients) _sc.jumpTo(off.clamp(0.0, _sc.position.maxScrollExtent));
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        jump();
        if (off > 0) Future.delayed(const Duration(milliseconds: 250), () => mounted ? jump() : null); // after the rows are laid out
      });
    }
    _lastCur = c;
    _lastKey = k;
    if (mounted) setState(() {});
  }

  /// round 162: one step back through the pages really visited; false when there is none
  bool _histBack() {
    while (_hist.isNotEmpty && _hist.last.page == ctl.cur()) {
      _hist.removeLast();
    }
    if (_hist.isEmpty) return false;
    final h = _hist.removeLast();
    _restore = h;
    ctl.go(h.page, h.nav);
    return true;
  }

  /// phone back: from a bottom-bar page → the Dashboard; from any other page → the previous page, else home
  void _back({bool header = false}) {
    // round 153: the page's own steps first (Debtors & Creditors: Payable → Receivable → … → the page as it opened)
    // round 164: not for the Back arrow in the header – it goes straight to the previous page
    if (!header && popInnerBack()) return;
    _goingBack = true;
    try {
      final home = ctl.home();
      final nav = ctl.nav;
      // round 162: also from a bottom-bar page, Back goes to the page really seen before (was: always the Dashboard)
      // round 11: back goes to the page really seen before (with its filters), so Categories → Products → back lands
      // on Categories once, and the next back on the Dashboard (it used to show Categories twice / jump around)
      if (_histBack()) {
      } else if (nav?['back'] != null && nav!['back'] != ctl.cur()) {
        ctl.go(str(nav['back']));
      } else {
        ctl.go(home);
      }
    } finally {
      _goingBack = false;
    }
  }


  /// round 138 (desktop): Backspace – the page seen before (with its filters), else the page this one came from, else
  /// the Dashboard. False on the Dashboard with nothing before it.
  bool _deskBack({bool header = false}) {
    if (ctl.me == null || store.db == null) return false;
    if (!header && popInnerBack()) return true; // round 153: the page's own steps first (round 164: not the header's Back)
    _goingBack = true;
    try {
      if (_histBack()) return true;
      final nav = ctl.nav, home = ctl.home();
      if (nav?['back'] != null && nav!['back'] != ctl.cur()) {
        ctl.go(str(nav['back']));
        return true;
      }
      if (ctl.cur() != home && ctl.cur().isNotEmpty) {
        ctl.go(home);
        return true;
      }
      return false;
    } finally {
      _goingBack = false;
    }
  }

  /// round 101: a shortcut works on every page, also while an entry form / pop-up is open – what is open is closed
  /// first, so only one entry page is open at a time (Ctrl + N, then Ctrl + P → the Challan closes, Purchase opens)
  static void closeOpen() => closeAllOpen();

  bool _key(KeyEvent e) {
    if (e is! KeyDownEvent || ctl.me == null || store.db == null) return false;
    final hw = HardwareKeyboard.instance;
    final ctrlDown = hw.isControlPressed || hw.isMetaPressed;
    final lb = shortcutKeyOf(e); // round 101: by the key's place on the keyboard (Windows / any layout), else its label
    if (ctrlDown && lb == 'K' && !hw.isAltPressed || hw.isAltPressed && !ctrlDown && lb == 'G') {
      closeOpen();
      _cmdk();
      return true;
    }
    if (ctrlDown && lb == '\\') {
      ctl.toggleCollapse();
      return true;
    }
    // round 141 (desktop app): Alt + M – the left menu, Alt + T – the top bar (not while a form or pop-up is open)
    if (desktopApp && hw.isAltPressed && !ctrlDown && !hw.isShiftPressed && (lb == 'M' || lb == 'T') && MediaQuery.sizeOf(context).width > 900) {
      if ((navKey.currentState?.canPop() ?? false) || shellNavCanPop()) return false;
      return DeskZone.enter(lb == 'M' ? 'menu' : 'bar');
    }
    // round 148 (desktop app): Ctrl + Tab / Ctrl + Shift + Tab (also Ctrl + PgDn / PgUp) – the next / previous tab of
    // the page (Pending → Approved → All → Deleted → Pending)
    if (desktopApp && ctrlDown && !hw.isAltPressed && (e.logicalKey == LogicalKeyboardKey.tab || e.logicalKey == LogicalKeyboardKey.pageDown || e.logicalKey == LogicalKeyboardKey.pageUp)) {
      final back = e.logicalKey == LogicalKeyboardKey.pageUp || (e.logicalKey == LogicalKeyboardKey.tab && hw.isShiftPressed);
      if (TabsBar.keyStep(back ? -1 : 1)) return true;
    }
    // round 148 (Tally: F2 date, Alt + F2 period): the period filter of the page – the From date takes the keyboard
    // round 150 (Tally): Page Up / Page Down on an entry's details page – the entry above / below in its list
    if (desktopApp && !ctrlDown && !hw.isAltPressed && !hw.isShiftPressed && (e.logicalKey == LogicalKeyboardKey.pageUp || e.logicalKey == LogicalKeyboardKey.pageDown) && entryPageOnTop()) {
      final pc = FocusManager.instance.primaryFocus?.context;
      final typing = pc != null && pc.mounted && (pc.widget is EditableText || pc.findAncestorStateOfType<EditableTextState>() != null);
      if (!typing && stepOpenEntry(e.logicalKey == LogicalKeyboardKey.pageUp ? -1 : 1, closeEntryPage)) return true;
    }
    // round 151 (Tally): Alt + A add a voucher (ledger: the picked entry's kind; a list page: its "+ New …"), Alt + X
    // cancel (delete) the picked entry – asked first, it can be restored from the Deleted tab
    if (desktopApp && hw.isAltPressed && !ctrlDown && !hw.isShiftPressed && (lb == 'A' || lb == 'X')) {
      final pc = FocusManager.instance.primaryFocus?.context;
      final inForm = pc != null && pc.mounted && EntryKeys.maybe(pc) != null;
      if (!inForm) {
        if (lb == 'A' && addVoucherKey()) return true;
        if (lb == 'X') {
          if (entryPageOnTop()) return detailActKey('delete') || true;
          if (cancelVoucherKey(entryPageOnTop, () => detailActKey('delete'))) return true;
        }
      }
    }
    // round 150 (Tally ERP 9: Alt + R remove line, Alt + U restore last, Alt + S restore all) – as Ctrl + R / Ctrl + U
    if (desktopApp && hw.isAltPressed && !ctrlDown && !hw.isShiftPressed && (lb == 'R' || lb == 'U') && listHideKey(lb == 'R')) return true;
    // round 150: Alt + F12 (Tally: Range filter) – the same: the period filter with its calendar, on every list page
    final f12 = e.logicalKey == LogicalKeyboardKey.f12 && hw.isAltPressed;
    if (desktopApp && (e.logicalKey == LogicalKeyboardKey.f2 || f12) && !ctrlDown && !hw.isShiftPressed) {
      final pc = FocusManager.instance.primaryFocus?.context;
      if (pc != null && pc.mounted && EntryKeys.maybe(pc) != null) return false; // an entry form keeps F2 (the product box)
      // a pop-up in front (the party ledger): only its own period choice
      if ((navKey.currentState?.canPop() ?? false) || shellNavCanPop()) return focusPopPeriod() || f12;
      if (focusPagePeriod()) return true;
      if (f12) notify('This page has no date filter');
      return f12;
    }
    // round 148 (Tally): Alt + P print, Alt + W share on WhatsApp, Alt + D delete, Alt + E edit – on an entry's details page
    if (desktopApp && hw.isAltPressed && !ctrlDown && !hw.isShiftPressed) {
      final what = switch (e.logicalKey) {
        LogicalKeyboardKey.digit2 || LogicalKeyboardKey.numpad2 => 'duplicate', // round 149: Tally Alt + 2
        LogicalKeyboardKey.keyP => 'print',
        LogicalKeyboardKey.keyW => 'share',
        LogicalKeyboardKey.keyD => 'delete',
        LogicalKeyboardKey.keyE => 'edit',
        _ => '',
      };
      if (what.isNotEmpty && detailActKey(what)) return true;
    }
    // round 149 (Tally): Ctrl + F8 credit note – the Sale return of the challan that is open
    if (desktopApp && ctrlDown && !hw.isAltPressed && e.logicalKey == LogicalKeyboardKey.f8 && detailActKey('return')) return true;
    // round 151 (Tally Ctrl + F9 – Debit note): no purchase return in this app yet – say so instead of doing nothing
    if (desktopApp && ctrlDown && !hw.isAltPressed && !hw.isShiftPressed && e.logicalKey == LogicalKeyboardKey.f9) {
      notify('Debit note (purchase return) is not in the app yet. For now, a General Entry or an Expense can adjust the supplier\'s account.', 'warn');
      return true;
    }
    // round 149 (Tally): F10 other vouchers (the Create list), F11 features (Settings), F12 configure (Print setup)
    if (desktopApp && !ctrlDown && !hw.isAltPressed && !hw.isShiftPressed && (e.logicalKey == LogicalKeyboardKey.f10 || e.logicalKey == LogicalKeyboardKey.f11 || e.logicalKey == LogicalKeyboardKey.f12)) {
      final pc = FocusManager.instance.primaryFocus?.context;
      final inForm = pc != null && pc.mounted && EntryKeys.maybe(pc) != null;
      if (!inForm) {
        if (e.logicalKey == LogicalKeyboardKey.f10) {
          closeOpen();
          _createSheet();
        } else if (e.logicalKey == LogicalKeyboardKey.f11) {
          if (!ctl.allowed().contains('Settings')) {
            notify(NO_ACCESS);
          } else {
            closeOpen();
            ctl.go('Settings');
          }
        } else {
          openPrintSetup();
        }
        return true;
      }
    }
    // round 148 (Tally): Ctrl + Q quits the open form / pop-up without saving (on a page with nothing open it is still
    // New Quotation)
    if (desktopApp && ctrlDown && !hw.isAltPressed && !hw.isShiftPressed && lb == 'Q' && ((navKey.currentState?.canPop() ?? false) || shellNavCanPop())) {
      closeOpen();
      return true;
    }
    // round 148 (Tally): F4 – Contra (our Transfer between bank / STP accounts); a date box or dropdown keeps F4
    if (e.logicalKey == LogicalKeyboardKey.f4 && !ctrlDown && !hw.isAltPressed && !hw.isShiftPressed && !focusOwnsF4()) {
      final pc = FocusManager.instance.primaryFocus?.context;
      if (pc == null || !pc.mounted || EntryKeys.maybe(pc) == null) {
        if (!canCreateKey('transfer')) {
          notify(NO_ACCESS);
          return true;
        }
        closeOpen();
        openCreateKey('transfer');
        return true;
      }
    }
    // round 169 (Tally): Alt + F7 – Stock Journal (stock from one product into another, manufacturing, adjustment)
    if (e.logicalKey == LogicalKeyboardKey.f7 && hw.isAltPressed && !ctrlDown && !hw.isShiftPressed) {
      if (!canCreateKey('stockjournal')) {
        notify(NO_ACCESS);
        return true;
      }
      closeOpen();
      openCreateKey('stockjournal');
      return true;
    }
    if (e.logicalKey == LogicalKeyboardKey.f1) {
      if (!_keyHelpOpen) _keyHelp();
      return true;
    }
    // round 100: Ctrl shortcuts – entry forms (Ctrl + letter), pages (Ctrl + number), AI, search and this list
    // round 101: they work with a form or pop-up open too (that one is closed first) – Ctrl + S etc. stay the form's own
    final ctrl = ctrlDown && !hw.isAltPressed && !hw.isShiftPressed;
    // round 150 (Tally): Ctrl + R on an entry list hides that entry, Ctrl + U brings back the last one hidden
    if (desktopApp && ctrl && (lb == 'R' || lb == 'U') && listHideKey(lb == 'R')) return true;
    // round 150: Ctrl + ` – the Dashboard from any page
    if (desktopApp && ctrl && (e.logicalKey == LogicalKeyboardKey.backquote || e.physicalKey == PhysicalKeyboardKey.backquote)) {
      closeOpen();
      ctl.go('Dashboard');
      return true;
    }
    // round 150: Ctrl + 1 … 9, 0 – the Dashboard cards in their order (1 = Challans, 2 = the second card …)
    if (desktopApp && ctrl && lb != null && RegExp(r'^[0-9]$').hasMatch(lb)) {
      closeOpen();
      openDashCard(lb == '0' ? 10 : int.parse(lb));
      return true;
    }
    if (ctrl && lb != null) {
      if (lb == '/') {
        if (!_keyHelpOpen) _keyHelp();
        return true;
      }
      final c = CTRL_CREATE.where((x) => x[0] == lb).firstOrNull;
      if (c != null) {
        if (!canCreateKey(c[1])) {
          notify(NO_ACCESS);
          return true;
        }
        closeOpen();
        openCreateKey(c[1]);
        return true;
      }
      final pg = CTRL_PAGES.where((x) => x[0] == lb).firstOrNull;
      if (pg != null) {
        closeOpen();
        ctl.go(pg[1]);
        return true;
      }
      if (lb == 'I') {
        closeOpen();
        if (ctl.allowed().contains('AI Assistant')) ctl.go('AI Assistant', {'back': ctl.cur()});
        return true;
      }
      if (lb == 'F') {
        closeOpen();
        openGlobalSearch();
        return true;
      }
    }
    const fk = {'F5': 'payment', 'F6': 'receipt', 'F7': 'party', 'F8': 'sale', 'F9': 'purchase'};
    final f = hw.isAltPressed || ctrlDown ? null : fk[e.logicalKey.keyLabel];
    if (f != null) {
      // round 148 (Tally): F5 on an open receipt makes it a payment, F6 on an open payment makes it a receipt
      if ((f == 'payment' || f == 'receipt') && convertOpenMoneyVoucher(e.logicalKey.keyLabel)) return true;
      if (!createList(ctl.me).any((c) => c[0] == f)) {
        notify(NO_ACCESS);
        return true;
      }
      closeOpen();
      openCreate(f);
      return true;
    }
    return false;
  }

  bool _keyHelpOpen = false;

  void _cmdk() {
    final items = <M>[];
    for (final g in _groups()) {
      for (final t in g.value) {
        items.add({'id': t, 'name': navLabel(t), 'group': g.key});
      }
    }
    openModal((ctx) => _Cmdk(items: items), maxWidth: 520);
  }

  void _keyHelp() {
    if (_keyHelpOpen) return;
    _keyHelpOpen = true;
    openModal((ctx) => const _KeyHelp(), title: 'Keyboard shortcuts', maxWidth: 560).whenComplete(() => _keyHelpOpen = false);
  }

  /// round 29: the AI Assistant is not in the sidebar / phone menu any more – only the button in the header opens it
  List<MapEntry<String, List<String>>> _groups() {
    final tabs = ctl.tabs().where((t) => t != 'AI Assistant').toList();
    return [
      for (final g in GROUPS)
        if ((g[1] as List).any((t) => tabs.contains(t))) MapEntry(g[0] as String, (g[1] as List).cast<String>().where(tabs.contains).toList()),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final mob = MediaQuery.sizeOf(context).width <= 900;
    final cur = ctl.cur();
    final side = mob ? _phoneDrawer(cur) : DeskZone(name: 'menu', child: _side(cur, mob)); // round 141: Alt + M
    final body = mob
        ? Column(
            children: [
              _phoneBar(cur),
              Expanded(child: _withBar(_main(cur, mob: true))),
              _phoneNav(cur),
            ],
          )
        : Column(
            children: [
              DeskZone(name: 'bar', column: false, child: _top(mob)), // round 141: Alt + T
              Expanded(child: _withBar(_main(cur))),
            ],
          );
    if (mob) {
      final atHome = cur == ctl.home() || cur.isEmpty;
      final cl = createList(ctl.me);
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (menuOpen) {
            setState(() => menuOpen = false);
          } else if (shellNavCanPop()) {
            shellNavKey.currentState!.maybePop();
          } else if (!atHome) {
            _back();
          } else {
            SystemNavigator.pop();
          }
        },
        child: Stack(
          children: [
            Positioned.fill(child: body),
            // round 10: the round + (Create) button is on the dashboard only
            if (cl.isNotEmpty && !menuOpen && atHome)
              Positioned(
                right: 16,
                bottom: 64 + 16 + MediaQuery.paddingOf(context).bottom,
                child: FloatingActionButton(
                  heroTag: null,
                  tooltip: 'Create entry',
                  backgroundColor: C.ac,
                  foregroundColor: Colors.white,
                  onPressed: _createSheet,
                  child: Ic('Plus', size: 28, color: Colors.white, stroke: 2.2),
                ),
              ),
            if (menuOpen)
              Positioned.fill(
                child: GestureDetector(
                  onTap: () => setState(() => menuOpen = false),
                  child: Container(color: C.overlay),
                ),
              ),
            AnimatedPositioned(duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic, left: menuOpen ? 0 : -320, top: 0, bottom: 0, width: 304, child: side),
          ],
        ),
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        side,
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: body),
              // round 29: no floating AI button – the AI Assistant opens from the header only
            ],
          ),
        ),
      ],
    );
  }

  // the thin loading bar sits on the page's top edge while any request is running
  // round 5: no progress bar at the top any more; pages show skeleton loaders while they load
  Widget _withBar(Widget page) => page;

  // ───────── sidebar ─────────
  Widget _side(String cur, bool mob) {
    final col = ctl.collapsed && !mob;
    final co = str(asMap(firstSettings(store.db))['name']);
    final badge = {'Challans': n0(ctl.alertSummary['pendingChallans']).toInt(), 'Sales': n0(ctl.alertSummary['pendingSales']).toInt(), 'Purchases': n0(ctl.alertSummary['pendingPurchases']).toInt()};
    void go(String t) {
      final fromMenu = DeskZone.active() == 'menu'; // round 141: opened with the keyboard → the keyboard goes onto the page
      setState(() => menuOpen = false);
      ctl.go(t);
      if (fromMenu) FocusGuard.focusPageSoon();
    }

    Widget navBtn(String t, {bool kid = false, String? text}) {
      final on = t == cur;
      final b = badge[t] ?? 0;
      final w = Hover(
        onTap: () => go(t),
        builder: (h) => Container(
          margin: const EdgeInsets.only(bottom: 1),
          padding: EdgeInsets.symmetric(horizontal: col ? 0 : 9, vertical: col ? 8 : 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: on ? null : (h ? C.acSoft : null),
            gradient: on ? LinearGradient(colors: [C.ac, C.acH]) : null,
            boxShadow: on ? [BoxShadow(color: C.ac.withValues(alpha: .4), offset: const Offset(0, 2), blurRadius: 6)] : null,
          ),
          child: Row(
            mainAxisAlignment: col ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: [
              Ic(ICONS[t] ?? 'FileText', size: kid ? 14 : 16, color: on ? Colors.white : C.navTx),
              if (!col) ...[
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    text ?? label(t),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ts(w: on ? FontWeight.w600 : FontWeight.w500, color: on ? Colors.white : C.navTx, ls: 0),
                  ),
                ),
                if (b > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(color: on ? Colors.white.withValues(alpha: .25) : C.ac, borderRadius: BorderRadius.circular(99)),
                    child: Text(
                      '$b',
                      style: ts(size: 9.5, w: FontWeight.w600, color: Colors.white, height: 1.65, style: FontStyle.italic),
                    ),
                  ),
              ],
            ],
          ),
        ),
      );
      final w2 = on ? DeskZoneHome(child: w) : w; // round 141: Alt + M starts on the page that is open
      return col ? Tooltip(message: label(t), waitDuration: const Duration(milliseconds: 300), child: w2) : w2;
    }

    final groups = _groups();
    return Container(
      width: mob ? 280 : (col ? 60 : 224),
      decoration: BoxDecoration(
        color: C.navBg,
        border: Border(right: BorderSide(color: C.bd)),
      ),
      child: Column(
        children: [
          Hover(
            onTap: () => go(ctl.home()),
            builder: (_) => SizedBox(
              height: 52,
              child: Row(
                mainAxisAlignment: col ? MainAxisAlignment.center : MainAxisAlignment.start,
                children: [
                  if (!col) const SizedBox(width: 16),
                  const _Logo(),
                  if (!col) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            co.isEmpty ? Brand.name : co,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ts(size: 12.5, w: FontWeight.w600, ls: -.1, height: 1.2), // round 31: a little smaller
                          ),
                          Text(
                            Brand.menuSubtitle, // round 145: the brand's line under the company (lib/core/brand.dart)
                            style: ts(size: Z.fsXs, color: C.mu, height: 1.2),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                ],
              ),
            ),
          ),
          Expanded(
            // round 138: the menu is never scrolled by the arrow keys of the page (it stays put)
            child: NoKeyScroll(child: ListView(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
              children: [
                for (var gi = 0; gi < groups.length; gi++) ...[
                  if (!col)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
                      child: Text(
                        groups[gi].key.toUpperCase(),
                        style: ts(size: 10.5, w: FontWeight.w600, color: C.mu, ls: .84),
                      ),
                    ),
                  if (col && gi > 0) Container(height: 1, color: C.bd, margin: const EdgeInsets.symmetric(vertical: 8, horizontal: 6)),
                  for (final t in groups[gi].value) navBtn(t),
                ],
              ],
            )),
          ),
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: C.bd)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Hover(
              onTap: mob ? () => setState(() => menuOpen = false) : ctl.toggleCollapse,
              builder: (h) => Container(
                padding: EdgeInsets.symmetric(horizontal: col ? 0 : 9, vertical: 6),
                decoration: BoxDecoration(color: h ? C.acSoft : null, borderRadius: BorderRadius.circular(8)),
                child: Row(
                  mainAxisAlignment: col ? MainAxisAlignment.center : MainAxisAlignment.start,
                  children: [
                    RotatedBox(
                      quarterTurns: col ? 2 : 0,
                      child: Ic('ChevronsLeft', size: 16, color: C.navTx),
                    ),
                    if (!col) ...[
                      const SizedBox(width: 9),
                      Text(
                        'Collapse menu',
                        style: ts(w: FontWeight.w500, color: C.navTx),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ───────── top bar ─────────
  Widget _top(bool mob) {
    final me = ctl.me!;
    final cl = createList(me);
    final total = n0(ctl.alertSummary['totalAlerts']).toInt();
    final narrow = MediaQuery.sizeOf(context).width < 1100;
    return Container(
      height: 52,
      padding: EdgeInsets.symmetric(horizontal: mob ? 10 : 20),
      decoration: BoxDecoration(
        color: C.card,
        border: Border(bottom: BorderSide(color: C.bd)),
      ),
      child: Row(
        children: [
          IconBtn(mob ? 'Menu' : 'PanelLeft', tip: 'Menu', box: 34, onTap: () => mob ? setState(() => menuOpen = !menuOpen) : ctl.toggleCollapse()),
          // round 29: no Search box / icon in the header (Ctrl K still opens the page search)
          const Spacer(),
          // round 29: the AI Assistant opens only from here (not from the sidebar)
          if (ctl.cur() != 'AI Assistant' && ctl.allowed().contains('AI Assistant')) ...[
            AiModeButton(phone: mob, onTap: () => ctl.go('AI Assistant', {'back': ctl.cur()})), // round 92: green GST · orange GST + STP
            const SizedBox(width: 10),
          ],
          if (cl.isNotEmpty) ...[
            _Drop(
              width: 290,
              button: (open) => Btn.primary(mob ? '' : 'Create', icon: 'Plus', height: 34, tip: 'Create a challan or another entry', onTap: open),
              panel: (close) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _DdLbl('Create entry'),
                  for (final c in cl)
                    _DdItem(
                      icon: 'Plus',
                      text: c[1],
                      trail: ctrlKeyOf(c[0]) != null ? Kbd(ctrlKeyOf(c[0])!) : (_FKEY[c[0]] != null ? Kbd(_FKEY[c[0]]!) : null), // round 100: the Ctrl key
                      onTap: () {
                        close();
                        openCreate(c[0]);
                      },
                    ),
                  const SizedBox(height: 4),
                ],
              ),
            ),
            const SizedBox(width: 10),
          ],
          const _SyncBadge(),
          // round 95: no GST / GST + STP label in the header; the mode is switched from the Dashboard filter
          if (!mob && !narrow) ...[
            const SizedBox(width: 10),
            Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                border: Border.all(color: C.bd),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Ic('Calendar', size: 13, color: C.mu),
                  const SizedBox(width: 6),
                  Text(
                    DateFormat('EEE, d MMM, y').format(istNow()),
                    style: ts(size: Z.fsSm, color: C.mu),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(width: 6),
          // round 100: the keyboard shortcuts (Ctrl + N new challan …) – also F1 / Ctrl + /
          if (!mob) ...[IconBtn('Keyboard', key: const ValueKey('keysBtn'), box: 34, tip: 'Keyboard shortcuts (F1)', onTap: _keyHelp), const SizedBox(width: 4)],
          IconBtn(ctl.dark ? 'Sun' : 'Moon', box: 34, tip: ctl.dark ? 'Light mode' : 'Dark mode', onTap: () => ctl.setDark(!ctl.dark)),
          const SizedBox(width: 4),
          _Drop(
            width: 240,
            button: (open) => IconBtn('Palette', box: 34, tip: 'Appearance', onTap: open),
            panel: (close) => ListenableBuilder(
              listenable: ctl,
              builder: (_, __) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _DdLbl('Theme'),
                  _Tg(
                    v: ctl.dark ? 'd' : 'l',
                    c: (v) => ctl.setDark(v == 'd'),
                    o: const [
                      ['l', 'Light', 'Sun'],
                      ['d', 'Dark', 'Moon'],
                    ],
                  ),
                  const _DdLbl('Density'),
                  _Tg(
                    v: ctl.density,
                    c: ctl.setDensity,
                    o: const [
                      ['compact', 'Compact', 'Rows'],
                      ['comfortable', 'Comfortable', 'Monitor'],
                    ],
                  ),
                  // round 30: Poppins (default), Roboto, Inter, Lato, Open Sans
                  const _DdLbl('Font'),
                  for (final f in FONTS.entries)
                    _DdItem(
                      icon: 'Type',
                      text: f.value.$1,
                      trail: ctl.font == f.key ? Ic('Check', size: 15, color: C.acIc) : null,
                      onTap: () => ctl.setFont(f.key),
                    ),
                  const SizedBox(height: 4),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
          _Drop(
            width: 340,
            button: (open) => IconBtn(
              'Bell',
              box: 34,
              tip: 'Alerts',
              onTap: () {
                ctl.fetchAlerts();
                open();
              },
              badge: total > 0
                  ? Container(
                      constraints: const BoxConstraints(minWidth: 16),
                      height: 16,
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: const Color(0xFFD53D4F), borderRadius: BorderRadius.circular(8)),
                      child: Text(
                        '$total',
                        style: ts(size: 9.5, w: FontWeight.w700, color: Colors.white, height: 1),
                      ),
                    )
                  : null,
            ),
            panel: (close) => ListenableBuilder(listenable: ctl, builder: (_, __) => _alerts(close)),
          ),
          const SizedBox(width: 6),
          _Drop(
            width: 250,
            button: (open) => Hover(
              onTap: open,
              builder: (h) => Container(
                height: 34,
                padding: const EdgeInsets.fromLTRB(2, 2, 8, 2),
                decoration: BoxDecoration(color: h ? C.mutedBg : null, borderRadius: BorderRadius.circular(99)),
                child: Row(
                  children: [
                    Avatar(str(me['name']), size: 28, font: 10.5, brand: true),
                    if (!mob) ...[
                      const SizedBox(width: 8),
                      Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // round 29: the name a little smaller
                          Text(
                            str(me['name']),
                            style: ts(size: Z.fsSm - 1.5, w: FontWeight.w600, height: 1.15),
                          ),
                          Text(
                            roleName(me['role']),
                            style: ts(size: Z.fsXs - 1, color: C.mu, height: 1.15),
                          ),
                        ],
                      ),
                      const SizedBox(width: 8),
                      Ic('ChevronDown', size: 13, color: C.mu),
                    ],
                  ],
                ),
              ),
            ),
            panel: (close) {
              final tabs = ctl.tabs();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: C.hd,
                      border: Border(bottom: BorderSide(color: C.bd)),
                    ),
                    child: Row(
                      children: [
                        Avatar(str(me['name']), size: 36, font: 12, brand: true),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(str(me['name']), style: ts(w: FontWeight.w600)),
                              Text(
                                '@${me['username']} · ${roleName(me['role'])}',
                                style: ts(size: Z.fsXs, color: C.mu),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (tabs.contains('Settings'))
                    _DdItem(
                      icon: 'Settings',
                      text: 'Settings',
                      onTap: () {
                        close();
                        ctl.go('Settings');
                      },
                    ),
                  if (tabs.contains('Users'))
                    _DdItem(
                      icon: 'KeyRound',
                      text: 'Users & passwords',
                      onTap: () {
                        close();
                        ctl.go('Users');
                      },
                    ),
                  _DdItem(
                    icon: 'Zap',
                    text: 'Quick search',
                    trail: const Kbd('Ctrl K'),
                    onTap: () {
                      close();
                      _cmdk();
                    },
                  ),
                  _DdItem(
                    icon: 'Zap',
                    text: 'Keyboard shortcuts',
                    trail: const Kbd('F1'),
                    onTap: () {
                      close();
                      _keyHelp();
                    },
                  ),
                  _DdItem(
                    icon: 'Layers',
                    text: 'My default godown',
                    trail: Text(
                      _gdName(),
                      style: ts(size: Z.fsXs, color: C.mu),
                    ),
                    onTap: () {
                      close();
                      _myGodown();
                    },
                  ),
                  _DdItem(
                    icon: 'Printer',
                    text: 'Printing setup',
                    trail: Text(Paper.saved.name.split(' (').first, style: ts(size: Z.fsXs, color: C.mu)),
                    onTap: () {
                      close();
                      openPrintSetup();
                    },
                  ),
                  Container(height: 1, color: C.bd, margin: const EdgeInsets.symmetric(vertical: 4)),
                  _DdItem(
                    icon: 'LogOut',
                    text: 'Sign out',
                    bad: true,
                    onTap: () {
                      close();
                      ctl.logout();
                    },
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _alerts(VoidCallback close) {
    final total = n0(ctl.alertSummary['totalAlerts']).toInt();
    final tabs = ctl.tabs();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: C.hd,
            border: Border(bottom: BorderSide(color: C.bd)),
          ),
          child: Row(
            children: [
              Ic('Bell', size: 15, color: C.tx),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Alerts', style: ts(w: FontWeight.w600)),
                  Text(
                    total > 0 ? '$total things need attention' : 'You are all caught up',
                    style: ts(size: Z.fsXs, color: C.mu),
                  ),
                ],
              ),
            ],
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360),
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n.metrics.extentAfter < 25 && !ctl.alertBusy && ctl.alertPage < ctl.alertPages) ctl.fetchAlerts(ctl.alertPage + 1, true);
              return false;
            },
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [
                for (final a in ctl.alerts) _alertRow(a, tabs, close),
                if (ctl.alertBusy)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Center(
                      child: Text('Loading...', style: ts(size: 12, color: C.mu)),
                    ),
                  ),
                if (ctl.alertPage < ctl.alertPages && !ctl.alertBusy)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Center(child: LinkBtn('Load more (${ctl.alertTotal - ctl.alerts.length} remaining)', onTap: () => ctl.fetchAlerts(ctl.alertPage + 1, true))),
                  ),
                if (ctl.alerts.isEmpty && !ctl.alertBusy)
                  Padding(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      children: [
                        const Tile('CheckCircle', c: 'green'),
                        const SizedBox(height: 8),
                        Text('All clear', style: ts(w: FontWeight.w600)),
                        Text(
                          'No pending approvals, dues or low stock',
                          style: ts(size: Z.fsSm, color: C.mu),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _alertRow(M a, List<String> tabs, VoidCallback close) {
    final t = str(a['type']), cat = str(a['category']);
    final icon = (t == 'chat_message' || cat == 'chat')
        ? 'MessageCircle' // round 81: a Pending Orders / SPH Orders message – a tap opens the group at that message
        : (t == 'pending_challan' || cat == 'challan')
        ? 'Clock'
        : (t == 'pending_purchase' || cat == 'purchase')
        ? 'ShoppingCart'
        : (t == 'low_stock' || cat == 'stock')
        ? 'Package'
        : 'IndianRupee';
    final col = (a['severity'] == 'danger' || a['tone'] == 'rose')
        ? 'rose'
        : (a['severity'] == 'warning' || a['tone'] == 'amber')
        ? 'amber'
        : 'blue';
    return Hover(
      onTap: () {
        close();
        final g = str(a['go']);
        if (tabs.contains(g)) ctl.go(g, a['meta'] is Map ? Map<String, dynamic>.from(a['meta']) : null);
      },
      builder: (h) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: h ? C.mutedBg : null,
          border: Border(bottom: BorderSide(color: C.bd)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Tile(icon, c: col, box: 32, icon: 14, radius: 9),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(str(a['title']), style: ts(w: FontWeight.w600)),
                  if (truthy(a['subtitle']))
                    Text(
                      str(a['subtitle']),
                      style: ts(size: Z.fsXs, color: C.mu),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ───────── main area ─────────
  Widget _main(String cur, {bool mob = false}) {
    final denied = ctl.denied;
    final nav = ctl.nav;
    final view = denied == null ? pageView(cur) : null;
    final grp = groupOf(cur);
    final w = MediaQuery.sizeOf(context).width;
    final padH = w < 600
        ? 8.0
        : w <= 900
        ? 12.0
        : 22.0; // round 22: less empty space at the sides of a phone
    Widget header() => Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 18),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (nav?['back'] != null && nav!['back'] != cur) ...[
                Btn('Back', icon: 'ArrowLeft', tip: 'Back to the previous page', onTap: () => _deskBack(header: true), focusable: false), // round 162: the page seen before
                const SizedBox(width: 14),
              ],
              Tile(ICONS[cur] ?? 'FileText', c: TINTS[cur] ?? 'blue', box: 44, icon: 20, radius: 12),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pageTitle(cur),
                    style: ts(size: Z.fsH - 1, w: FontWeight.w700, ls: -.2, height: 1.2),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Hover(
                        onTap: () => ctl.go(ctl.home()),
                        focusable: false, // round 141: Esc goes home
                        builder: (h) => Row(
                          children: [
                            Ic('Home', size: 12, color: h ? C.acTx : C.mu),
                            const SizedBox(width: 4),
                            Text(
                              'Home',
                              style: ts(size: Z.fsXs, color: h ? C.acTx : C.mu),
                            ),
                          ],
                        ),
                      ),
                      _sep(),
                      if (grp != null) ...[
                        Text(
                          grp,
                          style: ts(size: Z.fsXs, color: C.mu),
                        ),
                        _sep(),
                      ],
                      Text(
                        pageTitle(cur),
                        style: ts(size: Z.fsXs, color: C.acTx, w: FontWeight.w600),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          if ((DESC[cur] ?? '').isNotEmpty)
            Text(
              DESC[cur]!,
              style: ts(size: Z.fsSm, color: C.mu),
            ),
        ],
      ),
    );
    Widget content;
    if (denied != null) {
      content = _NoAccess(page: pageTitle(denied));
    } else if (view == null) {
      content = cur.isEmpty ? _Welcome(name: str(ctl.me!['name'])) : PendingPage(page: cur);
    } else {
      // round 162: the page's own key – kept while the page is in the Back history, so its state comes back
      final e = _curE != null && _curE!.page == cur ? _curE! : (_curE = PageEntry(cur, nav));
      content = KeyedSubtree(key: e.key, child: view(PageArgs(nav: e.nav)));
    }
    // round 25: the AI Assistant fills the page (its own scrolling chat + the message box at the bottom)
    // round 81: so do the Pending Orders / SPH Orders group chats
    if (denied == null && view != null && (cur == 'AI Assistant' || cur == 'Pending Orders' || cur == 'SPH Orders' || cur == 'Receipt Chat')) {
      return Container(
        color: C.bg,
        child: KeyedSubtree(key: ValueKey('ai|${ctl.pageKey}'), child: view(PageArgs(nav: nav))),
      );
    }
    final scroll = SingleChildScrollView(
      controller: _sc, // round 162: its position is kept for Back
      // phone: pull down to load the latest data (filters on the page stay as they are)
      physics: mob ? const AlwaysScrollableScrollPhysics() : null,
      padding: EdgeInsets.fromLTRB(padH, mob ? 12 : 18, padH, mob ? 96 : 88),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [if (denied == null && cur.isNotEmpty && !mob) header(), content]),
    );
    final pageBody = Container(
      color: C.bg,
      // round 36: pull down from the top refreshes quietly in the background – no spinner over the page
      child: Stack(children: [
        // round 162: the last pages of the Back history, alive but not shown (nothing runs on them: no animations)
        if (denied == null) Positioned.fill(child: _keptPages()),
        Positioned.fill(child: mob ? SilentPull(onPull: _silentRefresh, child: scroll) : scroll),
      ]),
    );
    // a nested navigator: full-page forms (Create, edit) open over the page but under the header and sidebar
    return HeroControllerScope.none(
      child: Navigator(
        key: shellNavKey,
        pages: [MaterialPage(key: const ValueKey('shell-page'), child: pageBody)],
        onDidRemovePage: (_) {},
      ),
    );
  }

  static const _notKept = {'AI Assistant', 'Pending Orders', 'SPH Orders', 'Receipt Chat'};
  Widget _keptPages() {
    final cur = _curE;
    final kept = <PageEntry>[];
    for (final e in _hist.reversed) {
      if (kept.length >= _alive) break;
      if (identical(e, cur) || _notKept.contains(e.page) || pageView(e.page) == null || kept.any((x) => identical(x, e))) continue;
      kept.add(e);
    }
    if (kept.isEmpty) return const SizedBox.shrink();
    return Offstage(
      child: TickerMode(
        enabled: false,
        // no keyboard focus on a page that is not shown (a key never acts on it)
        child: ExcludeFocus(child: Stack(children: [
          for (final e in kept.reversed)
            Positioned.fill(child: SingleChildScrollView(child: KeyedSubtree(key: e.key, child: pageView(e.page)!(PageArgs(nav: e.nav))))),
        ])),
      ),
    );
  }

  // ───────── phone: app bar, bottom navigation, bottom sheets ─────────
  Future<void> _sheet(Widget Function(VoidCallback close) build) => showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: C.card,
    showDragHandle: true,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .88),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (ctx) => ListenableBuilder(
      listenable: ctl,
      builder: (_, __) => SafeArea(top: false, child: SingleChildScrollView(child: build(() => Navigator.of(ctx).pop()))),
    ),
  );

  Widget _sheetItem(String icon, String text, VoidCallback onTap, {String? sub, bool bad = false, Widget? trail}) => ListTile(
    leading: Ic(icon, size: 20, color: bad ? C.bad : C.tx2),
    title: Text(
      text,
      style: ts(size: 15, w: FontWeight.w500, color: bad ? C.bad : C.tx),
    ),
    subtitle: sub != null ? Text(sub, style: ts(size: 12, color: C.mu)) : null,
    trailing: trail,
    onTap: onTap,
    minLeadingWidth: 24,
  );

  /// round 139: Alt + I (Insert Voucher) – the entry form of the same kind as the ledger row, on that row's date. A row
  /// with no entry behind it (the opening balance) asks which entry to insert.
  void _insertVch(String k) {
    final date = InsertVch.pendingDate;
    if (date.isEmpty) return;
    void go(String kind) {
      if (!canCreateKey(kind)) {
        InsertVch.clear();
        notify(NO_ACCESS);
        return;
      }
      InsertVch.arm(date, party: InsertVch.pendingParty);
      closeOpen();
      notify('Insert voucher · ${fmtD(date)}', 'info');
      openCreateKey(kind);
    }

    if (k.isNotEmpty) return go(k);
    final party = InsertVch.pendingParty;
    InsertVch.clear();
    final opts = CTRL_CREATE.where((c) => canCreateKey(c[1])).toList();
    if (opts.isEmpty) return notify(NO_ACCESS);
    openModal(
      (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text('The new entry is dated ${fmtD(date)}. Pick the kind of entry:', style: ts(size: 13, color: C.mu)),
        const SizedBox(height: 8),
        for (final c in opts)
          ListTile(
            key: ValueKey('insVch-${c[1]}'),
            dense: true,
            leading: Ic(_CREATE_IC[c[1]] ?? 'Plus', size: 18, color: C.acTx),
            title: Text(c[2]),
            onTap: () {
              Navigator.of(ctx).pop();
              InsertVch.arm(date, party: party);
              go(c[1]);
            },
          ),
      ]),
      title: 'Insert voucher',
    );
  }

  void _createSheet() => _sheet(
    (close) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text('Create entry', style: ts(size: 17, w: FontWeight.w700)),
        ),
        for (final c in createList(ctl.me))
          _sheetItem(_CREATE_IC[c[0]] ?? 'Plus', c[1], () {
            close();
            openCreate(c[0]);
          }),
        const SizedBox(height: 8),
      ],
    ),
  );

  void _alertsSheet() {
    ctl.fetchAlerts();
    _sheet((close) => _alerts(close));
  }

  String _gdName() {
    final db = store.db;
    if (db == null) return '';
    final g = godowns(db).where((x) => str(x['id']) == userGd).firstOrNull;
    return g == null ? 'Not set' : str(g['name']);
  }

  /// round 3: every user can pick their own default godown (the admin can also set it under Users)
  void _myGodown() {
    var v = userGd;
    openModal(
      (ctx) => StatefulBuilder(
        builder: (ctx, ss) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'New challan and purchase lines start with this godown. You can still change the godown on any line.',
              style: ts(size: Z.fsXs, color: C.mu),
            ),
            const SizedBox(height: 10),
            Fld(
              l: 'Default godown',
              ns: true,
              v: v,
              c: (x) => ss(() => v = x),
              o: [
                ['', 'No default (first godown)'],
                ...godowns(store.db!).map((g) => [str(g['id']), str(g['name'])]),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Btn('Cancel', onTap: () => Navigator.of(ctx).pop()),
                const SizedBox(width: 8),
                Btn.primary(
                  'Save',
                  icon: 'Save',
                  onTap: () async {
                    try {
                      final u = await Api.updateMe({'defaultGodown': v});
                      if (u['id'] == null) throw ApiError('The server did not save the godown');
                      await ctl.refreshMe(force: true);
                      userGd = str(u['defaultGodown']);
                      notify('Saved default godown');
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    } catch (e) {
                      notify(e is ApiError && e.status == 404 ? 'Update the server to the round 7 backend to save a default godown' : (e is ApiError ? e.message : 'Could not save default godown'));
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
      title: 'My default godown',
      maxWidth: 440,
    );
  }

  // phone: a native-style navigation drawer, with the signed-in user at the top and the account options at the bottom
  Widget _phoneDrawer(String cur) {
    final me = ctl.me!;
    final co = str(asMap(firstSettings(store.db))['name']).ifEmpty('Accounting');
    final badge = {'Challans': n0(ctl.alertSummary['pendingChallans']).toInt(), 'Sales': n0(ctl.alertSummary['pendingSales']).toInt(), 'Purchases': n0(ctl.alertSummary['pendingPurchases']).toInt()};
    final groups = _groups();
    void close() => setState(() => menuOpen = false);
    void go(String t) {
      close();
      ctl.go(t);
    }

    Widget item(String icon, String text, VoidCallback onTap, {bool on = false, int b = 0, bool bad = false, Widget? trail}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
      child: Material(
        color: on ? C.acSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(99),
        child: InkWell(mouseCursor: kClick, 
          borderRadius: BorderRadius.circular(99),
          onTap: onTap,
          child: SizedBox(
            height: 46,
            child: Row(
              children: [
                const SizedBox(width: 16),
                Ic(icon, size: 19, color: bad ? C.bad : (on ? C.acTx : C.tx2)),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ts(size: 14.5, w: on ? FontWeight.w700 : FontWeight.w500, color: bad ? C.bad : (on ? C.acTx : C.tx)),
                  ),
                ),
                if (b > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                    decoration: BoxDecoration(color: C.ac, borderRadius: BorderRadius.circular(99)),
                    child: Text(
                      '$b',
                      style: ts(size: 11, w: FontWeight.w700, color: Colors.white),
                    ),
                  ),
                if (trail != null) trail,
                const SizedBox(width: 14),
              ],
            ),
          ),
        ),
      ),
    );
    Widget head(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(26, 14, 16, 6),
      child: Text(
        t,
        style: ts(size: 12, w: FontWeight.w700, color: C.mu, ls: .3),
      ),
    );
    final top = MediaQuery.paddingOf(context).top;
    return Material(
      color: C.card,
      elevation: 16,
      shadowColor: Colors.black54,
      borderRadius: const BorderRadius.horizontal(right: Radius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // profile header
          Container(
            padding: EdgeInsets.fromLTRB(20, top + 18, 16, 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [C.ac, C.acH]),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .35), shape: BoxShape.circle),
                      child: Avatar(str(me['name']), size: 52, font: 18, brand: true),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: close,
                      tooltip: 'Close',
                      icon: Ic('X', size: 22, color: Colors.white),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  str(me['name']),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: ts(size: 17, w: FontWeight.w700, color: Colors.white),
                ),
                const SizedBox(height: 2),
                Text('@${me['username']} · ${roleName(me['role'])}', style: ts(size: 12.5, color: Colors.white.withValues(alpha: .9))),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final t in [('Store', co), ('Warehouse', 'Godown: ${_gdName()}')])
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .18), borderRadius: BorderRadius.circular(99)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Ic(t.$1, size: 14, color: Colors.white),
                            const SizedBox(width: 5),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 190),
                              child: Text(
                                t.$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ts(size: 11.5, w: FontWeight.w600, color: Colors.white),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(top: 6, bottom: 12),
              children: [
                for (final g in groups) ...[head(g.key), for (final t in g.value) item(ICONS[t] ?? 'FileText', label(t), () => go(t), on: t == cur, b: badge[t] ?? 0)],
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Divider(height: 1, color: C.bd, indent: 20, endIndent: 20),
                ),
                head('Account'),
                item(
                  ctl.dark ? 'Sun' : 'Moon',
                  ctl.dark ? 'Light theme' : 'Dark theme',
                  () => ctl.setDark(!ctl.dark),
                  trail: Switch(value: ctl.dark, onChanged: (v) => ctl.setDark(v)),
                ),
                item(
                  'Type',
                  ctl.density == 'compact' ? 'Larger text' : 'Smaller text',
                  () => ctl.setDensity(ctl.density == 'compact' ? 'comfortable' : 'compact'),
                  trail: Switch(value: ctl.density == 'comfortable', onChanged: (v) => ctl.setDensity(v ? 'comfortable' : 'compact')),
                ),
                // round 30: the font on the phone too (Poppins by default)
                item('Type', 'Font: ${FONTS[ctl.font]?.$1 ?? 'Poppins'}', () => _pickFont()),
                item('Layers', 'My default godown', () {
                  close();
                  _myGodown();
                }),
                item('Printer', 'Printing setup', () {
                  close();
                  openPrintSetup();
                }),
                item('LogOut', 'Sign out', () {
                  close();
                  ctl.logout();
                }, bad: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// round 30: pick the app font (phone menu)
  void _pickFont() => openModal(
    (ctx) => ListenableBuilder(
      listenable: ctl,
      builder: (_, __) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final f in FONTS.entries)
            ListTile(
              title: Text(f.value.$1, style: TextStyle(fontFamily: f.value.$2, fontSize: 16, color: C.tx)),
              trailing: ctl.font == f.key ? Ic('CheckCircle', size: 20, color: C.acIc) : null,
              onTap: () {
                ctl.setFont(f.key);
                Navigator.of(ctx).pop();
              },
            ),
        ],
      ),
    ),
    title: 'Font',
    maxWidth: 420,
  );

  Widget _phoneBar(String cur) {
    final atHome = cur == ctl.home() || cur.isEmpty;
    final co = str(asMap(firstSettings(store.db))['name']).ifEmpty('Accounting');
    final total = n0(ctl.alertSummary['totalAlerts']).toInt();
    final title = ctl.denied != null ? label(ctl.denied!) : (atHome ? co : label(cur));
    Widget act(String ic, String tip, VoidCallback onTap, {int badge = 0}) => IconButton(
      tooltip: tip,
      onPressed: onTap,
      icon: Badge(
        isLabelVisible: badge > 0,
        label: Text(badge > 99 ? '99+' : '$badge'),
        backgroundColor: const Color(0xFFD53D4F),
        child: Ic(ic, size: 22, color: C.tx),
      ),
    );
    return Material(
      color: C.card,
      child: SafeArea(
        bottom: false,
        child: Container(
          height: 56,
          padding: const EdgeInsets.only(left: 4, right: 4),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: C.bd)),
          ),
          child: Row(
            children: [
              atHome
                  ? IconButton(
                      tooltip: 'Menu',
                      onPressed: () => setState(() => menuOpen = true),
                      icon: Ic('Menu', size: 23, color: C.tx),
                    )
                  : IconButton(
                      tooltip: 'Back',
                      onPressed: () => _back(header: true),
                      icon: Ic('ArrowLeft', size: 23, color: C.tx),
                    ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: ts(size: atHome ? 16 : 18, w: FontWeight.w700, height: 1.2), // round 31: company name a little smaller
                    ),
                  ],
                ),
              ),
              const _SyncBadge(),
              // round 95: no GST / GST + STP label and no press-and-hold; the AI icon only opens the AI Assistant.
              // The mode is switched from the Dashboard filter (tap "Filters").
              if (cur != 'AI Assistant' && ctl.allowed().contains('AI Assistant')) AiModeButton(phone: true, onTap: () => ctl.go('AI Assistant', {'back': cur})),
              act('Bell', 'Alerts', _alertsSheet, badge: total),
              const SizedBox(width: 2),
            ],
          ),
        ),
      ),
    );
  }

  Widget _phoneNav(String cur) {
    final tabs = ctl.tabs();
    final items = <(String, String, String, String)>[
      for (final t in [
        ('Dashboard', 'Home', 'Home', 'Home'),
        ('Challans', 'ReceiptText', 'ReceiptText', 'Challans'),
        ('Customer Payments', 'ArrowDownLeft', 'ArrowDownLeft', 'Receipt'),
        // round 39: Payment instead of Day Book, Transfer instead of Purchase
        ('Supplier Payments', 'ArrowUpRight', 'ArrowUpRight', 'Payment'),
        ('Products & Stocks', 'Package', 'Package', 'Stock'),
      ])
        if (tabs.contains(t.$1)) t,
    ].take(4).toList();
    final idx = items.indexWhere((x) => x.$1 == cur);
    final canPur = tabs.contains('Transfer');
    final offBar = idx < 0 && canPur && cur != 'Transfer'; // a page not on the bar: nothing lit
    return NavigationBar(
      height: 64,
      backgroundColor: C.card,
      indicatorColor: offBar ? Colors.transparent : C.acSoft,
      labelTextStyle: offBar ? WidgetStatePropertyAll(ts(size: 12, w: FontWeight.w500, color: C.tx2)) : null,
      surfaceTintColor: Colors.transparent,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      // round 10: the last button opens Purchases instead of the menu (the menu stays on the ☰ of the home page);
      // a user without the Purchases page keeps the Menu button
      selectedIndex: idx < 0 ? items.length : idx,
      // a page that is not on the bar shows no highlight (the Purchase button lights up only on Purchases)

      onDestinationSelected: (i) {
        if (i == items.length) {
          if (canPur) {
            ctl.go('Transfer');
          } else {
            setState(() => menuOpen = true);
          }
        } else {
          ctl.go(items[i].$1);
        }
      },
      destinations: [
        for (final x in items)
          NavigationDestination(
            icon: MouseRegion(cursor: SystemMouseCursors.click, child: Ic(x.$2, size: 22, color: C.tx2)),
            selectedIcon: MouseRegion(cursor: SystemMouseCursors.click, child: Ic(x.$3, size: 22, color: C.acTx, stroke: 2)),
            label: x.$4,
          ),
        canPur
            ? NavigationDestination(
                icon: MouseRegion(cursor: SystemMouseCursors.click, child: Ic('ArrowLeftRight', size: 22, color: C.tx2)),
                selectedIcon: MouseRegion(cursor: SystemMouseCursors.click, child: offBar ? Ic('ArrowLeftRight', size: 22, color: C.tx2) : Ic('ArrowLeftRight', size: 22, color: C.acTx, stroke: 2)),
                label: 'Transfer',
              )
            : NavigationDestination(
                icon: MouseRegion(cursor: SystemMouseCursors.click, child: Ic('LayoutGrid', size: 22, color: C.tx2)),
                selectedIcon: MouseRegion(cursor: SystemMouseCursors.click, child: Ic('LayoutGrid', size: 22, color: C.acTx, stroke: 2)),
                label: 'Menu',
              ),
      ],
    );
  }

  Widget _sep() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: Text('/', style: ts(size: 10, color: C.ph, height: 1)),
  );
}

class _Logo extends StatelessWidget {
  final double size;
  const _Logo({this.size = 30});
  @override
  // round 143: the SmartVyapari icon (book with S V). round 145: the Accounting brand keeps the plain box (round 142).
  Widget build(BuildContext context) => Brand.iconLogo
      ? Image.asset(
          'assets/icon/app_icon.png',
          width: size,
          height: size,
          filterQuality: FilterQuality.medium,
        )
      : Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: C.logo, borderRadius: BorderRadius.circular(size * .3)),
          child: Ic('Package', size: size * .57, color: Colors.white),
        );
}

class Logo extends _Logo {
  const Logo({super.size});
}

// ───────── dropdown helpers (.ddw / .dd) ─────────
class _Drop extends StatefulWidget {
  final Widget Function(VoidCallback open) button;
  final Widget Function(VoidCallback close) panel;
  final double width;
  /// round 97: space between the button and the panel (the GST / GST + STP dropdown sits closer, a little higher)
  final double gap;
  /// round 97: the panel opens from the button's left edge to the right (the GST / GST + STP dropdown: hung from the
  /// right edge it went under the side menu on desktop and showed only its tick)
  final bool fromLeft;
  /// round 99: the panel opens to the right of the button, its middle level with the button (Filters title)
  final bool beside;
  const _Drop({required this.button, required this.panel, this.width = 220, this.gap = 8, this.fromLeft = false, this.beside = false});
  @override
  State<_Drop> createState() => _DropState();
}

class _DropState extends State<_Drop> {
  final _c = OverlayPortalController();
  final _link = LayerLink();
  final _grp = Object();
  void _toggle() => _c.isShowing ? _c.hide() : _c.show();
  @override
  Widget build(BuildContext context) => TapRegion(
    groupId: _grp,
    child: CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _c,
        overlayChildBuilder: (ctx) {
          final sw = MediaQuery.sizeOf(ctx).width;
          final w = sw <= 600 ? (widget.width < sw - 16 ? widget.width : sw - 16) : widget.width;
          // round 92: the panel always stays on the screen (8 px from each side). It hangs from the button's right
          // edge; a button far from the right side (the GST pill on a phone) moved it off the left edge before.
          var dx = 0.0;
          final box = context.findRenderObject();
          // round 97: measured inside the overlay the panel is drawn in (on desktop that is the page area, right of
          // the side menu), so the panel is never cut off by it
          final ov = Overlay.maybeOf(ctx)?.context.findRenderObject();
          final ovBox = ov is RenderBox && ov.hasSize ? ov : null;
          final ow = ovBox?.size.width ?? sw;
          if (box is RenderBox && box.hasSize) {
            final left = (ovBox != null ? box.localToGlobal(Offset.zero, ancestor: ovBox) : box.localToGlobal(Offset.zero)).dx;
            final right = left + box.size.width;
            if (widget.beside) {
              // round 99: start 12 px right of the title; keep 56 px free on the right for the close (X) button
              final maxRight = ow - 56;
              if (right + 12 + w > maxRight) dx = maxRight - (right + 12 + w);
              if (right + 12 + dx < 8) dx = 8 - (right + 12);
            } else if (widget.fromLeft) {
              if (left + w > ow - 8) dx = (ow - 8) - (left + w);
              if (left + dx < 8) dx = 8 - left;
            } else {
              if (right - w < 8) dx = 8 - (right - w);
              if (right + dx > ow - 8) dx = (ow - 8) - right;
            }
          }
          return CallbackShortcuts(
            bindings: {const SingleActivator(LogicalKeyboardKey.escape): _c.hide},
            child: Stack(
              children: [
                CompositedTransformFollower(
                  link: _link,
                  targetAnchor: widget.beside ? Alignment.centerRight : widget.fromLeft ? Alignment.bottomLeft : Alignment.bottomRight,
                  followerAnchor: widget.beside ? Alignment.centerLeft : widget.fromLeft ? Alignment.topLeft : Alignment.topRight,
                  offset: widget.beside ? Offset(12 + dx, -6) : Offset(dx, widget.gap),
                  child: Align(
                    alignment: widget.beside ? Alignment.centerLeft : widget.fromLeft ? Alignment.topLeft : Alignment.topRight,
                    child: TapRegion(
                      groupId: _grp,
                      onTapOutside: (_) => _c.hide(),
                      child: Material(
                        color: Colors.transparent,
                        child: Container(
                          width: w,
                          clipBehavior: Clip.antiAlias,
                          decoration: BoxDecoration(
                            color: C.card,
                            border: Border.all(color: C.bd),
                            borderRadius: BorderRadius.circular(10),
                            boxShadow: C.shPop,
                          ),
                          child: KeyMenu(onClose: _c.hide, child: widget.panel(_c.hide)), // round 141: ↑ / ↓, Enter, Esc
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
        child: widget.button(_toggle),
      ),
    ),
  );
}

class _DdLbl extends StatelessWidget {
  final String t;
  const _DdLbl(this.t);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
    child: Text(
      t.toUpperCase(),
      style: ts(size: Z.fsXs, w: FontWeight.w600, color: C.mu, ls: .6),
    ),
  );
}

class _DdItem extends StatelessWidget {
  final String icon, text;
  final Widget? trail;
  final VoidCallback onTap;
  final bool bad;
  const _DdItem({required this.icon, required this.text, required this.onTap, this.trail, this.bad = false});
  @override
  Widget build(BuildContext context) => Hover(
    onTap: onTap,
    builder: (h) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      color: h ? (bad ? C.badBg : C.mutedBg) : null,
      child: Row(
        children: [
          Ic(icon, size: 15, color: bad ? C.bad : C.mu),
          const SizedBox(width: 9),
          Expanded(
            child: Text(text, style: ts(color: bad ? C.bad : C.tx)),
          ),
          if (trail != null) trail!,
        ],
      ),
    ),
  );
}

class _Tg extends StatelessWidget {
  final String v;
  final void Function(String) c;
  final List<List<String>> o;
  const _Tg({required this.v, required this.c, required this.o});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(12, 2, 12, 8),
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(color: C.tabList, borderRadius: BorderRadius.circular(8)),
    child: Row(
      children: [
        for (final x in o)
          Expanded(
            child: Hover(
              onTap: () => c(x[0]),
              builder: (h) => Container(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                decoration: BoxDecoration(
                  color: v == x[0] ? C.card : null,
                  border: Border.all(color: v == x[0] ? C.bd : Colors.transparent),
                  borderRadius: BorderRadius.circular(6),
                  boxShadow: v == x[0] ? C.sh : null,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Ic(x[2], size: 13, color: v == x[0] ? C.tx : C.mu),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        x[1],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(w: FontWeight.w500, color: v == x[0] ? C.tx : C.mu),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

// ───────── sync badge (offline outbox) ─────────
class _SyncBadge extends StatelessWidget {
  const _SyncBadge();
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: Api.offlineState,
    builder: (_, __, ___) {
      // round 3: no offline mode. Only shows if an older app version left unsent entries on this device.
      final n = Api.outbox().length;
      if (n == 0) return const SizedBox.shrink();
      final tone = C.info;
      return Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Hover(
          onTap: () => _outbox(),
          builder: (h) => Container(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 9),
            decoration: BoxDecoration(
              color: C.infoBg,
              border: Border.all(color: C.infoBd),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              children: [
                Ic('Cloud', size: 14, color: tone),
                const SizedBox(width: 6),
                Text(
                  Api.isSyncing() ? 'Syncing…' : '$n to sync',
                  style: ts(size: Z.fsSm, w: FontWeight.w600, color: tone),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );

  void _outbox() => openModal(
    (ctx) => ValueListenableBuilder<int>(
      valueListenable: Api.offlineState,
      builder: (_, __, ___) {
        final l = Api.outbox();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Entries saved by an older version of the app while offline, waiting to be sent.', style: ts(color: C.mu)),
            const SizedBox(height: 10),
            Tbl(
              h: const ['Entry', 'Made at', 'Status', ''],
              empty: 'Nothing waiting',
              rows: [
                for (final i in l)
                  [
                    str(i['label']).isEmpty ? str(i['path']) : str(i['label']),
                    fmtD(istYmd(i['at'])),
                    i['status'] == 'failed' ? Tag('Failed: ${i['error'] ?? ''}', fg: C.bad, bg: C.badBg, border: C.badBd) : const Tag('Waiting'),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (i['status'] == 'failed') Btn('Retry', sm: true, onTap: () => Api.retry(str(i['key']))),
                        const SizedBox(width: 6),
                        Btn.bad(
                          'Discard',
                          sm: true,
                          onTap: () async {
                            if (await askConfirm('Discard this entry? It will not be sent to the server.')) Api.discard(str(i['key']));
                          },
                        ),
                      ],
                    ),
                  ],
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Btn.primary(
                  'Sync now',
                  icon: 'Cloud',
                  onTap: () async {
                    final n = await Api.syncNow();
                    if (n > 0) {
                      notify('Sent $n entr${n == 1 ? 'y' : 'ies'} to the server');
                      store.up();
                    }
                  },
                ),
              ],
            ),
          ],
        );
      },
    ),
    title: 'Offline entries',
    maxWidth: 640,
  );
}

// ───────── command palette ─────────
class _Cmdk extends StatefulWidget {
  final List<M> items;
  const _Cmdk({required this.items});
  @override
  State<_Cmdk> createState() => _CmdkState();
}

class _CmdkState extends State<_Cmdk> {
  String q = '';
  final _tc = TextEditingController(); // round 43: so the microphone can fill it

  @override
  void dispose() {
    _tc.dispose();
    _sc.dispose();
    super.dispose();
  }
  int i = 0;
  // round 148: the highlighted row always stays in view while ↑ / ↓ move it
  final _sc = ScrollController();
  final Map<int, GlobalKey> _rk = {};
  void _go(int to, int len) {
    if (len == 0) return;
    setState(() => i = to.clamp(0, len - 1));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _rk[i]?.currentContext;
      if (c != null && c.mounted) Scrollable.ensureVisible(c, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      final c2 = _rk[i]?.currentContext;
      if (c2 != null && c2.mounted) Scrollable.ensureVisible(c2, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    });
  }

  List<M> get list => widget.items.where((t) => '${t['name']} ${t['group']} ${DESC[t['id']] ?? ''}'.toLowerCase().contains(q.toLowerCase())).toList();
  void _open(M t) {
    Navigator.of(context).pop();
    ctl.go(str(t['id']));
  }

  @override
  Widget build(BuildContext context) {
    final l = list;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Focus(
          onKeyEvent: (_, e) {
            if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
            final k = e.logicalKey;
            if (k == LogicalKeyboardKey.arrowDown) {
              _go(i + 1 >= l.length ? 0 : i + 1, l.length); // the end wraps to the top, like Tally's Go To
              return KeyEventResult.handled;
            }
            if (k == LogicalKeyboardKey.arrowUp) {
              _go(i - 1 < 0 ? l.length - 1 : i - 1, l.length);
              return KeyEventResult.handled;
            }
            if (k == LogicalKeyboardKey.pageDown || k == LogicalKeyboardKey.pageUp) {
              _go(i + (k == LogicalKeyboardKey.pageDown ? 8 : -8), l.length);
              return KeyEventResult.handled;
            }
            if (e.logicalKey == LogicalKeyboardKey.enter && i < l.length) {
              _open(l[i]);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: Container(
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: C.bd)),
            ),
            child: Row(
              children: [
                Ic('Search', size: 16, color: C.mu),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _tc,
                    autofocus: true,
                    style: ts(size: 13),
                    cursorColor: C.ac,
                    decoration: InputDecoration(
                      border: InputBorder.none,
                      hintText: 'Search pages and actions…',
                      hintStyle: ts(size: 13, color: C.ph),
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() {
                      q = v;
                      i = 0;
                    }),
                  ),
                ),
                // round 43: speak a page or action
                ?micBtn((said) {
                  final v = said.trim();
                  _tc.value = TextEditingValue(text: v, selection: TextSelection.collapsed(offset: v.length));
                  setState(() {
                    q = v;
                    i = 0;
                  });
                }, prompt: 'Say a page or action', size: 15),
                const Kbd('Esc'),
              ],
            ),
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360),
          child: l.isEmpty
              ? const Empty(t: 'No match', s: 'Try another word')
              : SingleChildScrollView(
                  controller: _sc,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (var n = 0; n < l.length; n++)
                      MouseRegion(
                        key: _rk.putIfAbsent(n, GlobalKey.new),
                        onEnter: (_) => setState(() => i = n),
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: () => _open(l[n]),
                          child: Container(
                            key: n == i ? const ValueKey('cmdkHi') : null,
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                            // round 148: a clear mark on the picked row – tinted, with a coloured edge and the Enter key
                            decoration: BoxDecoration(
                              color: n == i ? C.acSoft : null,
                              borderRadius: BorderRadius.circular(7),
                              border: Border.all(color: n == i ? C.ac : Colors.transparent, width: 1.5),
                            ),
                            child: Row(
                              children: [
                                Tile(ICONS[l[n]['id']] ?? 'FileText', c: TINTS[l[n]['id']] ?? 'blue', box: 24, icon: 13, radius: 6),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(str(l[n]['name']), style: ts(color: n == i ? C.acTx : C.tx)),
                                ),
                                Text(
                                  str(l[n]['group']),
                                  style: ts(size: Z.fsXs, color: C.mu),
                                ),
                                if (n == i) ...[const SizedBox(width: 6), Ic('CornerDownLeft', size: 13, color: C.ac)],
                              ],
                            ),
                          ),
                        ),
                      ),
                  ]),
                ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: C.bd)),
          ),
          child: Wrap(
            spacing: 12,
            children: [
              for (final x in [
                ['↑ ↓', 'move'],
                ['Enter', 'open'],
                ['Ctrl \\', 'toggle menu'],
              ])
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Kbd(x[0]),
                    const SizedBox(width: 4),
                    Text(
                      x[1],
                      style: ts(size: Z.fsXs, color: C.mu),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// round 100: the shortcuts list (F1, Ctrl + /, the keyboard button in the top bar) – in groups
final KEY_GROUPS = <(String, List<List<String>>)>[
  // round 148: the Tally keys first (TallyPrime / Tally ERP 9), then the app's own
  ('Tally keys (the same as TallyPrime)', [
    ['Alt + G', 'Go To: a page or action (↑ / ↓ move and scroll, Enter opens)'],
    ['F2  ·  Alt + F2  ·  Alt + F12', 'Filter by date: on any list (also the party ledger and Account ledger) Custom opens with the From calendar – pick with the arrows, Enter → To\'s calendar, Enter applies (Tab → Reset)'],
    ['Ctrl + R  (Alt + R)', 'On a list entry: hides it at once – totals and balances are worked out without it; nothing is deleted. Leave the page and it shows again. No entry picked: New Receipt'],
    ['Alt + A', 'Add voucher: on a ledger a new entry of the picked entry\'s kind; on a list page its "+ New …" button'],
    ['Ctrl + U  (Alt + U)', 'Bring back the last hidden entry (again for the one before it)'],
    ['Page Up / Page Down', 'On an entry\'s details page: the entry above / below in the list it was opened from'],
    ['F4', 'Contra: a new Transfer between bank / STP accounts'],
    ['F5', 'Payment. On an open receipt: turn it into a payment (filled in, the keyboard on Save: Enter saves)'],
    ['F6', 'Receipt. On an open payment: turn it into a receipt (filled in, the keyboard on Save: Enter saves)'],
    ['F7', 'Journal: a new General Entry (party to party)'],
    ['Alt + F7', 'Stock Journal: move stock from one product into another, manufacturing, consumption, stock adjustment'],
    ['F8', 'Sales: a new Sale (without challan)'],
    ['F9', 'Purchase: a new Purchase invoice'],
    ['Ctrl + F8', 'Credit note: the Sale return of the challan that is open'],
    ['F10', 'Other vouchers: the Create list (every entry type)'],
    ['F11', 'Features: Settings'],
    ['F12', 'Configure: Print setup (paper and printer)'],
    ['Alt + 2', 'Duplicate the open receipt / payment (a new one, filled in)'],
    ['Ctrl + A', 'Accept: save the entry'],
    ['Ctrl + Q', 'Quit the open form or pop-up without saving'],
    ['Alt + C', 'Create a new party / product from the box you are in'],
    ['Alt + I', 'Ledger: Insert Voucher on the date of the picked entry'],
    ['Alt + P', 'Print the entry that is open'],
    ['Alt + D', 'Delete the entry that is open'],
    ['Enter', 'Next field; after the last field, Save'],
    ['Backspace', 'Previous field (when the field is empty)'],
    ['Esc', 'Close / go back'],
    ['Backspace  (not typing)', 'On a details page (challan, receipt, purchase …), a party ledger or a print view: back to the list'],
  ]),
  ('Tally keys that work differently here', [
    ['Alt + W', 'Share the open entry on WhatsApp (Tally: Ctrl + M / Alt + M e-mail)'],
    ['Alt + E', 'Edit the open entry (Tally: export; here use the PDF button)'],
    ['Alt + M', 'The left menu (Tally: e-mail)'],
    ['Ctrl + Q  on a page', 'New Quotation when no form is open'],
    ['Ctrl + F9', 'Debit note: not in the app yet (a message says so)'],
    ['Alt + X', 'Cancel voucher: here it deletes the picked entry, after asking (restore it from the Deleted tab)'],
    ['Ctrl + R  outside a list', 'New Receipt (in a list it hides the entry, as in Tally)'],
  ]),
  ('Create an entry', [for (final c in CTRL_CREATE) ['Ctrl + ${c[0]}', c[2]]]),
  // round 150: Ctrl + ` the Dashboard, Ctrl + 1 … 0 its cards in their order (a card the shop does not show is skipped)
  ('Open a page (from any page)', [
    ['Ctrl + `', 'Dashboard'],
    ['Ctrl + 1', 'Challans (the 1st Dashboard card)'],
    ['Ctrl + 2', 'The 2nd Dashboard card (Day Book)'],
    ['Ctrl + 3', 'The 3rd card (Stock in godown)'],
    ['Ctrl + 4  /  5  /  6', 'Due Debtors  /  High Due Debtors  /  Locked Debtors'],
    ['Ctrl + 7  /  8', 'Outstanding receivable  /  Outstanding payable'],
    ['Ctrl + 9  /  0', 'Receipt  /  Payment'],
    ['Note', 'The numbers follow the Dashboard card order – if your shop hides a card, the next one moves up'],
  ]),
  ('Dashboard quick keys (not while typing in a box)', [for (final q in DASH_QUICK_HELP) q]),
  ('Anywhere', [
    ['Ctrl + I', 'Open the AI Assistant'],
    ['Ctrl + F', 'Search everything (parties, challans, entries, banks)'],
    ['Ctrl + K', 'Go to a page or action (as Alt + G)'],
    ['Ctrl + Tab', 'Next tab of the page (Pending → Approved → All → Deleted → Pending)'],
    ['Type a letter or number', 'On a list or entry: it goes into the page\'s Search box by itself'],
    ['Ctrl + Shift + Tab', 'Previous tab (also Ctrl + Page Up / Page Down)'],
    ['Ctrl + \\', 'Collapse / expand the menu'],
    ['F1  or  Ctrl + /', 'Show this list of shortcuts (also in Settings)'],
  ]),
  ('Inside a form', [
    ['Ctrl + S', 'Save the form'],
    ['Ctrl + Enter', 'Save the form (desktop entry forms)'],
    ['Enter  or  Tab', 'Next field (Tally style) – after the last field the Save button'],
    ['← / →  on Save', 'Save ⇄ Cancel; Enter presses it'],
    ['Shift + Enter  or  Shift + Tab', 'Previous field'],
    ['Alt + N', 'Add products / a line (Challan, Purchase, General Entry search)'],
    ['↑ / ↓', 'Move through a dropdown (it opens by itself when the cursor comes in)'],
    ['F4', 'Open the dropdown or the calendar (in a date box or dropdown)'],
    ['Type 5, 5/3 or 05/03/2026', 'Date box: the date; ↑ / ↓ a day (entry forms); F4 or Space the calendar'],
    ['Calendar: ← → ↑ ↓', 'A day / a week; Page Up / Down a month; T today; Enter takes it; Tab goes on; Esc closes'],
    ['← / →  or  Space', 'Switch a choice (Tax / STP, GST / STP)'],
    ['Challan / Purchase', 'GST + STP mode: the cursor starts on the Bill type; GST mode: on the Party'],
    ['Esc', 'Close the dropdown, pop-up or the entry; Esc again → Dashboard'],
  ]),
  ('Lists and pages', [
    ['↑ / ↓', 'The entry above / below (the list scrolls with it). On the last / first entry the page scrolls and the cursor stays on it'],
    ['↑ / ↓  from a button or the Search box', 'Onto the list\'s entries (the picked one has a purple bar and colour)'],
    ['Enter  ·  double click', 'Open the entry (one click only picks it)'],
    ['Tab  /  Shift + Tab', 'The next / previous tab of the page (Pending → Approved → All → Deleted)'],
    ['← / →', 'The columns of the picked entry (the list scrolls sideways); on the Action column Enter goes to its buttons'],
    ['Shift + ← / →', 'Scroll a wide list sideways'],
    ['Home / End', 'The first / last entry'],
    ['↑ / ↓ · Page Up / Page Down', 'Scroll the page (when no list uses the arrows)'],
    ['Backspace  (on a page)', 'Back to the page before (when not typing in a box)'],
    ['Dashboard: ← → ↑ ↓ · Tab · Enter', 'Move between the cards (Challans first) and open one'],
    ['Pending / SPH Orders: ↑ / ↓ · Enter', 'The page opens on the newest order; Enter opens it (on its Dispatch button), Ctrl + Enter = Dispatch'],
    ['↑ ↓ ← →  with nothing picked', 'The keyboard comes back to the page (its list, first entry picked)'],
  ]),
  ('Moving around', [
    ['Alt + M', 'The left menu: ↑ / ↓ choose a page, Enter opens it; Alt + M again, → or Esc back to the page'],
    ['Alt + T', 'The top bar (AI Assistant, Create, date, alerts, user): ← / → choose, Enter opens, ↓ or Esc back'],
    ['Tab  /  Shift + Tab', 'Next / previous field, button, tab or option on the page (never into the menu)'],
    ['← / →', 'The button, card or option beside (Print · Party ledger · Edit … on a challan)'],
    ['↑ / ↓', 'The button above / below when it is on the screen, else scroll the page'],
    ['Enter  or  Space', 'Press / open what has the purple ring'],
  ]),
  ('Product selection', [
    ['Enter on the Product box', 'Open the product list (F2 / Space change the product)'],
    ['↑ / ↓', 'Choose a product'],
    ['Enter', 'Add it – back on the form at its Qty (a product already on the form is added as a new line)'],
    ['Shift + Enter  or  Insert', 'Tick / untick it (to add several)'],
    ['Ctrl + Enter', 'Add the ticked products'],
  ]),
];
final KEYS = [for (final g in KEY_GROUPS) ...g.$2];

class _KeyHelp extends StatelessWidget {
  const _KeyHelp();
  Widget _row(List<String> k) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        SizedBox(
          width: 200,
          child: Wrap(
            spacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [for (final p in k[0].split(RegExp(r'\s+(?=\+|or)|(?<=\+|or)\s+'))) p == '+' || p == 'or' ? Text(p, style: ts(color: C.mu)) : Kbd(p.trim())],
          ),
        ),
        Expanded(child: Text(k[1], style: ts())),
      ],
    ),
  );
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final g in KEY_GROUPS) ...[
        Padding(padding: const EdgeInsets.only(top: 10, bottom: 2), child: Text(g.$1, style: ts(size: Z.fsSm, w: FontWeight.w700, color: C.mu))),
        for (final k in g.$2) _row(k),
      ],
      const SizedBox(height: 8),
      Text('On a Mac use ⌘ in place of Ctrl. The entry and page keys work while no form or pop-up is open.', style: ts(size: 12, color: C.mu)),
    ],
  );
}

class _NoAccess extends StatelessWidget {
  final String page;
  const _NoAccess({required this.page});
  @override
  Widget build(BuildContext context) => AppCard(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 30),
      child: Column(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: C.badBg, borderRadius: BorderRadius.circular(16)),
            alignment: Alignment.center,
            child: Ic('Lock', size: 26, color: C.bad),
          ),
          const SizedBox(height: 12),
          Text(
            NO_ACCESS,
            style: ts(size: 16, w: FontWeight.w700),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            '$page is not part of your login. Ask your admin to tick it for you on the Users → Permissions screen.',
            style: ts(color: C.mu),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 14),
          Btn.primary('Back to dashboard', icon: 'ArrowLeft', onTap: () => ctl.go(ctl.tabs().isNotEmpty ? ctl.tabs().first : '')),
        ],
      ),
    ),
  );
}

class _Welcome extends StatelessWidget {
  final String name;
  const _Welcome({required this.name});
  @override
  Widget build(BuildContext context) => AppCard(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 30),
      child: Column(
        children: [
          const Tile('Plus', box: 56, icon: 26),
          const SizedBox(height: 12),
          Text('Welcome, $name', style: ts(size: 16, w: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(
            'Use the Create button at the top to add an entry. Ask your admin if you need to see more pages.',
            style: ts(color: C.mu),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );
}

/// a page that has not been ported to Flutter yet (honest placeholder)
class PendingPage extends StatelessWidget {
  final String page;
  const PendingPage({super.key, required this.page});
  @override
  Widget build(BuildContext context) => AppCard(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 30),
      child: Column(
        children: [
          const Tile('Clock', c: 'amber', box: 56, icon: 26),
          const SizedBox(height: 12),
          Text(
            '${pageTitle(page)} is not available in the app yet',
            style: ts(size: 16, w: FontWeight.w700),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            'This screen still works in the web app. Nothing is lost – the data is on the same server.',
            style: ts(color: C.mu),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );
}

// ───────── server address (desktop / Android) ─────────
/// the server address is set once at install time, so it is not shown on screen: a double click (round 104) or a long
/// press on the logo of the sign-in page (or "Change server" on the connection error screen) opens this box
void openServerBox() => openModal(
  (ctx) => const Padding(padding: EdgeInsets.only(bottom: 4), child: ServerBox()),
  title: 'Server address',
  maxWidth: 460,
);

class ServerBox extends StatefulWidget {
  final bool restartOnSave;
  const ServerBox({super.key, this.restartOnSave = true});
  @override
  State<ServerBox> createState() => _ServerBoxState();
}

class _ServerBoxState extends State<ServerBox> {
  late final tc = TextEditingController(text: Api.serverUrl());
  String st = '';
  Future<void> _test() async {
    final u = tc.text.trim().replaceAll(RegExp(r'/+$'), '');
    if (!RegExp(r'^https?://\S+$', caseSensitive: false).hasMatch(u)) {
      setState(() => st = 'Enter an address like https://accounts.myshop.in');
      return;
    }
    if (Api.httpsOnly && Api.insecure(u)) {
      setState(() => st = 'Use the secure https:// address of the server.');
      return;
    }
    setState(() => st = 'Checking…');
    if (await Api.health(u)) {
      await Api.setServerUrl(u);
      setState(() => st = 'Connected.');
      if (ctl.me != null) {
        await ctl.logout();
      }
      if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
      notify('Connected to $u', 'ok');
    } else {
      setState(() => st = 'Could not reach $u. Check the address and the internet.');
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        'Server address',
        style: ts(size: Z.fsSm, w: FontWeight.w500, color: C.tx2),
      ),
      const SizedBox(height: 5),
      Row(
        children: [
          Expanded(
            child: SizedBox(
              height: Z.hIn,
              child: TextField(
                key: const ValueKey('server-url'),
                controller: tc,
                autofocus: true, // round 104: type at once; Enter = Use
                style: ts(size: Z.fsSm),
                decoration: inputDeco(ph: 'https://accounts.myshop.in'),
                onSubmitted: (_) => _test(),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Btn('Use', onTap: _test),
        ],
      ),
      if (st.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Text(
            st,
            style: ts(size: Z.fsXs, color: C.mu),
          ),
        ),
      const InsecureNote(),
    ],
  );
}

/// round 97: a short warning while the server address is a plain http:// address on the internet (logins and data
/// are not encrypted on the way). Nothing is shown for https:// or a local address.
class InsecureNote extends StatelessWidget {
  const InsecureNote({super.key});
  @override
  Widget build(BuildContext context) {
    if (!Api.insecure()) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Ic('AlertTriangle', size: 14, color: C.warn),
        const SizedBox(width: 6),
        Expanded(
          child: Text('Not a secure connection (http://). Ask for the server\'s https:// address and set it by double-clicking the logo on the sign-in page.',
              style: ts(size: Z.fsXs, color: C.warn)),
        ),
      ]),
    );
  }
}

/// round 36: the data a pull-down asks for, loaded in the background. When the book did not change the page's own
/// list is still loaded again (it may come from other users' changes), without any loader.
bool _pulling = false;
Future<void> _silentRefresh() async {
  if (_pulling) return;
  _pulling = true;
  try {
    final before = store.dataVersion;
    await ctl.refreshLive(force: true);
    if (store.dataVersion == before) store.emitDataChanged(true);
  } catch (_) {
  } finally {
    _pulling = false;
  }
}

/// round 36: pull-to-refresh without the spinner. Pulling the page down past its top by about 80 px (finger still on
/// the screen) calls [onPull] once; the page itself does not move or show anything.
class SilentPull extends StatefulWidget {
  final Widget child;
  final Future<void> Function() onPull;
  const SilentPull({super.key, required this.child, required this.onPull});
  @override
  State<SilentPull> createState() => _SilentPullState();
}

class _SilentPullState extends State<SilentPull> {
  double pulled = 0;
  bool fired = false;

  bool _on(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical || n.depth != 0) return false;
    if (n is ScrollStartNotification) {
      pulled = 0;
      fired = false;
    } else if (n is OverscrollNotification && n.dragDetails != null && n.overscroll < 0 && n.metrics.extentBefore == 0) {
      pulled -= n.overscroll; // Android: the list stays at the top, the finger keeps pulling
    } else if (n is ScrollUpdateNotification && n.dragDetails != null && n.metrics.pixels < 0) {
      pulled = -n.metrics.pixels; // iOS-style bounce
    } else if (n is ScrollEndNotification) {
      pulled = 0;
    }
    if (!fired && pulled > 80) {
      fired = true;
      HapticFeedback.selectionClick();
      widget.onPull();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollNotification>(onNotification: _on, child: widget.child);
}


/// round 91: which view of the books is open – "GST" (the default after every login and app start) or "GST + STP"
/// (every entry, as before). Always shown in the top bar, on every page. Tapping it opens the switch: GST + STP needs
/// the Admin or the STP › View tick (Users › Permissions); the server checks that too and writes every switch to the
/// Activity Log.
/// round 92: GST + STP asks for the password every time; round 100: the app goes back to GST by itself after
/// 10 minutes (STP_IDLE_MINUTES) with no activity or away from the app (StpGuard). The AI Assistant button is green in
/// GST and orange in GST + STP.

Future<void> switchBookView(String v) async {
  if ((v == 'all') == !Api.gstOnly) return;
  String? pw;
  if (v == 'all') {
    pw = await _askStpPassword();
    if (pw == null) return;
  }
  Api.hold();
  try {
    await DataLayer.whenSaved(); // nothing half-saved is carried into the other view
    await Api.setBookView(v, password: pw);
    // round 116: a NEW load in the new view (a load of the old view still running must not be reused)
    await store.load(onAuthFail: () => ctl.logout(), retry: true);
    store.emitDataChanged(true);
    ctl.fetchAlerts();
    // round 93: no message on a switch (only a wrong password is told)
  } on ApiError catch (e) {
    notify(e.message.isNotEmpty ? e.message : 'Could not switch', 'bad');
  } catch (_) {
    notify('Could not switch', 'bad');
  } finally {
    Api.release();
  }
}

/// round 124: closes the Filters sheet / dialog [ctx] is in – only that pop-up (a page under it stays). Does nothing
/// when [ctx] is not inside a pop-up.
void closeFiltersOf(BuildContext ctx) {
  final r = ModalRoute.of(ctx);
  if (r == null || r is! PopupRoute || !r.isActive) return;
  final nav = r.navigator;
  if (nav == null) return;
  if (r.isCurrent) {
    nav.pop();
  } else {
    nav.removeRoute(r);
  }
}

/// round 92: the password step before GST + STP (the user's own login password; the server checks it)
Future<String?> _askStpPassword() {
  var pw = '';
  return openModal<String>(
    (ctx) => StatefulBuilder(
      builder: (ctx, set) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Fld(l: 'Password', v: pw, t: 'password', autoFocus: true, noCheck: true, c: (x) => pw = x),
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          Btn('Cancel', onTap: () => Navigator.of(ctx).pop()),
          const SizedBox(width: 8),
          Btn.primary('OK', icon: 'Lock', onTap: () {
            if (pw.isEmpty) return;
            Navigator.of(ctx).pop(pw);
          }),
        ]),
      ]),
    ),
    title: 'GST + STP',
    maxWidth: 420,
  );
}

/// round 92: back to GST by itself. Round 100: after [idle] (10 minutes by default; STP_IDLE_MINUTES in the server's .env)
/// with no touch / click / key, or that long away from the app (closed, minimised, phone locked). Coming back to the app
/// within that time opens it again in the mode it was in (GST or GST + STP) – also when the phone had closed the app
/// meanwhile (the mode, its key and the time are kept on this device for that).
class StpGuard {
  static Timer? _t;
  static bool _on = false;
  static DateTime? _awayAt;
  static DateTime _lastSave = DateTime(2000);
  static const _pref = 'stpMode';

  /// the time-out in minutes: from the server (/auth/me, /auth/view), kept on this device; 10 until the server says
  static int get minutes {
    int? n;
    try {
      n = Api.prefs.getInt('stpIdleMin');
    } catch (_) {}
    return n != null && n >= 1 && n <= 720 ? n : 10;
  }

  static Duration get idle => Duration(minutes: minutes);
  static String get _idleTxt => '$minutes minute${minutes == 1 ? '' : 's'}';

  /// called once at start-up
  static void install() {
    if (_on) return;
    _on = true;
    bookModeMenu = (w, {beside = false}) => BookModeMenu(beside: beside, child: w); // round 95: the Dashboard filter opens the GST / GST + STP choice
    Api.bookView.addListener(() {
      if (Api.gstOnly) {
        _t?.cancel();
        _awayAt = null;
        _forget();
      } else {
        poke(force: true);
      }
    });
    HardwareKeyboard.instance.addHandler((_) {
      poke();
      return false;
    });
    AppLifecycleListener(
      onHide: () => _away(),
      onPause: () => _away(),
      onDetach: () => _away(),
      onResume: () => _back(),
      onShow: () => _back(),
    );
    if (!Api.gstOnly) poke(force: true); // round 100: opened again in GST + STP (restore) – the time-out runs from now
  }

  /// round 100: at start-up (before the books are loaded) – the app was closed in GST + STP less than [idle] ago by the
  /// same login: it opens in GST + STP again. Otherwise GST, as always.
  static void restore(M? me) {
    try {
      final raw = Api.prefs.getString(_pref);
      if (raw == null || me == null) return;
      final m = asMap(jsonDecode(raw));
      final at = DateTime.fromMillisecondsSinceEpoch(n0(m['at']).toInt());
      final fresh = DateTime.now().difference(at) < idle && !DateTime.now().isBefore(at.subtract(const Duration(minutes: 1)));
      if (fresh && str(m['uid']) == str(me['id']) && str(m['key']).isNotEmpty && mayViewStp(me)) {
        Api.viewKey = str(m['key']);
        Api.bookView.value = 'all';
      } else {
        _forget();
      }
    } catch (_) {
      _forget();
    }
  }

  static void _forget() {
    try {
      Api.prefs.remove(_pref);
    } catch (_) {}
  }

  /// the mode, its key and the time of the last activity – so a phone that closed the app can open it in the same mode
  static void _save({bool force = false}) {
    if (Api.gstOnly || Api.viewKey == null) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastSave).inSeconds < 20) return;
    _lastSave = now;
    try {
      Api.prefs.setString(_pref, jsonEncode({'uid': str(ctl.me?['id']), 'key': Api.viewKey, 'at': now.millisecondsSinceEpoch}));
    } catch (_) {}
  }

  /// any activity: the time-out starts again
  static void poke({bool force = false}) {
    if (Api.gstOnly) return;
    _t?.cancel();
    _t = Timer(idle, () => revert('$_idleTxt with no activity'));
    _save(force: force);
  }

  /// round 100: the app went to the background / was closed – nothing changes now; the time away is counted
  static void _away() {
    if (Api.gstOnly) return;
    _awayAt ??= DateTime.now();
    _save(force: true);
  }

  /// round 100: back in the app – within the time-out the mode stays as it was, else back to GST
  static void _back() {
    final at = _awayAt;
    _awayAt = null;
    if (Api.gstOnly || at == null) return;
    if (DateTime.now().difference(at) >= idle) {
      revert('away from the app for $_idleTxt');
    } else {
      poke(force: true);
    }
  }

  static Future<void> revert(String why) async {
    if (Api.gstOnly) return;
    _t?.cancel();
    _awayAt = null;
    _forget();
    try {
      await DataLayer.whenSaved().timeout(const Duration(seconds: 2));
    } catch (_) {}
    if (Api.gstOnly) return;
    Api.dropToGst(why);
    // an open pop-up / page on top may show STP figures: closed
    try {
      shellNavKey.currentState?.popUntil((r) => r.isFirst);
      navKey.currentState?.popUntil((r) => r.isFirst);
    } catch (_) {}
    try {
      await store.load(onAuthFail: () => ctl.logout());
      store.emitDataChanged(true);
      ctl.fetchAlerts();
    } catch (_) {}
    // round 93: no message (the colour of the AI button shows GST again)
  }
}

/// round 92: the AI Assistant button takes the colour of the mode – green in GST, orange in GST + STP
class AiModeButton extends StatelessWidget {
  final bool phone;
  final VoidCallback onTap;
  const AiModeButton({super.key, required this.phone, required this.onTap});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: Api.bookView,
    builder: (_, v, __) {
      final all = v == 'all';
      final fg = all ? C.warn : C.ok, bg = all ? C.warnBg : C.okBg;
      const tip = 'Open AI Assistant'; // round 95: no mode name shown
      if (phone) return IconButton(tooltip: tip, onPressed: onTap, icon: Ic('Wand', size: 22, color: fg));
      return Tooltip(
        message: tip,
        child: Hover(
          onTap: onTap,
          builder: (h) => Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: bg, border: Border.all(color: fg.withValues(alpha: h ? .9 : .5)), borderRadius: BorderRadius.circular(8)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Ic('Wand', size: 15, color: fg),
              const SizedBox(width: 6),
              Text('AI Assistant', style: ts(size: Z.fsSm, w: FontWeight.w600, color: fg)),
            ]),
          ),
        ),
      );
    },
  );
}

/// round 95: the GST / GST + STP choice, with no label of its own. It wraps the "Filters" title of the Dashboard
/// filter sheet (phone) and the filter icon of the Dashboard filter bar (desktop): a tap opens a small dropdown with
/// GST and GST + STP (a tick on the open one). GST + STP still needs the STP View tick and the password (switchBookView).
/// The header label and the press-and-hold on the AI icon are gone.
class BookModeMenu extends StatelessWidget {
  final Widget child;
  /// round 99: on the "Filters" title of the filter sheet the dropdown opens beside the title (to its right, a little
  /// higher), in the empty space before the close (X) button, instead of below it over Period and the date chips
  final bool beside;
  const BookModeMenu({super.key, required this.child, this.beside = false});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: Api.bookView,
    builder: (_, v, __) => _Drop(
      width: 200,
      gap: 2, // round 97: moved a little upward (it was 8 px below the Filters title / filter icon)
      beside: beside,
      fromLeft: true, // round 97: opens to the right of the icon / title, fully on screen
      button: (open) => MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          key: const ValueKey('book-mode-menu'),
          behavior: HitTestBehavior.opaque,
          onTap: open,
          child: Align(alignment: Alignment.centerLeft, widthFactor: 1, child: child),
        ),
      ),
      panel: (close) {
        final may = mayViewStp(ctl.me);
        Widget opt(String key, String title, String icon, {bool off = false}) => Opacity(
          opacity: off ? .5 : 1,
          child: _DdItem(
            icon: icon,
            text: title,
            trail: v == key ? Ic('Check', size: 15, color: C.acIc) : null,
            onTap: () {
              if (off) return notify('You do not have the STP View permission. Ask the admin to tick STP View for you on Users › Permissions.');
              close();
              // round 121: inside the Dashboard's Filters sheet (phone) / dialog (desktop) a switch to the other view
              // closes it too. Round 124: closed AT ONCE (pop, not maybePop). maybePop waits a moment before it pops,
              // and by then the switch had already opened something on top (the GST + STP password, a refresh), so
              // it popped nothing and the Filters sheet stayed open after the mode had changed.
              if (beside && v != key) closeFiltersOf(context);
              switchBookView(key);
            },
          ),
        );
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          opt('gst', 'GST', 'FileText'),
          if (shopModOn(ctl.me, 'stp')) opt('all', 'GST + STP', 'Layers', off: !may), // round 140: not shown when the shop has no GST + STP Mode
        ]);
      },
    ),
  );
}

