// Port of dash.jsx Dashboard (the Top debtors / creditors, Cash & bank and recent payments panels were removed on request).
// Every tile opens the page behind the number with the same dates and party; that page shows "Back to Dashboard".
import 'dart:async';
import 'dart:typed_data' show Uint8List; // round 178: the debtor-card PDF
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import 'global_search.dart' show GlobalSearchButton;
import '../core/js.dart';
import '../core/logic.dart';
import '../core/store.dart';
import '../ui/theme.dart';
import '../ui/icons.dart' show Ic;
import '../ui/widgets.dart';
import '../ui/key_nav.dart';
import 'common.dart';
import 'pending_actions.dart' show openPendingEdit;
import 'party_summary.dart' show openPartySummary;
import 'today_sales.dart' show salesQtyText;
import 'print.dart' show tablePdfBytes, sharePdfBytes, downloadPdfNow; // round 178
import '../core/paper.dart' show Paper;

/// round 23: where the "Stock in godown" card goes – Categories & Sub-Category for every role that may open it (admin,
/// manager, a godown user with the Stock right); Products & Stocks only for a login without it
String stockTilePage() {
  final a = ctl.allowed();
  return a.contains('Categories') ? 'Categories' : a.contains('Products & Stocks') ? 'Products & Stocks' : 'Dashboard';
}

/// round 169: the First entry date on the Dashboard (fixed; the server sends the same date)
const FIRST_ENTRY_DATE = '2026-11-07';

M? _kept; // the filter is kept while the app is open, so coming back shows the same view

/// round 150 (desktop app): the Overview cards in the order they are shown (name, what opening it does) – Ctrl + 1 …
/// Ctrl + 9, Ctrl + 0 open them from any page; typing a name on the Dashboard picks one ([dashQuick])
List<(String, VoidCallback)> dashCards = [];

/// round 150: the Dashboard quick keys – type the start of a word (not in a text box) and the cursor goes to that
/// card; Enter opens it. Earlier lines win, so C = Challans, O = Outstanding payable, S = STP, G = GST, God = Stock in
/// godown, P / Pending = Pending Challan.
const DASH_QUICK = <(String, List<String>)>[
  ('Challans', ['challans']),
  ('Pending Challan', ['pending', 'pendingchallan']),
  ('Outstanding payable', ['outstandingpayable', 'opayable', 'payable']),
  ('STP', ['stp']),
  ('Net GST', ['gst', 'netgst']),
  ('Stock in godown', ['godown', 'stock', 'stockingodown']),
  ('Day Book', ['daybook', 'db']),
  ("Today's Sales", ['todayssales', 'todaysales', 'tsales']), // round 170
  ('Due Debtors (30–45 Days)', ['due', 'duedebtors']), // round 178: three cards
  ('High Due Debtors (46–59 Days)', ['high', 'highdue', 'highduedebtors']),
  ('Locked Debtors (60+ Days)', ['locked', 'lockeddebtors']),
  ('Outstanding receivable', ['receivable', 'outstandingreceivable', 'oreceivable']),
  ('Receipt (received)', ['receipt', 'received']),
  ('Payment (paid)', ['payment', 'paid']),
  ('Total sale', ['totalsale', 'sale']),
  ('Total purchase', ['totalpurchase', 'purchase']),
  ('Bank balance', ['bank', 'bankbalance']),
  ('SPH Orders', ['sph', 'sphorders']),
  ('Receipt', ['receiptchat', 'rchat']), // round 183: the Receipt chat card
];

/// the quick keys as shown in the shortcut list (F1 / Settings › Keyboard Shortcuts)
const DASH_QUICK_HELP = [
  ['C', 'Challans'],
  ['O', 'Outstanding payable (O R → Outstanding receivable)'],
  ['S', 'STP'],
  ['G', 'Net GST'],
  ['God  or  Sto', 'Stock in godown'],
  ['P  or  Pending', 'Pending Challan (orders group)'],
  ['D  /  Du', 'Day Book  /  Due Debtors'],
  ['Tod', "Today's Sales"],
  ['H  or  High', 'High Due Debtors'], // round 178
  ['R  /  Recei  /  Receip', 'Outstanding receivable  /  Receipt'],
  ['Pa  /  Paym  /  Pu', 'Outstanding payable  /  Payment  /  Total purchase'],
  ['T  /  B  /  L  /  Sp', 'Total sale  /  Bank balance  /  Locked Debtors  /  SPH Orders'],
  ['Enter', 'Open the card the cursor is on'],
];
int? _wantCard;
State? _dashOn;

/// round 150: Ctrl + [n] (1 = the first card). Not on the Dashboard: it opens first, then the card once its figures are in.
void openDashCard(int n) {
  final i = n - 1;
  if (_dashOn != null && _dashOn!.mounted && dashCards.isNotEmpty) {
    if (i < dashCards.length) return dashCards[i].$2();
    return notify('There is no card $n on the Dashboard');
  }
  _wantCard = i;
  ctl.go('Dashboard');
}

class DashboardPage extends StatefulWidget {
  final PageArgs a;
  const DashboardPage(this.a, {super.key});
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> with Refetch {
  @override
  void initState() {
    super.initState();
    _dashOn = this; // round 150: Ctrl + 1 … 0
    Api.salesRev.addListener(_onSalesRev); // round 175
  }

  void _onSalesRev() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    if (_dashOn == this) _dashOn = null;
    Api.salesRev.removeListener(_onSalesRev);
    super.dispose();
  }

  // round 89: All time by default (was This month)
  late M fl = _kept ?? {'from': '', 'to': '', 'party': ''};
  M? d;
  String dashErr = ''; // round 84
  int _retry = 0;
  static final Map<String, M> _lastDash = {};
  int? todayCount;
  String _tsKey = ''; // round 175: the day and the sales change number the card was loaded for
  M? todaySales; // round 170: the Today's Sales card (amount, qty, products of today)
  bool refreshing = false;

  /// reload everything on the dashboard from the server, keeping the dates and party as they are
  Future<void> refresh() async {
    setState(() => refreshing = true);
    try {
      await ctl.refreshLive(force: true);
    } finally {
      if (mounted) setState(() => refreshing = false);
    }
  }

  void setFl(M v) {
    _kept = v;
    setState(() => fl = v);
  }

  @override
  Widget build(BuildContext context) {
    final db = store.db!;
    final from = str(fl['from']), to = str(fl['to']), party = str(fl['party']);
    want('today', '', () async {
      try {
        await DataLayer.whenSaved().timeout(const Duration(seconds: 8), onTimeout: () {}); // round 116: never waits for ever
      } catch (_) {}
      ctl.loadOrderInfo(); // round 83: today's order counts (they change when a challan is approved)
      if (!shopCardOn(ctl.me, 'daybook')) return; // round 140: no Day Book card for this shop
      final x = await Api.report('day-book', {'tab': 'all', 'from': today(), 'to': today(), 'pageSize': 1});
      setS(() => todayCount = n0(x is Map ? x['total'] : 0).toInt());
    });
    // round 170: Today's Sales card – today's approved sales (challans and sales without challan), qty and products
    // round 175: asked again only when the day turns or a SALE changed (Api.salesRev), not on every change in the app
    final tsKey = '${today()}|${Api.salesRev.value ?? 'dv:${store.dataVersion}'}';
    if (tsKey != _tsKey) {
      final was = _tsKey;
      _tsKey = tsKey;
      // the first sales number heard (from the card's own answer) is not a change
      final adopt = was.startsWith('${today()}|dv:') && !tsKey.contains('|dv:');
      if (!adopt) {
        scheduleMicrotask(() async {
          if (!shopCardOn(ctl.me, 'todaySales') || !ctl.allowed().contains("Today's Sales")) return;
          try {
            await DataLayer.whenSaved().timeout(const Duration(seconds: 8), onTimeout: () {});
          } catch (_) {}
          try {
            final x = await Api.report('today-sales', {'from': today(), 'to': today(), 'level': 'totals'}); // round 173: the figures only
            if (x is Map) setS(() => todaySales = Map<String, dynamic>.from(x));
          } catch (_) {}
        });
      }
    }
    final key = jsonOf([from, to, party, _retry]);
    // round 84: the Dashboard never waits on a loader forever – the last figures show at once, a slow or failed call
    // is given up after a while and tried again, and a failure shows a Retry instead of an endless skeleton
    final ck = jsonOf([str(ctl.me?['id']), str(ctl.me?['shopId']), from, to, party]);
    if (d == null && _lastDash[ck] != null) d = _lastDash[ck];
    want('dash', key, () async {
      try {
        await DataLayer.whenSaved().timeout(const Duration(seconds: 8), onTimeout: () {});
      } catch (_) {}
      try {
        final x = await Api.report('dashboard', {'from': from, 'to': to, 'party': party}).timeout(const Duration(seconds: 45));
        if (x is Map && (still('dash', key) || d == null)) {
          final m = Map<String, dynamic>.from(x);
          _lastDash[ck] = m;
          setS(() {
            d = m;
            dashErr = '';
          });
        }
      } catch (e) {
        if (!mounted) return;
        setS(() => dashErr = e is ApiError ? e.message : 'The dashboard is taking too long to load');
        Future.delayed(const Duration(seconds: 6), () {
          if (mounted && d == null) setS(() => _retry++);
        });
      }
    });

    // round 54: Negative stock / Incomplete dealers – one item opens its Edit page straight away; several open the list,
    // where a tap opens that item's Edit page
    Future<void> pendingEdit(String tab, int n) async {
      void list() => ctl.go('Pending Actions', {'back': 'Dashboard', 'from': from, 'to': to, 'party': party, 'tab': tab});
      if (n != 1) return list();
      try {
        final r = await Api.report('pending-actions', {'tab': tab});
        final l = r is Map ? maps(r[tab == 'stock' ? 'negativeStock' : tab == 'products' ? 'incompleteProducts' : 'incompleteDealers']) : const <M>[];
        if (l.length == 1) return openPendingEdit(tab, l.first, done: () { if (mounted) refresh(); });
      } catch (_) {}
      list();
    }

    // round 133: the desktop app's cards all use the same fixed layout (see Stat.desk)
    final deskCards = desktopApp && !kIsWeb && !isPhone(context);
    final made = <Widget, (String, VoidCallback)>{}; // round 150
    Widget tile(String k, String v, {String? ic, String? sub, String? tone, String? page, M? extra, (int, int)? pc, VoidCallback? on, String? fill, bool blink = false}) {
      final open = on ?? (page == null ? null : () => ctl.go(page, {'back': 'Dashboard', 'from': from, 'to': to, 'party': party, ...?extra}));
      final w = Stat(
        desk: deskCards,
        k: k,
        v: v,
        ic: ic,
        sub: sub,
        tone: tone,
        pc: pc,
        on: open,
        fill: fill, // round 178: the debtor cards in orange / red
      );
      // round 178: High Due Debtors – the whole card blinks
      final w0 = blink ? Blink(low: .45, child: w) : w;
      // round 138 (desktop app): every card can be reached and opened with the keyboard
      final out = desktopApp ? KeyCell(id: k, onEnter: open, radius: 12, child: w0) : w0;
      if (open != null) made[out] = (k, open);
      return out;
    }

    final children = <Widget>[
      // round 5: on phone the Refresh and New Challan buttons are gone (pull down / the + menu do the same)
      // round 11: no Refresh / New Challan buttons on the desktop either (the figures reload by themselves; + Create makes a challan)
      FilterBar(v: fl, c: setFl, parties: partiesOf(db), children: const [], compactDates: true, trail: const GlobalSearchButton(), modeMenu: true), // round 89: Search at the right of the filter (desktop and phone) // round 66: From / To on one line (desktop app)
      // round 81: the two order group chats, for every user (Admins and Managers)
      // round 87: the two cards redraw on every count change (live), not only when the Dashboard itself redraws
      // round 169: First entry date (fixed, 7 Nov) and Last entry date (latest approved Challan / Purchase / Receipt /
      // Payment / General Entry) on one line under the filters
      ValueListenableBuilder<String>(valueListenable: Api.bookView, builder: (_, _, _) => _entryDates(context, d)), // round 169: recoloured with the view
      ListenableBuilder(listenable: ctl, builder: (ctx, _) => _orderCards(ctx)),
      const SizedBox(height: 14),
      Sec('Overview${party.isNotEmpty ? ' · ${pname(db, party)}' : ''}'),
    ];
    final dd = d;
    // round 137: the Due / Locked Debtors of the Dashboard colour the same names on Debtors & Creditors and Receivables
    if (dd != null && dd['dueDebtors'] is Map) noteDueDebtors(asMap(dd['dueDebtors']), all: party.isEmpty);
    // round 178 (point 18): an open card list follows the Dashboard's new figures (a payment received → that party leaves)
    if (dd != null && dd['dueDebtors'] is Map && party.isEmpty && !identical(dd['dueDebtors'], _dueRaw)) {
      _dueRaw = dd['dueDebtors'];
      final m = asMap(dd['dueDebtors']);
      WidgetsBinding.instance.addPostFrameCallback((_) => dueCardsLive.value = m);
    }
    if (dd == null && dashErr.isNotEmpty) {
      children.add(Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: C.bdCard)),
        child: Row(children: [
          Expanded(child: Text('$dashErr. Trying again…', style: ts(size: 13, color: C.mu))),
          Btn('Retry', icon: 'RotateCcw', sm: true, onTap: () => setState(() {
                dashErr = '';
                _retry++;
              })),
        ]),
      ));
    } else if (dd == null) {
      children.add(Column(children: [
        // round 131: the desktop app's loading rows are 6 / 6 / 5 like its cards
        // round 133 (update): desktop 5 / 5 / 5 (GST only) or 5 / 5 / 6 (GST + STP)
        for (final n in (isPhone(context) ? const [4, 4, 4] : [7, 4, Api.gstOnly ? 4 : 5])) ...[CardGrid(cols: n, minW: deskCards ? 128 : 210, equal: true, children: [for (var i = 0; i < n; i++) Stat(k: '', v: '', loading: true, desk: deskCards)]), const SizedBox(height: 14)],
      ]));
    } else {
      final r = asMap(dd['receivable']), py = asMap(dd['payable']), bks = maps(dd['banks']);
      double kindSum(String type, String Function(M v) acct, String kind) {
        final s = scope(db, from, to, party);
        return sum(maps(s['vouchers']).where((v) => v['type'] == type && modeKind(acct(v), v['chq']) == kind), (v) => n0(v['amt']));
      }

      final rSplit = dd['receiptSplit'] is Map ? asMap(dd['receiptSplit']) : {'Cash': kindSum('Receipt', (v) => str(v['dr']), 'Cash'), 'Bank': kindSum('Receipt', (v) => str(v['dr']), 'Bank')};
      final pSplit = dd['paymentSplit'] is Map ? asMap(dd['paymentSplit']) : {'Cash': kindSum('Payment', (v) => str(v['cr']), 'Cash'), 'Bank': kindSum('Payment', (v) => str(v['cr']), 'Bank')};
      final gstOut = n0(dd['gstOutput'] ?? asMap(dd['gst'])['output']), gstIn = n0(dd['gstInput'] ?? asMap(dd['gst'])['input']);
      final gstNet = dd['gstNet'] != null ? n0(dd['gstNet']) : (asMap(dd['gst'])['net'] != null ? n0(asMap(dd['gst'])['net']) : r2(gstOut - gstIn));
      final pendCount = n0(dd['pendChallans'] ?? challansOf(db).where((c) => c['status'] == 'Pending' && !truthy(c['direct']) && (party.isEmpty || eqId(c['party'], party))).length).toInt();
      final compCount = n0(dd['completedChallans']).toInt();
      final bBal = sum(bks, (b) => n0(b['bal']));
      String fmtBank(double v) => money(v.abs()) + (v < -0.005 ? ' (OD)' : '');
      final totalRecv = r['total'] != null ? n0(r['total']) : n0(r['gst']) + n0(r['cash']);
      final totalPay = py['total'] != null ? n0(py['total']) : n0(py['gst']) + n0(py['cash']);
      final sale = n0(dd['sale']);
      // round 45: Pending / Completed on the Sales, Purchase, Challan, Receipt and Payment cards (as on the Challan card).
      // Pending = waiting for the admin (its own Pending tab, or the Approvals page); it is not in any figure yet.
      final cn = asMap(dd['counts']);
      // round 46: shown as a "Pending N · Completed N" line on each card (it was a third text line, cut off on phones)
      (int, int)? pc(String k) {
        if (cn[k] is! Map) return null;
        final m = asMap(cn[k]);
        return (n0(m['pending']).toInt(), n0(m['completed']).toInt());
      }
      final pendC = cn['challan'] is Map ? n0(asMap(cn['challan'])['pending']).toInt() : pendCount;
      final compC = cn['challan'] is Map ? n0(asMap(cn['challan'])['completed']).toInt() : compCount;
      final pa = asMap(dd['pendingActions']);
      // round 134: Net profit and Capital are in the left menu now (not Dashboard cards)
      // round 131: the desktop app's cards, made once and placed in its own order below
      // round 178: three cards – Due (30–45 days), High Due (46–59) and Locked (60 days and more; the account lock
      // starts on day 60). Round 181: they look like every other Dashboard card – no orange / red fill, no blinking;
      // in the High Due Debtors list every party name blinks instead. The server works the lists out from the whole
      // book each time the Dashboard loads, so a party that has paid is no longer in its card.
      Widget dueTile(String k, String key, String sub) {
        final b = asMap(asMap(dd['dueDebtors'])[key]);
        final n = n0(b['count']).toInt();
        final red = key == 'locked';
        return tile(k, '$n ${n == 1 ? 'debtor' : 'debtors'}',
            ic: red ? 'Lock' : key == 'high' ? 'AlertTriangle' : 'Clock',
            tone: n > 0 ? (red ? 'bad' : 'warn') : 'ok',
            sub: n > 0 ? '${money(b['amount'])} due · $sub' : sub,
            on: () => openDueDebtors(k, maps(b['parties']), key: key));
      }
      final saleT = tile('Total sale', money(sale), ic: 'IndianRupee', sub: '${numStr(n0(dd['saleCount']))} bills · incl. GST', pc: pc('sale'), page: 'Sales Register');
      final purchaseT = tile('Total purchase', money(dd['purchase']), ic: 'ShoppingCart', sub: '${numStr(n0(dd['purchaseCount']))} purchase invoices', pc: pc('purchase'), page: 'Purchases', extra: {'tab': n0(asMap(cn['purchase'])['pending']) > 0 ? 'pend' : 'ok'});
      final dayBookT = tile('Day Book', todayCount == null ? '…' : '$todayCount ${todayCount == 1 ? 'entry' : 'entries'}', ic: 'BookOpen', sub: "Today's entries · open the Day Book", page: 'Day Book', extra: {'date': today()});
      final ts0 = todaySales;
      // round 173: Qty (large), then Products, Amount, Bills
      final todaySalesT = tile("Today's Sales", ts0 == null ? '…' : 'Qty ${salesQtyText(ts0)}',
          ic: 'IndianRupee',
          tone: ts0 != null && n0(ts0['bills']) > 0 ? 'ok' : null,
          sub: ts0 == null
              ? "Today's sales · products and parties"
              : '${numStr(n0(ts0['products']))} ${n0(ts0['products']) == 1 ? 'product' : 'products'}\nAmount ${money(ts0['amount'] ?? 0)} · ${numStr(n0(ts0['bills']))} ${n0(ts0['bills']) == 1 ? 'bill' : 'bills'}',
          page: "Today's Sales",
          extra: {'date': today()});
      final challanT = tile('Challans', '${compC + pendC}', ic: 'Receipt', tone: pendC > 0 ? 'bad' : 'ok', sub: 'Challans in this period', pc: (pendC, compC), page: 'Challans', extra: {'tab': pendC > 0 ? 'pending' : 'all'});
      final dueT = dueTile('Due Debtors (30–45 Days)', 'due', 'payment due 30 to 45 days');
      final highT = dueTile('High Due Debtors (46–59 Days)', 'high', 'due 46 to 59 days · locks at 60');
      final lockedT = dueTile('Locked Debtors (60+ Days)', 'locked', '60 days or more · account locked');
      final receiptT = tile('Receipt (received)', money(dd['receipts'] ?? 0), ic: 'ArrowDownLeft', tone: 'ok', sub: Api.gstOnly ? 'Bank ${money(rSplit['Bank'] ?? 0)}' : 'STP ${money(rSplit['Cash'] ?? 0)} · Bank ${money(rSplit['Bank'] ?? 0)}', pc: pc('receipt'), page: 'Customer Payments', extra: {'tab': n0(asMap(cn['receipt'])['pending']) > 0 ? 'pending' : 'approved'});
      final paymentT = tile('Payment (paid)', money(dd['payments'] ?? 0), ic: 'ArrowUpRight', sub: Api.gstOnly ? 'Bank ${money(pSplit['Bank'] ?? 0)}' : 'STP ${money(pSplit['Cash'] ?? 0)} · Bank ${money(pSplit['Bank'] ?? 0)}', pc: pc('payment'), page: 'Supplier Payments', extra: {'tab': n0(asMap(cn['payment'])['pending']) > 0 ? 'pending' : 'approved'});
      final recvT = tile('Outstanding receivable', money(totalRecv),
          ic: 'Users', tone: totalRecv > 0.005 ? 'bad' : null, sub: totalRecv > 0.005 ? (Api.gstOnly ? 'GST ${money(r['gst'])}' : 'GST ${money(r['gst'])} · STP ${money(r['cash'])}') : 'No pending dues', page: 'Debtors & Creditors', extra: {'tab': 'recv'});
      final payT = tile('Outstanding payable', money(totalPay),
          ic: 'Truck', tone: totalPay > 0.005 ? 'bad' : null, sub: totalPay > 0.005 ? (Api.gstOnly ? 'GST ${money(py['gst'])}' : 'GST ${money(py['gst'])} · STP ${money(py['cash'])}') : 'No pending payables', page: 'Debtors & Creditors', extra: {'tab': 'pay'});
      final stpT = tile('STP', money(dd['cash']),
          ic: 'Banknote', tone: n0(dd['cash']) < -0.005 ? 'bad' : null, sub: n0(dd['cheque']) != 0 ? 'Cheques in hand ${money(dd['cheque'])}' : 'Current STP balance', page: 'Ledger', extra: {'acct': 'Cash'});
      final bankT = tile('Bank balance', fmtBank(bBal),
          ic: 'Landmark',
          tone: bBal < -0.005 ? 'bad' : null,
          sub: bks.length > 1 ? '${bks.length} bank accounts' : (bks.isNotEmpty && truthy(bks[0]['name']) ? acc(db, bks[0]['id']) : (bks.length == 1 ? '1 bank account' : 'No bank accounts')),
          page: 'Bank Details');
      final gstT = tile('Net GST', money(gstNet.abs()) + (gstNet < -0.005 ? ' (ITC)' : ''),
          ic: 'Percent', tone: gstNet > 0.005 ? 'bad' : gstNet < -0.005 ? 'ok' : null, sub: 'Output ${money(gstOut)} · Input ${money(gstIn)}', page: 'GST Summary');
      final stockT = tile('Stock in godown', money(dd['stockValue']), ic: 'Package', sub: () {
        final pcs = dd['stockQtyPcs'] != null ? n0(dd['stockQtyPcs']) : sum(productsOf(db).where((p) => !isSqUnit(p['unit'])), (p) => stockQtyFast(db, p['id']));
        final sqf = dd['stockQtySqft'] != null ? n0(dd['stockQtySqft']) : sum(productsOf(db).where((p) => isSqUnit(p['unit'])), (p) => stockQtyFast(db, p['id']));
        return 'Unit: ${numStr(r2(pcs))} pcs\nSq.ft: ${numStr(r2(sqf))} · ${numStr(n0(dd['products']))} products';
      }(), page: stockTilePage());
      children.addAll([
        // round 134: ONE order on desktop, web and phone (Net profit and Capital are in the menu › Reports):
        //   Row 1: Challan, Day Book, Today's Sales (round 170), Stock in Godown, Due Debtors, High Due Debtors (round 178),
        //          Locked Debtors
        //   Row 2: Outstanding Receivable, Outstanding Payable, Receipt, Payment
        //   Row 3: Total Sale, Total Purchase, Bank Balance, (GST + STP view: STP,) GST
        // Phone: the same cards two to a row, one after the other with no gap (no half-empty row in the middle).
        ...() {
          // round 140: only the cards the Super Admin allows this shop (Super Admin › Module access › Dashboard cards)
          bool on(String k) => shopCardOn(ctl.me, k);
          final rows = [
            [if (on('challans')) challanT, if (on('daybook')) dayBookT, if (on('todaySales') && ctl.allowed().contains("Today's Sales")) todaySalesT, if (on('stock')) stockT, if (on('due')) dueT, if (on('high') && asMap(dd['dueDebtors']).containsKey('high')) highT, if (on('locked')) lockedT],
            [if (on('receivable')) recvT, if (on('payable')) payT, if (on('receipt')) receiptT, if (on('payment')) paymentT],
            [if (on('sale')) saleT, if (on('purchase')) purchaseT, if (on('bank')) bankT, if (!Api.gstOnly && on('stp')) stpT, if (on('gst')) gstT],
          ].where((r) => r.isNotEmpty).toList();
          // round 150: Ctrl + 1 … 0 and the quick keys follow this order
          dashCards = [for (final r in rows) for (final w in r) if (made[w] case final x?) x];
          if (_wantCard != null) {
            final n = _wantCard!;
            _wantCard = null;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              if (n < dashCards.length) {
                dashCards[n].$2();
              } else {
                notify('There is no card ${n + 1} on the Dashboard');
              }
            });
          }
          if (isPhone(context)) return [CardGrid(cols: 2, minW: 120, equal: true, children: [for (final r in rows) ...r])];
          return [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) const SizedBox(height: 14),
              CardGrid(cols: rows[i].length, minW: deskCards ? 128 : 170, equal: true, children: rows[i]),
            ],
          ];
        }(),
        // round 45: Pending Actions – tap a card to open the list (Negative Stock / Incomplete Dealers tabs, each with Export)
        if (pa.isNotEmpty && ['negativeStock', 'incompleteDealers', 'incompleteProducts', 'approvals'].any((k) => shopCardOn(ctl.me, k))) ...[
          const SizedBox(height: 18),
          const Sec('Pending Actions'),
          CardGrid(cols: 4, equal: true, children: [
            if (shopCardOn(ctl.me, 'negativeStock'))
            tile('Negative stock', '${n0(pa['negativeStock']).toInt()}',
                ic: 'AlertTriangle', tone: n0(pa['negativeStock']) > 0 ? 'bad' : 'ok', sub: n0(pa['negativeStock']) > 0 ? 'Products with stock below zero' : 'No product below zero', page: 'Pending Actions', on: () => pendingEdit('stock', n0(pa['negativeStock']).toInt())),
            if (shopCardOn(ctl.me, 'incompleteDealers'))
            tile('Incomplete dealers', '${n0(pa['incompleteDealers']).toInt()}',
                ic: 'Users', tone: n0(pa['incompleteDealers']) > 0 ? 'bad' : 'ok', sub: 'Missing mobile, address, GST / URP or Account Name', page: 'Pending Actions', on: () => pendingEdit('dealers', n0(pa['incompleteDealers']).toInt())),
            // round 98: Incomplete products (left) and Waiting for your approval (right), on the next row on a phone
            if (pa.containsKey('incompleteProducts') && shopCardOn(ctl.me, 'incompleteProducts'))
              tile('Incomplete products', '${n0(pa['incompleteProducts']).toInt()}',
                  ic: 'Package', tone: n0(pa['incompleteProducts']) > 0 ? 'bad' : 'ok', sub: 'Missing HSN, name, selling price (sq.ft: Sq.Ft products only)', page: 'Pending Actions', on: () => pendingEdit('products', n0(pa['incompleteProducts']).toInt())),
            if ((n0(cn['approvals']) > 0 || pa.containsKey('incompleteProducts')) && shopCardOn(ctl.me, 'approvals'))
              tile(isAdmin(ctl.me) ? 'Waiting for your approval' : 'Waiting for the admin', '${n0(cn['approvals']).toInt()}', ic: 'CheckCircle', tone: n0(cn['approvals']) > 0 ? 'bad' : 'ok', sub: n0(cn['approvals']) > 0 ? 'Managers\' changes – they count after approval' : 'Nothing waiting', page: 'Approvals'),
          ]),
        ],
      ]);
    }
    // round 40: no challan list at the bottom of the Dashboard (Challans has its own page)
    // round 138 (desktop app): the Challans card has the cursor when the Dashboard opens; ← → ↑ ↓ / Tab move, Enter opens
    return KeyNavScope(initial: 'Challans', quick: DASH_QUICK, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children));
  }

  /// round 169: "First entry 07 Nov 2026 · Last entry 28 Dec 2026" under the Dashboard filters. The server works the
  /// last date out from the whole book (whatever the date / party filter), from approved entries only, so it moves as
  /// soon as the admin approves a newer entry (the Dashboard reloads on every change).
  Widget _entryDates(BuildContext context, M? dd) {
    final phone = isPhone(context);
    final e = dd == null ? const <String, dynamic>{} : asMap(dd['entryDates']);
    final first = str(e['first']).ifEmpty(FIRST_ENTRY_DATE);
    final last = str(e['last']);
    final lastType = str(e['lastType']);
    // the last date: "…" while the figures load, "—" when nothing is approved yet (or the server is older than round 169)
    final lastTxt = dd == null ? '…' : last.isEmpty ? '—' : fmtDate(last);
    // round 169: the dates take the colour of the AI Assistant button – green in GST, orange in GST + STP (as AiModeButton)
    final fg = Api.bookView.value == 'all' ? C.warn : C.ok;
    Widget part(String k, String v, {String? tip}) {
      final w = Row(mainAxisSize: MainAxisSize.min, children: [
        Ic('Calendar', size: phone ? 13 : 14, color: fg),
        SizedBox(width: phone ? 5 : 6),
        Flexible(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: '$k ', style: ts(size: phone ? 11.5 : 12.5, color: fg, w: FontWeight.w500)),
              TextSpan(text: v, style: ts(size: phone ? 12 : 13, color: fg, w: FontWeight.w700)),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ]);
      return tip == null ? w : Tooltip(message: tip, child: w);
    }

    return Padding(
      key: const ValueKey('dashEntryDates'),
      padding: EdgeInsets.only(bottom: phone ? 10 : 12, left: 2, right: 2),
      child: Row(children: [
        Expanded(child: Align(alignment: Alignment.centerLeft, child: part('First Entry', fmtDate(first)))),
        SizedBox(width: phone ? 8 : 14),
        // round 177: no approved entry (or a server older than round 169) → no Last Entry at all, never a made-up date
        if (dd == null || last.isNotEmpty)
          Expanded(
            child: Align(
              alignment: phone ? Alignment.centerRight : Alignment.centerLeft,
              child: part('Last Entry', lastTxt, tip: lastType.isEmpty ? null : 'Latest approved entry: $lastType'),
            ),
          )
        else
          const Expanded(child: SizedBox()),
      ]),
    );
  }

  /// round 81: Pending Orders / SPH Orders – how many orders wait in each group and how many are new for this user
  // round 83/84: two cards in ONE row – Pending Challan (left) and SPH Orders (right), today's counts only:
  // Dispatch Pending · Pending Challan · Created Challan. A card the user may not see (permission) is not shown.
  Widget _orderCards(BuildContext context) {
    final g = asMap(ctl.orderInfo['groups']);
    final phone = isPhone(context);
    final me = ctl.me;
    Widget card(String title, String page, String key, String tint) {
      final x = asMap(g[key]), t = asMap(x['today']);
      final loaded = x.isNotEmpty;
      // round 85: one row per count – label on the left, number on the right
      Widget num(String l, String k, Color fg) => Padding(
            padding: EdgeInsets.symmetric(vertical: phone ? 3 : 4),
            child: Row(children: [
              Container(width: 7, height: 7, decoration: BoxDecoration(color: fg, borderRadius: BorderRadius.circular(9))),
              SizedBox(width: phone ? 6 : 8),
              Expanded(child: Text(l, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: phone ? 11.5 : 12.5, color: C.tx2, w: FontWeight.w500))),
              loaded ? Text('${n0(t[k]).toInt()}', style: ts(size: phone ? 14 : 16, w: FontWeight.w800, color: fg)) : const Skel(18, h: 14),
            ]),
          );
      return KeyCell(id: title, radius: 14, onEnter: () => ctl.go(page, {'back': 'Dashboard'}), child: Container(
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14), boxShadow: C.sh),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(mouseCursor: kClick, 
            borderRadius: BorderRadius.circular(14),
            onTap: () => ctl.go(page, {'back': 'Dashboard'}),
            child: Container(
              padding: EdgeInsets.all(phone ? 9 : 14),
              decoration: BoxDecoration(border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Tile('MessageCircle', c: tint, box: phone ? 24 : 30, icon: phone ? 12 : 15, radius: 8),
                  SizedBox(width: phone ? 6 : 9),
                  Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: phone ? 12.5 : 14.5, w: FontWeight.w700))),
                ]),
                SizedBox(height: phone ? 4 : 6),
                // round 86: two counts – orders still to be dispatched, and their challans still waiting for approval
                num('Dispatch Remaining', 'dispatchPending', C.warn),
                Divider(height: 1, color: C.bd),
                num(key == 'receipt' ? 'Pending Receipt' : 'Pending Challan', 'pendingChallans', C.bad), // round 183
              ]),
            ),
          ),
        ),
      ));
    }

    // round 84: the cards follow the permission (the server sends only the groups this user may open)
    // round 140: + the shop's Dashboard cards (Super Admin › Module access)
    final showP = canOrder(me, 'pending') && shopCardOn(me, 'orderPending') && (g.isEmpty || g.containsKey('pending'));
    final showS = canOrder(me, 'sph') && shopCardOn(me, 'orderSph') && (g.isEmpty || g.containsKey('sph'));
    // round 183: the Receipt chat – a third card (only with its permission tick for a Manager)
    final showR = canOrder(me, 'receipt') && shopCardOn(me, 'orderReceipt') && (g.isEmpty || g.containsKey('receipt'));
    final cards = [
      if (showP) card('Pending Challan', 'Pending Orders', 'pending', 'purple'),
      if (showS) card('SPH Orders', 'SPH Orders', 'sph', 'rose'),
      if (showR) card('Receipt', 'Receipt Chat', 'receipt', 'green'),
    ];
    if (cards.isEmpty) return const SizedBox.shrink();
    final gap = SizedBox(width: phone ? 8 : 14);
    // two cards per row (as before); a third goes on the next row, half width, on a phone, and in the same row on a wide screen
    if (cards.length <= 2 || !phone) {
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (var i = 0; i < cards.length; i++) ...[if (i > 0) gap, Expanded(child: cards[i])],
        if (cards.length == 1) ...[gap, const Expanded(child: SizedBox.shrink())],
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: cards[0]), gap, Expanded(child: cards[1])]),
      SizedBox(height: phone ? 8 : 14),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: cards[2]), gap, const Expanded(child: SizedBox.shrink())]),
    ]);
  }
}


/// round 131 (desktop Dashboard): the debtors of the Due / Locked card – name, days, oldest unpaid challan and the
/// amount due; tap a name for its ledger. Round 178: Share and Download PDF next to the search box (All or Custom
/// parties).
/// round 178 (point 18): the Due / High Due / Locked lists of the Dashboard's last load
final dueCardsLive = ValueNotifier<M>({});
Object? _dueRaw;

/// [key]: the card ('due', 'high', 'locked'). round 178 (point 18): while the list is open it follows the Dashboard's
/// new figures – a party opened from it that pays (Party Summary › Receipt) leaves the list, the others keep their
/// place, their order and the search typed; a party that comes into the card is added where the server puts it.
void openDueDebtors(String title, List<M> rows0, {String? key}) {
  // round 137: a search box over the list – type part of the party name (or its area)
  var q = '';
  var rows = rows0;
  Object? seen = key == null ? null : dueCardsLive.value[key];
  openModal<void>(
    (ctx) => ValueListenableBuilder<M>(valueListenable: dueCardsLive, builder: (ctx, live, _) => StatefulBuilder(builder: (ctx, setS) {
      final fresh = key == null ? null : live[key];
      if (fresh is Map && !identical(fresh, seen)) {
        seen = fresh;
        rows = keepRowOrder(rows, maps(fresh['parties']));
      }
      final ws = q.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      final shown = ws.isEmpty ? rows : rows.where((r) => ws.every((w) => '${r['name']} ${r['area']}'.toLowerCase().contains(w))).toList();
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        if (rows.isNotEmpty) ...[
          Row(children: [
            Expanded(child: SearchIn(key: const ValueKey('dueDebtorsSearch'), v: q, c: (v) => setS(() => q = v), ph: 'Search party name', maxWidth: 1000, ms: 150)),
            const SizedBox(width: 8),
            IconBtn('Share2', key: const ValueKey('dueDebtorsShare'), tip: 'Share PDF', box: 40, size: 19, border: true, onTap: () => dueDebtorsPdf(title, rows, share: true)),
            const SizedBox(width: 6),
            IconBtn('Download', key: const ValueKey('dueDebtorsDownload'), tip: 'Download PDF', box: 40, size: 19, border: true, onTap: () => dueDebtorsPdf(title, rows, share: false)),
          ]),
          const SizedBox(height: 10),
        ],
        if (rows.isEmpty)
          const Empty(t: 'No debtors here', s: 'No debtor is in this step right now.')
        else if (shown.isEmpty)
          Empty(t: 'No party found', s: 'No debtor here matches "${q.trim()}".')
        else
          Tbl(
            h: const ['Debtor', 'Area', 'Days due', 'Oldest unpaid', 'Amount'],
            numCols: const {2, 4},
            // round 158: the ledger opens ON TOP of the Due Debtors list (it stays open), so Back goes
            // Party Ledger → Due Debtors → Dashboard, one step at a time
            onRow: (i) => openPartySummary(shown[i]['id'], name: str(shown[i]['name'])), // round 160: the Party Summary (its Party Ledger button is there)
            rows: [
              for (final r in shown)
                [
                  Who(str(r['name']), level: key == 'high' ? 'blink' : str(r['level']), tip: // round 181: High Due – every name blinks
                      dueNoteOf(n0(r['days']).toInt(), r['since'])),
                  str(r['area']).ifEmpty('—'),
                  Text('${n0(r['days']).toInt()}', style: ts(w: FontWeight.w700, color: dueTone(str(r['level'])))),
                  dmy(r['since']),
                  money(r['amount']),
                ]
            ],
          ),
      ]);
    })),
    title: title,
    wide: true,
  );
}

/// round 178: Share / Download PDF of a debtor card's list – first All parties or Custom parties (tick the ones wanted)
Future<void> dueDebtorsPdf(String title, List<M> rows, {required bool share}) async {
  if (rows.isEmpty) return notify('No debtors here');
  final verb = share ? 'Share' : 'Download';
  final how = await openModal<String>(
    (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Which parties go in the PDF?', style: ts(size: 14)),
      const SizedBox(height: 14),
      Btn('All parties (${rows.length})', key: const ValueKey('duePdfAll'), icon: 'Users', kind: BtnKind.primary, onTap: () => Navigator.of(ctx).pop('all')),
      const SizedBox(height: 8),
      Btn('Custom parties', key: const ValueKey('duePdfCustom'), icon: 'CheckCircle', onTap: () => Navigator.of(ctx).pop('custom')),
    ]),
    title: '$verb PDF · $title',
    maxWidth: 420,
  );
  if (how == null) return;
  final pick = how == 'all' ? rows : await _duePickParties(title, rows, verb);
  if (pick == null || pick.isEmpty) return;
  final file = '${title.replaceAll(RegExp(r'\s*\(.*?\)'), '').trim().replaceAll(' ', '-')}-${dmy(today())}';
  Future<Uint8List> build(M co, Paper pp) => dueDebtorsPdfBytes(co, title, pick, paper: pp);
  if (share) return sharePdfBytes(file, build);
  return downloadPdfNow(file, build);
}

/// round 178: Custom parties – tick the parties for the PDF (search, Select all)
Future<List<M>?> _duePickParties(String title, List<M> rows, String verb) {
  final on = <String>{};
  var q = '';
  return openModal<List<M>>(
    (ctx) => StatefulBuilder(builder: (ctx, setS) {
      final ws = q.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      final shown = ws.isEmpty ? rows : rows.where((r) => ws.every((w) => '${r['name']} ${r['area']}'.toLowerCase().contains(w))).toList();
      final allOn = shown.isNotEmpty && shown.every((r) => on.contains(str(r['id'])));
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SearchIn(key: const ValueKey('duePickSearch'), v: q, c: (v) => setS(() => q = v), ph: 'Search party name', maxWidth: 1000, ms: 150),
        CheckTile(
          key: const ValueKey('duePickAll'),
          value: allOn,
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(ws.isEmpty ? 'Select all (${rows.length})' : 'Select all shown (${shown.length})', style: ts(w: FontWeight.w600)),
          onChanged: (v) => setS(() {
            for (final r in shown) {
              v == true ? on.add(str(r['id'])) : on.remove(str(r['id']));
            }
          }),
        ),
        Divider(height: 1, color: C.bd),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 420),
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: shown.length,
            itemBuilder: (_, i) {
              final r = shown[i], id = str(r['id']);
              return CheckTile(
                key: ValueKey('duePick-$id'),
                value: on.contains(id),
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(str(r['name']), maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${n0(r['days']).toInt()} days · ${money(r['amount'])}${str(r['area']).isEmpty ? '' : ' · ${str(r['area'])}'}', style: ts(size: 12, color: C.mu)),
                onChanged: (v) => setS(() => v == true ? on.add(id) : on.remove(id)),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          Btn('Cancel', onTap: () => Navigator.of(ctx).pop()),
          const SizedBox(width: 8),
          Btn(on.isEmpty ? verb : '$verb (${on.length})', key: const ValueKey('duePickGo'), kind: BtnKind.primary, icon: verb == 'Share' ? 'Share2' : 'Download', onTap: on.isEmpty ? null : () => Navigator.of(ctx).pop([for (final r in rows) if (on.contains(str(r['id']))) r])),
        ]),
      ]);
    }),
    title: 'Custom parties · $title',
    maxWidth: 520,
  );
}

/// round 178: the PDF of a debtor card's parties – company, card, count, total; then # · Debtor · Area · Mobile ·
/// Days due · Oldest unpaid · Amount, and the total
Future<Uint8List> dueDebtorsPdfBytes(M co, String title, List<M> rows, {Paper? paper}) {
  final total = r2(sum(rows, (r) => n0(r['amount'])));
  final lines = [
    str(co['name']).ifEmpty(str(firstSettings(store.db)?['name'])).ifEmpty('Accounting'),
    title,
    '${rows.length} ${rows.length == 1 ? 'party' : 'parties'} · total due ${money(total)} · as on ${dmy(today())}',
  ];
  return tablePdfBytes(
    title,
    lines,
    const ['#', 'Debtor', 'Area', 'Mobile', 'Days due', 'Oldest unpaid', 'Amount'],
    [
      for (var i = 0; i < rows.length; i++)
        ['${i + 1}', str(rows[i]['name']), str(rows[i]['area']).ifEmpty('—'), str(rows[i]['mobile']).ifEmpty('—'), '${n0(rows[i]['days']).toInt()}', dmy(rows[i]['since']), money(rows[i]['amount'])],
    ],
    foot: ['', 'Total (${rows.length})', '', '', '', '', money(total)],
    right: const {0, 4, 6},
    flex: const [4, 22, 14, 12, 8, 11, 13],
    paper: paper,
  );
}
