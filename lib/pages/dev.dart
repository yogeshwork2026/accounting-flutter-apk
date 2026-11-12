// Development-only helpers (debug builds): open a screen directly for screenshots.
import 'challans.dart';
import '../app/ctl.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/widgets.dart';
import 'parties.dart';
import 'stock.dart';
import 'doc.dart';
import 'details.dart';
import 'print.dart';
import 'registry.dart';

void runDevAction(String a) {
  final db = store.db!;
  switch (a) {
    case 'cashledger':
      ctl.go('Ledger', {'acct': 'Cash'});
    case 'ledger':
      final p = partiesOf(db).where((p) => p['type'] != 'Supplier').first;
      openPartyLedger(p['id']);
    case 'newparty':
      openModal((ctx) => PartyForm(kind: 'Debtor', save: (_) {}), title: 'New Debtor', page: true, wide: true);
    case 'newproduct':
      openModal((ctx) => ProductForm(done: () {}), title: 'New product', page: true, wide: true);
    case 'sqcat': // round 10: Products & Stocks filtered on the first category that has Sq.Ft products
      final p = productsOf(db).where((p) => isSqUnit(p['unit'])).firstOrNull;
      if (p != null) ctl.go('Products & Stocks', {'cat': str(p['cid']), 'back': 'Categories'});
    case 'godown': // round 11: the Dashboard "Stock in godown" card
      Future.delayed(const Duration(seconds: 2), () => ctl.go('Categories', {'back': 'Dashboard'}));
    case 'addline': // round 11: new challan with the Add product sheet open (phone)
      openDoc('challan');
    case 'users':
      ctl.go('Users');
    case 'newchallan':
      openDoc('challan');
    case 'print':
      final c = challansOf(db).where((c) => stpOf(c) > 0).lastOrNull ?? challansOf(db).where((c) => c['bill'] == 'GST').lastOrNull ?? challansOf(db).last;
      openPrint(c, 'challan');
    case 'printsq':
      openPrint(challansOf(db).where((c) => maps(c['items']).any((i) => truthy(i['sqr']) && truthy(i['uu']))).last, 'challan');
    case 'printcash':
      openPrint(challansOf(db).where((c) => c['bill'] != 'GST' && c['status'] == 'Approved').last, 'challan');
    case 'cmdk':
      break;
    case 'toast':
      notify('Saved receipt RCP-0031');
      notify('Enter the amount');
    case 'noop': // a save with no change: must not send any write
      store.up((d) {});
    case 'gdpurchase': // what the purchase form saves for a non-admin user
      final pr = maps(db['products']).first, sup = partiesOf(db).where((p) => p['type'] == 'Supplier').first;
      store.up((d) {
        (d['purchases'] as List).add({
          'id': uid('B'), 'date': today(), 'pid': pr['id'], 'qty': 2, 'amt': 200, 'gst': 18, 'tax': 36, 'gd': myGd(d), 'sup': sup['id'], 'inv': uid('PI'),
          'invNo': nextNo(purchasesOf(d), 'PUR-${fy(today())}-', 'invNo'), 'billNo': 'T-1', 'mode': 'Multi', 'pays': [{'m': 'credit', 'amt': 0}], 'bill': 'GST', 'inter': false, 'round': 0,
          'part': 0, 'partMode': 'Cash', 'part2': 0, 'partMode2': 'Cash', 'advAmt': 0, 'advAmt2': 0, 'paidNow': 0, 'by': ctl.me?['name'], 'pend': true,
        });
      });
    case 'acceptlast': // the admin's Accept on the newest pending purchase
      final v = purchaseInvoices(db).where((p) => truthy(p['pend']) && !truthy(p['rej'])).lastOrNull;
      if (v != null) store.save((d) => acceptPurchase(d, str(v['id'] ?? v['key']), str(ctl.me?['name']))).then((ok) => trace('accept ${v['no']} ok=$ok'));
    case 'approveform': // the approval pop-up of the oldest pending GST challan (STP field)
      final c = challansOf(db).where((h) => h['status'] == 'Pending' && billOf(h) == 'GST').firstOrNull;
      if (c != null) openModal((ctx) => ApproveForm(c: c), title: 'Approve ${c['no']}');
    case 'approvestp': // approve the oldest pending GST challan with STP = 40% of its total
      final c = challansOf(db).where((h) => h['status'] == 'Pending' && billOf(h) == 'GST').firstOrNull;
      if (c != null) {
        final s = r2(total(c) * .4);
        store.save((d) => approveChallan(d, c['id'], str(ctl.me?['name']), stp: s)).then((ok) => trace('approvestp ${c['no']} party=${c['party']} total=${total(c)} stp=$s ok=$ok'));
      }
    case 'gdquote':
      final pr = maps(db['products']).first, cu = partiesOf(db).where((p) => p['type'] != 'Supplier').first;
      store.up((d) => (d['quotes'] as List).add({'id': uid('Q'), 'no': nextNo(quotesOf(d), 'QT-'), 'date': today(), 'party': cu['id'], 'bill': 'GST', 'inter': false, 'items': [{'pid': pr['id'], 'qty': 1, 'rate': 100, 'gst': 18}], 'status': 'Open'}));
    case 'addrows': // round 14 (phone): new challan with the Add products sheet holding 3 products, the last without a rate
      openDoc('challan');
      Future.delayed(const Duration(milliseconds: 900), () => devFillSheet());
    case 'exclusive': // round 14: a new challan switched to Exclusive GST
      openDoc('challan');
      Future.delayed(const Duration(milliseconds: 900), () => devFillSheet(exclusive: true));
    case 'norate': // round 14: a pending GST challan with one product without a rate, then its approval pop-up
      final ps = productsOf(db).where((p) => stockQtyFast(db, p['id']) > 20).take(2).toList(), cu = partiesOf(db).where((p) => p['type'] != 'Supplier').first;
      final id = uid('H');
      store.save((d) => (d['challans'] as List).add({
            'id': id, 'no': nextNo(challansOf(d), billPrefix('GST', today())), 'date': today(), 'at': now(), 'party': cu['id'], 'bill': 'GST', 'inter': false, 'inc': true, 'paid': 0, 'status': 'Pending', 'by': ctl.me?['name'],
            'items': [
              {'pid': ps[0]['id'], 'gd': myGd(d), 'qty': 4, 'rate': 1000, 'gst': 18},
              {'pid': ps[1]['id'], 'gd': myGd(d), 'qty': 6, 'rate': 0, 'gst': 18},
            ],
          })).then((_) {
        final c = challansOf(store.db!).firstWhere((h) => h['id'] == id);
        openModal((ctx) => ApproveForm(c: c), title: 'Approve challan ${c['no']}', maxWidth: 560);
      });
    case 'reopen': // round 15 (phone): 3 products added, then the sheet opened again from the 2nd line
      openDoc('challan');
      Future.delayed(const Duration(milliseconds: 900), devReopenSheet);
    case 'saleexcl': // round 15: a Sale without challan switched to Exclusive GST
      openDoc('sale');
      Future.delayed(const Duration(milliseconds: 900), () => devFillSheet(exclusive: true));
    case 'delivery': // round 16: a new Tax challan with a delivery charge
      openDoc('challan');
      Future.delayed(const Duration(milliseconds: 900), devDelivery);
    case 'deliverysave': // round 16: … saved, then printed
      openDoc('challan');
      Future.delayed(const Duration(milliseconds: 900), () => devDelivery(save: true));
      Future.delayed(const Duration(seconds: 9), () {
        final c = challansOf(store.db!).where((c) => n0(c['dlv']) > 0).lastOrNull;
        if (c != null) openPrint(c, 'challan');
      });
    case 'printdlv': // round 16: print of the newest challan with a delivery charge
      final c = challansOf(db).where((c) => n0(c['dlv']) > 0).lastOrNull;
      if (c != null) openPrint(c, 'challan');
    case 'sales':
      ctl.go('Sales');
    case 'salesave': // round 14: save a Sale without challan through the form, then show the Sales page
      openDoc('sale');
      Future.delayed(const Duration(milliseconds: 900), devSaveSale);
      Future.delayed(const Duration(seconds: 4), () => ctl.go('Sales'));
    default:
      if (a.startsWith('detail:')) {
        final k = a.substring(7);
        final row = switch (k) {
          'challan' => challansOf(db).where((c) => c['status'] == 'Approved' && billOf(c) == 'GST' && !truthy(c['ret'])).last,
          'debtor' => partiesOf(db).where((p) => p['type'] != 'Supplier').first,
          'creditor' => partiesOf(db).where((p) => p['type'] == 'Supplier').first,
          'product' => productsOf(db).where((p) => stockQtyFast(db, p['id']) > 0).first,
          'quote' => quotesOf(db).last,
          _ => vouchersOf(db).where((v) => v['type'] == (k == 'receipt' ? 'Receipt' : 'Payment')).last,
        };
        openDetail(k, row);
      }
      if (a.startsWith('create:')) createForm(a.substring(7))?.call();
  }
}
