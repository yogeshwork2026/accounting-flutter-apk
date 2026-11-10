// Development-only helpers (debug builds): open a screen directly for screenshots.
import 'challans.dart';
import '../app/ctl.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/widgets.dart';
import 'parties.dart';
import 'stock.dart';
import 'doc.dart';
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
    default:
      if (a.startsWith('create:')) createForm(a.substring(7))?.call();
  }
}
