// Port of dash.jsx Dashboard (the Top debtors / creditors, Cash & bank and recent payments panels were removed on request).
// Every tile opens the page behind the number with the same dates and party; that page shows "Back to Dashboard".
import 'package:flutter/material.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'pending_actions.dart' show openPendingEdit;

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
  late M fl = _kept ?? {'from': range('month')[0], 'to': range('month')[1], 'party': ''};
  M? d;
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
      await DataLayer.whenSaved();
      ctl.loadOrderInfo(); // round 83: today's order counts (they change when a challan is approved)
      final x = await Api.report('day-book', {'tab': 'all', 'from': today(), 'to': today(), 'pageSize': 1});
      setS(() => todayCount = n0(x is Map ? x['total'] : 0).toInt());
    });
    final key = jsonOf([from, to, party]);
    want('dash', key, () async {
      await DataLayer.whenSaved();
      final x = await Api.report('dashboard', {'from': from, 'to': to, 'party': party});
      if (still('dash', key) && x is Map) setS(() => d = Map<String, dynamic>.from(x));
    });

    // round 54: Negative stock / Incomplete dealers – one item opens its Edit page straight away; several open the list,
    // where a tap opens that item's Edit page
    Future<void> pendingEdit(String tab, int n) async {
      void list() => ctl.go('Pending Actions', {'back': 'Dashboard', 'from': from, 'to': to, 'party': party, 'tab': tab});
      if (n != 1) return list();
      try {
        final r = await Api.report('pending-actions', {'tab': tab});
        final l = r is Map ? maps(tab == 'stock' ? r['negativeStock'] : r['incompleteDealers']) : const <M>[];
        if (l.length == 1) return openPendingEdit(tab, l.first, done: () { if (mounted) refresh(); });
      } catch (_) {}
      list();
    }

    Widget tile(String k, String v, {String? ic, String? sub, String? tone, String? page, M? extra, (int, int)? pc, VoidCallback? on}) => Stat(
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
      FilterBar(v: fl, c: setFl, parties: partiesOf(db), children: const [], compactDates: true), // round 66: From / To on one line (desktop app)
      // round 81: the two order group chats, for every user (Admins and Managers)
      _orderCards(context),
      const SizedBox(height: 14),
      Sec('Overview${party.isNotEmpty ? ' · ${pname(db, party)}' : ''}'),
    ];
    final dd = d;
    if (dd == null) {
      children.add(Column(children: [
        for (final n in [4, 5, 5]) ...[CardGrid(cols: n, children: [for (var i = 0; i < n; i++) const Stat(k: '', v: '', loading: true)]), const SizedBox(height: 14)],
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
      children.addAll([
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
          tile('Receipt (received)', money(dd['receipts'] ?? 0), ic: 'ArrowDownLeft', tone: 'ok', sub: 'Cash ${money(rSplit['Cash'] ?? 0)} · Bank ${money(rSplit['Bank'] ?? 0)}', pc: pc('receipt'), page: 'Customer Payments', extra: {'tab': n0(asMap(cn['receipt'])['pending']) > 0 ? 'pending' : 'approved'}),
          tile('Payment (paid)', money(dd['payments'] ?? 0), ic: 'ArrowUpRight', sub: 'Cash ${money(pSplit['Cash'] ?? 0)} · Bank ${money(pSplit['Bank'] ?? 0)}', pc: pc('payment'), page: 'Supplier Payments', extra: {'tab': n0(asMap(cn['payment'])['pending']) > 0 ? 'pending' : 'approved'}),
          tile('Outstanding receivable', money(totalRecv),
              ic: 'Users', tone: totalRecv > 0.005 ? 'bad' : null, sub: totalRecv > 0.005 ? 'GST ${money(r['gst'])} · Cash ${money(r['cash'])}' : 'No pending dues', page: 'Debtors & Creditors', extra: {'tab': 'recv'}),
          tile('Outstanding payable', money(totalPay),
              ic: 'Truck', tone: totalPay > 0.005 ? 'bad' : null, sub: totalPay > 0.005 ? 'GST ${money(py['gst'])} · Cash ${money(py['cash'])}' : 'No pending payables', page: 'Debtors & Creditors', extra: {'tab': 'pay'}),
          tile('Cash in hand', money(dd['cash']),
              ic: 'Banknote', tone: n0(dd['cash']) < -0.005 ? 'bad' : null, sub: n0(dd['cheque']) != 0 ? 'Cheques in hand ${money(dd['cheque'])}' : 'Current cash balance', page: 'Ledger', extra: {'acct': 'Cash'}),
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
          tile('Receipt (received)', money(dd['receipts'] ?? 0), ic: 'ArrowDownLeft', tone: 'ok', sub: 'Cash ${money(rSplit['Cash'] ?? 0)} · Bank ${money(rSplit['Bank'] ?? 0)}', pc: pc('receipt'), page: 'Customer Payments', extra: {'tab': n0(asMap(cn['receipt'])['pending']) > 0 ? 'pending' : 'approved'}),
          tile('Payment (paid)', money(dd['payments'] ?? 0), ic: 'ArrowUpRight', sub: 'Cash ${money(pSplit['Cash'] ?? 0)} · Bank ${money(pSplit['Bank'] ?? 0)}', pc: pc('payment'), page: 'Supplier Payments', extra: {'tab': n0(asMap(cn['payment'])['pending']) > 0 ? 'pending' : 'approved'}),
          tile('Outstanding receivable', money(totalRecv),
              ic: 'Users', tone: totalRecv > 0.005 ? 'bad' : null, sub: totalRecv > 0.005 ? 'GST ${money(r['gst'])} · Cash ${money(r['cash'])}' : 'No pending dues', page: 'Debtors & Creditors', extra: {'tab': 'recv'}),
          tile('Outstanding payable', money(totalPay),
              ic: 'Truck', tone: totalPay > 0.005 ? 'bad' : null, sub: totalPay > 0.005 ? 'GST ${money(py['gst'])} · Cash ${money(py['cash'])}' : 'No pending payables', page: 'Debtors & Creditors', extra: {'tab': 'pay'}),
        ]),
        const SizedBox(height: 14),
        CardGrid(cols: 5, minW: 190, equal: true, children: [
          tile('Cash in hand', money(dd['cash']),
              ic: 'Banknote', tone: n0(dd['cash']) < -0.005 ? 'bad' : null, sub: n0(dd['cheque']) != 0 ? 'Cheques in hand ${money(dd['cheque'])}' : 'Current cash balance', page: 'Ledger', extra: {'acct': 'Cash'}),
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
        // round 45: Pending Actions – tap a card to open the list (Negative Stock / Incomplete Dealers tabs, each with Export)
        if (pa.isNotEmpty) ...[
          const SizedBox(height: 18),
          const Sec('Pending Actions'),
          CardGrid(cols: 4, equal: true, children: [
            tile('Negative stock', '${n0(pa['negativeStock']).toInt()}',
                ic: 'AlertTriangle', tone: n0(pa['negativeStock']) > 0 ? 'bad' : 'ok', sub: n0(pa['negativeStock']) > 0 ? 'Products with stock below zero' : 'No product below zero', page: 'Pending Actions', on: () => pendingEdit('stock', n0(pa['negativeStock']).toInt())),
            tile('Incomplete dealers', '${n0(pa['incompleteDealers']).toInt()}',
                ic: 'Users', tone: n0(pa['incompleteDealers']) > 0 ? 'bad' : 'ok', sub: 'Missing company, GST, phone, email, birthday or anniversary', page: 'Pending Actions', on: () => pendingEdit('dealers', n0(pa['incompleteDealers']).toInt())),
            if (n0(cn['approvals']) > 0)
              tile(isAdmin(ctl.me) ? 'Waiting for your approval' : 'Waiting for the admin', '${n0(cn['approvals']).toInt()}', ic: 'CheckCircle', tone: 'bad', sub: 'Managers\' changes – they count after approval', page: 'Approvals'),
          ]),
        ],
      ]);
    }
    // round 40: no challan list at the bottom of the Dashboard (Challans has its own page)
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  /// round 81: Pending Orders / SPH Orders – how many orders wait in each group and how many are new for this user
  // round 83: Pending Orders / SPH Orders – today's counts only: Dispatch Pending · Pending Challans · Created Challans
  Widget _orderCards(BuildContext context) {
    final g = asMap(ctl.orderInfo['groups']);
    final phone = isPhone(context);
    Widget card(String page, String key, String tint) {
      final x = asMap(g[key]), t = asMap(x['today']);
      final loaded = x.isNotEmpty;
      Widget num(String l, String k, Color fg) => Expanded(
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: phone ? 6 : 10, vertical: phone ? 7 : 9),
              decoration: BoxDecoration(color: C.mutedBg, borderRadius: BorderRadius.circular(10)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                loaded
                    ? Text('${n0(t[k]).toInt()}', style: ts(size: phone ? 18 : 22, w: FontWeight.w800, color: fg, height: 1.1))
                    : const Skel(24, h: 20),
                const SizedBox(height: 2),
                Text(l, maxLines: 2, style: ts(size: phone ? 10.5 : 11.5, color: C.mu, w: FontWeight.w500, height: 1.2)),
              ]),
            ),
          );
      return Container(
        decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(14), boxShadow: C.sh),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => ctl.go(page, {'back': 'Dashboard'}),
            child: Container(
              padding: EdgeInsets.all(phone ? 12 : 16),
              decoration: BoxDecoration(border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Tile('MessageCircle', c: tint, box: phone ? 30 : 34, icon: phone ? 15 : 17, radius: 9),
                  const SizedBox(width: 10),
                  Expanded(child: Text(page, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: phone ? 13.5 : 15, w: FontWeight.w700))),
                  Text('Today', style: ts(size: 11, color: C.mu, w: FontWeight.w600)),
                ]),
                SizedBox(height: phone ? 10 : 12),
                Row(children: [
                  num('Dispatch Pending', 'dispatchPending', C.warn),
                  const SizedBox(width: 8),
                  num('Pending Challans', 'pendingChallans', C.bad),
                  const SizedBox(width: 8),
                  num('Created Challans', 'created', C.ok),
                ]),
              ]),
            ),
          ),
        ),
      );
    }

    return CardGrid(cols: 2, equal: true, children: [
      card('Pending Orders', 'pending', 'purple'),
      card('SPH Orders', 'sph', 'rose'),
    ]);
  }
}

