// Port of the React app's src/logic.js: constants, invoice maths, stock, the accounting rules
// (receipts clear opening balance then challans, purchase posting, opening balances), validators and dates.
// Records are the same JSON maps the backend's /api/data returns, so both apps work on identical data.
import 'dart:math' as math;

import 'js.dart';

// ───────────────────────── constants ─────────────────────────
const UNITS = ['Sheet', 'Pcs', 'Sq.Ft', 'Cu.Ft', 'Run.Ft', 'mm', 'Bundle', 'Box', 'Kg', 'Ltr'];
// round 45: two roles only. Users saved as Godown Manager / Godown Worker before round 45 are Managers now, with the
// same rights (the server moved them when it started); the old names stay only to show old Activity Log rows.
const ROLES = {
  'admin': 'Admin',
  'manager': 'Manager',
};
const ROLE_LABELS = {...ROLES, 'godown_manager': 'Godown Manager', 'godown_worker': 'Godown Worker'};
String roleName(dynamic r) => ROLE_LABELS[str(r)] ?? str(r);

const TABS = {
  'admin': [
    'Dashboard',
    'Approvals', // round 45: a Manager's changes wait here for the Admin
    'Pending Actions', // round 45: opened from the Dashboard (negative stock, incomplete dealers)
    'Capital', // round 72: opened from the Dashboard's Capital card; round 134: in the left menu
    'Net Profit', // round 134: left menu (was a Dashboard card) – Reports › Profit & Loss
    'Day Book',
    "Today's Sales", // round 170: opened from the Dashboard's Today's Sales card (not in the menu)
    'AI Assistant',
    'Pending Orders', // round 81: Dashboard › Pending Orders group chat (every user)
    'SPH Orders', // round 81: Dashboard › SPH Orders group chat (every user)
    'Receipt Chat', // round 183: Dashboard › Receipt group chat (Dispatch makes a receipt)
    'Quotations',
    'Challans',
    'Sales',
    'Categories',
    'Products & Stocks',
    'Party-Wise Product Rates', // round 156: Admin – a party's own rate for a product
    'Stock Journal', // round 169: Alt + F7 – stock from one product into another, manufacturing, adjustment
    'Customers',
    'Suppliers',
    'Debtors & Creditors',
    'Purchases',
    'Customer Payments',
    'Supplier Payments',
    'Opening Balance',
    'Expenses',
    'Incomes',
    'Transfer',
    'General Entry',
    'Vouchers',
    'Challan Report',
    'GST Summary',
    'Reports',
    'Sales Register',
    'Ledger',
    'Receivables',
    'Bank Details',
    'Users',
    'Activity Log',
    'WhatsApp Activity', // round 131: every WhatsApp message sent (challan approved, birthday, anniversary)
    'Settings',
  ],
  // round 23: Categories (view) for the manager too – the Dashboard "Stock in godown" card opens it for every role
  'manager': [
    'Dashboard',
    'AI Assistant',
    'Pending Orders',
    'SPH Orders',
    'Receipt Chat',
    'Challans',
    'Sales',
    'Quotations',
    'Categories',
    'Products & Stocks',
    'Customers',
    'Debtors & Creditors',
  ],
};
/// round 45: Users › Permissions – one row per module, four ticks each: Add, View, Edit, Delete. Each tick is its own
/// right (one never turns on another). Kept in the user's `perms` as 'r45' and '<a|v|e|d>.<key>'.
/// [key, label, pages the View tick opens]
const R45 = 'r45';
const R45_ACTS = [
  ['a', 'Add'],
  ['v', 'View'],
  ['e', 'Edit'],
  ['d', 'Delete'],
];
const R45_MODULES = [
  ['challan', 'Challan', ['Challans']],
  ['payment', 'Payment', ['Supplier Payments']],
  ['purchase', 'Purchase', ['Purchases']],
  ['sales', 'Sales', ['Sales', 'Sales Register', "Today's Sales"]], // round 170: + Today's Sales (Dashboard card)
  ['receipt', 'Receipt', ['Customer Payments']],
  ['expense', 'Expense', ['Expenses']],
  ['income', 'Income', ['Incomes']],
  ['transfer', 'Transfer', ['Transfer']],
  ['general', 'General Entry', ['General Entry']],
  ['product', 'Product', ['Products & Stocks', 'Stock Journal']], // round 169: + Stock Journal (Add / Edit / Delete = the Product ticks)
  ['customer', 'Customer', ['Customers']],
  ['supplier', 'Supplier', ['Suppliers']],
  ['quote', 'Quotations', ['Quotations']],
  ['category', 'Categories', ['Categories']],
  ['dc', 'Debtors & Creditors', ['Debtors & Creditors']],
  ['daybook', 'Day Book', ['Day Book']],
  ['opening', 'Opening Balance', ['Opening Balance']],
  ['vouchers', 'Vouchers', ['Vouchers']],
  ['ledger', 'Ledger', ['Ledger']],
  ['receivables', 'Receivables', ['Receivables']],
  ['challanReport', 'Challan Report', ['Challan Report']],
  ['gst', 'GST Summary', ['GST Summary']],
  ['bank', 'Bank Details', ['Bank Details']],
];

/// what a new Manager starts with (the Admin can change any tick later)
/// round 56: no Edit / Delete by default, except: Transfer, Ledger, Receivables and Vouchers – Add + Edit; Opening
/// Balance, Challan Report and GST Summary – Edit; Bank Details – Edit (with the View it had)
const R45_DEFAULT = {
  'challan': 'av', 'payment': 'av', 'purchase': 'av', 'sales': 'av', 'receipt': 'av', 'expense': 'av', 'income': 'av',
  'transfer': 'ae', 'general': 'av', 'product': 'av', 'customer': 'av', 'supplier': 'av', 'quote': 'av',
  'category': 'av', 'dc': 'av', 'daybook': 'av', 'opening': 'e', 'vouchers': 'ae', 'ledger': 'ae', 'receivables': 'ae',
  'challanReport': 'e', 'gst': 'e', 'bank': 've',
};
List<String> r45Default() => [
  R45,
  for (final e in R45_DEFAULT.entries)
    for (final a in e.value.split('')) '$a.${e.key}',
];

/// round 167: a page of the menu that no module above covers gets a module of its own, BY ITSELF – a "View" row on
/// Users › Permissions and a row on the Super Admin's Module access – so a page added to the software later never needs
/// its permission added by hand. Key: 'pg_' + the page name (e.g. 'pg_party_wise_product_rates').
/// Not listed: the pages every user has, and the Admin's own pages (the server lets only the Admin use them).
const ALWAYS_PAGES = {'Dashboard', 'Approvals', 'Pending Actions', 'AI Assistant', 'Pending Orders', 'SPH Orders', 'Receipt Chat'};
const ADMIN_ONLY_PAGES = {'Users', 'Settings', 'WhatsApp Activity'};
String pageModKey(String page) => 'pg_${page.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '')}';
bool isPageMod(String key) => key.startsWith('pg_');
/// round 178: the Party-Wise Product Rates module – its own page module, with Add / Edit / Delete ticks as well as View
const PR_MOD = 'pg_party_wise_product_rates';

/// the pages of the menu that no module covers (each becomes its own module)
List<String> autoPages() {
  final covered = {for (final m in R45_MODULES) ...(m[2] as List).cast<String>()};
  return [for (final p in TABS['admin']!) if (!covered.contains(p) && !ALWAYS_PAGES.contains(p) && !ADMIN_ONLY_PAGES.contains(p)) p];
}

/// Users › Permissions rows: the modules above and, after them, one per uncovered page ([key, label, pages])
List<List<dynamic>> get permModules => [
      ...R45_MODULES,
      for (final p in autoPages()) [pageModKey(p), p, [p]],
    ];

/// the Super Admin's Module access rows for the uncovered pages – [catalog] is the server's list; a page it already
/// lists (by its pages) is not added again
List<M> autoCatalogModules(List<M> catalog) {
  final listed = {for (final m in catalog) ...asList(m['pages']).map(str)};
  return [
    for (final p in TABS['admin']!)
      if (!listed.contains(p) && !ALWAYS_PAGES.contains(p) && p != 'Settings') {'key': pageModKey(p), 'label': p, 'group': 'Other pages', 'pages': [p], 'auto': true, 'note': 'Added by itself (a page with no module of its own)'},
  ];
}

/// round 56: every module – a Manager's add, edit or delete of any entry waits for the Admin's approval
final APPROVAL_MODULES = {for (final m in R45_MODULES) m[0] as String};

bool isAdmin(M? u) => u?['role'] == 'admin';
// a login saved before round 45 that the app still has in memory: the server moved it, the next refresh brings the new
// list – until then the default Manager rights apply
List<String> _permsOf(M? u) {
  final p = asList(u?['perms']).map(str).toList();
  return p.contains(R45) ? p : r45Default();
}

/// round 84: the Dashboard cards Pending Orders / SPH Orders – a View tick each on Users › Permissions. A Manager whose
/// permissions were not saved since round 84 (no 'r84' marker) keeps both, as before.
const R84 = 'r84';
const ORDER_CARDS = [
  ['orderPending', 'pending', 'View Pending Challan', 'Allow the manager to view and open the Pending Challan card (Pending Orders chat)'],
  ['orderSph', 'sph', 'View SPH Orders', 'Allow the manager to view and open the SPH Orders card'],
  // round 183: the Receipt chat – off for every Manager until the Admin ticks it (never given by default)
  ['orderReceipt', 'receipt', 'Receipt', 'Allow the manager to view and open the Receipt card (Receipt chat)'],
];
/// round 183: the order chats a Manager keeps until the Admin saves the permissions once (not the Receipt chat)
const ORDER_CARDS_DEFAULT = ['orderPending', 'orderSph'];
/// round 183: the group → its module / permission key
String orderMod(String grp) => grp == 'sph' ? 'orderSph' : grp == 'receipt' ? 'orderReceipt' : 'orderPending';
/// round 91: Users › Permissions › STP View – may switch to the GST + STP view (the Admin always may)
const STP_PERM = 'v.stp';
bool mayViewStp(M? u) => u != null && shopModOn(u, 'stp') && (isAdmin(u) || truthy(u['canStp']) || asList(u['perms']).map(str).contains(STP_PERM));

/// round 140: the modules the Super Admin allows this shop (Super Admin › Shops › Module access). Sent with the login and
/// /auth/me as {mode, off, pagesOff, permsOff, cardsOff, waTplOff} – the lists hold what is OFF, so nothing sent (an older
/// server, Full access) means everything on. The server refuses the same modules (lib/modules.js), this only hides them.
M _shopMods(M? u) => asMap(u?['modules']);
const NO_MODULE = 'This module is not enabled for your shop. Please contact the Super Admin.';
bool _offIn(M? u, String list, String key) => asList(_shopMods(u)[list]).map(str).contains(key);
bool shopModOn(M? u, String key) => !_offIn(u, 'off', key);
bool shopPageOn(M? u, String page) => !_offIn(u, 'pagesOff', page) && !_offIn(u, 'off', pageModKey(page)); // round 167: + a page's own module
bool shopCardOn(M? u, String card) => !_offIn(u, 'cardsOff', card);
bool shopTplOn(M? u, String kind) => !_offIn(u, 'waTplOff', kind);
bool shopPermOn(M? u, String mod) => !_offIn(u, 'permsOff', mod) && !(isPageMod(mod) && _offIn(u, 'off', mod));
bool shopCustom(M? u) => str(_shopMods(u)['mode']) == 'custom';

bool canOrder(M? u, String grp) {
  if (u != null && !shopModOn(u, orderMod(grp))) return false; // round 140
  if (u == null || isAdmin(u)) return true;
  final p = asList(u['perms']).map(str).toList();
  if (grp == 'receipt') return p.contains('v.orderReceipt'); // round 183: only with its tick
  if (!p.contains(R84)) return true;
  return p.contains('v.${orderMod(grp)}');
}

/// may [u] do [act] ('a' add, 'v' view, 'e' edit, 'd' delete) in module [mod]?
bool can(M? u, String mod, String act) => u == null || (shopPermOn(u, mod) && (isAdmin(u) || _permsOf(u).contains('$act.$mod'))); // round 140: + the shop's modules

/// round 45: the old names kept so every page asks the same question
bool isGodown(M? u) => false;
bool canMod(M? u, String key, String act) => can(u, key, act);
const _CREATE_MOD = {'challan': 'challan', 'receipt': 'receipt', 'sale': 'sales', 'purchase': 'purchase', 'payment': 'payment', 'general': 'general', 'quote': 'quote'};
bool canCreate(M? u, M? db, String k) => can(u, _CREATE_MOD[k] ?? k, 'a');
/// the old extra rights in round 45 terms
bool canDo(M? u, String k) {
  if (isAdmin(u)) return true;
  switch (k) {
    case 'approve':
      return false; // approving challans / sales is the Admin's
    case 'stock':
      return can(u, 'product', 'e') && can(u, 'product', 'd');
    case 'stock_add':
      return can(u, 'product', 'a');
    case 'parties':
      return can(u, 'customer', 'e') || can(u, 'supplier', 'e');
  }
  return _permsOf(u).contains(k);
}

/// does a Manager's add / edit in [mod] wait for the Admin?
bool waitsForApproval(M? u, String mod) => !isAdmin(u) && APPROVAL_MODULES.contains(mod);

List<String> pagesOf(M u, [M? db]) {
  // round 140: a page of a module the Super Admin turned off for the shop is nobody's (not even the Admin's)
  if (isAdmin(u)) return TABS['admin']!.where((p) => shopPageOn(u, p)).toList();
  final set = <String>{'Dashboard', 'Approvals', 'Pending Actions', 'AI Assistant', if (canOrder(u, 'pending')) 'Pending Orders', if (canOrder(u, 'sph')) 'SPH Orders', if (canOrder(u, 'receipt')) 'Receipt Chat'}; // round 81/84: the order chats (Dashboard card ticks)
  for (final m in permModules) {
    if (can(u, m[0] as String, 'v')) set.addAll((m[2] as List).cast<String>());
  }
  return TABS['admin']!.where((p) => set.contains(p) && shopPageOn(u, p)).toList();
}

const BILLS = {'GST': 'Tax Challan', 'CASH': 'STP Challan'};
const BILL_KEYS = ['GST', 'CASH'];
const GST_RATES = [0, 5, 12, 18, 28];
const TAX_ACCOUNTS = ['Output CGST', 'Output SGST', 'Output IGST'];
const INPUT_TAX = ['Input CGST', 'Input SGST', 'Input IGST'];
const _LABELS = {
  'Sales-GST': 'Sales (Tax challans)',
  'Sales-Cash': 'Sales (STP challans)',
  'Cheque': 'Cheques in hand',
  'Cash': 'STP', // round 91: the cash in hand account is called STP
  'Advance_GST': 'Advance (GST)',
  'Advance_CASH': 'Advance (STP)',
  'Advance': 'Advance',
};
const BANK_KINDS = [
  ['Bank', 'Bank account'],
  ['OD', 'Overdraft (OD)'],
  ['UPI', 'UPI / wallet (PhonePe)'],
];

String fmtBankName(dynamic name, [String kind = 'Bank']) {
  if (!truthy(name)) return '';
  return str(name).trim().replaceFirst(RegExp(r'^Bank\s*-\s*', caseSensitive: false), '').trim();
}

/// round 110: Settings › GST Data API – on unless the Admin unticked it; round 111: or the Super Admin turned it off
bool gstApiOn(M? db) => firstSettings(db)?['gstApi'] != false && firstSettings(db)?['gstAllowed'] != false;

M? firstSettings(M? db) {
  final s = asList(db?['settings']);
  return s.isEmpty
      ? null
      : asMap(s[0]).isEmpty
      ? null
      : s[0] as M;
}

M co(M db) => db['settings'][0] as M;
List<M> banks(M? db) => maps(firstSettings(db)?['banks']);
/// round 92: true while the app is in GST mode (set by the app from Api.bookView): the STP account (cash in hand) and
/// every STP figure are left out of lists, dropdowns and hints
bool Function() stpHidden = () => false;
List<String> moneyAccts(M db) => [if (!stpHidden()) 'Cash', ...banks(db).map((b) => str(b['id']))];
const ACCOUNTS = ['Capital', 'Expense', 'Income', 'Sales-GST', 'Sales-Cash', 'Purchase', ...TAX_ACCOUNTS, ...INPUT_TAX];
List<String> accounts(M db) => [...moneyAccts(db), 'Cheque', ...ACCOUNTS.where((a) => !(stpHidden() && a == 'Sales-Cash'))];
String modeKind(dynamic acct, dynamic chq) => truthy(chq) || acct == 'Cheque'
    ? 'Cheque'
    : acct == 'Cash'
    ? 'Cash'
    : 'Bank';

// ───────────────────────── small helpers ─────────────────────────
double r2(num n) => _round(n.toDouble(), 100);
double r4(num n) => _round(n.toDouble(), 1e4);
double r8(num n) => _round(n.toDouble(), 1e8);
double _round(double n, double f) {
  if (n.isNaN || n.isInfinite) return n;
  // Math.round((n + EPSILON) * f) / f  (JS rounds .5 up toward +∞)
  final v = ((n + 2.220446049250313e-16) * f);
  final r = (v + 0.5).floorToDouble();
  final out = r / f;
  return out == 0 ? 0.0 : out;
}

/// Indian digit grouping: 12,34,567.89
String inGroup(double v, [int decimals = 2]) {
  final neg = v < 0;
  final s = v.abs().toStringAsFixed(decimals);
  final parts = s.split('.');
  var i = parts[0];
  String out;
  if (i.length <= 3) {
    out = i;
  } else {
    final last3 = i.substring(i.length - 3);
    var rest = i.substring(0, i.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    out = '${groups.join(',')},$last3';
  }
  return (neg ? '-' : '') + out + (decimals > 0 ? '.${parts[1]}' : '');
}

String money(dynamic n) {
  final val = r2(n0(n));
  if (val < 0) return '-₹${inGroup(val.abs())}';
  return '₹${inGroup(val)}';
}

/// number for display: rounded to at most 2 digits after the dot (no trailing zeros, no trailing .0)
String numStr(dynamic n) {
  final v = r2(n0(n));
  if (v == v.truncateToDouble() && v.abs() < 1e15) return v.toInt().toString();
  return v.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

/// number as JS would print it, full precision (form values that feed later sums: rates per sq.ft, unit factors)
String numRaw(dynamic n) {
  final v = n0(n);
  if (v == v.truncateToDouble() && v.abs() < 1e15) return v.toInt().toString();
  return v.toString();
}

String _two(int n) => n.toString().padLeft(2, '0');
String ymd(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';
// round 41: every date and time in the app is India time (IST, UTC+5:30), whatever time zone the phone or PC is set to
const istOffset = Duration(hours: 5, minutes: 30);
/// now in IST (the fields year … minute are the IST clock)
DateTime istNow() => DateTime.now().toUtc().add(istOffset);
/// a time from the server in IST. A time without a zone ("2026-11-17T05:30:00", how the server sends challan times) is UTC.
DateTime? istOf(dynamic at) {
  final s = str(at).trim();
  if (s.isEmpty) return null;
  final z = s.length > 10 && !RegExp(r'([zZ]|[+-]\d\d:?\d\d)$').hasMatch(s) ? '${s.replaceFirst(' ', 'T')}Z' : s;
  final d = DateTime.tryParse(z);
  if (d == null) return null;
  return s.length <= 10 ? d : d.toUtc().add(istOffset);
}
/// "2026-11-17" of a server time, in IST
String istYmd(dynamic at) {
  final d = istOf(at);
  return d == null ? str(at) : ymd(d);
}
/// "04:05 pm" of a server time, in IST
String istTime(dynamic at) {
  final d = istOf(at);
  if (d == null || str(at).trim().length <= 10) return '';
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  return '${_two(h)}:${_two(d.minute)} ${d.hour < 12 ? 'am' : 'pm'}';
}
String today() => ymd(istNow());
/// the moment now, sent to the server (round 41: in UTC with the zone, so the server and every screen read it the same way;
/// before it was the device's own clock without a zone, which the server took as UTC → times off by 5½ hours)
String now() => DateTime.now().toUtc().toIso8601String();

final _rnd = math.Random.secure();
String uid([String? _]) {
  final b = List<int>.generate(16, (_) => _rnd.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

bool live(M c) => c['status'] != 'Cancelled' && c['status'] != 'Pending';
String billOf(M c) => truthy(c['bill']) ? str(c['bill']) : 'CASH';
List<M> partiesOf(M db) => maps(db['parties']);
List<M> productsOf(M db) => maps(db['products']);
List<M> challansOf(M db) => maps(db['challans']);
List<M> vouchersOf(M db) => maps(db['vouchers']);
List<M> purchasesOf(M db) => maps(db['purchases']);
List<M> catsOf(M db) => maps(db['cats']);
List<M> quotesOf(M db) => maps(db['quotes']);

M? partyById(M db, dynamic id) {
  // round 116 (speed): parties by id, kept until the party list changes (like prod()). Before, every call went
  // through the whole list (and copied it) – a list of 6,000 bills × 800 parties froze the phone (Total sale card)
  if (id == null) return null;
  final l = db['parties'];
  final n = asList(l).length;
  if (!identical(_ptL, l) || _ptN != n) {
    _ptL = l;
    _ptN = n;
    _pt = {};
    _ptLo = {};
    for (final p in partiesOf(db)) {
      final k = str(p['id']);
      _pt.putIfAbsent(k, () => p);
      _ptLo.putIfAbsent(k.toLowerCase(), () => p);
    }
  }
  final k = str(id);
  return _pt[k] ?? (id is String ? _ptLo[k.toLowerCase()] : null);
}

Object? _ptL;
int _ptN = -1;
Map<String, M> _pt = {}, _ptLo = {};

String pname(M db, dynamic id) => partyById(db, id)?['name']?.toString() ?? str(id);
M prod(M db, dynamic id) {
  // round 11 (speed): products by id, kept until the product list changes
  final l = db['products'];
  final n = asList(l).length;
  if (!identical(_pbL, l) || _pbN != n) {
    _pbL = l;
    _pbN = n;
    _pb = {};
    for (final p in productsOf(db)) {
      _pb.putIfAbsent(str(p['id']), () => p);
    }
  }
  final hit = _pb[str(id)];
  if (hit != null) return hit;
  return productsOf(db).firstWhere((p) => eqId(p['id'], id), orElse: () => <String, dynamic>{});
}

Object? _pbL;
int _pbN = -1;
Map<String, M> _pb = {};
/// round 148: an account as a dropdown / search shows it – a bank with its account number ("HDFC Bank · A/c 5010…"),
/// so two accounts at the same bank can be told apart. Everything else as [acc].
String accOpt(M db, dynamic a) {
  final s = str(a), name = acc(db, a);
  for (final b in [...banks(db), ...maps(db['banks'])]) {
    if (str(b['id']).toLowerCase() == s.toLowerCase()) {
      final no = str(b['accountNo']).trim();
      return no.isEmpty || name.contains(no) ? name : '$name · A/c $no';
    }
  }
  return name;
}

String acc(M db, dynamic a) {
  if (!truthy(a)) return '';
  final s = str(a);
  if (s.toLowerCase().startsWith('p:')) return pname(db, s.substring(2));
  for (final b in [...banks(db), ...maps(db['banks'])]) {
    if (str(b['id']) == s || str(b['id']).toLowerCase() == s.toLowerCase())
      return fmtBankName(b['name'], str(b['kind']));
  }
  if (_LABELS[s] != null) return _LABELS[s]!;
  if (RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false).hasMatch(s))
    return 'Bank / Online';
  return s;
}

const CAT_LEVELS = ['Category', 'Sub-category'];
int catDepth(M db, dynamic id) {
  var n = 0;
  M? c = catsOf(db).where((x) => eqId(x['id'], id)).firstOrNull;
  while (c != null && truthy(c['parent'])) {
    n++;
    final par = c['parent'];
    c = catsOf(db).where((x) => eqId(x['id'], par)).firstOrNull;
  }
  return n;
}

List<M> catTree(M db, [dynamic parent]) =>
    catsOf(db)
        .where((c) => (truthy(c['parent']) ? c['parent'] : null) == parent)
        .expand((c) => [c, ...catTree(db, c['id'])])
        .toList();
List<dynamic> catAll(M db, dynamic id) => [
  id,
  ...catsOf(db).where((c) => eqId(c['parent'], id)).expand((c) => catAll(db, c['id'])),
];
String catName(M db, dynamic id) {
  final c = catsOf(db).where((x) => eqId(x['id'], id)).firstOrNull;
  if (c == null) return '';
  return truthy(c['parent']) ? '${catName(db, c['parent'])} › ${c['name']}' : str(c['name']);
}

String stateOf(dynamic g) {
  final s = str(g);
  return RegExp(r'^\d{2}').hasMatch(s) ? s.substring(0, 2) : '';
}

bool isInter(M? co, M? party) {
  final a = stateOf(co?['gst']), b = stateOf(party?['gst']);
  return a.isNotEmpty && b.isNotEmpty && a != b;
}

// ───────────────────────── invoice maths ─────────────────────────
class Calc {
  final double taxable, cgst, sgst, igst, tax, total;

  /// round 8 (STP): the part of the challan moved to the party's Cash account, and the factor the tax challan was scaled by
  final double stp, k;

  /// round 16: the delivery charge inside [taxable] (before GST; scaled like the rest when there is an STP part)
  final double dlv;

  /// round 21: the automatic round off (9.3 → 9, 9.6 → 10) added to the total of a new challan / sale
  final double ro;

  /// round 38: the discount given on the products (₹, on the rates as typed: incl. GST when the rates include it)
  final double disc;
  const Calc(
    this.taxable,
    this.cgst,
    this.sgst,
    this.igst,
    this.tax,
    this.total, [
    this.stp = 0,
    this.k = 1,
    this.dlv = 0,
    this.ro = 0,
    this.disc = 0,
  ]);
}

/// round 21: challans and sales made from round 21 on are saved with 'ro': true – their total is rounded to whole
/// rupees (.50 and more goes up). Older challans have no flag, so their totals (and the ledgers) do not move.
bool roOn(M c) => truthy(c['ro']) && !truthy(c['ret']);
double roundOffOf(double full) => r2(full.roundToDouble() - full);

/// round 16: the optional delivery charge of a challan / sale, before GST. On a Tax challan GST is added on it at
/// [dlvGstOf] % (the highest GST % of its products, saved with the challan).
double dlvOf(M c) => truthy(c['ret']) ? 0 : math.max(0, n0(c['dlv'])).toDouble();
double dlvGstOf(M c) => billOf(c) == 'GST' ? n0(c['dlvGst']).toDouble() : 0;

/// the GST % for delivery: the highest GST % of the products (delivery goes with the goods)
double dlvRateFor(Iterable<M> items) => items.fold<double>(0, (a, i) => math.max(a, n0(i['gst']).toDouble()));

/// round 38: discount on a challan / sale – a % ('discPct') or a ₹ amount ('disc') off the products (not the freight).
/// The ₹ amount is on the rates as they were typed (incl. GST when the rates include it). Every product line is
/// reduced by the same share, so the taxable value and the GST of each line come down together.
double discBase(M c) {
  final g = billOf(c) == 'GST' && truthy(c['inc']);
  return r2(sum(maps(c['items']), (i) => n0(i['qty']) * n0(i['rate']) * (g ? 1 + n0(i['gst']) / 100 : 1)).abs());
}

/// round 69: a Claim ('claim': true) is the same amount / % ADDED to the products, so its share is negative (the
/// rates go up by it, the GST is worked out on the amount after it) – the same as the server's engine.discF
double discF(M c) {
  if (truthy(c['ret'])) return 0;
  final p = n0(c['discPct']), a = n0(c['disc']), cl = truthy(c['claim']);
  if (p > 0) return (cl ? -p : math.min(100, p)) / 100;
  final b = discBase(c);
  return a > 0 && b > 0 ? (cl ? -a / b : math.min(1, a / b).toDouble()) : 0;
}

/// round 69: the Discount / Claim box as a label: 'Discount' or 'Claim'
String discWord(M c) => truthy(c['claim']) ? 'Claim' : 'Discount';

double discAmt(M c) => r2(discBase(c) * discF(c));

/// the lines the totals are worked out on: the products (less the discount) plus the delivery charge as one more line
List<M> calcItems(M c) => [
  if (discF(c) != 0)
    for (final i in maps(c['items'])) {...i, 'rate': n0(i['rate']) * (1 - discF(c))}
  else
    ...maps(c['items']),
  if (dlvOf(c) > 0) {'qty': 1, 'rate': dlvOf(c), 'gst': dlvGstOf(c), 'dlv': true},
];

/// STP (round 8): set by the admin when approving a GST challan; that part is a Cash sale, the rest stays the tax challan
double stpOf(M c) => billOf(c) == 'GST' && !truthy(c['ret']) ? n0(c['stp']) : 0;

/// what a challan adds to one account of the party: its own bill gets the total, the Cash account gets the STP part
double billAmt(M c, String bill) => billOf(c) == bill ? total(c) : (bill == 'CASH' ? calc(c).stp : 0);

Calc calc(M c) {
  final items = calcItems(c), dl = dlvOf(c), ds = discAmt(c);
  final taxable = r2(sum(items, (i) => n0(i['qty']) * n0(i['rate'])));
  if (billOf(c) != 'GST') {
    final ro = roOn(c) ? roundOffOf(taxable) : 0.0;
    return Calc(taxable, 0, 0, 0, 0, r2(taxable + ro), 0, 1, dl, ro, ds);
  }
  double cgst = 0, sgst = 0, igst = 0;
  if (truthy(c['inc'])) {
    // round 11: rates typed including GST – the total is the inclusive amount, GST is what is left after the taxable value
    final gross = r2(sum(items, (i) => n0(i['qty']) * n0(i['rate']) * (1 + n0(i['gst']) / 100))),
        t = r2(gross - taxable);
    if (truthy(c['inter'])) {
      igst = t;
    } else {
      cgst = r2(t / 2);
      sgst = r2(t - cgst);
    }
  } else {
    for (final i in items) {
      final t = n0(i['qty']) * n0(i['rate']) * n0(i['gst']) / 100;
      if (truthy(c['inter'])) {
        igst += t;
      } else {
        cgst += t / 2;
        sgst += t / 2;
      }
    }
    cgst = r2(cgst);
    sgst = r2(sgst);
    igst = r2(igst);
  }
  final tax = r2(cgst + sgst + igst);
  final full0 = r2(taxable + tax),
      ro = roOn(c) ? roundOffOf(full0) : 0.0,
      full = r2(full0 + ro),
      st = math.min(stpOf(c), full);
  if (!(st > 0) || !(full > 0)) return Calc(taxable, cgst, sgst, igst, tax, full, 0, 1, dl, ro, ds);
  // the tax challan is for (total − STP), with GST worked out on that amount
  final k = (full - st) / full, tot = r2(full - st);
  final c2 = r2(cgst * k), s2 = r2(sgst * k), i2 = r2(igst * k), t2 = r2(c2 + s2 + i2), ro2 = r2(ro * k);
  return Calc(r2(tot - t2 - ro2), c2, s2, i2, t2, tot, r2(st), k, r2(dl * k), ro2, ds);
}

double total(M c) => calc(c).total;
double due(M c) => live(c) && !truthy(c['ret']) ? r2(total(c) - n0(c['paid'])) : 0;

// ───────────────────────── stock ─────────────────────────
List<M> godowns(M db) {
  final g = maps(co(db)['godowns']);
  return g.isNotEmpty
      ? g
      : [
          {'id': 'G1', 'name': 'Main godown'},
        ];
}

/// the logged-in user's default godown (set by the admin under Users, or by the user from the account menu)
String userGd = '';

/// the default godown first, then the rest (when the default is not one of the shop's godowns, the list is unchanged)
List<M> godownsMineFirst(M db) {
  final G = godowns(db);
  final i = G.indexWhere((g) => str(g['id']) == userGd);
  return i <= 0 ? G : [G[i], ...G.where((g) => str(g['id']) != userGd)];
}

String myGd(M db) => str(godownsMineFirst(db)[0]['id']);
String gdOf(M db, M x) {
  if (truthy(x['gd'])) return str(x['gd']);
  // round 65 (speed): the first godown without copying the whole godown list for every line
  final l = co(db)['godowns'];
  if (l is List) {
    for (final g in l) {
      if (g is Map) return str(g['id']);
    }
  }
  return str(godowns(db)[0]['id']);
}
double stockQty(M db, dynamic pid, [String? gd]) => db['_stkO'] != null
    ? stockQtyFast(db, pid, gd) // round 119: only part of the book is on the phone – the rest comes as totals
    : sum(
      purchasesOf(db).where((p) => eqId(p['pid'], pid) && !truthy(p['pend']) && (gd == null || gdOf(db, p) == gd)),
      (p) => n0(p['qty']),
    ) -
    sum(
      challansOf(db).where(live),
      (c) => sum(
        maps(c['items']).where((i) => eqId(i['pid'], pid) && (gd == null || gdOf(db, i) == gd)),
        (i) => n0(i['qty']),
      ),
    );

/// round 11 (speed): the stock of every product (and per godown) worked out in ONE pass over purchases and challans,
/// kept until the book changes. stockQty() scans the whole book for one product, so pickers that list 1,700
/// products used to scan it 1,700 times on every key press.
class _StockIdx {
  final Object? pur, ch, gds;
  final int np, nc;
  final Map<String, double> q;
  _StockIdx(this.pur, this.ch, this.gds, this.np, this.nc, this.q);
}

final List<_StockIdx> _stockIdx = [];

/// round 119 (no whole book on the phone): the stock of every product = what the rows on the phone add up to + the
/// server's total of every row that is NOT on the phone (db['_stkO'], set by the store). Editing a loaded challan or
/// purchase therefore moves the stock exactly as on the whole book.
final List<(Object?, Map<String, double>, Map<String, double>)> _stockMix = [];
Map<String, double> stockIndex(M db) {
  final rows = _stockRows(db);
  final o = db['_stkO'];
  if (o is! Map) return rows;
  for (final x in _stockMix) {
    if (identical(x.$1, o) && identical(x.$2, rows)) return x.$3;
  }
  final q = <String, double>{...rows};
  asMap(o['q']).forEach((k, v) => q[k] = (q[k] ?? 0) + n0(v));
  _stockMix.insert(0, (o, rows, q));
  if (_stockMix.length > 4) _stockMix.removeLast();
  return q;
}

/// the stock the rows on the phone add up to (the whole stock when the whole book is on the phone)
Map<String, double> stockRowsIndex(M db) => _stockRows(db);

/// round 119: the number already used for each number prefix in rows that are not on the phone (new numbers go on
/// from it). Empty when the whole book is on the phone.
final Map<String, int> noFloor = {};

Map<String, double> _stockRows(M db) {
  final pur = db['purchases'], ch = db['challans'], gds = co(db)['godowns'];
  final np = asList(pur).length, nc = asList(ch).length;
  for (final x in _stockIdx) {
    if (identical(x.pur, pur) && identical(x.ch, ch) && identical(x.gds, gds) && x.np == np && x.nc == nc) return x.q;
  }
  final q = <String, double>{};
  void add(dynamic pid, String gd, double n) {
    final k = str(pid);
    q[k] = (q[k] ?? 0) + n;
    q['$k|$gd'] = (q['$k|$gd'] ?? 0) + n;
  }

  for (final p in purchasesOf(db)) {
    if (!truthy(p['pend'])) add(p['pid'], gdOf(db, p), n0(p['qty']).toDouble());
  }
  for (final c in challansOf(db)) {
    if (!live(c)) continue;
    for (final i in maps(c['items'])) {
      add(i['pid'], gdOf(db, i), -n0(i['qty']).toDouble());
    }
  }
  _stockIdx.insert(0, _StockIdx(pur, ch, gds, np, nc, q));
  if (_stockIdx.length > 4) _stockIdx.removeLast();
  return q;
}

/// same as stockQty, from the one-pass index (use it for lists and pickers)
double stockQtyFast(M db, dynamic pid, [String? gd]) => stockIndex(db)[gd == null ? str(pid) : '${str(pid)}|$gd'] ?? 0;

double avg(M db, dynamic pid) {
  final ps = purchasesOf(db).where((p) => eqId(p['pid'], pid) && !truthy(p['pend'])).toList();
  // round 119: + the purchases that are not on the phone (server totals: [amount, qty])
  final o = db['_stkO'] is Map ? asList(asMap(asMap(db['_stkO'])['aq'])[str(pid)]) : const [];
  final q = sum(ps, (p) => n0(p['qty'])) + (o.length == 2 ? n0(o[1]) : 0);
  return q != 0 ? (sum(ps, (p) => n0(p['amt'])) + (o.length == 2 ? n0(o[0]) : 0)) / q : 0;
}

/// first line that is short: {pid, gd, have}
M? shortage(M db, List<M> items) {
  final need = <String, double>{};
  for (final i in items) {
    final k = '${str(i['pid'])}|${gdOf(db, i)}';
    need[k] = (need[k] ?? 0) + n0(i['qty']);
  }
  for (final k in need.keys) {
    final parts = k.split('|');
    if (need[k]! > stockQty(db, parts[0], parts[1]) + 1e-9)
      return {'pid': parts[0], 'gd': parts[1], 'have': stockQty(db, parts[0], parts[1])};
  }
  return null;
}

// ───────────────────────── units & square feet ─────────────────────────
double sizeSqft(dynamic name) {
  final m = RegExp(
    r"(\d+(?:\.\d+)?)\s*(?:ft|')?\s*[x×*]\s*(\d+(?:\.\d+)?)",
    caseSensitive: false,
  ).firstMatch(str(name));
  return m != null ? r2(double.parse(m.group(1)!) * double.parse(m.group(2)!)) : 0;
}

/// round 7: a product whose primary unit is square feet
bool isSqUnit(dynamic u) => RegExp(r'^sq\.?\s*ft$', caseSensitive: false).hasMatch(str(u).trim());

/// round 7: stock of a sq.ft product with "sq.ft per piece" is shown in pieces; others in their own unit → (qty, unit)
(double, String) pieceQty(M p, double n) =>
    isSqUnit(p['unit']) && n0(p['af']) > 0 ? (r2(n / n0(p['af'])), str(p['alt']).ifEmpty('Pcs')) : (n, str(p['unit']));

/// round 10: Products & Stocks, categories and sub-categories show a sq.ft product's stock in sq.ft; others in their own unit
(double, String) stockShow(M p, double n) => isSqUnit(p['unit']) ? (r2(n), 'sq.ft') : (n, str(p['unit']));

/// round 8: a sq.ft product with a piece size is sold in pieces only, its rate entered per sq.ft
bool sqPcs(M p) => isSqUnit(p['unit']) && n0(p['af']) > 0 && truthy(p['alt']);

/// sq.ft in one base unit (a product kept in sq.ft is 1)
double sqPer(M p) => isSqUnit(p['unit']) ? 1 : n0(p['sqft']).toDouble();

/// round 100: sq.ft in one piece of a Sq.Ft product for the AI forms – its "Sq.ft per piece", else a sheet size in feet
/// in the name (8x4 → 32); 0 = a Pcs product or no piece size (the same rule as the server's lib/sqUnit.js). The AI
/// takes the qty of such a product in pieces and works out sq.ft = pieces × this, amount = sq.ft × rate per sq.ft.
double aiSqPer(M? p) {
  if (p == null || !isSqUnit(p['unit'])) return 0;
  if (n0(p['af']) > 0) return n0(p['af']).toDouble();
  final m = RegExp(r"(\d+(?:\.\d+)?)\s*(?:ft|')?\s*[x×*]\s*(\d+(?:\.\d+)?)", caseSensitive: false).firstMatch(str(p['name']));
  if (m == null) return 0;
  final a = double.parse(m.group(1)!), b = double.parse(m.group(2)!);
  return a > 0 && b > 0 && a <= 12 && b <= 12 ? r2(a * b) : 0;
}

/// round 100: the piece unit of such a product ("Pcs")
String aiPieceUnit(M? p) => p != null && truthy(p['alt']) && n0(p['af']) > 0 ? str(p['alt']) : 'Pcs';

List<List<dynamic>> unitsOf(M p) => [
  [truthy(p['unit']) ? str(p['unit']) : 'Pcs', 1.0],
  if (truthy(p['alt']) && n0(p['af']) > 0) [str(p['alt']), n0(p['af'])],
];
double _factor(M p, dynamic uu) {
  for (final u in unitsOf(p)) {
    if (u[0] == uu) return (u[1] as num).toDouble();
  }
  return 1;
}

/// entered line {uq, uu, rm ('u'|'s'), rv} → stored {qty, rate, uq?, uu?, sqr?}
/// [inc] (round 11): the rate was typed including the line's GST – the stored rate is the rate before GST, kept to
/// 8 decimals so qty × rate × (1 + GST%) gives back the typed amount exactly
M lineVals(M p, M l, {bool inc = false}) {
  final f = _factor(p, l['uu']), sq = sqPer(p), qty = r4(n0(l['uq']) * f);
  if (inc) {
    final rv = n0(l['rv']) / (1 + n0(l['gst']) / 100);
    final rate = l['rm'] == 's' && sq != 0 ? r8(rv * sq) : r8(rv / f);
    return {
      'qty': qty,
      'rate': rate,
      if (f != 1) 'uq': num0(l['uq']),
      if (f != 1) 'uu': l['uu'],
      if (l['rm'] == 's' && sq != 0) 'sqr': r8(rv),
    };
  }
  final rate = l['rm'] == 's' && sq != 0 ? r4(n0(l['rv']) * sq) : r4(n0(l['rv']) / f);
  return {
    'qty': qty,
    'rate': rate,
    if (f != 1) 'uq': num0(l['uq']),
    if (f != 1) 'uu': l['uu'],
    if (l['rm'] == 's' && sq != 0) 'sqr': num0(l['rv']),
  };
}

/// [inc] (round 11): show the rate with the line's GST again, as it was typed on an inclusive challan
M lineEntry(M p, M i, {bool inc = false}) {
  final f = _factor(p, i['uu']);
  if (inc) {
    final m = 1 + n0(i['gst']) / 100;
    return {
      'uu': i['uu'] ?? p['unit'],
      'uq': numRaw(i['uq'] ?? i['qty']),
      'rm': truthy(i['sqr']) ? 's' : 'u',
      'rv': numRaw(r4((truthy(i['sqr']) ? n0(i['sqr']) : n0(i['rate']) * f) * m)),
    };
  }
  return {
    'uu': i['uu'] ?? p['unit'],
    'uq': numRaw(i['uq'] ?? i['qty']),
    'rm': truthy(i['sqr']) ? 's' : 'u',
    'rv': numRaw(i['sqr'] ?? r4(n0(i['rate']) * f)),
  };
}

String qtyText(M p, M i) => truthy(i['uu'])
    ? '${numStr(i['uq'])} ${i['uu']} (${numStr(i['qty'])} ${str(p['unit'])})'
    : '${numStr(i['qty'])} ${str(p['unit'])}';
double sqftOf(M p, M i) => n0(p['sqft']) > 0 ? r2(n0(i['qty']) * n0(p['sqft'])) : 0;

void transferStock(M d, dynamic pid, String from, String to, double qty, String date) {
  final a = r4(avg(d, pid) * qty), tr = uid();
  (d['purchases'] as List).addAll([
    {'id': uid(), 'date': date, 'pid': pid, 'qty': -qty, 'amt': -a, 'adj': true, 'tr': tr, 'gd': from},
    {'id': uid(), 'date': date, 'pid': pid, 'qty': qty, 'amt': a, 'adj': true, 'tr': tr, 'gd': to},
  ]);
}

// ───────────────────────── credit limit ─────────────────────────
/// round 131: creditDaysIssue leaves the credit limit out (creditBlock stops it on save); only the credit days are told
String creditIssue(M db, dynamic party, [double add = 0]) => _creditIssue(db, party, add, true);
String creditDaysIssue(M db, dynamic party) => _creditIssue(db, party, 0, false);
String _creditIssue(M db, dynamic party, double add, bool limit) {
  final p = partyById(db, party);
  if (p == null) return '';
  final out = r2(sum(BILL_KEYS, (b) => outstanding(db, party, b)));
  final m = <String>[];
  if (limit && n0(p['creditLimit']) > 0 && out + add > n0(p['creditLimit']) + 0.005) {
    m.add(
      'Credit limit ${money(p['creditLimit'])} crossed (outstanding ${money(out)}${add != 0 ? ' + this challan ${money(add)}' : ''})',
    );
  }
  if (n0(p['creditDays']) > 0) {
    final dates = [
      ...challansOf(db).where((c) => live(c) && eqId(c['party'], party) && due(c) > 0.005).map((c) => str(c['date'])),
      if (obDue(db, party) > 0.005) obDate(db),
    ]..sort();
    final age = dates.isNotEmpty ? DateTime.parse(today()).difference(DateTime.parse(dates[0])).inDays : 0;
    if (age > n0(p['creditDays'])) m.add('Payment pending for $age days (allowed ${numStr(p['creditDays'])} days)');
  }
  return m.join(' · ');
}

/// round 131: the challans of a party still waiting for approval (they become dues once approved)
double pendingTotal(M db, dynamic party, [dynamic exceptId]) => r2(sum(
    challansOf(db).where((c) => c['status'] == 'Pending' && !truthy(c['ret']) && !truthy(c['deleted']) && eqId(c['party'], party) && (exceptId == null || !eqId(c['id'], exceptId))),
    (c) => total(c)));

/// round 131: the party credit limit (Cash + GST together) – the same rule as the server's engine.creditBlock. What the
/// customer owes on both accounts + its challans waiting for approval + [add] must stay within its limit; a party with
/// no limit is never stopped. Nobody can go past it (the admin raises the limit on the party). '' = allowed.
String creditBlock(M db, dynamic party, [double add = 0, dynamic exceptId]) {
  final p = partyById(db, party);
  if (p == null || p['type'] == 'Supplier' || !(n0(p['creditLimit']) > 0)) return '';
  final lim = r2(n0(p['creditLimit']));
  final out = r2(sum(BILL_KEYS, (b) => outstanding(db, party, b)));
  final pend = pendingTotal(db, party, exceptId);
  final used = r2(out + pend), after = r2(used + add);
  if (after <= lim + 0.005) return '';
  final left = r2(math.max(0, lim - used));
  return 'Credit limit reached for ${str(p['name'])}: limit ${money(lim)} (Cash + GST). Outstanding ${money(out)}'
      '${pend > 0.005 ? ' + challans waiting for approval ${money(pend)}' : ''}${add != 0 ? ' + this challan ${money(add)} = ${money(after)}' : ''}. '
      '${left > 0.005 ? 'Only ${money(left)} is left.' : 'Nothing is left.'} A new challan cannot be made until a payment is received or the credit limit is raised.';
}

// ───────────────────────── accounting ─────────────────────────
dynamic _nk(dynamic x) => x is String ? x.toLowerCase() : x;
// ───────── round 101: per-book caches (the Payment page was slow on phones) ─────────
// Balances, purchase invoices and party dues were worked out again from every voucher on each tap / key press. They
// are now worked out once per book and kept until the book changes (the app never changes the book on screen in
// place: every save makes a new copy). Only the book on screen is cached ([memoOk], set by the store), never a copy
// that a save is changing; the counts of vouchers / purchases / challans are checked too.
bool Function(M db) memoOk = (_) => false;
final _memo = Expando<Map<String, Object?>>();
T memoDb<T>(M db, String key, T Function() make) {
  if (!memoOk(db)) return make();
  final vs = db['vouchers'], ps = db['purchases'], cs = db['challans'], pt = db['parties'];
  final fp = '${vs is List ? vs.length : -1}/${ps is List ? ps.length : -1}/${cs is List ? cs.length : -1}/${pt is List ? pt.length : -1}';
  var m = _memo[db];
  if (m == null || m['#'] != fp) {
    m = <String, Object?>{'#': fp};
    _memo[db] = m;
  }
  if (m.containsKey(key)) return m[key] as T;
  final v = make();
  m[key] = v;
  return v;
}

/// every account's balance, in total ('') and per bill type – one pass over the vouchers
Map<dynamic, Map<String, double>> _balIndex(M db) {
  final ix = <dynamic, Map<String, double>>{};
  void add(dynamic acct, dynamic bill, double a) {
    final e = ix.putIfAbsent(_nk(acct), () => <String, double>{});
    e[''] = (e[''] ?? 0) + a;
    if (bill is String && bill.isNotEmpty) e[bill] = (e[bill] ?? 0) + a;
  }
  for (final v in vouchersOf(db)) {
    final a = n0(v['amt']).toDouble();
    add(v['dr'], v['bill'], a);
    add(v['cr'], v['bill'], -a);
  }
  return ix;
}

/// round 119: every account's balance from the rows on the phone only (no server totals)
Map<dynamic, Map<String, double>> balRowsIndex(M db) => _balIndex(db);

double bal(M db, String a, [String? bill]) => _balRows(db, a, bill) + _balOther(db, a, bill);

/// round 119 (no whole book on the phone): the server's balance of the entries NOT on the phone (db['_balO'], set by
/// the store) – the balance of Cash, a bank or any party not loaded is then still the whole shop's
double _balOther(M db, String a, String? bill) {
  final o = db['_balO'];
  if (o is! Map) return 0;
  final e = o[_nk(a)];
  if (e is! Map) return 0;
  return n0(bill == null || bill.isEmpty ? e[''] : e[bill]).toDouble();
}

double _balRows(M db, String a, [String? bill]) {
  if (memoOk(db)) {
    final e = memoDb(db, 'bal', () => _balIndex(db))[_nk(a)];
    if (e == null) return 0;
    return (bill == null || bill.isEmpty ? e[''] : e[bill]) ?? 0;
  }
  final t = _nk(a);
  final vs = vouchersOf(db);
  return sum(
        vs.where((v) => _nk(v['dr']) == t && (bill == null || bill.isEmpty || v['bill'] == bill)),
        (v) => n0(v['amt']),
      ) -
      sum(
        vs.where((v) => _nk(v['cr']) == t && (bill == null || bill.isEmpty || v['bill'] == bill)),
        (v) => n0(v['amt']),
      );
}

M V(String type, dynamic dr, dynamic cr, dynamic amt, [String? nar, String? ref, String? bill]) => {
  'id': uid(),
  // round 38: when it was entered (the server keeps its own time; this one is used until the book is read again)
  'createdAt': DateTime.now().toUtc().toIso8601String(),
  'date': today(),
  'type': type,
  'dr': dr,
  'cr': cr,
  'amt': r2(n0(amt)),
  'nar': nar ?? '',
  'ref': ref ?? '',
  if (bill != null && bill.isNotEmpty) 'bill': bill,
};

List<M> saleEntries(M c, [bool reverse = false, String? nar]) {
  final k = calc(c), b = billOf(c), p = 'P:${str(c['party'])}', type = reverse ? 'Sale Return' : 'Sale';
  M? one(String a, double amt, String text) => amt > 0
      ? (reverse ? V(type, a, p, amt, text, str(c['no']), b) : V(type, p, a, amt, text, str(c['no']), b))
      : null;
  return [
    // round 21: the round off goes with the sale value, so the party is charged exactly the rounded total
    one(
      b == 'GST' ? 'Sales-GST' : 'Sales-Cash',
      r2(k.taxable + k.ro),
      nar ?? (reverse ? 'Cancelled ${c['no']}' : '${BILLS[b]} sale'),
    ),
    one('Output CGST', k.cgst, 'CGST on ${c['no']}'),
    one('Output SGST', k.sgst, 'SGST on ${c['no']}'),
    one('Output IGST', k.igst, 'IGST on ${c['no']}'),
    if (k.stp > 0)
      reverse
          ? V(type, 'Sales-Cash', p, k.stp, 'STP of ${c['no']} cancelled', str(c['no']), 'CASH')
          : V(type, p, 'Sales-Cash', k.stp, 'STP part of ${c['no']}', str(c['no']), 'CASH'),
  ].whereType<M>().toList();
}

/// a general entry's journal. Round 45: a Party to Expense entry too (Dr Expense with the expense category, Cr the
/// party, ref GE-…) – the same rule as the server's engine.isGE
/// round 64: an Income line of a general entry too (Dr the From party / Cr Income with the income category, ref GE-…)
/// round 69: every journal with a GE- number is a general entry line (the Dr / Cr form posts party, expense, income and
/// bank / cash journals) – the same rule as the server's engine.isGE
bool isGE(M v) => v['type'] == 'Journal' && (v['cat'] == 'General entry' || str(v['ref']).startsWith('GE-'));

/// round 69: a journal of a Debit / Credit general entry (its narration says "(Dr/Cr)")
bool isJournalGE(M v) => isGE(v) && str(v['nar']).contains('(Dr/Cr)');

/// round 69: an account of a journal line as a name: an expense / income by its category
String geAccName(M db, String a, dynamic cat) => a == 'Expense' || a == 'Income' ? '${str(cat).ifEmpty(a)} (${a.toLowerCase()})' : acc(db, a);
bool isExpenseGE(M v) => v['type'] == 'Journal' && v['dr'] == 'Expense' && str(v['ref']).startsWith('GE-');
bool isIncomeGE(M v) => v['type'] == 'Journal' && v['cr'] == 'Income' && str(v['ref']).startsWith('GE-');

/// round 68: a From → Expense line of a general entry (Dr the To party / Cr Expense with the From category, ref GE-…).
/// The expense goes down, so profit goes up.
bool isFromExpenseGE(M v) => v['type'] == 'Journal' && v['cr'] == 'Expense' && str(v['ref']).startsWith('GE-') && str(v['dr']).toLowerCase().startsWith('p:');

/// round 64: the From party of a general entry journal (an income line debits it; the other lines credit it)
String geFromAcc(M v) => str(isIncomeGE(v) ? v['dr'] : v['cr']);

/// round 68: the From side of a journal as a key (a From expense is kept apart per category) and as a name
String geFromKey(M v) => isFromExpenseGE(v) ? 'Expense|${str(v['cat'])}' : geFromAcc(v);
String geFromKeyName(M db, String k) => k.startsWith('Expense|') ? '${k.substring(8).ifEmpty('Expense')} (expense)' : acc(db, k);
String geFromName(M db, M v) => geFromKeyName(db, geFromKey(v));

/// round 50: a purchase line's value before GST and its GST from the total typed. Inclusive: the total already has
/// the GST inside it (₹1,180 at 18% = ₹1,000 + ₹180), nothing is added. Exclusive: the total is before GST and the GST
/// is added on it (₹1,000 + ₹180 = ₹1,180).
({double amt, double tax, double total}) purchaseLineMath(double typed, double gst, bool inc) {
  final t = r2(typed);
  if (inc && gst > 0) {
    final amt = r2(t * 100 / (100 + gst));
    return (amt: amt, tax: r2(t - amt), total: t);
  }
  final tax = lineTax({'amt': t, 'gst': gst});
  return (amt: t, tax: tax, total: r2(t + tax));
}

/// round 50: the journals of one general entry number, in line order (a split entry has one per line)
List<M> geSplitOf(M db, String no, [String bill = '']) {
  if (no.isEmpty) return [];
  final l = vouchersOf(db).where((x) => isGE(x) && str(x['ref']) == no && (bill.isEmpty || str(x['bill']) == bill)).toList();
  int at(M x) => int.tryParse(RegExp(r'\(line (\d+) of \d+').firstMatch(str(x['nar']))?.group(1) ?? '') ?? 0;
  l.sort((a, b) => at(a).compareTo(at(b)));
  return l;
}

/// round 27: vouchers and challans grouped by party once per book (the Receipt page asked for every customer's
/// outstanding and advance on each build, and every one of those scanned the whole book several times – with a
/// big book the page froze). Rebuilt when the vouchers / challans lists are replaced or change length; the
/// filters (status, bill …) are still applied on each call, so edits made in place are seen.
class _PartyIdx {
  final Object? vs, ch;
  final int nv, nc;
  final Map<String, List<M>> vCr = {}, vDr = {}, chOf = {};
  final Map<String, M> ob = {};
  _PartyIdx(this.vs, this.ch, this.nv, this.nc);
}

_PartyIdx? _pIdx;
_PartyIdx _pidx(M db) {
  final vs = db['vouchers'], ch = db['challans'];
  final nv = asList(vs).length, nc = asList(ch).length;
  final x = _pIdx;
  if (x != null && identical(x.vs, vs) && identical(x.ch, ch) && x.nv == nv && x.nc == nc) return x;
  final n = _PartyIdx(vs, ch, nv, nc);
  for (final v in vouchersOf(db)) {
    (n.vCr[str(v['cr'])] ??= []).add(v);
    (n.vDr[str(v['dr'])] ??= []).add(v);
    final k = v['ob'];
    if (k != null) n.ob.putIfAbsent(str(k), () => v);
  }
  for (final c in challansOf(db)) {
    (n.chOf[str(c['party'])] ??= []).add(c);
  }
  return _pIdx = n;
}

List<M> _rcptsOf(M db, dynamic party, String bill) => (_pidx(db).vCr['P:${str(party)}'] ?? const <M>[])
    .where((v) => (v['type'] == 'Receipt' || isGE(v)) && v['bill'] == bill)
    .toList();
List<M> _geDr(M db, dynamic party, String bill) =>
    (_pidx(db).vDr['P:${str(party)}'] ?? const <M>[]).where((v) => isGE(v) && v['bill'] == bill).toList();
List<M> _billsOf(M db, dynamic party, String bill) => (_pidx(db).chOf[str(party)] ?? const <M>[])
    .where((c) => live(c) && !truthy(c['ret']) && (billOf(c) == bill || (bill == 'CASH' && stpOf(c) > 0)))
    .toList();
List<M> _retsOf(M db, dynamic party, String bill) =>
    (_pidx(db).chOf[str(party)] ?? const <M>[]).where((c) => live(c) && truthy(c['ret']) && billOf(c) == bill).toList();
/// round 38: the allocation of one party's account (GST or Cash). Money received never adjusts against a challan
/// dated after it: an earlier receipt (an advance), an opening Cr balance or a general entry credit stays with the
/// party as advance, and the new challan stays due. Money clears only the dues already there on its date (oldest
/// first, same day included). An advance is used on a challan only when the user says so: an "Advance adjustment"
/// receipt (dr = cr = the party), which takes that much from the oldest unused advance and clears the open dues.
/// A challan counts as due from the later of its date and its approval date. On the approval day the approval time
/// (okAt) is compared with the time each receipt was entered (createdAt): money entered before the approval is an
/// advance too. Without a time a due counts from the start of its day and money from the end of it (as before).
class PartyAlloc {
  final Map<String, List<M>> out = {};
  double due = 0, adv = 0, obDue = 0;
}

PartyAlloc partyAlloc(M db, dynamic party, String bill) => memoDb(db, 'pa|${str(party)}|$bill', () => _partyAlloc(db, party, bill)); // round 101

PartyAlloc _partyAlloc(M db, dynamic party, String bill) => allocCore(
  party,
  bill,
  getPartyOb(db, party, bill),
  _rcptsOf(db, party, bill),
  _retsOf(db, party, bill),
  _geDr(db, party, bill),
  _billsOf(db, party, bill),
);

String _ts(dynamic x) {
  final s = str(x);
  if (s.length < 19) return '';
  return s.length >= 23 ? s.substring(0, 23) : s;
}

PartyAlloc allocCore(dynamic party, String bill, M o, List<M> rcpts, List<M> rets, List<M> ge, List<M> bills) {
  final res = PartyAlloc();
  // events: [date, time, rank, key, item]; rank 0 = a due, 1 = money in, 2 = an advance adjustment
  final ev = <List<dynamic>>[];
  if (o['side'] == 'Dr' && n0(o['amt']) != 0) {
    ev.add(['', '', 0, '', {'t': {'ob': true}, 'left': n0(o['amt']), 'ob': true}]);
  }
  if (o['side'] == 'Cr' && n0(o['amt']) != 0) {
    ev.add(['', '', 1, '', {'id': 'OB:${str(party)}#$bill', 'ref': 'Opening balance', 'left': n0(o['amt'])}]);
  }
  for (final v in ge) {
    ev.add([str(v['date']), _ts(v['createdAt']), 0, str(v['ref']), {'t': {'ge': v['id']}, 'left': n0(v['amt'])}]);
  }
  for (final c in bills) {
    // a challan is due from the day it was approved (a receipt made while it waited for approval is an advance)
    final d0 = str(c['date']), ok = str(c['okOn']), dd = ok.compareTo(d0) > 0 ? ok : d0;
    ev.add([
      dd,
      ok.isNotEmpty && dd == ok ? _ts(c['okAt']) : '',
      0,
      str(c['no']),
      {'t': billOf(c) == bill ? {'c': c} : {'c': c, 'stp': true}, 'left': billAmt(c, bill)},
    ]);
  }
  for (final v in rcpts) {
    final memo = v['type'] == 'Receipt' && v['dr'] == v['cr'];
    ev.add([
      str(v['date']),
      _ts(v['createdAt']).ifEmpty('~'),
      memo ? 2 : 1,
      str(v['ref']),
      {'id': str(v['id']), 'ref': str(v['ref']), 'date': v['date'], 'left': n0(v['amt']), 'memo': memo, if (str(v['forCh']).isNotEmpty) 'forCh': str(v['forCh'])},
    ]);
  }
  for (final c in rets) {
    ev.add([str(c['date']), '~', 1, str(c['no']), {'id': 'RET:${c['id']}', 'ref': c['no'], 'left': -total(c)}]);
  }
  ev.sort((a, b) {
    var k = (a[0] as String).compareTo(b[0] as String);
    if (k != 0) return k;
    k = (a[1] as String).compareTo(b[1] as String);
    if (k != 0) return k;
    k = (a[2] as int) - (b[2] as int);
    return k != 0 ? k : (a[3] as String).compareTo(b[3] as String);
  });
  final open = <M>[], pool = <M>[];
  // [cr] pays the open dues, oldest first, up to [cap]; returns what it paid
  double pay(M cr, double cap, [M? memo]) {
    var paid = 0.0;
    while (open.isNotEmpty && cap - paid > 0.005 && (cr['left'] as double) > 0.005) {
      final d = open.first;
      final a = r2(math.min(math.min(cr['left'] as double, d['left'] as double), cap - paid));
      if (a > 0) {
        (res.out[cr['id'] as String] ??= []).add({...(d['t'] as M), 'amt': a, if (memo != null) 'adj': memo['ref']});
        if (memo != null) {
          final t = d['t'] as M;
          (res.out[memo['id'] as String] ??= []).add({
            'adjOf': cr['ref'],
            'what': t['c'] != null ? str((t['c'] as M)['no']) : t['ob'] == true ? 'Opening' : 'General entry',
            'amt': a,
          });
        }
      }
      cr['left'] = r2((cr['left'] as double) - a);
      d['left'] = r2((d['left'] as double) - a);
      paid = r2(paid + a);
      if ((d['left'] as double) <= 0.005) open.removeAt(0);
    }
    return paid;
  }

  for (final e in ev) {
    final x = e[4] as M;
    if (e[2] == 0) {
      if ((x['left'] as double) > 0.005) open.add(x);
    } else if (x['memo'] == true) {
      var want = x['left'] as double;
      // round 169: "Advance adjusted on <challan>" uses the advance on that challan first, the rest oldest first
      final fc = x['forCh'];
      final ti = fc is String ? open.indexWhere((d) => (d['t'] as M)['c'] is Map && str(((d['t'] as M)['c'] as Map)['id']) == fc) : -1;
      if (ti >= 0) {
        final td = open.removeAt(ti);
        open.insert(0, td);
        var w2 = math.min(want, td['left'] as double);
        for (final p in pool) {
          if (w2 <= 0.005 || open.isEmpty || !identical(open.first, td)) break;
          final got = pay(p, w2, x);
          w2 = r2(w2 - got);
          want = r2(want - got);
        }
        if ((td['left'] as double) > 0.005 && open.isNotEmpty && identical(open.first, td)) {
          open.removeAt(0);
          open.insert(ti, td);
        }
      }
      for (final p in pool) {
        if (want <= 0.005 || open.isEmpty) break;
        want = r2(want - pay(p, want, x));
      }
      pool.removeWhere((p) => (p['left'] as double) <= 0.005);
    } else {
      if (!((x['left'] as double) > 0.005)) continue;
      // round 169: a receipt from Challans › Collect Payment clears its own challan first (when it is due by then),
      // the rest goes oldest first as usual. A part-paid challan keeps its place in the oldest-first order.
      final fc = x['forCh'];
      if (fc is String) {
        final i = open.indexWhere((d) => (d['t'] as M)['c'] is Map && str(((d['t'] as M)['c'] as Map)['id']) == fc);
        if (i >= 0) {
          final d = open.removeAt(i);
          open.insert(0, d);
          pay(x, d['left'] as double);
          if ((d['left'] as double) > 0.005) {
            open.removeAt(0);
            open.insert(i, d);
          }
        }
      }
      pay(x, double.infinity);
      if ((x['left'] as double) > 0.005) pool.add(x);
    }
  }
  res.due = r2(sum(open, (d) => d['left'] as double));
  res.obDue = r2(sum(open.where((d) => d['ob'] == true), (d) => d['left'] as double));
  res.adv = r2(sum(pool, (p) => p['left'] as double));
  return res;
}

double outstanding(M db, dynamic party, String bill) => partyAlloc(db, party, bill).due;
double advance(M db, dynamic party, [String? bill]) => bill != null && bill.isNotEmpty
    ? partyAlloc(db, party, bill).adv
    : r2(sum(BILL_KEYS, (b) => advance(db, party, b)));

/// receipt id → [{ob:true, amt} | {c: challan, amt, adj?} | {ge: id, amt} | {adjOf, what, amt} (on an adjustment)]
Map<String, List<M>> allocations(M db) {
  final out = <String, List<M>>{};
  final parties = <String>{
    ...challansOf(db).map((c) => str(c['party'])),
    ...vouchersOf(db)
        .where((v) => (v['type'] == 'Receipt' || isGE(v)) && str(v['cr']).startsWith('P:'))
        .map((v) => str(v['cr']).substring(2)),
  };
  for (final party in parties) {
    for (final bill in BILL_KEYS) {
      partyAlloc(db, party, bill).out.forEach((k, l) => (out[k] ??= []).addAll(l));
    }
  }
  return out;
}

M challanPayments(M db, M doc) {
  final ch =
      challansOf(db).where((x) => x['id'] == doc['id']).firstOrNull ??
      challansOf(db).where((x) => x['no'] == doc['no']).firstOrNull ??
      doc;
  final rows = <M>[];
  allocations(db).forEach((rid, list) {
    for (final x in list) {
      if (x['c'] == null || (x['c'] as M)['id'] != ch['id'] || !(n0(x['amt']) > 0)) continue;
      // round 31: money against the cash (STP) part is shown on the same challan, marked "cash part"
      final cp = x['stp'] == true ? ' (STP part)' : '';
      final id = rid;
      // round 38: an advance used on this challan by an "Advance adjustment" entry
      if (x['adj'] != null) {
        final src = id.startsWith('OB:')
            ? 'opening balance'
            : id.startsWith('RET:')
            ? 'sale return'
            : str(vouchersOf(db).where((z) => str(z['id']) == id).firstOrNull?['ref']).ifEmpty('advance');
        rows.add({'kind': 'adv', 'label': 'Advance adjusted · $src (by ${x['adj']})$cp', 'amt': x['amt']});
        continue;
      }
      if (id.startsWith('OB:')) {
        rows.add({'kind': 'adv', 'label': 'Advance adjusted · opening balance$cp', 'amt': x['amt']});
        continue;
      }
      if (id.startsWith('RET:')) {
        final r = challansOf(db).where((c) => str(c['id']) == id.substring(4)).firstOrNull;
        rows.add({'kind': 'ret', 'label': 'Sale return${r != null ? ' · ${r['no']}' : ''}$cp', 'amt': x['amt']});
        continue;
      }
      final v = vouchersOf(db).where((z) => str(z['id']) == rid).firstOrNull;
      if (v == null) continue;
      if (isGE(v)) {
        rows.add({
          'kind': 'ge',
          'label': 'General entry · ${str(v['ref'])} (${isExpenseGE(v) ? 'paid for ${str(v['cat']).ifEmpty('an expense')}' : isFromExpenseGE(v) ? 'expense ${str(v['cat']).ifEmpty('–')} charged' : 'paid to ${pname(db, str(v['dr']).substring(2))}'})$cp',
          'amt': x['amt'],
        });
        continue;
      }
      final how = modeKind(v['dr'], v['chq']);
      final where = how == 'Cash'
          ? 'STP'
          : how == 'Cheque'
          ? 'Cheque${truthy(v['chq']) ? ' ${v['chq']}' : ''}'
          : acc(db, v['dr']);
      if (str(v['date']).compareTo(str(ch['date'])) < 0) {
        rows.add({
          'kind': 'adv',
          'label': 'Advance adjusted · ${str(v['ref'])} ($where, ${str(v['date']).split('-').reversed.join('-')})$cp',
          'amt': x['amt'],
        });
      } else {
        rows.add({
          'kind': how.toLowerCase(),
          'label':
              (how == 'Bank'
                  ? 'Bank received · $where'
                  : how == 'Cheque'
                  ? '$where received'
                  : 'STP received') +
              (truthy(v['ref']) ? ' · ${v['ref']}' : '') +
              cp,
          'amt': x['amt'],
        });
      }
    }
  });
  double by(String k) => r2(sum(rows.where((r) => r['kind'] == k), (r) => n0(r['amt'])));
  final k = calc(ch), t = r2(k.total + k.stp), paid = r2(sum(rows, (r) => n0(r['amt'])));
  return {
    'rows': rows,
    'advance': by('adv'),
    'cash': by('cash'),
    'bank': by('bank'),
    'cheque': by('cheque'),
    'ret': by('ret'),
    'paid': paid,
    'total': t,
    'due': r2(t - paid),
  };
}

/// round 31: money received against the cash (STP) part of each Tax challan, by challan id
Map<String, double> stpPaidOf(M db) {
  final out = <String, double>{};
  allocations(db).forEach((_, l) {
    for (final x in l) {
      if (x['c'] != null && x['stp'] == true) {
        final id = str((x['c'] as M)['id']);
        out[id] = r2((out[id] ?? 0) + n0(x['amt']));
      }
    }
  });
  return out;
}

/// recomputes "paid" on every challan from the receipts
M settle(M d) {
  final list = challansOf(d);
  for (final c in list) {
    c['paid'] = 0.0;
  }
  allocations(d).forEach((_, l) {
    for (final x in l) {
      if (x['c'] != null && x['stp'] != true) {
        final c = x['c'] as M;
        c['paid'] = r2(n0(c['paid']) + n0(x['amt']));
      }
    }
  });
  return d;
}

void approveChallan(M d, dynamic id, String by, {double stp = 0, String? on}) {
  final c = challansOf(d).firstWhere((h) => eqId(h['id'], id));
  if (stp > 0 && billOf(c) == 'GST') c['stp'] = r2(stp);
  c['status'] = 'Approved';
  c['okBy'] = by;
  // round 46: the approval date can be picked (today by default). A past date has no time, so the money already
  // entered on that day clears the challan (the server does the same)
  final day = (on ?? '').isEmpty ? today() : on!;
  c['okOn'] = day;
  c['okAt'] = day.compareTo(today()) < 0 ? null : DateTime.now().toUtc().toIso8601String(); // round 38: money entered before this moment is an advance
  for (final i in maps(c['items'])) {
    i['cost'] = r4(avg(d, i['pid']));
  }
  for (final v in saleEntries(c)) {
    (d['vouchers'] as List).add({...v, 'date': c['date']});
  }
}

double profitOf(M db, M c) => r2(
  sum(
    maps(c['items']),
    (i) => n0(i['qty']) * (n0(i['rate']) * (1 - discF(c)) - (i['cost'] != null ? n0(i['cost']) : avg(db, i['pid']))),
  ),
);
Map<int, double> returnedQty(M db, M c) {
  final q = <int, double>{};
  for (final r in challansOf(db).where((r) => live(r) && eqId(r['ret'], c['id']))) {
    for (final i in maps(r['items'])) {
      final l = n0(i['line']).toInt();
      q[l] = r4((q[l] ?? 0) - n0(i['qty']));
    }
  }
  return q;
}

M makeReturn(M d, M c, List<List<num>> lines, String date, String by) {
  final items = maps(c['items']);
  final r = <String, dynamic>{
    'id': uid(),
    'no': nextNo(challansOf(d), 'RET-${fy(date)}-'),
    'date': date,
    'at': now(),
    'party': c['party'],
    'bill': billOf(c),
    'inter': c['inter'],
    if (truthy(c['inc'])) 'inc': true,
    'ret': c['id'],
    'status': 'Approved',
    'paid': 0,
    'by': by,
    'okBy': by,
    'okOn': today(),
    'items': lines.map((l) {
      final n = l[0].toInt(), q = l[1].toDouble();
      final i = items[n];
      // a challan with STP: the goods come back at the tax-challan rate (the STP part stays in the Cash account)
      // round 38: a discounted challan takes the goods back at the discounted rate
      final kk = calc(c).k * (1 - discF(c));
      return {
        'pid': i['pid'],
        'gd': i['gd'],
        'gst': i['gst'],
        'rate': kk < 1 ? (truthy(c['inc']) ? r8(n0(i['rate']) * kk) : r4(n0(i['rate']) * kk)) : i['rate'],
        'cost': i['cost'],
        'qty': -q,
        'line': n,
      };
    }).toList(),
  };
  (d['challans'] as List).add(r);
  final pos = {
    ...r,
    'items': maps(r['items']).map((i) => {...i, 'qty': -n0(i['qty'])}).toList(),
  };
  for (final v in saleEntries(pos, true, 'Sale return against ${c['no']}')) {
    (d['vouchers'] as List).add({...v, 'ref': r['no'], 'date': date});
  }
  return r;
}

double? lastSale(M db, dynamic party, dynamic pid) {
  final l =
      challansOf(db)
          .where(
            (c) =>
                live(c) &&
                !truthy(c['ret']) &&
                eqId(c['party'], party) &&
                maps(c['items']).any((i) => eqId(i['pid'], pid)),
          )
          .toList()
        ..sort((a, b) => str(b['date']).compareTo(str(a['date'])));
  return l.isEmpty ? null : n0(maps(l[0]['items']).firstWhere((i) => eqId(i['pid'], pid))['rate']);
}

double? lastBuy(M db, dynamic pid) {
  final l =
      purchasesOf(db)
          .where((p) => eqId(p['pid'], pid) && !truthy(p['adj']) && !truthy(p['pend']) && n0(p['qty']) > 0)
          .toList()
        ..sort((a, b) => str(b['date']).compareTo(str(a['date'])));
  return l.isEmpty ? null : r2(n0(l[0]['amt']) / n0(l[0]['qty']));
}

List<M> ledgerVs(M db, String a, [String? bill]) {
  final out = <M>[];
  final seen = <String, M>{};
  for (final v in vouchersOf(db).where(
    (v) => (v['dr'] == a || v['cr'] == a) && v['dr'] != v['cr'] && (bill == null || bill.isEmpty || v['bill'] == bill),
  )) {
    final isP =
        a.startsWith('P:') &&
        (v['type'] == 'Sale' || v['type'] == 'Sale Return' || v['type'] == 'Purchase') &&
        truthy(v['ref']);
    final k = isP
        // round 28: the bill is part of the key for sales too – the cash part (STP) of a split tax challan stays its own Cash line
        ? '${v['type']}|${v['ref']}|${v['dr'] == a ? 'D' : 'C'}|${str(v['bill'])}${v['cat'] == CASH_FOR_PARTY ? '|cfp' : ''}'
        : null;
    // round 50: a split general entry is one line for its main party (the same rule as the server's engine.ledgerVs)
    final g = k == null && a.startsWith('P:') && v['cr'] == a && truthy(v['ref']) && isGE(v) ? 'GE|${v['ref']}|${str(v['bill'])}' : null;
    if (g != null && seen[g] != null) {
      seen[g]!['amt'] = r2(n0(seen[g]!['amt']) + n0(v['amt']));
      (seen[g]!['split'] as List).add({'dr': v['dr'], 'cat': v['cat'], 'amt': v['amt']});
      continue;
    }
    if (g != null) {
      final x = {...v, 'split': <M>[{'dr': v['dr'], 'cat': v['cat'], 'amt': v['amt']}]};
      out.add(x);
      seen[g] = x;
      continue;
    }
    // round 60: a To party of an entry with several From parties (or whose amount came from two of them) is one line too
    final gd = k == null && a.startsWith('P:') && v['dr'] == a && truthy(v['ref']) && isGE(v) ? 'GED|${v['ref']}|${str(v['bill'])}' : null;
    if (gd != null && seen[gd] != null) {
      final y = seen[gd]!;
      y['amt'] = r2(n0(y['amt']) + n0(v['amt']));
      final fs = y['froms'] as List<M>;
      // round 68: a From expense (Cr Expense) is kept apart per category
      final fc = v['cr'] == 'Expense' || v['cr'] == 'Income' ? str(v['cat']) : ''; // round 69: Income too
      final f = fs.where((z) => z['cr'] == v['cr'] && str(z['cat']) == fc).firstOrNull;
      if (f != null) {
        f['amt'] = r2(n0(f['amt']) + n0(v['amt']));
      } else {
        fs.add({'cr': v['cr'], 'amt': v['amt'], if (fc.isNotEmpty) 'cat': fc});
      }
      continue;
    }
    if (gd != null) {
      final x = {...v, 'froms': <M>[{'cr': v['cr'], 'amt': v['amt'], if ((v['cr'] == 'Expense' || v['cr'] == 'Income') && str(v['cat']).isNotEmpty) 'cat': v['cat']}]};
      out.add(x);
      seen[gd] = x;
      continue;
    }
    if (k != null && seen[k] != null) {
      seen[k]!['amt'] = r2(n0(seen[k]!['amt']) + n0(v['amt']));
      final c = v['dr'] == a ? 'cr' : 'dr';
      if (RegExp(r'^(Purchase|Sales)').hasMatch(str(v[c]))) seen[k]![c] = v[c];
      continue;
    }
    final x = {...v};
    out.add(x);
    if (k != null) seen[k] = x;
  }
  return out;
}

// ───────────────────────── purchase invoices ─────────────────────────
double partyAdvance(M db, dynamic partyId, [String? bill]) {
  if (!truthy(partyId)) return 0;
  final p = partyById(db, partyId);
  if (p == null) return 0;
  if (p['type'] == 'Supplier') {
    return math.max(0, r2(bal(db, 'P:${str(partyId)}', bill)));
  }
  return advance(db, partyId, bill);
}

M partyAdvanceBreakdown(M db, dynamic partyId) {
  if (!truthy(partyId)) return {'gst': 0.0, 'cash': 0.0, 'total': 0.0, 'text': ''};
  final gst = partyAdvance(db, partyId, 'GST'), cash = partyAdvance(db, partyId, 'CASH');
  final t = r2(gst + cash);
  final tot = t != 0 ? t : partyAdvance(db, partyId);
  var text = '';
  if (gst > 0.005 && cash > 0.005) {
    text = 'GST: ${money(gst)}, STP: ${money(cash)}';
  } else if (gst > 0.005) {
    text = 'GST: ${money(gst)}';
  } else if (cash > 0.005) {
    text = 'STP: ${money(cash)}';
  }
  return {'gst': gst, 'cash': cash, 'total': tot, 'text': text};
}

String cashLimitNote(M db, dynamic party, String date, dynamic amt, String kind) {
  final pa = 'P:${str(party)}';
  double day(List<M> vs) => vs
      .where(
        (v) =>
            v['date'] == date &&
            (kind == 'pay' ? v['dr'] == pa && v['cr'] == 'Cash' : v['cr'] == pa && v['dr'] == 'Cash'),
      )
      .fold(0.0, (s, v) => s + n0(v['amt']));
  final tot = r2(day(vouchersOf(db)) + n0(amt));
  if (kind == 'pay' && tot > 10000) {
    return 'Reminder: cash paid to this party on $date is ${money(tot)}. Above ₹10,000 a day, sec 40A(3) of the Income-tax Act does not allow it as an expense. Pay by bank where you can.';
  }
  if (kind == 'rec' && tot >= 200000) {
    return 'Reminder: cash received from this party on $date is ${money(tot)}. Sec 269ST does not allow ₹2,00,000 or more in cash from one person in a day (penalty equal to the amount).';
  }
  return '';
}

double availToPay(M db, String mode) {
  final b0 = r2(bal(db, mode));
  final b = banks(db).where((x) => x['id'] == mode).firstOrNull;
  return b != null && b['kind'] == 'OD' && n0(b['odLimit']) > 0 ? r2(b0 + n0(b['odLimit'])) : b0;
}

/// the bank accounts that can pay [amt] (balance, plus the OD limit). Round 87: an OD (overdraft) account is always
/// in the list, whatever the amount; [keep] (the account an entry being edited already uses) stays too.
List<M> banksThatCanPay(M db, dynamic amt, [dynamic keep]) =>
    banks(db)
        .where((b) => b['id'] == keep || str(b['kind']) == 'OD' || availToPay(db, str(b['id'])) >= math.max(0.01, r2(n0(amt))) - 0.005)
        .toList();
String checkPayBalance(M db, String? mode, dynamic amt) {
  final needed = r2(n0(amt));
  if (needed <= 0.005) return '';
  if (mode == 'Cash') {
    final cashBal = r2(bal(db, 'Cash'));
    if (cashBal < needed - 0.005)
      return 'Insufficient STP balance! Available: ${money(cashBal)}, Required: ${money(needed)}';
  } else if (mode != null && mode.isNotEmpty && mode != 'Credit' && !mode.startsWith('Advance') && mode != 'Cheque') {
    final b = banks(db).where((x) => x['id'] == mode).firstOrNull;
    final bankBal = r2(bal(db, mode));
    final bankName = acc(db, mode);
    if (b != null && b['kind'] == 'OD') {
      final lim = r2(n0(b['odLimit']));
      if (lim > 0 && bankBal + lim < needed - 0.005) {
        return '$bankName has only ${money(r2(bankBal + lim))} available (balance ${money(bankBal)} + OD limit ${money(lim)}). Required: ${money(needed)}';
      }
      return '';
    }
    if (bankBal < needed - 0.005)
      return 'Insufficient balance in $bankName! Available: ${money(bankBal)}, Required: ${money(needed)}';
  }
  return '';
}

List<M> splitAdvanceUsage(M db, dynamic partyId, dynamic amt, [String preferredBill = 'GST']) {
  final needed = r2(n0(amt));
  if (needed <= 0.005) return [];
  final gstAdv = partyAdvance(db, partyId, 'GST'), cashAdv = partyAdvance(db, partyId, 'CASH');
  final isGstPref = preferredBill == 'GST';
  double takePref, takeOther;
  if (isGstPref) {
    takePref = math.min(gstAdv, needed);
    takeOther = math.min(cashAdv, r2(needed - takePref));
  } else {
    takePref = math.min(cashAdv, needed);
    takeOther = math.min(gstAdv, r2(needed - takePref));
  }
  final result = <M>[];
  if (isGstPref) {
    if (takePref > 0.005) result.add({'bill': 'GST', 'amt': takePref});
    if (takeOther > 0.005) result.add({'bill': 'CASH', 'amt': takeOther});
  } else {
    if (takePref > 0.005) result.add({'bill': 'CASH', 'amt': takePref});
    if (takeOther > 0.005) result.add({'bill': 'GST', 'amt': takeOther});
  }
  if (result.isEmpty && needed > 0.005) result.add({'bill': preferredBill, 'amt': needed});
  return result;
}

double lineTax(M l) => r2(n0(l['amt']) * n0(l['gst']) / 100);

/// round 53: the GST on a purchase's freight amount (GST bill only)
double purchaseDlvTax(M v) => r2(math.max(0, n0(v['dlv'])) * n0(v['dlvGst']) / 100);

List<M> purchaseInvoices(M db) => List.of(memoDb(db, 'pi', () => _purchaseInvoices(db))); // round 101: once per book

List<M> _purchaseInvoices(M db) {
  final m = <String, M>{};
  final ps = purchasesOf(db);
  for (var i = 0; i < ps.length; i++) {
    final p = ps[i];
    if (truthy(p['adj'])) continue;
    final key = truthy(p['inv']) ? str(p['inv']) : 'L${str(p['id'])}';
    m.putIfAbsent(
      key,
      () => {
        'key': key,
        'no': truthy(p['invNo']) ? str(p['invNo']) : 'PUR-${pad(i + 1, 4)}',
        'date': p['date'],
        'sup': truthy(p['sup']) ? str(p['sup']) : '',
        'billNo': str(p['billNo']),
        'mode': str(p['mode']),
        'paid': p['paidNow'],
        'bill': truthy(p['bill']) ? str(p['bill']) : 'CASH',
        'inter': truthy(p['inter']),
        'inc': truthy(p['inc']), // round 50: rates typed incl. GST
        'stp': n0(p['stp']), // round 52: the cash part set when the purchase was approved (rest is the GST bill)
        'round': n0(p['round']),
        // round 53: Freight amount (before GST) and the GST % on it (the highest GST % of the products, GST bill only)
        'dlv': math.max(0, n0(p['dlv'])).toDouble(),
        'dlvGst': truthy(p['bill']) && str(p['bill']) == 'GST' ? n0(p['dlvGst']) : 0.0,
        // round 55: Claim discount (as on a challan) – a ₹ amount or a % off the products; the lines are saved after it
        'disc': n0(p['disc']),
        'discPct': n0(p['discPct']),
        'frt': n0(p['frt']), // round 159: the Freight amount (its part of dlv; the rest is Other expenses)
        'claim': truthy(p['claim']), // round 159: Claim (added) instead of Discount
        'bilty': truthy(p['bilty']), // round 159: a Bilty photo is saved
        'part': n0(p['part']),
        'partMode': truthy(p['partMode']) ? str(p['partMode']) : 'Cash',
        'part2': n0(p['part2']),
        'partMode2': truthy(p['partMode2']) ? str(p['partMode2']) : 'Cash',
        'advAmt': n0(p['advAmt']),
        'advAmt2': n0(p['advAmt2']),
        'pays': p['pays'] is List ? p['pays'] : null,
        'pend': truthy(p['pend']),
        'rej': truthy(p['rej']),
        'okBy': str(p['okBy']),
        'src': str(p['src']),
        'by': str(p['by']),
        'nar': str(p['nar']), // round 16
        'lines': <M>[],
      },
    );
    (m[key]!['lines'] as List<M>).add(p);
  }
  final vs = vouchersOf(db);
  return m.values.map((v) {
    final lines = v['lines'] as List<M>;
    // round 53: the freight is part of the taxable value, with GST on it on a GST bill (as on a challan)
    final dlv = n0(v['dlv']), dlvTax = purchaseDlvTax(v);
    final taxable = r2(sum(lines, (l) => n0(l['amt'])) + dlv),
        tax = r2(sum(lines, (l) => n0(l['tax'])) + dlvTax),
        tot = r2(taxable + tax + n0(v['round']));
    final mode = str(v['mode']);
    final isAdv = mode.startsWith('Advance');
    final isAdv2 = isAdv && str(v['partMode']).startsWith('Advance');
    final advUsed = isAdv
        ? (n0(v['advAmt']) != 0
              ? n0(v['advAmt'])
              : (v['partMode'] == 'Credit' ? r2(math.max(0, tot - n0(v['part']))) : tot))
        : 0.0;
    final adv2Used = isAdv2 ? (n0(v['advAmt2']) != 0 ? n0(v['advAmt2']) : n0(v['part'])) : 0.0;
    final paymentsSum = r2(
      sum(
        // round 55: with a cash for party amount on a GST bill, only the GST bill's payments count for the bill
        vs.where((x) => x['type'] == 'Payment' && x['ref'] == v['no'] && x['dr'] == 'P:${v['sup']}' && (n0(v['stp']) > 0 && v['bill'] == 'GST' ? x['bill'] == 'GST' : true)),
        (x) => n0(x['amt']),
      ),
    );
    final pays = maps(v['pays']);
    final advMulti = mode == 'Multi' && v['pays'] != null
        ? r2(math.min(tot, sum(pays.where((x) => str(x['m']).startsWith('Advance')), (x) => n0(x['amt']))))
        : 0.0;
    double? paid;
    if (truthy(v['pend'])) {
      paid = 0;
    } else if (mode == 'Multi') {
      paid = r2(advMulti + paymentsSum);
    } else if (mode == 'Credit' || mode == 'Split') {
      paid = paymentsSum;
    } else if (isAdv) {
      paid = r2(
        advUsed +
            adv2Used +
            (v['partMode'] == 'Credit' || (isAdv2 && v['partMode2'] == 'Credit')
                ? paymentsSum
                : (isAdv2 ? n0(v['part2']) : r2(tot - advUsed))),
      );
    } else {
      paid = v['paid'] != null ? n0(v['paid']) : tot;
    }
    return <String, dynamic>{
      ...v,
      'taxable': taxable,
      'tax': tax,
      'total': tot,
      'paid': paid,
      'bal': r2(math.max(0, tot - paid)),
    };
  }).toList();
}

List<double> _purchaseRound(M db) =>
    purchaseInvoices(db).where((v) => !truthy(v['pend']) && n0(v['round']) != 0).map((v) => n0(v['round'])).toList();

void Function(String cr, dynamic amt, String nar, String bill) _purchaseBillPoster(M d, M v) {
  var taxLeft = r2(n0(v['tax'])), left = r2(n0(v['total']));
  return (cr, amt0, nar, bill) {
    var amt = r2(math.min(n0(amt0), left));
    if (amt <= 0.005) return;
    var t = amt >= left - 0.005 ? taxLeft : r2(n0(v['total']) != 0 ? n0(v['tax']) * amt / n0(v['total']) : 0);
    t = r2(math.max(0, math.min(math.min(t, taxLeft), amt)));
    taxLeft = r2(taxLeft - t);
    left = r2(left - amt);
    void push(String dr, double a) {
      if (a.abs() > 0.005)
        (d['vouchers'] as List).add({...V('Purchase', dr, cr, r2(a), nar, str(v['no']), bill), 'date': v['date']});
    }

    push('Purchase', amt - t);
    if (t > 0.005) {
      if (truthy(v['inter'])) {
        push('Input IGST', t);
      } else {
        final h = r2(t / 2);
        push('Input CGST', h);
        push('Input SGST', t - h);
      }
    }
  };
}

void _postPurchasePay(M d, M v, String? mode, dynamic amt0, String nar) {
  final amt = r2(n0(amt0));
  if (!truthy(v['sup']) ||
      amt <= 0.005 ||
      mode == null ||
      mode.isEmpty ||
      mode == 'Credit' ||
      mode.startsWith('Advance'))
    return;
  final parts = invPayParts(d, v, amt);
  for (final (bl, a) in parts) {
    (d['vouchers'] as List).add({
      ...V('Payment', 'P:${v['sup']}', mode, a, nar + (parts.length > 1 ? ' · ${bl == 'GST' ? 'GST' : 'cash'} part' : ''), str(v['no']), bl),
      'date': v['date'],
      'against': 'INV',
      'vno': nextNo(vouchersOf(d).where((x) => x['type'] == 'Payment').toList(), 'PAY-', 'vno'),
    });
  }
}

/// round 52/55: a payment against a GST purchase that has a "cash for party" amount goes to the GST bill's due first,
/// and anything above it to the party's Cash account (the cash amount)
List<(String, double)> invPayParts(M db, M pi, double amt, [List<M> more = const []]) {
  final cp = purchaseCashPart(pi), bill = str(pi['bill']);
  if (!(cp > 0) || bill != 'GST') return [(bill, amt)];
  final sup = 'P:${pi['sup']}';
  double paid(String b) => r2(sum([...vouchersOf(db), ...more].where((v) => v['type'] == 'Payment' && str(v['ref']) == str(pi['no']) && v['dr'] == sup && str(v['bill']) == b), (v) => n0(v['amt'])));
  final gDue = r2(math.max(0, n0(pi['total']) - paid('GST')));
  final g = r2(math.min(amt, gDue)), c = r2(amt - g);
  return [if (g > 0.005) ('GST', g), if (c > 0.005) ('CASH', c)];
}

void postPurchase(M d, String key) {
  final v = purchaseInvoices(d).where((x) => x['key'] == key).firstOrNull;
  if (v == null || truthy(v['pend'])) return;
  _postCashForParty(d, v); // round 55
  final mode = str(v['mode']);
  final isAdv = mode.startsWith('Advance');
  final isCred = mode == 'Credit', isSplit = mode == 'Split';
  final b = str(v['bill']),
      bn = truthy(v['billNo']) ? ' · supplier bill ${v['billNo']}' : '',
      nar = 'Purchase invoice$bn';
  final book = _purchaseBillPoster(d, v);
  final sup = str(v['sup']);
  final tot = n0(v['total']);

  if (mode == 'Multi' && v['pays'] is List) {
    final rows = maps(v['pays'])
        .map((x) => {'m': str(x['m']), 'amt': r2(n0(x['amt']))})
        .where((x) => (x['m'] as String).isNotEmpty && (x['amt'] as double) > 0.005)
        .toList();
    if (sup.isEmpty) {
      var left = tot;
      for (final x in rows.where((x) => !(x['m'] as String).startsWith('Advance'))) {
        final a = r2(math.min(left, x['amt'] as double));
        book(x['m'] as String, a, nar, b);
        left = r2(left - a);
      }
      if (left > 0.005) book('Cash', left, nar, b);
      return;
    }
    var rem = tot;
    for (final x in rows.where((x) => (x['m'] as String).startsWith('Advance'))) {
      final pool = x['m'] == 'Advance_CASH' ? 'CASH' : 'GST', used = r2(math.min(rem, x['amt'] as double));
      book('P:$sup', used, 'Purchase invoice · advance ($pool)$bn', pool);
      rem = r2(rem - used);
    }
    book('P:$sup', rem, nar, b);
    for (final x in rows.where((x) => !(x['m'] as String).startsWith('Advance'))) {
      _postPurchasePay(
        d,
        v,
        x['m'] as String,
        x['amt'],
        'Payment against purchase invoice$bn (${x['m'] == 'Cash'
            ? 'cash'
            : x['m'] == 'Cheque'
            ? 'cheque'
            : 'bank'})',
      );
    }
    return;
  }

  if (isAdv && sup.isNotEmpty) {
    final advPool = mode == 'Advance_CASH' ? 'CASH' : (mode == 'Advance_GST' ? 'GST' : b);
    final advUsed = r2(math.min(tot, n0(v['advAmt']) != 0 ? n0(v['advAmt']) : partyAdvance(d, sup, advPool)));
    book('P:$sup', advUsed, 'Purchase invoice · advance ($advPool)$bn', advPool);
    var rem = r2(math.max(0, tot - advUsed));
    final partMode = str(v['partMode']);
    if (rem > 0.005 && partMode.startsWith('Advance')) {
      final adv2Pool = partMode == 'Advance_CASH' ? 'CASH' : 'GST';
      final adv2Used = r2(
        math.min(
          rem,
          n0(v['advAmt2']) != 0
              ? n0(v['advAmt2'])
              : (n0(v['part']) != 0 ? n0(v['part']) : partyAdvance(d, sup, adv2Pool)),
        ),
      );
      book('P:$sup', adv2Used, 'Purchase invoice · advance ($adv2Pool)$bn', adv2Pool);
      rem = r2(math.max(0, rem - adv2Used));
      book('P:$sup', rem, 'Purchase invoice (balance)$bn', b);
      if (v['partMode2'] != 'Credit')
        _postPurchasePay(
          d,
          v,
          truthy(v['partMode2']) ? str(v['partMode2']) : 'Cash',
          rem,
          'Part payment (balance after advances) · ${v['no']}',
        );
    } else if (rem > 0.005) {
      book('P:$sup', rem, 'Purchase invoice (balance)$bn', b);
      if (partMode != 'Credit')
        _postPurchasePay(
          d,
          v,
          partMode.isNotEmpty ? partMode : 'Cash',
          rem,
          'Part payment (balance after advance) · ${v['no']}',
        );
    }
    return;
  }

  if (sup.isEmpty) {
    book(isSplit || isCred ? 'Cash' : (mode.isNotEmpty ? mode : 'Cash'), tot, nar, b);
    return;
  }
  book('P:$sup', tot, nar, b);
  if (isSplit) {
    _postPurchasePay(
      d,
      v,
      truthy(v['partMode']) ? str(v['partMode']) : 'Cash',
      v['part'],
      'STP payment against purchase invoice$bn',
    );
    _postPurchasePay(d, v, str(v['partMode2']), v['part2'], 'Bank payment against purchase invoice$bn');
  } else if (isCred) {
    _postPurchasePay(d, v, truthy(v['partMode']) ? str(v['partMode']) : 'Cash', v['part'], 'Part payment · ${v['no']}');
  } else {
    _postPurchasePay(
      d,
      v,
      mode.isNotEmpty ? mode : 'Cash',
      tot,
      'Payment against purchase invoice${truthy(v['billNo']) ? ' (Bill ${v['billNo']})' : ''}',
    );
  }
}

/// round 55: "Cash for party" of a purchase (saved as stp) – an amount added to the supplier's Cash balance when the
/// purchase is approved. It is NOT part of the purchase bill: the bill total, the products and the print are unchanged.
double purchaseCashPart(M v) => truthy(v['sup']) ? r2(math.max(0, n0(v['stp']))) : 0;

/// round 55: the "cash for party" entry – Dr Purchase, Cr the supplier on the Cash account, its own ledger line
const CASH_FOR_PARTY = 'cash-for-party';
void _postCashForParty(M d, M v) {
  final cp = purchaseCashPart(v);
  if (!(cp > 0.005)) return;
  (d['vouchers'] as List).add({
    ...V('Purchase', 'Purchase', 'P:${v['sup']}', cp, 'STP for party · purchase ${v['no']}', str(v['no']), 'CASH'),
    'date': v['date'],
    'cat': CASH_FOR_PARTY,
  });
}

/// round 52/55: [stp] – the cash for party amount (the admin can change it when approving)
void acceptPurchase(M d, String key, String by, {double? stp}) {
  for (final p in purchasesOf(d)) {
    if ((truthy(p['inv']) ? str(p['inv']) : 'L${p['id']}') == key) {
      p.remove('pend');
      p['okBy'] = by;
      if (stp != null) p['stp'] = r2(math.max(0, stp));
    }
  }
  postPurchase(d, key);
}

String nextNo(List<M> list, String prefix, [String key = 'no']) {
  final nums = list
      .where((x) => str(x[key]).startsWith(prefix))
      .map((x) => parseIntJs(str(x[key]).substring(prefix.length)));
  final n = math.max(nums.fold<int>(0, (a, b) => math.max(a, b)), noFloor[prefix] ?? 0);
  return prefix + (n + 1).toString().padLeft(4, '0');
}

String fy(String d) {
  final y = int.parse(d.substring(0, 4)), s = int.parse(d.substring(5, 7)) >= 4 ? y : y - 1;
  return '$s-${(s + 1).toString().substring(2)}';
}

String billPrefix(String b, [String? d]) => '${b == 'GST' ? 'GST-' : 'CASH-'}${fy(d ?? today())}-';

/// round 14: a Sale without challan has its own numbers (SALE-GST-… / SALE-CASH-…), so no challan number is used
String salePrefix(String b, [String? d]) => 'SALE-${billPrefix(b, d)}';
const CH_TABS = [
  ['pending', 'Pending approval'],
  ['approved', 'Approved'],
];
bool inTab(M c, String t) => t == 'pending' ? c['status'] == 'Pending' : live(c);

M fin(M db) {
  final cl = challansOf(db).where(live).toList();
  final g = cl.where((c) => billOf(c) == 'GST'), k = cl.where((c) => billOf(c) != 'GST');
  final salesGst = sum(g, (c) => calc(c).taxable),
      salesCash = sum(k, (c) => calc(c).taxable),
      tax = sum(cl, (c) => calc(c).tax);
  final purchase = r2(
    sum(purchasesOf(db).where((p) => !truthy(p['pend'])), (p) => n0(p['amt'])) + sum(_purchaseRound(db), (x) => x),
  );
  final stock = sum(productsOf(db), (p) => stockQty(db, p['id']) * avg(db, p['id']));
  final E = _headTotals(db, 'Expense'), I = _headTotals(db, 'Income');
  final exp = E['D']! + E['I']!, income = I['D']! + I['I']!;
  final sales = salesGst + salesCash;
  return {
    'salesGst': salesGst,
    'salesCash': salesCash,
    'sales': sales,
    'tax': tax,
    'purchase': purchase,
    'stock': stock,
    'exp': exp,
    'expD': E['D'],
    'expI': E['I'],
    'income': income,
    'incD': I['D'],
    'incI': I['I'],
    'profit': sales + stock - purchase - exp + income,
  };
}

M billSummary(M db, String bill) {
  final cl = challansOf(db).where((c) => live(c) && billOf(c) == bill).toList();
  return {
    'count': cl.length,
    'taxable': sum(cl, (c) => calc(c).taxable),
    'tax': sum(cl, (c) => calc(c).tax),
    'billed': sum(cl, total),
    'paid': sum(cl, (c) => n0(c['paid'])),
    'due': sum(cl, due),
    'gross': sum(cl, (c) => sum(maps(c['items']), (i) => n0(i['qty']) * (n0(i['rate']) * (1 - discF(c)) - avg(db, i['pid'])))),
  };
}

// ───────────────────────── amount in words (Indian system) ─────────────────────────
const _ONES = [
  '',
  'One',
  'Two',
  'Three',
  'Four',
  'Five',
  'Six',
  'Seven',
  'Eight',
  'Nine',
  'Ten',
  'Eleven',
  'Twelve',
  'Thirteen',
  'Fourteen',
  'Fifteen',
  'Sixteen',
  'Seventeen',
  'Eighteen',
  'Nineteen',
];
const _TENS = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'];
String _twoW(int n) => n < 20 ? _ONES[n] : _TENS[n ~/ 10] + (n % 10 != 0 ? ' ${_ONES[n % 10]}' : '');
String _threeW(int n) => (n >= 100 ? '${_ONES[n ~/ 100]} Hundred${n % 100 != 0 ? ' ' : ''}' : '') + _twoW(n % 100);
String inWords(num amt) {
  final r = (amt.abs() * 100).round();
  var n = r ~/ 100;
  final p = r % 100;
  if (r == 0) return 'Zero Rupees Only';
  final out = <String>[];
  for (final e in [
    [10000000, 'Crore'],
    [100000, 'Lakh'],
    [1000, 'Thousand'],
  ]) {
    final q = n ~/ (e[0] as int);
    if (q != 0) {
      out.add('${_threeW(q)} ${e[1]}');
      n %= e[0] as int;
    }
  }
  if (n != 0) out.add(_threeW(n));
  return 'Rupees ${out.isEmpty ? 'Zero' : out.join(' ')}${p != 0 ? ' and ${_twoW(p)} Paise' : ''} Only';
}

String nextPartyCode(List<M> parties, [String type = 'Customer']) {
  final prefix = type == 'Supplier' ? 'CRE-' : 'DEB-';
  final nums = parties
      .where(
        (p) =>
            (type == 'Supplier' ? p['type'] == 'Supplier' : p['type'] != 'Supplier') &&
            str(p['code']).toUpperCase().startsWith(prefix),
      )
      .map((p) => parseIntJs(str(p['code']).substring(prefix.length)));
  return prefix + (nums.fold<int>(0, math.max) + 1).toString().padLeft(3, '0');
}

String nextProductCode(List<M> products) {
  const prefix = 'PROD-';
  final nums = products
      .where((p) => str(p['code']).toUpperCase().startsWith(prefix))
      .map((p) => parseIntJs(str(p['code']).substring(prefix.length)));
  return prefix + (nums.fold<int>(0, math.max) + 1).toString().padLeft(3, '0');
}

String nextCategoryCode(List<M> cats, [dynamic parentId]) {
  final prefix = truthy(parentId) ? 'SUBCAT-' : 'CAT-';
  final nums = cats
      .where(
        (c) =>
            (truthy(parentId) ? truthy(c['parent'] ?? c['parentId']) : !truthy(c['parent'] ?? c['parentId'])) &&
            str(c['code']).toUpperCase().startsWith(prefix),
      )
      .map((c) => parseIntJs(str(c['code']).substring(prefix.length)));
  return prefix + (nums.fold<int>(0, math.max) + 1).toString().padLeft(3, '0');
}

/// round 10: lists keep every loaded page under each other (scroll paging), so the row index is already the S No.
/// Round 65: the desktop app shows one page at a time (page numbers), so S No goes on from the pages before.
String sno(int i, [int page = 1, int pageSize = 10]) => (snoOffset(page, pageSize) + i + 1).toString().padLeft(2, '0');
/// set by the UI layer: rows before [page] when lists are paged by number (0 when every page is kept under the other)
int Function(int page, int pageSize) snoOffset = (_, _) => 0;

// ───────────────────────── date ranges, scoping, expenses, P&L ─────────────────────────
String addDays(String d, int n) {
  final x = DateTime.utc(
    int.parse(d.substring(0, 4)),
    int.parse(d.substring(5, 7)),
    int.parse(d.substring(8, 10)),
  ).add(Duration(days: n));
  return '${x.year}-${_two(x.month)}-${_two(x.day)}';
}

bool inR(dynamic d, String? from, String? to) {
  final s = str(d);
  return (from == null || from.isEmpty || s.compareTo(from) >= 0) && (to == null || to.isEmpty || s.compareTo(to) <= 0);
}

const PRESETS = [
  ['today', 'Today'],
  ['month', 'This month'],
  ['last', 'Last month'],
  ['fy', 'This FY'],
  ['all', 'All time'],
];
List<String> range(String k) {
  final t = today(), y = int.parse(t.substring(0, 4)), m = int.parse(t.substring(5, 7));
  String ms(int yy, int mm) => '$yy-${_two(mm)}-01';
  if (k == 'today') return [t, t];
  if (k == 'month') return [ms(y, m), t];
  if (k == 'last') return [ms(m == 1 ? y - 1 : y, m == 1 ? 12 : m - 1), addDays(ms(y, m), -1)];
  if (k == 'fy') return ['${m >= 4 ? y : y - 1}-04-01', t];
  return ['', ''];
}

M scope(M db, String from, String to, [String? party]) => {
  ...db,
  'challans': challansOf(db)
      .where((c) => inR(c['date'], from, to) && (party == null || party.isEmpty || eqId(c['party'], party)))
      .toList(),
  'purchases': purchasesOf(db).where((p) => inR(p['date'], from, to)).toList(),
  'vouchers': vouchersOf(db)
      .where(
        (v) =>
            inR(v['date'], from, to) &&
            (party == null || party.isEmpty || v['dr'] == 'P:$party' || v['cr'] == 'P:$party'),
      )
      .toList(),
};

const EXP_CATS = [
  'Rent',
  'Salary & Wages',
  'Transport & Freight',
  'Loading & Unloading',
  'Electricity',
  'Telephone & Internet',
  'Repairs & Maintenance',
  'Office & Stationery',
  'Tea & Refreshments',
  'Fuel',
  'Insurance',
  'Bank Charges',
  'Marketing',
  'Other',
];
List<String> expCats(M db) => co(db)['expCats'] is List ? asList(co(db)['expCats']).map(str).toList() : EXP_CATS;
const DIRECT_EXP = ['Transport & Freight', 'Loading & Unloading'];
const INC_CATS = ['Freight charged', 'Commission received', 'Discount received', 'Interest received', 'Other income'];
List<String> incCats(M db) => co(db)['incCats'] is List ? asList(co(db)['incCats']).map(str).toList() : INC_CATS;
bool isDirect(M db, String kind, String cat) =>
    (kind == 'Income'
            ? (co(db)['incDirect'] is List ? asList(co(db)['incDirect']).map(str).toList() : ['Freight charged'])
            : (co(db)['expDirect'] is List ? asList(co(db)['expDirect']).map(str).toList() : DIRECT_EXP))
        .contains(cat);
Map<String, double> _headTotals(M db, String a) {
  double d = 0, i = 0;
  for (final v in vouchersOf(db)) {
    final sg =
        (v['dr'] == a
            ? 1
            : v['cr'] == a
            ? -1
            : 0) *
        (a == 'Income' ? -1 : 1);
    if (sg != 0) {
      if (isDirect(db, a, catOf(v))) {
        d += sg * n0(v['amt']);
      } else {
        i += sg * n0(v['amt']);
      }
    }
  }
  return {'D': r2(d), 'I': r2(i)};
}

String catOf(M v) =>
    truthy(v['cat']) ? str(v['cat']) : (v['nar'] == 'Stock written off' ? 'Stock write-off' : 'Uncategorised');
List<List<dynamic>> expByCat(M db, [String a = 'Expense']) {
  final o = <String, List<dynamic>>{};
  for (final v in vouchersOf(db)) {
    final sg =
        (v['dr'] == a
            ? 1
            : v['cr'] == a
            ? -1
            : 0) *
        (a == 'Income' ? -1 : 1);
    if (sg != 0) {
      final k = catOf(v);
      o[k] ??= [k, 0.0, 0];
      o[k]![1] = (o[k]![1] as double) + sg * n0(v['amt']);
      o[k]![2] = (o[k]![2] as int) + 1;
    }
  }
  final l = o.values.map((r) => [r[0], r2(r[1] as double), r[2]]).toList()
    ..sort((a, b) => (b[1] as double).compareTo(a[1] as double));
  return l;
}

M pnl(M db, String from, String to) {
  final f = fin(scope(db, from, to));
  final opening = from.isNotEmpty ? n0(fin(scope(db, '', addDays(from, -1)))['stock']) : 0.0;
  final closing = n0(fin(scope(db, '', to))['stock']);
  final gross = r2(n0(f['sales']) + closing - opening - n0(f['purchase']) - n0(f['expD']) + n0(f['incD']));
  return {
    ...f,
    'opening': opening,
    'closing': closing,
    'gross': gross,
    'profit': r2(gross - n0(f['expI']) + n0(f['incI'])),
  };
}

// ───────────────────────── live field validation ─────────────────────────
String vMobile(String? s) {
  s = s ?? '';
  if (s.isEmpty) return '';
  if (RegExp(r'\D').hasMatch(s)) return 'Only digits are allowed in mobile number';
  if (!RegExp(r'^[6-9]').hasMatch(s)) return 'Mobile number must start with 6, 7, 8 or 9';
  if (s.length < 10) return 'Enter 10 digits (${s.length}/10)';
  if (s.length > 10) return 'Mobile number must be exactly 10 digits';
  return '';
}

String vEmail(String? s) {
  s = (s ?? '').trim();
  if (s.isEmpty) return '';
  if (RegExp(r'\s').hasMatch(s)) return 'Email cannot contain spaces';
  final at = s.split('@');
  if (at.length < 2) return 'Email must contain @ (e.g. name@gmail.com)';
  if (at.length > 2) return 'Email can contain only one @';
  if (at[0].isEmpty) return 'Enter the part before @';
  if (!RegExp(r'^[^.]+(\.[^.]+)+$').hasMatch(at[1])) return 'Enter a valid domain after @ (e.g. gmail.com)';
  if (!RegExp(r'\.[a-z]{2,}$', caseSensitive: false).hasMatch(at[1])) return 'Domain must end like .com, .in, .co.in';
  return '';
}

final _gstParts = [
  [0, 2, RegExp(r'^\d$'), 'Characters 1-2 must be the state code digits (e.g. 22)'],
  [2, 7, RegExp(r'^[A-Z]$'), 'Characters 3-7 must be letters (from PAN)'],
  [7, 11, RegExp(r'^\d$'), 'Characters 8-11 must be digits (from PAN)'],
  [11, 12, RegExp(r'^[A-Z]$'), 'Character 12 must be a letter (from PAN)'],
  [12, 13, RegExp(r'^[1-9A-Z]$'), 'Character 13 must be 1-9 or a letter'],
  [13, 14, RegExp(r'^Z$'), 'Character 14 must be the letter Z'],
  [14, 15, RegExp(r'^[0-9A-Z]$'), 'Character 15 must be a digit or letter'],
];
/// round 106: a party with no GST number is URP (Unregistered Person)
/// round 169: only when its URP box is ticked – no GST number and no tick = the GST number is missing
bool partyUrp(M? p) => str(p?['gst']).trim().isEmpty && truthy(p?['urp']);

String vGst(String? s0) {
  final s = (s0 ?? '').toUpperCase();
  if (s.isEmpty) return '';
  if (s.length > 15) return 'GSTIN must be exactly 15 characters';
  for (final g in _gstParts) {
    for (var i = g[0] as int; i < math.min(g[1] as int, s.length); i++) {
      if (!(g[2] as RegExp).hasMatch(s[i])) return g[3] as String;
    }
  }
  if (s.length >= 2) {
    final st = int.tryParse(s.substring(0, 2)) ?? 0;
    if (!((st >= 1 && st <= 38) || st == 97 || st == 99)) return 'Invalid state code ${s.substring(0, 2)} (use 01-38)';
  }
  if (s.length < 15) return 'GSTIN must be 15 characters (${s.length}/15)';
  return '';
}

String vPhone(String? s) {
  s = s ?? '';
  if (s.isEmpty) return '';
  if (RegExp(r'[^0-9 +-]').hasMatch(s)) return 'Only digits, space, + and - are allowed';
  final n = s.replaceAll(RegExp(r'\D'), '').length;
  if (n < 8) return 'Phone number is too short ($n digits)';
  if (n > 13) return 'Phone number is too long';
  return '';
}

String vHsn(String? s) {
  s = s ?? '';
  if (s.isEmpty) return '';
  if (RegExp(r'\D').hasMatch(s)) return 'HSN code must contain digits only';
  if (![4, 6, 8].contains(s.length)) return 'HSN code must be 4, 6 or 8 digits (${s.length} entered)';
  return '';
}

String vAmt(dynamic s, {bool req = false, bool min0 = false}) {
  if (s == null || s == '') return req ? 'Amount is required' : '';
  final n = num0(s);
  if (n.isNaN) return 'Enter a number';
  if (n < 0) return 'Amount cannot be negative';
  if (!min0 && req && !(n > 0)) return 'Amount must be more than 0';
  return '';
}

// ───────────────────────── opening balances ─────────────────────────
String obDate(M? db) => truthy(firstSettings(db)?['obDate']) ? str(firstSettings(db)!['obDate']) : today();
M getOb(M db, String acct) {
  final t = _nk(acct);
  final v = vouchersOf(db).where((x) => _nk(x['ob']) == t).firstOrNull;
  return v != null ? {'amt': n0(v['amt']), 'side': _nk(v['dr']) == t ? 'Dr' : 'Cr'} : {'amt': 0.0, 'side': ''};
}

String _normAcct(String a) => RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(a.trim()) ? a.trim().toLowerCase() : a.trim();
String? addOb(M d, String acct, dynamic amt0, String side, [String? date]) {
  final amt = r2(n0(amt0));
  final a = _normAcct(acct);
  if (amt > 0) {
    final id = uid();
    (d['vouchers'] as List).insert(0, {
      ...V('Opening', side == 'Cr' ? 'Capital' : a, side == 'Cr' ? a : 'Capital', amt, 'Opening balance'),
      'id': id,
      'date': date ?? obDate(d),
      'ob': a,
    });
    return id;
  }
  return null;
}

void updateObEntry(M d, String voucherId, String acct, dynamic amt0, String side, [String? date]) {
  final amt = r2(n0(amt0));
  final a = _normAcct(acct);
  final list = d['vouchers'] as List;
  final idx = list.indexWhere((v) => (v as Map)['id'] == voucherId);
  if (idx == -1) return;
  if (amt > 0) {
    final old = list[idx] as M;
    list[idx] = {
      ...old,
      'date': date ?? (truthy(old['date']) ? old['date'] : obDate(d)),
      'dr': side == 'Cr' ? 'Capital' : a,
      'cr': side == 'Cr' ? a : 'Capital',
      'amt': amt,
      'ob': a,
    };
  } else {
    list.removeAt(idx);
  }
}

void removeObEntry(M d, String voucherId) => d['vouchers'] = vouchersOf(d).where((v) => v['id'] != voucherId).toList();
void setOb(M d, String acct, dynamic amt0, String side, [String? date]) {
  final existing = vouchersOf(d).where((v) => v['ob'] == acct).firstOrNull;
  d['vouchers'] = vouchersOf(d).where((v) => v['ob'] != acct).toList();
  final amt = r2(n0(amt0));
  if (amt > 0) {
    final id = existing != null ? existing['id'] : uid();
    (d['vouchers'] as List).insert(0, {
      ...V('Opening', side == 'Cr' ? 'Capital' : acct, side == 'Cr' ? acct : 'Capital', amt, 'Opening balance'),
      'id': id,
      'date': date ?? obDate(d),
      'ob': acct,
    });
  }
}

/// purchases and challans made after the opening (so a new target quantity replaces the stock instead of adding to it).
/// round 120: + the server's total of the rows not on the phone (db['_stkO']['tn'])
double txnNet(M db, dynamic id) => txnNetRows(db, id) + n0(asMap(asMap(db['_stkO'])['tn'])[str(id)]).toDouble();

double txnNetRows(M db, dynamic id) {
  // round 108: in GST mode the stock moved by STP entries comes as one hidden line (stpStk) – it is not opening stock
  // round 169: + the Stock Journal lines (sj) – a new target quantity keeps what a journal moved
  final buy = sum(purchasesOf(db).where((x) => eqId(x['pid'], id) && !truthy(x['ob']) && (!truthy(x['adj']) || truthy(x['stpStk']) || truthy(x['sj'])) && !truthy(x['pend'])), (x) => n0(x['qty']));
  final sold = sum(challansOf(db).where(live), (c) => sum(maps(c['items']).where((i) => eqId(i['pid'], id)), (i) => n0(i['qty'])));
  return buy - sold;
}

/// round 120: txnNetRows of every product the loaded rows touch
Map<String, double> txnNetIndex(M db) {
  final o = <String, double>{};
  for (final x in purchasesOf(db)) {
    if (!truthy(x['ob']) && (!truthy(x['adj']) || truthy(x['stpStk']) || truthy(x['sj'])) && !truthy(x['pend'])) o[str(x['pid'])] = (o[str(x['pid'])] ?? 0) + n0(x['qty']);
  }
  for (final c in challansOf(db).where(live)) {
    for (final i in maps(c['items'])) o[str(i['pid'])] = (o[str(i['pid'])] ?? 0) - n0(i['qty']);
  }
  return o;
}

M? getObStock(M db, dynamic pid) => purchasesOf(db).where((p) => truthy(p['ob']) && eqId(p['pid'], pid)).firstOrNull;
void setObStock(M d, dynamic pid, dynamic qty0, dynamic rate0, [String? date]) {
  d['purchases'] = purchasesOf(d).where((p) => !(truthy(p['ob']) && eqId(p['pid'], pid))).toList();
  d['vouchers'] = vouchersOf(d).where((v) => v['ob'] != 'S:${str(pid)}').toList();
  final qty = n0(qty0), rate = n0(rate0);
  final fd = date ?? obDate(d);
  if (qty != 0) {
    final amt = r2(qty * rate);
    (d['purchases'] as List).insert(0, {
      'id': uid(),
      'date': fd,
      'pid': pid,
      'qty': qty,
      'amt': amt,
      'adj': true,
      'ob': true,
      'rate': rate,
    });
    if (amt > 0)
      (d['vouchers'] as List).insert(0, {
        ...V('Opening', 'Purchase', 'Capital', amt, 'Opening stock', str(prod(d, pid)['name'])),
        'date': fd,
        'ob': 'S:${str(pid)}',
      });
  }
}

String _obKey(dynamic party, String bill) => 'P:${str(party)}#$bill';
M getPartyOb(M db, dynamic party, String bill) {
  final k = _obKey(party, bill);
  final v = _pidx(db).ob[k]; // round 27: from the one-pass index (was a full scan of every voucher per call)
  if (v == null) return {'amt': 0.0, 'side': '', 'bank': ''};
  final dr = v['dr'] == 'P:${str(party)}';
  return {'amt': n0(v['amt']), 'side': dr ? 'Dr' : 'Cr', 'bank': dr ? v['cr'] : v['dr']};
}

void setPartyOb(M d, dynamic party, String bill, dynamic amt0, String? side, [String? date, String? targetAccount]) {
  setOb(d, _obKey(party, bill), 0, '', date);
  final amt = r2(n0(amt0));
  final a = 'P:${str(party)}';
  final fd = date ?? obDate(d);
  final opp = targetAccount != null && targetAccount.isNotEmpty && targetAccount != 'Capital'
      ? targetAccount
      : 'Capital';
  if (amt > 0) {
    (d['vouchers'] as List).insert(0, {
      ...V(
        'Opening',
        side == 'Cr' ? opp : a,
        side == 'Cr' ? a : opp,
        amt,
        'Opening balance${opp != 'Capital' ? ' (${side == 'Cr' ? 'received in ' : 'paid from '}${acc(d, opp)})' : ''}',
        '',
        bill,
      ),
      'date': fd,
      'ob': _obKey(party, bill),
      if (opp != 'Capital') 'cat': 'ob-via',
    });
  }
}

/// round 5: what is really still payable to a supplier, per open purchase invoice and per opening balance. An invoice's own
/// balance only counts payments made against it; on-account payments, general entries and advances also reduce what is
/// owed, so the supplier's real payable in each account (GST / Cash) is spread over the newest invoices first, then the
/// opening balance (older items are cleared first, as everywhere else in the books).
M supplierDues(M db, String sup) {
  final inv = <String, double>{}, ob = <String, double>{};
  for (final b in BILL_KEYS) {
    var left = math.max(0.0, r2(-bal(db, 'P:$sup', b)));
    final open =
        purchaseInvoices(db)
            .where(
              (i) =>
                  !truthy(i['pend']) &&
                  eqId(i['sup'], sup) &&
                  str(i['bill']).ifEmpty('CASH') == b &&
                  n0(i['bal']) > 0.005,
            )
            .toList()
          ..sort((x, y) => str(y['date']).compareTo(str(x['date'])));
    for (final i in open) {
      final d = r2(math.min(n0(i['bal']), left));
      inv[str(i['no'])] = d;
      left = r2(left - d);
    }
    ob[b] = r2(math.min(obDue(db, sup, b), left));
  }
  return {'inv': inv, 'ob': ob};
}

double obDue(M db, dynamic party, [String? bill]) {
  if (bill == null) return r2(sum(BILL_KEYS, (b) => obDue(db, party, b)));
  final o = getPartyOb(db, party, bill), p = partyById(db, party) ?? {};
  if (p['type'] == 'Supplier') {
    return o['side'] == 'Cr'
        ? r2(
            n0(o['amt']) -
                sum(
                  vouchersOf(db).where(
                    (v) =>
                        v['type'] == 'Payment' &&
                        v['against'] == 'OB' &&
                        v['bill'] == bill &&
                        v['dr'] == 'P:${str(party)}',
                  ),
                  (v) => n0(v['amt']),
                ),
          )
        : 0;
  }
  return o['side'] == 'Dr' ? partyAlloc(db, party, bill).obDue : 0;
}

String tryOn(M db, String? Function(M) fn) => fn(deepCopy(db) as M) ?? '';

// ───────────────────────── challan report periods ─────────────────────────
const MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String fmtD(dynamic d0) {
  final d = str(d0);
  if (d.length < 10) return '';
  return '${int.parse(d.substring(8, 10))} ${MON[int.parse(d.substring(5, 7)) - 1]} ${d.substring(0, 4)}';
}

List<String> periodOf(String date, String k) {
  if (k == 'month')
    return [date.substring(0, 7), '${MON[int.parse(date.substring(5, 7)) - 1]} ${date.substring(0, 4)}'];
  if (k == 'week') {
    final dow =
        (DateTime.utc(
              int.parse(date.substring(0, 4)),
              int.parse(date.substring(5, 7)),
              int.parse(date.substring(8, 10)),
            ).weekday +
            6) %
        7;
    final s = addDays(date, -dow), e = addDays(s, 6);
    return [s, '${fmtD(s)} – ${fmtD(e)}'];
  }
  return [date, fmtD(date)];
}

/// "05 Nov 2026" (print layout)
String fmtDate(dynamic d0) {
  final d = str(d0);
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(d)) return d;
  return '${d.substring(8, 10)} ${MON[int.parse(d.substring(5, 7)) - 1]} ${d.substring(0, 4)}';
}

// ───────────────────────── round 21: payment due alerts ─────────────────────────
/// round 131: four steps, Debtors and Creditors alike (the server's engine.js has the same rules). The age is counted
/// from the oldest entry still unpaid: for a customer the oldest approved challan with money due (receipts clear the
/// oldest first), for a supplier the oldest bill / opening credit not yet covered by the payments (first in, first out).
/// Parties in the "Personal" category are left out of every step.
///   30 days or more   → orange
///   more than 40 days → red
///   more than 50 days → red, blinking
///   60 days or more   → account locked: no new challan (customer) / purchase (supplier) unless the admin makes it
const DUE_ORANGE_DAYS = 30, DUE_RED_DAYS = 40, DUE_BLINK_DAYS = 50, DUE_STOP_DAYS = 60;

String partyGroup(M? p) => str(p?['group']).ifEmpty(str(p?['area'])).trim();
/// round 136: every Personal category ("Personal", "Personal A/c", "Staff Personal" …), as on the server
// round 177: the same rule as the server (lib/engine.js) – also "Personel", "Persnal", "PersonalAc", पर्सनल, निजी
final _personalRx = RegExp(r'p\s*e\s*r\s*s\s*o?\s*n\s*n?\s*[ae]\s*l|पर्सनल|परसनल|पर्शनल|निजी', caseSensitive: false);
bool isPersonal(M? p) => _personalRx.hasMatch(partyGroup(p));

class _DueIdx {
  final Object? ch, vs;
  final int n, nv;
  final String day;
  final Map<String, String> m;
  _DueIdx(this.ch, this.n, this.vs, this.nv, this.day, this.m);
}

_DueIdx? _dueIdx;

/// party id → date of its oldest unpaid entry. Customers: the oldest approved challan / sale with money due (payments
/// clear the oldest first). Suppliers (round 131): the oldest purchase / opening credit not covered by what was paid
/// to them, first in first out. Worked out once per book version.
Map<String, String> oldestDueIndex(M db) {
  final ch = db['challans'], n = asList(ch).length, vs = db['vouchers'], nv = asList(vs).length, day = today();
  final x = _dueIdx;
  if (x != null && identical(x.ch, ch) && x.n == n && identical(x.vs, vs) && x.nv == nv && x.day == day) return x.m;
  final m = <String, String>{};
  for (final c in challansOf(db)) {
    if (!live(c) || truthy(c['ret']) || !(due(c) > 0.005)) continue;
    final k = str(c['party']).toLowerCase(), d = str(c['date']);
    if (k.isEmpty || d.length < 10) continue;
    final o = m[k];
    if (o == null || d.compareTo(o) < 0) m[k] = d;
  }
  // suppliers: their credits (bills, opening balance) against everything paid to them, oldest first
  final sups = <String>{for (final p in partiesOf(db)) if (p['type'] == 'Supplier') 'P:${p['id']}'};
  if (sups.isNotEmpty) {
    final cr = <String, List<(String, double)>>{}, dr = <String, double>{};
    for (final v in vouchersOf(db)) {
      final c = str(v['cr']), d = str(v['dr']);
      if (sups.contains(c)) (cr[c] ??= []).add((str(v['date']).length >= 10 ? str(v['date']).substring(0, 10) : str(v['date']), n0(v['amt'])));
      if (sups.contains(d)) dr[d] = (dr[d] ?? 0) + n0(v['amt']);
    }
    for (final e in cr.entries) {
      var paid = r2(dr[e.key] ?? 0);
      final list = e.value..sort((a, b) => a.$1.compareTo(b.$1));
      for (final (d, amt) in list) {
        if (paid + 0.005 >= amt) {
          paid = r2(paid - amt);
          continue;
        }
        if (d.length >= 10) m[e.key.substring(2).toLowerCase()] = d;
        break;
      }
    }
  }
  _dueIdx = _DueIdx(ch, n, vs, nv, day, m);
  return m;
}

/// the date of the oldest unpaid entry of a party ('' when nothing is due)
String oldestDueDate(M db, dynamic party) => oldestDueIndex(db)[str(party).toLowerCase()] ?? '';

/// days since the oldest unpaid entry of a party (0 when nothing is due)
int dueAge(M db, dynamic party) {
  final d = oldestDueDate(db, party);
  if (d.isEmpty) return 0;
  final a = DateTime.tryParse(d.substring(0, 10)), t = DateTime.tryParse(today());
  if (a == null || t == null) return 0;
  return t.difference(a).inDays;
}

/// round 131: '' | 'orange' | 'red' | 'blink' | 'lock' for a number of days due
String dueTier(int n) => n >= DUE_STOP_DAYS
    ? 'lock'
    : n > DUE_BLINK_DAYS
        ? 'blink'
        : n > DUE_RED_DAYS
            ? 'red'
            : n >= DUE_ORANGE_DAYS
                ? 'orange'
                : '';

/// round 131: the step of a party (Debtor or Creditor; '' for Personal or nothing due 30 days)
String dueLevel(M db, dynamic party) {
  final p = partyById(db, party);
  if (p == null || isPersonal(p)) return '';
  return dueTier(dueAge(db, party));
}

/// true when the party's name is shown in red (more than 40 days; blinking after 50; locked at 60)
bool dueRed(M db, dynamic party) => const {'red', 'blink', 'lock'}.contains(dueLevel(db, party));

/// a short note for the coloured name, e.g. "Payment due for 34 days (since 10-10-2026)"
String dueNote(M db, dynamic party) {
  final n = dueAge(db, party);
  if (n <= 0) return '';
  final sup = partyById(db, party)?['type'] == 'Supplier';
  return dueNoteOf(n, oldestDueDate(db, party), sup: sup);
}

String dueNoteOf(int n, dynamic since, {bool sup = false}) {
  final lock = n >= DUE_STOP_DAYS ? ' · account locked' : '';
  return sup ? 'Bill unpaid for $n days (oldest unpaid bill ${dmy(since)})$lock' : 'Payment due for $n days (oldest unpaid challan ${dmy(since)})$lock';
}

/// why a new challan (customer) or purchase (supplier) cannot be made ('' = allowed): the oldest unpaid entry is 60
/// days old or more; never for Personal parties. The admin may still make it (the form only warns the admin).
String dueStop(M db, dynamic party) {
  final p = partyById(db, party);
  if (p == null || isPersonal(p)) return '';
  final n = dueAge(db, party);
  if (n < DUE_STOP_DAYS) return '';
  final sup = p['type'] == 'Supplier';
  return "${str(p['name'])}'s account is locked: ${sup ? 'a bill' : 'a payment'} has been pending for $n days (oldest unpaid ${sup ? 'bill / balance' : 'challan'} dated ${dmy(oldestDueDate(db, party))}). "
      'New ${sup ? 'purchases' : 'challans'} are stopped at $DUE_STOP_DAYS days. Please ${sup ? 'clear the payment' : 'collect the payment'} first, or ask the admin.';
}

/// round 21: dates on PDFs as DD-MM-YYYY
String dmy(dynamic d0) {
  final d = str(d0);
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(d)) return d;
  return '${d.substring(8, 10)}-${d.substring(5, 7)}-${d.substring(0, 4)}';
}

// ───────────────────────── round 36: per-party book (speed) ─────────────────────────
/// The book cut down to one party: its own entries (where it is Dr or Cr, opening balances included) and its own
/// challans. bal / outstanding / advance on it give the same answers as on the whole book, without going through every
/// entry for every party (1,500 parties × 18,000 entries took seconds on each key press of a search). Built once per
/// book (the store replaces the book on every change, so a new book gets a new index).
M partyBook(M db, dynamic party) {
  final ix = _partyIx(db);
  final k = str(party).toLowerCase();
  return ix.books.putIfAbsent(k, () => {...db, 'vouchers': ix.vs[k] ?? <M>[], 'challans': ix.cs[k] ?? <M>[]});
}

class _PartyIx {
  final Object? v, c;
  final int nv, nc;
  final Map<String, List<M>> vs = {}, cs = {};
  final Map<String, M> books = {};
  _PartyIx(this.v, this.c, this.nv, this.nc);
}

final _partyIxs = <_PartyIx>[];
_PartyIx _partyIx(M db) {
  final v = db['vouchers'], c = db['challans'];
  final nv = asList(v).length, nc = asList(c).length;
  for (final x in _partyIxs) {
    if (identical(x.v, v) && identical(x.c, c) && x.nv == nv && x.nc == nc) return x;
  }
  final ix = _PartyIx(v, c, nv, nc);
  void put(String acc, M e) {
    if (!acc.startsWith('p:')) return;
    (ix.vs[acc.substring(2)] ??= <M>[]).add(e);
  }
  for (final e in vouchersOf(db)) {
    final dr = str(e['dr']).toLowerCase(), cr = str(e['cr']).toLowerCase();
    put(dr, e);
    if (cr != dr) put(cr, e);
  }
  for (final h in challansOf(db)) {
    (ix.cs[str(h['party']).toLowerCase()] ??= <M>[]).add(h);
  }
  _partyIxs.insert(0, ix);
  if (_partyIxs.length > 3) _partyIxs.removeLast();
  return ix;
}

/// round 36: a party's balance from its own entries (same as bal(db, 'P:id'))
double partyBal(M db, dynamic party, [String? bill]) => bal(partyBook(db, party), 'P:$party', bill);

/// round 44: the total quantity of a purchase (or any lines with pid + qty in the product's unit), unit by unit:
/// "11 Pcs + 5 Sheet". Empty when there is no quantity.
/// round 45: the Total Qty row – bold, first in the totals of a challan and a purchase (add form, view, edit form, print)
const TOTAL_QTY = 'Total Qty';
List<dynamic> totalQtyRow(String text) => [TOTAL_QTY, text, 'bold'];

String totalQtyText(M db, Iterable<M> lines) {
  final by = <String, double>{};
  for (final l in lines) {
    if (!truthy(l['pid'])) continue;
    final u = str(prod(db, l['pid'])['unit']).ifEmpty('Pcs');
    by[u] = (by[u] ?? 0) + n0(l['qty']).toDouble();
  }
  return by.entries.where((e) => e.value != 0).map((e) => '${numStr(r4(e.value))} ${e.key}').join(' + ');
}
