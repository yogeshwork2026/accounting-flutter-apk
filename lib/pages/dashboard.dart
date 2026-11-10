// Port of dash.jsx Dashboard (the Top debtors / creditors, Cash & bank and recent payments panels were removed on request).
// Every tile opens the page behind the number with the same dates and party; that page shows "Back to Dashboard".
import 'package:flutter/material.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/store.dart';
import '../ui/theme.dart' show phoneLayout;
import '../ui/widgets.dart';
import '../app/shell.dart' show createList;
import 'challans.dart';
import 'doc.dart' show openDoc;
import 'common.dart';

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
      final x = await Api.report('day-book', {'tab': 'all', 'from': today(), 'to': today(), 'pageSize': 1});
      setS(() => todayCount = n0(x is Map ? x['total'] : 0).toInt());
    });
    final key = jsonOf([from, to, party]);
    want('dash', key, () async {
      await DataLayer.whenSaved();
      final x = await Api.report('dashboard', {'from': from, 'to': to, 'party': party, '_': DateTime.now().millisecondsSinceEpoch});
      if (still('dash', key) && x is Map) setS(() => d = Map<String, dynamic>.from(x));
    });

    Widget tile(String k, String v, {String? ic, String? sub, String? tone, String? page, M? extra}) => Stat(
          k: k,
          v: v,
          ic: ic,
          sub: sub,
          tone: tone,
          on: page == null ? null : () => ctl.go(page, {'back': 'Dashboard', 'from': from, 'to': to, 'party': party, ...?extra}),
        );

    final children = <Widget>[
      // round 5: on phone the Refresh and New Challan buttons are gone (pull down / the + menu do the same)
      FilterBar(v: fl, c: setFl, parties: partiesOf(db), children: [
        if (!phoneLayout) Btn(refreshing ? 'Refreshing…' : 'Refresh', icon: 'RotateCcw', tip: 'Load the latest figures, keeping these filters', onTap: refreshing ? null : refresh),
        if (!phoneLayout && (ctl.me?['role'] == 'admin' || createList(ctl.me).any((c) => c[0] == 'challan')))
          Btn.primary('New Challan', icon: 'Plus', onTap: () async {
            await openDoc('challan');
            ctl.refreshLive(force: true);
          }),
      ]),
      Sec('Overview${party.isNotEmpty ? ' · ${pname(db, party)}' : ''}'),
    ];
    final dd = d;
    if (dd == null) {
      children.add(Column(children: [
        for (final n in [4, 4, 5]) ...[CardGrid(cols: n, children: [for (var i = 0; i < n; i++) const Stat(k: '', v: '', loading: true)]), const SizedBox(height: 14)],
      ]));
    } else {
      final r = asMap(dd['receivable']), py = asMap(dd['payable']), bks = maps(dd['banks']);
      double kindSum(String type, String Function(M v) acct, String kind) {
        final s = scope(db, from, to, party);
        return sum(maps(s['vouchers']).where((v) => v['type'] == type && modeKind(acct(v), v['chq']) == kind), (v) => n0(v['amt']));
      }

      final rSplit = dd['receiptSplit'] is Map ? asMap(dd['receiptSplit']) : {'Cash': kindSum('Receipt', (v) => str(v['dr']), 'Cash'), 'Bank': kindSum('Receipt', (v) => str(v['dr']), 'Bank')};
      final pSplit = dd['paymentSplit'] is Map ? asMap(dd['paymentSplit']) : {'Cash': kindSum('Payment', (v) => str(v['cr']), 'Cash'), 'Bank': kindSum('Payment', (v) => str(v['cr']), 'Bank')};
      final profitVal = n0(dd['profit']);
      final gstOut = n0(dd['gstOutput'] ?? asMap(dd['gst'])['output']), gstIn = n0(dd['gstInput'] ?? asMap(dd['gst'])['input']);
      final gstNet = dd['gstNet'] != null ? n0(dd['gstNet']) : (asMap(dd['gst'])['net'] != null ? n0(asMap(dd['gst'])['net']) : r2(gstOut - gstIn));
      final pendCount = n0(dd['pendChallans'] ?? challansOf(db).where((c) => c['status'] == 'Pending' && (party.isEmpty || eqId(c['party'], party))).length).toInt();
      final compCount = n0(dd['completedChallans']).toInt();
      final bBal = sum(bks, (b) => n0(b['bal']));
      String fmtBank(double v) => money(v.abs()) + (v < -0.005 ? ' (OD)' : '');
      final totalRecv = r['total'] != null ? n0(r['total']) : n0(r['gst']) + n0(r['cash']);
      final totalPay = py['total'] != null ? n0(py['total']) : n0(py['gst']) + n0(py['cash']);
      final sale = n0(dd['sale']);
      children.addAll([
        CardGrid(cols: 4, equal: true, children: [
          tile('Total sale', money(sale), ic: 'IndianRupee', sub: '${numStr(n0(dd['saleCount']))} challans · incl. GST', page: 'Sales Register'),
          tile('Total purchase', money(dd['purchase']), ic: 'ShoppingCart', sub: '${numStr(n0(dd['purchaseCount']))} purchase invoices', page: 'Purchases', extra: {'tab': 'ok'}),
          tile('Day Book', todayCount == null ? '…' : '$todayCount ${todayCount == 1 ? 'entry' : 'entries'}', ic: 'BookOpen', sub: "Today's entries · open the Day Book", page: 'Day Book', extra: {'date': today()}),
          tile('Challans', '${compCount + pendCount}', ic: 'Receipt', tone: pendCount > 0 ? 'bad' : 'ok', sub: '$pendCount pending · $compCount completed', page: 'Challans', extra: {'tab': pendCount > 0 ? 'pending' : 'all'}),
        ]),
        const SizedBox(height: 14),
        CardGrid(cols: 4, equal: true, children: [
          tile('Outstanding receivable', money(totalRecv),
              ic: 'Users', tone: totalRecv > 0.005 ? 'bad' : null, sub: totalRecv > 0.005 ? 'GST ${money(r['gst'])} · Cash ${money(r['cash'])}' : 'No pending dues', page: 'Debtors & Creditors', extra: {'tab': 'recv'}),
          tile('Outstanding payable', money(totalPay),
              ic: 'Truck', tone: totalPay > 0.005 ? 'bad' : null, sub: totalPay > 0.005 ? 'GST ${money(py['gst'])} · Cash ${money(py['cash'])}' : 'No pending payables', page: 'Debtors & Creditors', extra: {'tab': 'pay'}),
          tile('Net GST', money(gstNet.abs()) + (gstNet < -0.005 ? ' (ITC)' : ''),
              ic: 'Percent', tone: gstNet > 0.005 ? 'bad' : gstNet < -0.005 ? 'ok' : null, sub: 'Output ${money(gstOut)} · Input ${money(gstIn)}', page: 'GST Summary'),
          tile('Stock in godown', money(dd['stockValue']), ic: 'Package', sub: () {
            // round 10: piece products and sq.ft products counted apart (round 12 backend sends both; older ones are worked out here)
            final pcs = dd['stockQtyPcs'] != null ? n0(dd['stockQtyPcs']) : sum(productsOf(db).where((p) => !isSqUnit(p['unit'])), (p) => stockQty(db, p['id']));
            final sqf = dd['stockQtySqft'] != null ? n0(dd['stockQtySqft']) : sum(productsOf(db).where((p) => isSqUnit(p['unit'])), (p) => stockQty(db, p['id']));
            return 'Unit: ${numStr(r2(pcs))} pcs\nSq.ft: ${numStr(r2(sqf))} · ${numStr(n0(dd['products']))} products';
          }(), page: ctl.allowed().contains('Categories') ? 'Categories' : 'Products & Stocks'),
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
          tile('Receipt (received)', money(dd['receipts'] ?? 0), ic: 'ArrowDownLeft', tone: 'ok', sub: 'Cash ${money(rSplit['Cash'] ?? 0)} · Bank ${money(rSplit['Bank'] ?? 0)}', page: 'Customer Payments'),
          tile('Payment (paid)', money(dd['payments'] ?? 0), ic: 'ArrowUpRight', sub: 'Cash ${money(pSplit['Cash'] ?? 0)} · Bank ${money(pSplit['Bank'] ?? 0)}', page: 'Supplier Payments'),
          tile('Total profit', money(profitVal),
              ic: 'TrendingUp', tone: profitVal < -0.005 ? 'bad' : 'ok', sub: sale != 0 ? '${(profitVal / sale * 100).toStringAsFixed(1)}% margin on sales' : 'Gross profit on sales', page: 'Reports', extra: {'tab': 'pl'}),
        ]),
      ]);
    }
    children.addAll([
      const SizedBox(height: 14),
      AppCard(title: 'Challans', ic: 'Receipt', child: ChallanList(defaultTab: 'all', pageSize: 10, from: from, to: to, party: party, newBtn: false)),
    ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}

