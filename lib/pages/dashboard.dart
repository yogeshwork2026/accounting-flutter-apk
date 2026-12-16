// Port of dash.jsx Dashboard (the Top debtors / creditors, Cash & bank and recent payments panels were removed on request).
// Every tile opens the page behind the number with the same dates and party; that page shows "Back to Dashboard".
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import 'global_search.dart' show GlobalSearchButton;
import '../core/js.dart';
import '../core/logic.dart';
import '../core/store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'pending_actions.dart' show openPendingEdit;
import 'parties.dart' show openPartyLedger;

/// round 23: where the "Stock in godown" card goes – Categories & Sub-Category for every role that may open it (admin,
/// manager, a godown user with the Stock right); Products & Stocks only for a login without it
String stockTilePage() {
  final a = ctl.allowed();
  return a.contains('Categories') ? 'Categories' : a.contains('Products & Stocks') ? 'Products & Stocks' : 'Dashboard';
}

M? _kept; // the filter is kept while the app is open, so coming back shows the same view

class DashboardPage extends StatefulWidget {
  final PageArgs a;
  const DashboardPage(this.a, {super.key});
  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> with Refetch {
  // round 89: All time by default (was This month)
  late M fl = _kept ?? {'from': '', 'to': '', 'party': ''};
  M? d;
  String dashErr = ''; // round 84
  int _retry = 0;
  static final Map<String, M> _lastDash = {};
  int? todayCount;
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
      final x = await Api.report('day-book', {'tab': 'all', 'from': today(), 'to': today(), 'pageSize': 1});
      setS(() => todayCount = n0(x is Map ? x['total'] : 0).toInt());
    });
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
    Widget tile(String k, String v, {String? ic, String? sub, String? tone, String? page, M? extra, (int, int)? pc, VoidCallback? on}) => Stat(
          desk: deskCards,
          k: k,
          v: v,
          ic: ic,
          sub: sub,
          tone: tone,
          pc: pc,
          on: on ?? (page == null ? null : () => ctl.go(page, {'back': 'Dashboard', 'from': from, 'to': to, 'party': party, ...?extra})),
        );

    final children = <Widget>[
      // round 5: on phone the Refresh and New Challan buttons are gone (pull down / the + menu do the same)
      // round 11: no Refresh / New Challan buttons on the desktop either (the figures reload by themselves; + Create makes a challan)
      FilterBar(v: fl, c: setFl, parties: partiesOf(db), children: const [], compactDates: true, trail: const GlobalSearchButton(), modeMenu: true), // round 89: Search at the right of the filter (desktop and phone) // round 66: From / To on one line (desktop app)
      // round 81: the two order group chats, for every user (Admins and Managers)
      // round 87: the two cards redraw on every count change (live), not only when the Dashboard itself redraws
      ListenableBuilder(listenable: ctl, builder: (ctx, _) => _orderCards(ctx)),
      const SizedBox(height: 14),
      Sec('Overview${party.isNotEmpty ? ' · ${pname(db, party)}' : ''}'),
    ];
    final dd = d;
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
        for (final n in (deskCards ? [5, 5, Api.gstOnly ? 5 : 6] : [4, 5, 5])) ...[CardGrid(cols: n, minW: deskCards ? 128 : 210, equal: true, children: [for (var i = 0; i < n; i++) Stat(k: '', v: '', loading: true, desk: deskCards)]), const SizedBox(height: 14)],
      ]));
    } else {
      final r = asMap(dd['receivable']), py = asMap(dd['payable']), bks = maps(dd['banks']);
      double kindSum(String type, String Function(M v) acct, String kind) {
        final s = scope(db, from, to, party);
        return sum(maps(s['vouchers']).where((v) => v['type'] == type && modeKind(acct(v), v['chq']) == kind), (v) => n0(v['amt']));
      }

      final rSplit = dd['receiptSplit'] is Map ? asMap(dd['receiptSplit']) : {'Cash': kindSum('Receipt', (v) => str(v['dr']), 'Cash'), 'Bank': kindSum('Receipt', (v) => str(v['dr']), 'Bank')};
      final pSplit = dd['paymentSplit'] is Map ? asMap(dd['paymentSplit']) : {'Cash': kindSum('Payment', (v) => str(v['cr']), 'Cash'), 'Bank': kindSum('Payment', (v) => str(v['cr']), 'Bank')};
      // round 68: the net profit of the period (profit on sales − expenses + incomes, General Entry lines included);
      // an older server sends only the profit on sales
      final hasNet = dd['netProfit'] != null;
      final salesProfit = n0(dd['profit']);
      final profitVal = hasNet ? n0(dd['netProfit']) : salesProfit;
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
      // round 72/75: Capital = Assets − Liabilities (admin), the name next to the value; tap = Capital Details
      Widget? capTile;
      if (isAdmin(ctl.me) && dd['capital'] is Map) {
        final cp = asMap(dd['capital']), v = n0(cp['value']), nm = str(cp['name']);
        capTile = tile(nm.isEmpty ? 'Capital' : 'Capital · $nm', money(v),
            ic: 'Scale',
            tone: v < -0.005 ? 'bad' : 'ok',
            sub: 'Assets ${money(cp['assets'])} − Liabilities ${money(cp['liabilities'])}${nm.isEmpty ? '\nTap to see the details and add a name' : ''}',
            page: 'Capital',
            extra: {'to': to});
      }
      // round 131: the desktop app's cards, made once and placed in its own order below
      final deskOrder = desktopApp && !kIsWeb && !isPhone(context);
      Widget dueTile(String k, String key, String sub) {
        final b = asMap(asMap(dd['dueDebtors'])[key]);
        final n = n0(b['count']).toInt();
        return tile(k, '$n ${n == 1 ? 'debtor' : 'debtors'}',
            ic: key == 'locked' ? 'Lock' : 'Clock',
            tone: n > 0 ? (key == 'locked' ? 'bad' : 'warn') : 'ok',
            sub: n > 0 ? '${money(b['amount'])} due · $sub' : sub,
            on: () => openDueDebtors(k, maps(b['parties'])));
      }
      final saleT = tile('Total sale', money(sale), ic: 'IndianRupee', sub: '${numStr(n0(dd['saleCount']))} bills · incl. GST', pc: pc('sale'), page: 'Sales Register');
      final purchaseT = tile('Total purchase', money(dd['purchase']), ic: 'ShoppingCart', sub: '${numStr(n0(dd['purchaseCount']))} purchase invoices', pc: pc('purchase'), page: 'Purchases', extra: {'tab': n0(asMap(cn['purchase'])['pending']) > 0 ? 'pend' : 'ok'});
      final dayBookT = tile('Day Book', todayCount == null ? '…' : '$todayCount ${todayCount == 1 ? 'entry' : 'entries'}', ic: 'BookOpen', sub: "Today's entries · open the Day Book", page: 'Day Book', extra: {'date': today()});
      final challanT = tile('Challans', '${compC + pendC}', ic: 'Receipt', tone: pendC > 0 ? 'bad' : 'ok', sub: 'Challans in this period', pc: (pendC, compC), page: 'Challans', extra: {'tab': pendC > 0 ? 'pending' : 'all'});
      final dueT = dueTile('Due Debtors (30 & 40 Days)', 'due', 'payment due 30 to 50 days');
      final lockedT = dueTile('Locked Debtors (50 to 60 Days)', 'locked', 'more than 50 days · locked at 60');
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
      final profitT = tile(hasNet ? 'Net profit' : 'Total profit', money(profitVal),
          ic: 'TrendingUp',
          tone: profitVal < -0.005 ? 'bad' : 'ok',
          sub: hasNet
              ? 'Sales ${money(salesProfit)} − Exp ${money(dd['periodExpense'])} + Inc ${money(dd['periodIncome'])}'
              : sale != 0
                  ? '${(profitVal / sale * 100).toStringAsFixed(1)}% margin on sales'
                  : 'Gross profit on sales',
          page: 'Reports',
          extra: {'tab': 'pl'});
      children.addAll([
        // round 131 (desktop app only – the phone app keeps its own layout): the cards in the exact order asked for
        //   round 133 (update): in this order, 5 to a row – Challan, Day Book, Due Debtors, Locked Debtors, Total Sale |
        //   Total Purchase, Stock in Godown, Receipt, Payment, Outstanding Receivable | Outstanding Payable, STP (GST + STP
        //   view only), Bank Balance, GST, Profit, Capital
        if (deskOrder) ...[
          // round 133 (update): 5 cards a row. GST only: 5 / 5 / 5. GST + STP (STP card too): 5 / 5 / 6.
          ...() {
            final all = [challanT, dayBookT, dueT, lockedT, saleT, purchaseT, stockT, receiptT, paymentT, recvT, payT, if (!Api.gstOnly) stpT, bankT, gstT, profitT, ?capTile];
            final rows = [all.sublist(0, 5), all.sublist(5, 10), all.sublist(10)];
            return [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) const SizedBox(height: 14),
                CardGrid(cols: rows[i].length < 5 ? 5 : rows[i].length, minW: 128, equal: true, children: rows[i]),
              ],
            ];
          }(),
        ] else ...[
        CardGrid(cols: 4, equal: true, children: [
          tile('Total sale', money(sale), ic: 'IndianRupee', sub: '${numStr(n0(dd['saleCount']))} bills · incl. GST', pc: pc('sale'), page: 'Sales Register'),
          tile('Total purchase', money(dd['purchase']), ic: 'ShoppingCart', sub: '${numStr(n0(dd['purchaseCount']))} purchase invoices', pc: pc('purchase'), page: 'Purchases', extra: {'tab': n0(asMap(cn['purchase'])['pending']) > 0 ? 'pend' : 'ok'}),
          tile('Day Book', todayCount == null ? '…' : '$todayCount ${todayCount == 1 ? 'entry' : 'entries'}', ic: 'BookOpen', sub: "Today's entries · open the Day Book", page: 'Day Book', extra: {'date': today()}),
          tile('Challans', '${compC + pendC}', ic: 'Receipt', tone: pendC > 0 ? 'bad' : 'ok', sub: 'Challans in this period', pc: (pendC, compC), page: 'Challans', extra: {'tab': pendC > 0 ? 'pending' : 'all'}),
        ]),
        const SizedBox(height: 14),
        // round 75: desktop – 4 / 5 / 5 cards (Receipt, Payment, Outstanding ×2, Cash in hand · Bank, Net GST, Stock, Net
        // profit, Capital); phone – two to a row with Capital right next to Net profit
        if (!isPhone(context)) ...[
        CardGrid(cols: 5, minW: 170, equal: true, children: [
          tile('Receipt (received)', money(dd['receipts'] ?? 0), ic: 'ArrowDownLeft', tone: 'ok', sub: Api.gstOnly ? 'Bank ${money(rSplit['Bank'] ?? 0)}' : 'STP ${money(rSplit['Cash'] ?? 0)} · Bank ${money(rSplit['Bank'] ?? 0)}', pc: pc('receipt'), page: 'Customer Payments', extra: {'tab': n0(asMap(cn['receipt'])['pending']) > 0 ? 'pending' : 'approved'}),
          tile('Payment (paid)', money(dd['payments'] ?? 0), ic: 'ArrowUpRight', sub: Api.gstOnly ? 'Bank ${money(pSplit['Bank'] ?? 0)}' : 'STP ${money(pSplit['Cash'] ?? 0)} · Bank ${money(pSplit['Bank'] ?? 0)}', pc: pc('payment'), page: 'Supplier Payments', extra: {'tab': n0(asMap(cn['payment'])['pending']) > 0 ? 'pending' : 'approved'}),
          tile('Outstanding receivable', money(totalRecv),
              ic: 'Users', tone: totalRecv > 0.005 ? 'bad' : null, sub: totalRecv > 0.005 ? (Api.gstOnly ? 'GST ${money(r['gst'])}' : 'GST ${money(r['gst'])} · STP ${money(r['cash'])}') : 'No pending dues', page: 'Debtors & Creditors', extra: {'tab': 'recv'}),
          tile('Outstanding payable', money(totalPay),
              ic: 'Truck', tone: totalPay > 0.005 ? 'bad' : null, sub: totalPay > 0.005 ? (Api.gstOnly ? 'GST ${money(py['gst'])}' : 'GST ${money(py['gst'])} · STP ${money(py['cash'])}') : 'No pending payables', page: 'Debtors & Creditors', extra: {'tab': 'pay'}),
          if (!Api.gstOnly) // round 91: the STP account is shown in GST + STP view only
          tile('STP', money(dd['cash']),
              ic: 'Banknote', tone: n0(dd['cash']) < -0.005 ? 'bad' : null, sub: n0(dd['cheque']) != 0 ? 'Cheques in hand ${money(dd['cheque'])}' : 'Current STP balance', page: 'Ledger', extra: {'acct': 'Cash'}),
        ]),
        const SizedBox(height: 14),
        CardGrid(cols: capTile != null ? 5 : 4, minW: 170, equal: true, children: [
          tile('Bank balance', fmtBank(bBal),
              ic: 'Landmark',
              tone: bBal < -0.005 ? 'bad' : null,
              sub: bks.length > 1 ? '${bks.length} bank accounts' : (bks.isNotEmpty && truthy(bks[0]['name']) ? acc(db, bks[0]['id']) : (bks.length == 1 ? '1 bank account' : 'No bank accounts')),
              page: 'Bank Details'),
          tile('Net GST', money(gstNet.abs()) + (gstNet < -0.005 ? ' (ITC)' : ''),
              ic: 'Percent', tone: gstNet > 0.005 ? 'bad' : gstNet < -0.005 ? 'ok' : null, sub: 'Output ${money(gstOut)} · Input ${money(gstIn)}', page: 'GST Summary'),
          tile('Stock in godown', money(dd['stockValue']), ic: 'Package', sub: () {
            // round 10: piece products and sq.ft products counted apart (round 12 backend sends both; older ones are worked out here)
            final pcs = dd['stockQtyPcs'] != null ? n0(dd['stockQtyPcs']) : sum(productsOf(db).where((p) => !isSqUnit(p['unit'])), (p) => stockQtyFast(db, p['id']));
            final sqf = dd['stockQtySqft'] != null ? n0(dd['stockQtySqft']) : sum(productsOf(db).where((p) => isSqUnit(p['unit'])), (p) => stockQtyFast(db, p['id']));
            return 'Unit: ${numStr(r2(pcs))} pcs\nSq.ft: ${numStr(r2(sqf))} · ${numStr(n0(dd['products']))} products';
          }(), page: stockTilePage()),
          tile(hasNet ? 'Net profit' : 'Total profit', money(profitVal),
              ic: 'TrendingUp',
              tone: profitVal < -0.005 ? 'bad' : 'ok',
              sub: hasNet
                  ? 'Sales ${money(salesProfit)} − Exp ${money(dd['periodExpense'])} + Inc ${money(dd['periodIncome'])}'
                  : sale != 0
                  ? '${(profitVal / sale * 100).toStringAsFixed(1)}% margin on sales'
                  : 'Gross profit on sales',
              page: 'Reports',
              extra: {'tab': 'pl'}),
          if (capTile != null) capTile,
        ]),
        ] else ...[
        CardGrid(cols: 4, equal: true, children: [
          tile('Receipt (received)', money(dd['receipts'] ?? 0), ic: 'ArrowDownLeft', tone: 'ok', sub: Api.gstOnly ? 'Bank ${money(rSplit['Bank'] ?? 0)}' : 'STP ${money(rSplit['Cash'] ?? 0)} · Bank ${money(rSplit['Bank'] ?? 0)}', pc: pc('receipt'), page: 'Customer Payments', extra: {'tab': n0(asMap(cn['receipt'])['pending']) > 0 ? 'pending' : 'approved'}),
          tile('Payment (paid)', money(dd['payments'] ?? 0), ic: 'ArrowUpRight', sub: Api.gstOnly ? 'Bank ${money(pSplit['Bank'] ?? 0)}' : 'STP ${money(pSplit['Cash'] ?? 0)} · Bank ${money(pSplit['Bank'] ?? 0)}', pc: pc('payment'), page: 'Supplier Payments', extra: {'tab': n0(asMap(cn['payment'])['pending']) > 0 ? 'pending' : 'approved'}),
          tile('Outstanding receivable', money(totalRecv),
              ic: 'Users', tone: totalRecv > 0.005 ? 'bad' : null, sub: totalRecv > 0.005 ? (Api.gstOnly ? 'GST ${money(r['gst'])}' : 'GST ${money(r['gst'])} · STP ${money(r['cash'])}') : 'No pending dues', page: 'Debtors & Creditors', extra: {'tab': 'recv'}),
          tile('Outstanding payable', money(totalPay),
              ic: 'Truck', tone: totalPay > 0.005 ? 'bad' : null, sub: totalPay > 0.005 ? (Api.gstOnly ? 'GST ${money(py['gst'])}' : 'GST ${money(py['gst'])} · STP ${money(py['cash'])}') : 'No pending payables', page: 'Debtors & Creditors', extra: {'tab': 'pay'}),
        ]),
        const SizedBox(height: 14),
        CardGrid(cols: 5, minW: 190, equal: true, children: [
          if (!Api.gstOnly) // round 91: the STP account is shown in GST + STP view only
          tile('STP', money(dd['cash']),
              ic: 'Banknote', tone: n0(dd['cash']) < -0.005 ? 'bad' : null, sub: n0(dd['cheque']) != 0 ? 'Cheques in hand ${money(dd['cheque'])}' : 'Current STP balance', page: 'Ledger', extra: {'acct': 'Cash'}),
          tile('Bank balance', fmtBank(bBal),
              ic: 'Landmark',
              tone: bBal < -0.005 ? 'bad' : null,
              sub: bks.length > 1 ? '${bks.length} bank accounts' : (bks.isNotEmpty && truthy(bks[0]['name']) ? acc(db, bks[0]['id']) : (bks.length == 1 ? '1 bank account' : 'No bank accounts')),
              page: 'Bank Details'),
          tile('Net GST', money(gstNet.abs()) + (gstNet < -0.005 ? ' (ITC)' : ''),
              ic: 'Percent', tone: gstNet > 0.005 ? 'bad' : gstNet < -0.005 ? 'ok' : null, sub: 'Output ${money(gstOut)} · Input ${money(gstIn)}', page: 'GST Summary'),
          tile('Stock in godown', money(dd['stockValue']), ic: 'Package', sub: () {
            // round 10: piece products and sq.ft products counted apart (round 12 backend sends both; older ones are worked out here)
            final pcs = dd['stockQtyPcs'] != null ? n0(dd['stockQtyPcs']) : sum(productsOf(db).where((p) => !isSqUnit(p['unit'])), (p) => stockQtyFast(db, p['id']));
            final sqf = dd['stockQtySqft'] != null ? n0(dd['stockQtySqft']) : sum(productsOf(db).where((p) => isSqUnit(p['unit'])), (p) => stockQtyFast(db, p['id']));
            return 'Unit: ${numStr(r2(pcs))} pcs\nSq.ft: ${numStr(r2(sqf))} · ${numStr(n0(dd['products']))} products';
          }(), page: stockTilePage()),
          tile(hasNet ? 'Net profit' : 'Total profit', money(profitVal),
              ic: 'TrendingUp',
              tone: profitVal < -0.005 ? 'bad' : 'ok',
              sub: hasNet
                  ? 'Sales ${money(salesProfit)} − Exp ${money(dd['periodExpense'])} + Inc ${money(dd['periodIncome'])}'
                  : sale != 0
                  ? '${(profitVal / sale * 100).toStringAsFixed(1)}% margin on sales'
                  : 'Gross profit on sales',
              page: 'Reports',
              extra: {'tab': 'pl'}),
          if (capTile != null) capTile,
        ]),
        ],
        ],
        // round 45: Pending Actions – tap a card to open the list (Negative Stock / Incomplete Dealers tabs, each with Export)
        if (pa.isNotEmpty) ...[
          const SizedBox(height: 18),
          const Sec('Pending Actions'),
          CardGrid(cols: 4, equal: true, children: [
            tile('Negative stock', '${n0(pa['negativeStock']).toInt()}',
                ic: 'AlertTriangle', tone: n0(pa['negativeStock']) > 0 ? 'bad' : 'ok', sub: n0(pa['negativeStock']) > 0 ? 'Products with stock below zero' : 'No product below zero', page: 'Pending Actions', on: () => pendingEdit('stock', n0(pa['negativeStock']).toInt())),
            tile('Incomplete dealers', '${n0(pa['incompleteDealers']).toInt()}',
                ic: 'Users', tone: n0(pa['incompleteDealers']) > 0 ? 'bad' : 'ok', sub: 'GST parties missing phone, email, birthday or anniversary', page: 'Pending Actions', on: () => pendingEdit('dealers', n0(pa['incompleteDealers']).toInt())),
            // round 98: Incomplete products (left) and Waiting for your approval (right), on the next row on a phone
            if (pa.containsKey('incompleteProducts'))
              tile('Incomplete products', '${n0(pa['incompleteProducts']).toInt()}',
                  ic: 'Package', tone: n0(pa['incompleteProducts']) > 0 ? 'bad' : 'ok', sub: 'Missing HSN, name, selling price (sq.ft: Sq.Ft products only)', page: 'Pending Actions', on: () => pendingEdit('products', n0(pa['incompleteProducts']).toInt())),
            if (n0(cn['approvals']) > 0 || pa.containsKey('incompleteProducts'))
              tile(isAdmin(ctl.me) ? 'Waiting for your approval' : 'Waiting for the admin', '${n0(cn['approvals']).toInt()}', ic: 'CheckCircle', tone: n0(cn['approvals']) > 0 ? 'bad' : 'ok', sub: n0(cn['approvals']) > 0 ? 'Managers\' changes – they count after approval' : 'Nothing waiting', page: 'Approvals'),
          ]),
        ],
      ]);
    }
    // round 40: no challan list at the bottom of the Dashboard (Challans has its own page)
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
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
      return Container(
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
                num('Pending Challan', 'pendingChallans', C.bad),
              ]),
            ),
          ),
        ),
      );
    }

    // round 84: the cards follow the permission (the server sends only the groups this user may open)
    final showP = canOrder(me, 'pending') && (g.isEmpty || g.containsKey('pending'));
    final showS = canOrder(me, 'sph') && (g.isEmpty || g.containsKey('sph'));
    if (!showP && !showS) return const SizedBox.shrink();
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (showP) Expanded(child: card('Pending Challan', 'Pending Orders', 'pending', 'purple')),
      if (showP && showS) SizedBox(width: phone ? 8 : 14),
      if (showS) Expanded(child: card('SPH Orders', 'SPH Orders', 'sph', 'rose')),
      if (showP != showS) const Expanded(child: SizedBox.shrink()),
    ]);
  }
}


/// round 131 (desktop Dashboard): the debtors of the Due / Locked card – name, days, oldest unpaid challan and the
/// amount due; tap a name for its ledger
void openDueDebtors(String title, List<M> rows) => openModal<void>(
      (ctx) => rows.isEmpty
          ? const Empty(t: 'No debtors here', s: 'No debtor is in this step right now.')
          : Tbl(
              h: const ['Debtor', 'Area', 'Days due', 'Oldest unpaid', 'Amount due'],
              numCols: const {2, 4},
              onRow: (i) {
                Navigator.of(ctx).pop();
                openPartyLedger(rows[i]['id']);
              },
              rows: [
                for (final r in rows)
                  [
                    Who(str(r['name']), level: str(r['level']), tip: dueNoteOf(n0(r['days']).toInt(), r['since'])),
                    str(r['area']).ifEmpty('—'),
                    Text('${n0(r['days']).toInt()}', style: ts(w: FontWeight.w700, color: dueTone(str(r['level'])))),
                    dmy(r['since']),
                    money(r['amount']),
                  ]
              ],
            ),
      title: title,
      wide: true,
    );
