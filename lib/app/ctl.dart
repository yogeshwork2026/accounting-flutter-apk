// App-wide state: who is logged in, the open page, appearance (theme / density / font), alerts.
// Port of the state that lives in App.jsx.
import 'dart:async';
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/live.dart';
import '../core/push.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../pages/order_chat.dart' show OrderChatCache;

final store = AppStore();
final ctl = AppCtl();

const NO_ACCESS = 'You do not have permission to access this feature.';

const ICONS = {
  'Approvals': 'CheckCircle', 'Pending Actions': 'AlertTriangle', 'Capital': 'Scale', 'Net Profit': 'TrendingUp', 'Pending Orders': 'MessageCircle', 'SPH Orders': 'MessageCircle', 'Receipt Chat': 'MessageCircle',
  'Day Book': 'BookOpen', "Today's Sales": 'IndianRupee', 'AI Assistant': 'Wand', 'GST Summary': 'Percent', 'Activity Log': 'Clock', 'WhatsApp Activity': 'MessageCircle', 'Debtors & Creditors': 'Scale', 'Products & Stocks': 'Package', 'Party-Wise Product Rates': 'Banknote', 'Stock Journal': 'Layers',
  'Customer Payments': 'ArrowDownLeft', 'Supplier Payments': 'ArrowUpRight', 'Opening Balance': 'Scale', 'Challan Report': 'FileChart', 'Categories': 'Tag', 'Products': 'Package',
  'Customers': 'Users', 'Suppliers': 'Truck', 'Purchases': 'ShoppingCart', 'Stock': 'Layers', 'Dashboard': 'LayoutDashboard', 'Quotations': 'FileText', 'Challans': 'Receipt', 'Sales': 'IndianRupee',
  'Payments': 'Wallet', 'Expenses': 'TrendingDown', 'Incomes': 'TrendingUp', 'Transfer': 'ArrowLeftRight', 'General Entry': 'Repeat', 'Vouchers': 'BookOpen', 'Reports': 'BarChart3',
  'Ledger': 'BookMarked', 'Receivables': 'Clock', 'Bank Details': 'Landmark', 'Sales Register': 'Table', 'Users': 'KeyRound', 'Settings': 'Settings',
};
const TINTS = {
  'Approvals': 'amber', 'Pending Actions': 'rose', 'Capital': 'green', 'Net Profit': 'green', 'Pending Orders': 'teal', 'SPH Orders': 'purple', 'Receipt Chat': 'green',
  'Day Book': 'teal', "Today's Sales": 'green', 'AI Assistant': 'purple', 'GST Summary': 'amber', 'Activity Log': 'purple', 'WhatsApp Activity': 'green', 'Debtors & Creditors': 'amber', 'Products & Stocks': 'blue', 'Party-Wise Product Rates': 'green', 'Stock Journal': 'teal', 'Dashboard': 'blue',
  'Quotations': 'teal', 'Challans': 'blue', 'Sales': 'green', 'Categories': 'teal', 'Products': 'blue', 'Stock': 'blue', 'Customers': 'green', 'Suppliers': 'amber', 'Purchases': 'amber',
  'Customer Payments': 'green', 'Supplier Payments': 'amber', 'Opening Balance': 'purple', 'Expenses': 'rose', 'Incomes': 'teal', 'Transfer': 'blue', 'General Entry': 'blue',
  'Vouchers': 'purple', 'Ledger': 'purple', 'Receivables': 'amber', 'Bank Details': 'blue', 'Challan Report': 'purple', 'Reports': 'purple', 'Sales Register': 'blue', 'Users': 'purple', 'Settings': 'teal',
};
const DESC = {
  'Approvals': 'Managers\' changes waiting for the admin – they count only after approval',
  'Pending Orders': 'Group chat of all Admins and Managers – send orders, Dispatch one to make its challan',
  'SPH Orders': 'Group chat for the SPH customer – Dispatch makes the challan for SPH directly', 'Receipt Chat': 'Group chat for money received – Dispatch makes the Receipt', 'Pending Actions': 'Negative stock, and dealers and products with missing details', 'Capital': 'Capital = Assets − Liabilities, and the year\'s profit carried to capital', 'Net Profit': 'Profit on sales − expenses + incomes (Profit & Loss)',
  'Day Book': 'Every entry date-wise, latest first', "Today's Sales": 'Products sold, their quantity and the parties who bought them', 'AI Assistant': 'Ask questions, see reports and make entries by chat', 'GST Summary': 'GST collected vs GST paid, month by month', 'Activity Log': 'Who did what, and when', 'WhatsApp Activity': 'Every WhatsApp message sent: challans, birthday and anniversary wishes',
  'Products & Stocks': 'Products, live stock, average cost and value', 'Party-Wise Product Rates': 'A party\'s own rate for a product – used on that party\'s challans', 'Stock Journal': 'Alt + F7 – move stock from one product into another, manufacturing, consumption and stock adjustment', 'Dashboard': 'Business overview for the selected period', 'Quotations': 'Price quotes you can convert into challans',
  'Challans': 'Made by managers, approved by admin', 'Sales': 'Sales without challan – a direct sale entry, approved by admin', 'Categories': 'Categories and optional sub-categories', 'Products': 'Product master: HSN, GST %, unit and opening stock',
  'Stock': 'Live stock, average cost and value', 'Customers': 'Debtors accounts, dues and ledgers', 'Suppliers': 'Creditors accounts and payables',
  'Debtors & Creditors': 'Who you receive from and who you pay', 'Purchases': 'Supplier purchase invoices',
  'Customer Payments': 'Money received from customers – clears opening balance, then challans', 'Supplier Payments': 'Money paid to suppliers', 'Opening Balance': 'Balances brought forward',
  'Expenses': 'Day-to-day business expenses', 'Incomes': 'Business income and miscellaneous receipts', 'Transfer': 'Move money between STP, bank, OD and UPI accounts',
  'General Entry': "Party-to-party payment – lowers the From party's receivable and the To party's payable", 'Vouchers': 'Journal entries and day book', 'Ledger': 'Account-wise ledger',
  'Receivables': 'Outstanding challans by age', 'Bank Details': 'Bank, OD & UPI balances and transactions', 'Challan Report': 'Daily / weekly / monthly challan summary', 'Reports': 'Financial statements',
  'Sales Register': 'Bill-wise sales with tax', 'Users': 'Logins and roles', 'Settings': 'Company profile and preferences',
};
const PAY_KIDS = [
  ['Customer Payments', 'Receipt'],
  ['Supplier Payments', 'Payment']
];
const GROUPS = [
  ['Overview', ['Dashboard', 'Approvals', 'Day Book', 'AI Assistant']],
  ['Product Inventory', ['Categories', 'Products & Stocks', 'Party-Wise Product Rates', 'Stock Journal']], // round 156; round 169: + Stock Journal
  ['Parties', ['Customers', 'Suppliers']],
  // round 40: the order asked for (Sales & Purchase: Challans, Sales, Purchases, Receivables, Quotations;
  // Payments: Receipt, Payment, Transfer, Opening Balance, Bank Details)
  ['Sales & Purchase', ['Challans', 'Sales', 'Purchases', 'Receivables', 'Quotations']],
  ['Payments', ['Customer Payments', 'Supplier Payments', 'Transfer', 'Opening Balance', 'Bank Details']],
  ['Accounts', ['Expenses', 'Incomes', 'General Entry', 'Ledger']],
  // round 134: Net Profit and Capital (they were Dashboard cards) are in the Reports section of the menu
  ['Reports', ['Challan Report', 'GST Summary', 'Reports', 'Sales Register', 'Net Profit', 'Capital']],
  ['Administration', ['Users', 'Activity Log', 'WhatsApp Activity', 'Settings']],
];
const HIDDEN = ['Reports', 'Debtors & Creditors', 'Vouchers', 'Pending Actions', "Today's Sales"]; // round 170: Today's Sales opens from its Dashboard card // round 134: Capital is in the menu // round 25: AI Assistant is in the menu now
final VIEW0 = [...TABS['admin']!, 'Products', 'Stock'];

String label(String t) {
  if (t == 'Customers') return 'Debtors';
  if (t == 'Suppliers') return 'Creditors';
  if (t == 'Categories') return 'Categories & Sub-Category';
  for (final k in PAY_KIDS) {
    if (k[0] == t) return k[1];
  }
  return t;
}

String navLabel(String t) {
  for (final k in PAY_KIDS) {
    if (k[0] == t) return 'Payments · ${k[1]}';
  }
  return label(t);
}

String pageTitle(String t) => navLabel(t);

String? groupOf(String t) {
  for (final g in GROUPS) {
    if ((g[1] as List).contains(t)) return g[0] as String;
  }
  return null;
}

class AppCtl extends ChangeNotifier {
  M? me;
  String tab = '';
  M? nav;
  String? denied;
  int pageKey = 0;
  bool collapsed = false, dark = false;
  String density = 'compact', font = 'poppins';
  // alerts under the bell (/reports/alerts)
  List<M> alerts = [];
  M alertSummary = {'totalAlerts': 0};
  int alertPage = 1, alertPages = 1, alertTotal = 0;
  bool alertBusy = false;

  void init() {
    final p = Api.prefs;
    dark = p.getString('theme') == 'dark';
    density = p.getString('density') ?? 'compact';
    // round 30: Poppins is the default font (a new setting, so everyone starts on Poppins)
    font = FONTS.containsKey(p.getString('font3')) ? p.getString('font3')! : 'poppins';
    collapsed = p.getString('sbc') == '1';
    me = Api.getToken() != null ? Api.savedUser() : null;
    userGd = str(me?['defaultGodown']);
    _applyLook();
  }

  void _applyLook() {
    Look.c = dark ? Tk.darkTk : Tk.light;
    Look.z = density == 'comfortable' ? Dz.comfortable : Dz.compact;
    Look.font = FONTS[font]?.$2 ?? 'Poppins';
  }

  void setDark(bool v) {
    dark = v;
    Api.prefs.setString('theme', v ? 'dark' : 'light');
    _applyLook();
    notifyListeners();
  }

  void setDensity(String v) {
    density = v;
    Api.prefs.setString('density', v);
    _applyLook();
    notifyListeners();
  }

  void setFont(String v) {
    font = v;
    Api.prefs.setString('font3', v);
    _applyLook();
    notifyListeners();
  }

  /// round 138: Pending Orders / SPH Orders open with the left menu minimized; the menu comes back as it was when
  /// another page opens (unless the user opened / closed it there themselves)
  bool? _colBefore;
  static const _miniPages = {'Pending Orders', 'SPH Orders', 'Receipt Chat'};
  void _autoCollapse(String t) {
    if (_miniPages.contains(t)) {
      _colBefore ??= collapsed;
      collapsed = true;
    } else if (_colBefore != null) {
      collapsed = _colBefore!;
      _colBefore = null;
    }
  }

  void toggleCollapse() {
    _colBefore = null;
    collapsed = !collapsed;
    Api.prefs.setString('sbc', collapsed ? '1' : '0');
    notifyListeners();
  }

  // pages this login may open (menu shows them minus HIDDEN)
  List<String> allowed() => me == null ? [] : pagesOf(me!, store.db);
  List<String> tabs() => allowed().where((t) => !HIDDEN.contains(t)).toList();
  String cur() {
    final a = allowed();
    if (a.contains(tab)) return tab;
    final t = _landing();
    return t.isNotEmpty ? t.first : '';
  }

  // round 25: the AI Assistant is in every menu, but a login still lands on its usual first page
  List<String> _landing() {
    final t = tabs(), o = t.where((x) => x != 'AI Assistant').toList();
    return o.isNotEmpty ? o : t;
  }

  String home() {
    final t = _landing();
    return t.contains('Dashboard') ? 'Dashboard' : (t.isNotEmpty ? t.first : '');
  }

  /// go(page, nav): nav carries where the user came from (back: 'Dashboard') and the dates / party / tab to open the page with
  void go(String t, [M? o]) {
    if (t.isNotEmpty && !allowed().contains(t) && VIEW0.contains(t)) {
      // the admin may have just granted this page: ask the server before saying no
      refreshMe(force: true).then((changed) {
        if (changed && allowed().contains(t)) go(t, o);
      });
      denied = t;
      // round 140: a module the Super Admin turned off for the shop says so
      notify(shopPageOn(me, t) ? NO_ACCESS : NO_MODULE);
      notifyListeners();
      return;
    }
    denied = null;
    _autoCollapse(t);
    if (t.isNotEmpty && t != tab) logView(t); // round 159: the Activity Log keeps every page opened
    tab = t;
    nav = o;
    pageKey++;
    notifyListeners();
    refreshLive();
  }

  // ── live data (round 3: no offline copy) ──
  DateTime _lastLive = DateTime.now();
  DateTime _lastMe = DateTime(2000);

  /// reloads the book, the user's permissions and the alerts from the server. Called when a page opens
  /// (at most every 8 seconds), when the app comes back to the front, and by pull-to-refresh / Refresh.
  Future<void> refreshLive({bool force = false}) async {
    if (me == null || store.db == null) return;
    // round 40: opening a page asks nothing new when the shop's change number was checked a moment ago (the
    // 30-second check and the back-in-front check keep it current); the book, the alerts and the user's rights are
    // loaded again only when something really changed, or when the user pulls to refresh
    if (!force && DateTime.now().difference(_lastLive).inSeconds < 30) return;
    _lastLive = DateTime.now();
    if (force) {
      Api.clearCache();
      Api.staleRev();
    }
    final before = Api.bookRev;
    await Future.wait([refreshMe(force: force), store.up()]);
    if (force || Api.bookRev != before) fetchAlerts();
  }

  /// fresh role / permissions / default godown from /auth/me; true when something changed
  Future<bool> refreshMe({bool force = false}) async {
    final cur = me;
    if (cur == null || cur['role'] == 'superadmin') return false;
    if (!force && DateTime.now().difference(_lastMe).inSeconds < 120) return false; // round 40: rights rarely change
    _lastMe = DateTime.now();
    try {
      final u = await Api.me();
      if (u['id'] == null || u['id'] != cur['id'] || me == null) return false;
      final merged = {...cur, ...u};
      if (jsonOf(merged) == jsonOf(cur)) return false;
      me = merged;
      userGd = str(merged['defaultGodown']);
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// round 46: the Super Admin signs in on the same page; they get the Super Admin screen (all shops), never a shop's books
  bool get isSuper => me?['role'] == 'superadmin';

  void login(M u) {
    me = u;
    if (u['role'] == 'superadmin') {
      tab = '';
      nav = null;
      notifyListeners();
      return;
    }
    userGd = str(u['defaultGodown']);
    tab = '';
    nav = null;
    notifyListeners();
    store.load(onAuthFail: logout).whenComplete(afterLoad); // round 116: the book first, then the rest
  }

  /// round 116: what starts once the book is in (alerts, fresh rights, live connection / push, order chats)
  void afterLoad() {
    final u = me;
    if (u == null || u['role'] == 'superadmin' || store.db == null) return;
    fetchAlerts();
    refreshMe(); // permissions may have changed since the last sign-in
    startLive(); // round 81: live chat / alerts, push token
  }

  /// round 116: the sign-in page shows FIRST, then the clean-up runs. Before, the screen changed only after the clean-up
  /// (the push token call to the server, the live connection…) had finished – a slow or failing call there, or a
  /// second logout running at the same time (several calls answer 401 together when a session ends), left the app on
  /// "Loading your data…" with no way out.
  Future<void>? _loggingOut;
  Future<void> logout() => _loggingOut ??= _logout().whenComplete(() => _loggingOut = null);
  Future<void> _logout() async {
    final hadToken = Api.getToken() != null;
    // round 116: calls of the old login still running (e.g. the book still downloading on a slow network) are stopped,
    // so they do not share the network with the next sign-in
    Api.resetClient(abort: true);
    // round 81: no more pushes for this login (the call takes the token with it when it starts, below it is dropped)
    final pushOff = hadToken ? Push.stop().timeout(const Duration(seconds: 5)).catchError((_) {}) : Future<void>.value();
    // round 159: the Activity Log keeps the logout (sent with the token, before it is dropped below)
    final logOff = hadToken && me != null ? Api.api('/auth/logout', method: 'POST', body: {}).timeout(const Duration(seconds: 5)).then((_) {}).catchError((_) {}) : Future<void>.value();
    // round 116: the old token is dropped AT ONCE (before anything is awaited). It used to be dropped at the end of the
    // logout – a sign-in made meanwhile then lost its new token and the app sat on "Loading your data…"
    final cleared = Api.logout().catchError((_) {});
    me = null;
    tab = '';
    nav = null;
    store.clear();
    notifyListeners();
    try {
      Live.stop();
    } catch (_) {}
    try {
      OrderChatCache.clear(); // round 84
    } catch (_) {}
    orderInfo = {};
    alerts = [];
    alertSummary = {'totalAlerts': 0};
    try {
      await cleared;
      await pushOff;
      await logOff;
    } catch (_) {}
    notifyListeners();
  }

  /// round 116: the first page asked again while it is still coming → the same call (start + live "hello")
  Future<void>? _alertsRun;
  Future<void> fetchAlerts([int page = 1, bool append = false]) {
    if (page == 1 && !append) return _alertsRun ??= _fetchAlerts(1, false).whenComplete(() => _alertsRun = null);
    return _fetchAlerts(page, append);
  }

  Future<void> _fetchAlerts(int page, bool append) async {
    if (isSuper) return;
    alertBusy = true;
    notifyListeners();
    try {
      await DataLayer.whenSaved();
      final d = await Api.report('alerts', {'page': page, 'pageSize': 10});
      final rows = d is Map ? maps(d['rows'] ?? d['items']) : maps(d);
      final sm = d is Map && d['summary'] is Map ? Map<String, dynamic>.from(d['summary']) : <String, dynamic>{};
      final tot = sm['totalAlerts'] ??
          (d is Map ? d['total'] : null) ??
          (sm.isNotEmpty ? n0(sm['pendingChallans']) + n0(sm['pendingSales']) + n0(sm['pendingPurchases']) + n0(sm['lowStock']) + n0(sm['unpaidCount']) : rows.length);
      alerts = append ? [...alerts, ...rows] : rows;
      alertSummary = {...sm, 'totalAlerts': tot};
      alertPage = d is Map ? n0(d['page'] ?? 1).toInt() : 1;
      alertPages = d is Map ? n0(d['pages'] ?? 1).toInt() : 1;
      alertTotal = d is Map ? n0(d['total'] ?? rows.length).toInt() : rows.length;
    } catch (e, st) {
      trace('alerts failed: $e $st');
    }
    alertBusy = false;
    notifyListeners();
  }

  // ── round 81: Pending Orders / SPH Orders ──
  /// {groups: {pending: {count, unread, title}, sph: {…, party}}} for the Dashboard cards
  M orderInfo = {};
  StreamSubscription<LiveEvent>? _liveSub;
  static const ORDER_PAGES = {'pending': 'Pending Orders', 'sph': 'SPH Orders', 'receipt': 'Receipt Chat'};

  /// the live connection, the phone's push token and the order chat counts (after login / at start)
  void startLive() {
    if (me == null || isSuper) return;
    _liveSub ??= Live.events.listen(_onLive);
    Live.start();
    Push.onOpen = openFromPush;
    Push.start();
    loadOrderInfo();
  }

  /// round 116: one call at a time – the start, the live connection's "hello" and the Dashboard each asked for it at the
  /// same moment (3 calls, each also loading both chats again)
  Future<void>? _orderRun;
  Future<void> loadOrderInfo({bool prefetch = true}) => _orderRun ??= _loadOrderInfo(prefetch).whenComplete(() => _orderRun = null);
  Future<void> _loadOrderInfo(bool prefetch) async {
    if (me == null || isSuper) return;
    try {
      final d = await Api.api('/order-chat/info');
      orderInfo = d is Map ? Map<String, dynamic>.from(d) : {};
      notifyListeners();
      // round 84: the chats this user may open are loaded in the background, so they open without a loader
      if (prefetch) {
        for (final g in asMap(orderInfo['groups']).keys) {
          OrderChatCache.prefetch(str(g));
        }
      }
    } catch (_) {}
  }

  // round 86: the Dashboard counts follow every change at once (many changes in a row → one call)
  Timer? _countsT;
  void _countsSoon() {
    _countsT?.cancel();
    _countsT = Timer(const Duration(milliseconds: 300), () => loadOrderInfo(prefetch: false));
  }

  /// a tapped push notification: the group chat at that message, or the Approvals page
  void openFromPush(M d) {
    if (me == null) return;
    final page = str(d['page']).isNotEmpty ? str(d['page']) : (ORDER_PAGES[str(d['grp'])] ?? '');
    if (page.isEmpty || !allowed().contains(page)) return;
    go(page, {if (str(d['msg']).isNotEmpty) 'msg': str(d['msg']), 'back': 'Dashboard'});
  }

  void _onLive(LiveEvent e) {
    if (me == null) return;
    final d = e.data;
    if (e.type == 'hello') {
      // (re)connected: whatever happened meanwhile
      loadOrderInfo();
      fetchAlerts();
    } else if (e.type == 'alerts') {
      fetchAlerts();
      if (isAdmin(me)) Push.desktop('Approval needed', 'A manager\'s change is waiting for your approval');
    } else if (e.type == 'rev') {
      // round 86: another phone changed the shop's data (a challan made / approved …) → this app's copy is checked
      // now, not at the next 30-second check, so the Challans › Pending list shows it at once
      Api.noteSalesRev(d['salesRev']); // round 175: Today's Sales reloads only when a sale changed
      Api.checkRev(force: true);
      if (d['challan'] == true) _countsSoon();
    } else if (e.type == 'chat') {
      final t = str(d['type']);
      if (t == 'new' || t == 'gone' || t == 'counts' || t == 'state') _countsSoon();
      // round 182: a message edited by another member – the same notice as a new message, saying it was edited
      final edit = t == 'state' && d['edited'] == true;
      if (t != 'new' && !edit) return;
      final m = asMap(d['msg']);
      if (str(edit ? d['by'] : m['userId']) == str(me?['id'])) return;
      fetchAlerts();
      final page = ORDER_PAGES[str(d['grp'])] ?? 'Pending Orders';
      final body = orderPreview(m);
      final who = edit ? '${str(d['byName']).ifEmpty(str(m['editedName'])).ifEmpty('A member')} (edited)' : str(m['userName']);
      if (tab != page) Toasts.push('$page · $who: $body', 'info');
      Push.desktop('$page · $who', body);
    }
  }

  /// activity log: every green "Saved / Done / Received" message is stored with the user and the time
  /// round 159: a create / edit / delete is now logged by the server itself, with the record's values before and after –
  /// those messages are not sent again here (they would show twice). Other actions (shared, printed, sent …) still are.
  void log(String msg) {
    final u = me;
    if (u == null || isSaveToast(msg)) return;
    Api.api('/logs', method: 'POST', body: {'at': now(), 'uid': u['id'], 'by': u['name'], 'role': u['role'], 'msg': msg, 'action': 'other', if (tab.isNotEmpty) 'page': tab}).catchError((_) => null);
  }

  /// round 159: a page opened (the Activity Log's Page views) – once per page change, the same page again within a
  /// minute is not sent twice
  String _lastView = '';
  DateTime _lastViewAt = DateTime(2000);
  void logView(String page) {
    final u = me;
    if (u == null) return;
    if (page == _lastView && DateTime.now().difference(_lastViewAt) < const Duration(minutes: 1)) return;
    _lastView = page;
    _lastViewAt = DateTime.now();
    Api.api('/logs', method: 'POST', body: {'action': 'view', 'page': page, 'msg': 'Opened $page'}).catchError((_) => null);
  }
}

/// round 81: one line for a chat message (toast, bell): "📷 Photo: text", "📄 order.pdf", or the text
String orderPreview(M m) {
  final k = str(m['kind']), f = asMap(m['file']);
  final t = str(m['text']).replaceAll(RegExp(r'\s+'), ' ').trim();
  final n = 1 + (m['photos'] is List ? (m['photos'] as List).length : 0); // round 96: several photos in one message
  final head = k == 'image' ? (n > 1 ? '📷 $n Photos' : '📷 Photo') : k == 'doc' ? '📄 ${str(f['name']).ifEmpty('Document')}' : '';
  final s = [head, t].where((x) => x.isNotEmpty).join(': ');
  return s.length > 120 ? '${s.substring(0, 118)}…' : s;
}

/// round 30: the fonts a user can pick (Appearance) – key → (name shown, font family)
const FONTS = <String, (String, String)>{
  'poppins': ('Poppins', 'Poppins'),
  'roboto': ('Roboto', 'Roboto'),
  'inter': ('Inter', 'Inter'),
  'lato': ('Lato', 'Lato'),
  'opensans': ('Open Sans', 'OpenSans'),
};

/// round 159: a green message about a save (the server's Activity Log already has it, with the values)
bool isSaveToast(String m) => RegExp(r'^(saved|deleted|updated|added|created|removed|restored|approved|rejected|received|paid|sent (to the admin|for approval)|moved|merged|cancelled|edited|changed|imported)\b', caseSensitive: false).hasMatch(m.trim());
