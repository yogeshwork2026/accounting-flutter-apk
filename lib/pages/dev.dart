// Development-only helpers (debug builds): open a screen directly for screenshots.
import 'dart:io' show File, Platform, stderr;

import 'package:flutter/material.dart' show Navigator;

import 'challans.dart';
import 'global_search.dart' show openGlobalSearch, openHit, searchBook;
import 'entry_tabs.dart' show editRequest, RequestView;
import '../app/ctl.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/widgets.dart';
import 'parties.dart';
import 'purchases.dart' show openPurchaseForm, devFillPurchase, devPurchaseFreight, devPurchaseSet, openPurchaseView, askPurchaseCash;
import 'stock.dart';
import 'pending_actions.dart' show openPendingEdit;
import 'dashboard.dart' show stockTilePage;
import 'doc.dart';
import 'details.dart';
import 'bilty.dart' show devBiltyReady, cropBilty, openBiltyEditor, showBilty;
import 'dart:ui' as ui;
import 'party_picker.dart' show pickPartyPage;
import 'print.dart';
import 'registry.dart';
import '../core/api.dart';
import 'assistant.dart';
import 'payments.dart' show openEditRcpt, rcptRow, openEditPay;
import 'transfers.dart' show GeneralEntryForm;
import 'statement.dart' show openAccountStatement, openBottomForm;
import 'books.dart' show addCategory, HeadEntryForm;
import '../app/shell.dart' show openCreateMenu;
import 'product_picker.dart' show devPicker;
import 'admin_pages.dart' show devPerms;

void runDevAction(String a) {
  // round 25: AI Assistant script for screenshots: PLY_OPEN='ai:show debtors|new challan|#yes' (one message after another)
  if (a.startsWith('ai:')) {
    _aiScript(a.substring(3).split('|'));
    return;
  }
  // round 46: PLY_OPEN='go:<page>:<tab>' opens a page on one of its tabs (Pending / Approved / Deleted)
  if (a.startsWith('go:')) {
    final p = a.split(':');
    ctl.go(p[1], {'tab': p.length > 2 ? p[2] : ''});
    return;
  }
  // round 87: PLY_OPEN='alter87:<module>' opens the Approvals page's Alter of the first pending request of that module
  if (a.startsWith('alter87:')) {
    final mod = a.substring(8);
    Future.delayed(const Duration(seconds: 1), () async {
      final r = await Api.api('/approvals', params: {'status': 'Pending', 'module': mod});
      final l = maps(r is Map ? r['rows'] : r);
      if (l.isEmpty) return;
      final d = asMap(await Api.api('/approvals/${l.first['batch']}'));
      Api.alters = str(d['batch']);
      try {
        await editRequest(mod, d, alter: true);
      } finally {
        Api.alters = null;
      }
    });
    return;
  }
  // round 87: PLY_OPEN='ledger87:<party name>' opens that party's ledger (the Admin sees Edit on every entry)
  if (a.startsWith('ledger87:')) {
    Future.delayed(const Duration(seconds: 1), () {
      final p = partiesOf(store.db!).where((x) => str(x['name']) == a.substring(9)).firstOrNull;
      if (p != null) openPartyLedger(p['id']);
      // PLY_STAGE=edit: the Edit of its first entry too
      if (p != null && Platform.environment['PLY_STAGE'] == 'edit') {
        Future.delayed(const Duration(seconds: 3), () async {
          final r = await Api.report('ledger', {'account': 'P:${p['id']}', 'order': 'asc', 'pageSize': 5});
          final l = maps(r is Map ? r['rows'] : r);
          if (l.isNotEmpty) editLedgerTxn(l.first);
        });
      }
    });
    return;
  }
  // round 46: PLY_OPEN='req46:<module>:view|edit' opens the first pending request of that module (screenshots)
  if (a.startsWith('req46:')) {
    final p = a.split(':');
    Future.delayed(const Duration(seconds: 1), () async {
      final r = await Api.api('/approvals', params: {'status': 'Pending', 'module': p[1]});
      final l = maps(r is Map ? r['rows'] : r);
      if (l.isEmpty) return;
      final d = asMap(await Api.api('/approvals/${l.first['batch']}'));
      if (p[2] == 'edit') {
        Api.replaces = str(d['batch']);
        await editRequest(p[1], d);
        Api.replaces = null;
      } else {
        await openModal((ctx) => RequestView(d: d, module: p[1]), title: 'Waiting for approval', maxWidth: 720);
      }
    });
    return;
  }
  // round 48: PLY_OPEN='editpay48:<PAY no>' opens Edit payment of that payment (screenshots)
  if (a.startsWith('editpay48:')) {
    final no = a.substring(10);
    Future.delayed(const Duration(seconds: 2), () {
      final v = vouchersOf(store.db!).where((z) => z['vno'] == no).firstOrNull;
      if (v != null) openEditPay(v);
    });
    return;
  }
  // round 58: PLY_OPEN='bilty58:<challan no>' opens View Challan, 'bilty58share:<no>' the Bilty view (screenshots)
  if (a.startsWith('bilty58')) {
    devBiltyReady();
    final no = a.substring(a.indexOf(':') + 1);
    Future.delayed(const Duration(seconds: 2), () {
      final c = challansOf(store.db!).where((x) => x['no'] == no).firstOrNull;
      if (c == null) return;
      if (a.startsWith('bilty58share')) return showBilty('http://localhost:4057/none.jpg', title: 'Bilty · $no', c: c);
      openDetail('challan', c);
    });
    return;
  }
  // round 89: PLY_OPEN='search89:<text>' the Dashboard's global search with <text> typed; 'search89open:<module>:<text>'
  // opens that module's first result (screenshots)
  if (a.startsWith('search89')) {
    Future.delayed(const Duration(seconds: 3), () {
      final parts = a.split(':');
      if (parts[0] == 'search89') return openGlobalSearch(parts.sublist(1).join(':'));
      final hits = searchBook(store.db!, parts.sublist(2).join(':'))[parts[1]] ?? const [];
      if (hits.isNotEmpty) openHit(hits.first);
    });
    return;
  }
  final db = store.db!;
  switch (a) {
    case 'split41': // round 41: Edit of an approved Tax challan – GST bill amount and Cash part
      final h = challansOf(db).where((c) => c['status'] == 'Approved' && billOf(c) == 'GST' && !truthy(c['ret']) && !truthy(c['direct'])).first;
      Future.delayed(const Duration(seconds: 2), () => openDoc('challan', init: h));
    case 'expense41': // round 41: a new expense from the bottom – the Save row pinned at the bottom
      Future.delayed(const Duration(seconds: 2), () => openBottomForm('New expense', (ctx, close) => HeadEntryForm(kind: 'Expense', onSaved: (_) => close(), onCancel: close)));
    case 'tabs44': // round 44: Purchases › Accepted, then Pending approval and back a few times (the list must fill)
    case 'ctabs44': // … the same on Challans
      ctl.go(a == 'tabs44' ? 'Purchases' : 'Challans', a == 'tabs44' ? {'tab': 'ok'} : null);
      Future.delayed(const Duration(seconds: 4), () async {
        for (final v in a == 'tabs44' ? ['pend', 'ok', 'pend', 'ok', 'pend'] : ['approved', 'pending', 'approved', 'pending']) {
          stderr.writeln('[tab] $v');
          tabSwitched();
          TabsBar.dev.last.c(v);
          await Future.delayed(const Duration(milliseconds: 1200));
        }
      });
    case 'pdet44': // round 44: details of the newest accepted purchase (total quantity, real payments)
      final v = purchaseInvoices(db).where((x) => !truthy(x['pend']) && !truthy(x['rej'])).lastOrNull;
      if (v != null) Future.delayed(const Duration(seconds: 2), () => openDetail('purchase', {...v, 'lines': maps(v['lines'])}));
    case 'pedit44': // round 44: edit of the newest accepted purchase – Qty × Per rate and Total rate
      final v = purchaseInvoices(db).where((x) => !truthy(x['pend']) && !truthy(x['rej'])).lastOrNull;
      if (v != null) Future.delayed(const Duration(seconds: 2), () => openPurchaseForm(init: {...v, 'key': v['key'] ?? v['id'], 'lines': maps(v['lines'])}));
    case 'pprint44': // round 44: print preview of a purchase – no Share button
      final v = purchaseInvoices(db).where((x) => !truthy(x['pend']) && !truthy(x['rej'])).lastOrNull;
      if (v != null) Future.delayed(const Duration(seconds: 2), () => openPurchaseView({...v, 'lines': maps(v['lines'])}));
    case 'pdel42': // round 42: Purchases › Deleted tab
      ctl.go('Purchases', {'tab': 'deleted'});
    case 'plist42': // round 42: Purchases › Accepted, with Edit and Delete
      ctl.go('Purchases', {'tab': 'ok'});
    case 'bankst': // round 39: a bank's statement page
      Future.delayed(const Duration(seconds: 2), () => openAccountStatement(str(banks(db).first['id'])));
    case 'cashledger':
      ctl.go('Ledger', {'acct': 'Cash'});
    case 'ledger':
      final p = partiesOf(db).where((p) => p['type'] != 'Supplier').first;
      openPartyLedger(p['id']);
    case 'newparty':
      openModal(
        (ctx) => PartyForm(kind: 'Debtor', save: (_) {}),
        title: 'New Debtor',
        page: true,
        wide: true,
      );
    case 'partyopt': // round 26: New Debtor / New Creditor after Save on an empty form – Email and GST no show no error
      openModal(
        (ctx) => PartyForm(kind: str(Platform.environment['PLY_KIND']).ifEmpty('Debtor'), save: (_) {}, showErr: true),
        title: 'New ${str(Platform.environment['PLY_KIND']).ifEmpty('Debtor')}',
        page: true,
        wide: true,
      );
    case 'rcptcard': // round 27: the Dashboard Receipt card
      Future.delayed(
        const Duration(seconds: 3),
        () => ctl.go('Customer Payments', {
          'back': 'Dashboard',
          'from': range('month')[0],
          'to': range('month')[1],
          'party': '',
        }),
      );
    case 'pur50inc' || 'pur50exc': // round 50: a new purchase, no supplier bill no., Inclusive / Exclusive GST
      openPurchaseForm();
      Future.delayed(const Duration(seconds: 2), () => devFillPurchase?.call(a == 'pur50inc'));
    case 'pa98' || 'pa98edit': // round 98: Pending Actions › Incomplete Products (and the Edit product page of the first one)
      ctl.go('Pending Actions', {'back': 'Dashboard', 'tab': 'products'});
      if (a == 'pa98edit') {
        Future.delayed(const Duration(seconds: 3), () async {
          final r = await Api.report('pending-actions', {'tab': 'products'});
          final l = maps(r['incompleteProducts']);
          if (l.isNotEmpty) openPendingEdit('products', l.first);
        });
      }
    case 'pa54stock' || 'pa54dealer': // round 54: tapping a Pending Actions row opens its Edit page
      final tab = a == 'pa54stock' ? 'stock' : 'dealers';
      ctl.go('Pending Actions', {'back': 'Dashboard', 'tab': tab});
      Future.delayed(const Duration(seconds: 3), () async {
        final r = await Api.report('pending-actions', {'tab': tab});
        final l = maps(tab == 'stock' ? r['negativeStock'] : r['incompleteDealers']);
        if (l.isNotEmpty) {
          openPendingEdit(tab, l.first);
        } else if (tab == 'stock' && productsOf(store.db!).isNotEmpty) {
          openPendingEdit(tab, {'id': productsOf(store.db!).first['id'], 'qty': -5});
        }
      });
    case 'pur55': // round 55: a new GST purchase with ₹200 claim discount and ₹500 cash for party
      openPurchaseForm();
      Future.delayed(const Duration(seconds: 2), () {
        devFillPurchase?.call(false);
        Future.delayed(const Duration(milliseconds: 400), () => devPurchaseSet?.call({'disc': '200', 'discMode': '₹', 'stp': '500', 'dlv': ''}));
      });
    case 'pur53frt': // round 53: a new GST purchase with ₹250 freight
      openPurchaseForm();
      Future.delayed(const Duration(seconds: 2), () {
        devFillPurchase?.call(false);
        Future.delayed(const Duration(milliseconds: 400), () => devPurchaseFreight?.call('250'));
      });
    case 'pur52cash': // round 52: Approve purchase – cash ₹500 of ₹5,000, GST ₹4,500
      Future.delayed(const Duration(seconds: 2), () => askPurchaseCash({'no': 'PUR-0042', 'total': 5000, 'stp': 500, 'bill': 'GST'}));
    case 'purchro': // round 27: a new purchase – the round off is filled by itself
      openPurchaseForm();
      Future.delayed(const Duration(seconds: 2), () => devFillPurchase?.call());
    case 'dashtoday': // round 27: Dashboard on Today, then the Challans card
      ctl.go('Challans', {'back': 'Dashboard', 'from': today(), 'to': today(), 'party': '', 'tab': 'pending'});
    case 'dashmonth':
      ctl.go('Challans', {
        'back': 'Dashboard',
        'from': range('month')[0],
        'to': range('month')[1],
        'party': '',
        'tab': 'pending',
      });
    case 'salero': // round 27: a new Sale without challan – rounded to the rupee like a challan
      openDoc('sale');
      Future.delayed(const Duration(milliseconds: 1500), devDelivery);
    case 'newproduct':
      openModal((ctx) => ProductForm(done: () {}), title: 'New product', page: true, wide: true);
    case 'sqcat': // round 10: Products & Stocks filtered on the first category that has Sq.Ft products
      final p = productsOf(db).where((p) => isSqUnit(p['unit'])).firstOrNull;
      if (p != null) ctl.go('Products & Stocks', {'cat': str(p['cid']), 'back': 'Categories'});
    case 'godown': // round 11: the Dashboard "Stock in godown" card (round 23: the card's own target, for the role logged in)
      Future.delayed(const Duration(seconds: 2), () => ctl.go(stockTilePage(), {'back': 'Dashboard'}));
    case 'addline': // round 11: new challan with the Add product sheet open (phone)
      openDoc('challan');
    case 'users':
      ctl.go('Users');
    case 'inc29': // round 29: product with selling price ₹100 on an Inclusive / Exclusive / Cash challan
    case 'exc29':
    case 'cash29':
    case 'excinc29':
      openDoc('challan');
      devRate29(str(Platform.environment['PLY_CODE']).ifEmpty('P-1115'), {'inc29': '', 'exc29': 'exc', 'cash29': 'cash', 'excinc29': 'exc-inc'}[a]!);
    case 'addcat40': // round 40: Expenses › Categories › Add category (a form from the bottom)
      Future.delayed(const Duration(seconds: 3), () => addCategory({}, 'Expense'));
    case 'create40': // round 40: the Create menu (phone: the sheet)
      Future.delayed(const Duration(seconds: 3), () => openCreateMenu());
    case 'tour40': // round 40: go back and forth between pages (to count the API calls)
      Future.delayed(const Duration(seconds: 4), () async {
        for (final pg in ['Customer Payments', 'Expenses', 'Dashboard', 'Customer Payments', 'Expenses', 'Dashboard', 'Receivables', 'Dashboard', 'Receivables']) {
          stderr.writeln('[page] $pg');
          ctl.go(pg);
          await Future.delayed(const Duration(milliseconds: 1500));
        }
      });
    case 'save40': // round 40: save an expense through the API, then come back to the page (optimistic update)
      Future.delayed(const Duration(seconds: 4), () async {
        stderr.writeln('[save] expense');
        await Api.vouchers.create({'date': today(), 'type': 'Expense', 'dr': 'Expense', 'cr': 'Cash', 'amt': 1, 'nar': 'round 40 test', 'cat': 'Salary'});
        await store.up();
        stderr.writeln('[save] done');
      });
    case 'tabs31': // round 31: press every tab of the page, then go back and forth (to count API calls / see flicker)
      Future.delayed(const Duration(seconds: 3), () async {
        final t0 = TabsBar.dev.isEmpty ? null : TabsBar.dev.last;
        if (t0 == null) return;
        final vs = [for (final x in t0.o.take(4)) x.first];
        for (final v in [...vs.skip(1), vs.first, ...vs.skip(1), vs.first]) {
          stderr.writeln('[tab] $v');
          tabSwitched();
          (TabsBar.dev.lastWhere((t) => t.o.first.first == t0.o.first.first)).c(v);
          await Future.delayed(const Duration(milliseconds: 900));
        }
      });
    case 'pick30':
    case 'pick30t':
      openDoc('challan');
      devPick30(tick: a == 'pick30t');
    case 'aidoc30': // round 30: a PDF attached in the AI chat → "Create a challan from this document" → details → (yes) form
    case 'aidoc30y':
      AiChat.i.newChat();
      ctl.go('AI Assistant');
      Future.delayed(const Duration(seconds: 2), () async {
        final f = File(str(Platform.environment['PLY_DOC']));
        AiChat.i.devAttach(f.uri.pathSegments.last, await f.readAsBytes());
        await Future.delayed(const Duration(milliseconds: 800));
        AiChat.i.send('Create a challan from this document');
        if (a == 'aidoc30y') {
          await Future.delayed(const Duration(seconds: 4));
          AiChat.i.send('Yes, fill the challan');
        }
      });
    case 'aiimg33': // round 33: a photo attached → "stock add karna hai" → the details read from it (purchase)
    case 'aiask33': // … or "Maine image diya na, isme kya hai?" → the AI's answer about the photo
      AiChat.i.newChat();
      ctl.go('AI Assistant');
      Future.delayed(const Duration(seconds: 2), () async {
        final f = File(str(Platform.environment['PLY_DOC']));
        AiChat.i.devAttach('Photo 14:47', await f.readAsBytes());
        await Future.delayed(const Duration(milliseconds: 800));
        AiChat.i.send(a == 'aiimg33' ? 'stock add karna hai' : 'Maine image diya na, isme kya kya hai aur total kitna hai?');
      });
    case 'nobill': // round 28: a new challan before the challan type is picked – Add product is disabled
      openDoc('challan');
    case 'swap0': // round 28: edit a challan › pencil on a product – Change product with it shown selected
    case 'swap1':
    case 'swap2':
      final c = challansOf(db).where((c) => maps(c['items']).length > 1).last;
      openDoc('challan', init: c);
      devChangeLine(step: int.parse(a.substring(4)));
    case 'swapdone': // … and Replace pressed: the line has the new product, same qty
      final c = challansOf(db).where((c) => maps(c['items']).length > 1).last;
      openDoc('challan', init: c);
      devChangeLine(step: 2);
      Future.delayed(const Duration(milliseconds: 6000), () {
        final pk = devPicker, one = pk?.widget.one;
        if (pk != null && pk.mounted && one?.id != null) Navigator.of(pk.context).pop(one!.id);
      });
    case 'ledger28': // round 28: the ledger PDF of the party with a split (GST + cash) tax challan
      final c = challansOf(db).where((c) => stpOf(c) > 0).last;
      final p = partyById(db, c['party'])!;
      Api.report('ledger', {'account': 'P:${p['id']}', 'pageSize': 'all', 'order': 'asc'}).then((r) {
        final all = maps(asMap(r)['rows']);
        final cols = ledgerPdfCols(all);
        openTablePdf(
          'ledger-${p['name']}',
          [str(firstSettings(store.db!)?['name']), 'Ledger: ${p['name']}'],
          LEDGER_PDF_HEAD,
          cols.rows,
          foot: ['', 'Total / closing', ...cols.totals, ''],
          right: const {2, 3, 4, 5, 6},
        );
      });
    case 'perms45': // round 45: Users › Permissions – Add / View / Edit / Delete of a manager
      ctl.go('Users');
      Future.delayed(const Duration(seconds: 3), () => devPerms?.call('mg2'));
    case 'ge50' || 'ge50save' || 'ge50full': // round 50: one General Entry split – To party ₹1,000, From party ₹400 (₹600 left)
      final ps = partiesOf(db).toList();
      final cu = ps.where((p) => p['type'] != 'Supplier').first, sups = ps.where((p) => p['type'] == 'Supplier').take(2).toList();
      final heads = asList(asMap(db['heads'])['expCats']);
      Future.delayed(const Duration(seconds: 2), () => openBottomForm('New general entry', (ctx, close) => GeneralEntryForm(
            onSaved: (_) => close(),
            onCancel: close,
            devFrom: str(cu['id']),
            devAmt: '1000',
            devSave: a == 'ge50save',
            devLines: [
              {'kind': 'party', 'to': str(sups[0]['id']), 'amt': '400'},
              if (a == 'ge50full') ...[
                {'kind': 'party', 'to': str(sups[1]['id']), 'amt': '300'},
                {'kind': 'expense', 'head': heads.isNotEmpty ? str(heads.first) : 'Electricity', 'amt': '300'},
              ],
            ],
          )));
    case 'ge60' || 'ge60save' || 'ge60ok' || 'ge60empty': // round 60: From parties on top, To parties / Expenses below
      final ps = partiesOf(db).toList();
      final cus = ps.where((p) => p['type'] != 'Supplier').take(2).toList(), sups = ps.where((p) => p['type'] == 'Supplier').take(2).toList();
      final heads = asList(asMap(db['heads'])['expCats']);
      Future.delayed(const Duration(seconds: 2), () => openBottomForm('New general entry', (ctx, close) => GeneralEntryForm(
            onSaved: (_) => close(),
            onCancel: close,
            devSave: a == 'ge60save',
            devFroms: a == 'ge60empty'
                ? null
                : [
                    {'from': str(cus[0]['id']), 'amt': '1000'},
                    {'from': str(cus[1]['id']), 'amt': '500'},
                  ],
            devLines: a == 'ge60empty'
                ? null
                : [
                    {'kind': 'party', 'to': str(sups[0]['id']), 'amt': '800'},
                    if (sups.length > 1) {'kind': 'party', 'to': str(sups[1]['id']), 'amt': '400'},
                    {'kind': 'expense', 'head': heads.isNotEmpty ? str(heads.first) : 'Electricity', 'amt': a == 'ge60ok' ? '300' : '200'},
                  ],
          )));
    case 'ge60detail': // round 60: the view of the last entry with several From parties
      final ge = vouchersOf(db).where(isGE).toList();
      final v = ge.where((v) => truthy(v['ref']) && ge.where((x) => x['ref'] == v['ref']).map((x) => x['cr']).toSet().length > 1).lastOrNull;
      if (v != null) openTxn({'type': 'Journal', 'id': v['id'], 'ref': v['ref']});
    case 'ge50ledger' || 'ge50detail': // round 50: the main party's ledger (one line) / the distribution of that line
      final v = vouchersOf(db).where((v) => isGE(v) && RegExp(r'\(line 1 of \d+').hasMatch(str(v['nar']))).lastOrNull;
      if (v != null) {
        if (a == 'ge50ledger') {
          openPartyLedger(str(v['cr']).substring(2));
        } else {
          openTxn({'type': 'Journal', 'id': v['id'], 'ref': v['ref']});
        }
      }
    case 'ge50line': // round 50: a From party's ledger – only its own amount
      final v = vouchersOf(db).where((v) => isGE(v) && RegExp(r'\(line 1 of \d+').hasMatch(str(v['nar'])) && str(v['dr']).startsWith('P:')).lastOrNull;
      if (v != null) openPartyLedger(str(v['dr']).substring(2));
    case 'ge45': // round 45: General Entry – Party to Expense
      Future.delayed(const Duration(seconds: 2), () => openBottomForm('New general entry', (ctx, close) => GeneralEntryForm(onSaved: (_) => close(), onCancel: close, devKind: 'expense')));
    case 'bilty56view' || 'bilty56crop' || 'bilty56edit': // round 56: View Challan Add / Edit Bilty, the Crop step, the editor
      devBiltyReady();
      final c = challansOf(db).where((c) => c['status'] == 'Approved' && !truthy(c['ret']) && !truthy(c['direct'])).lastOrNull;
      Future.delayed(const Duration(seconds: 2), () async {
        if (c == null) return;
        if (a == 'bilty56view') return openDetail('challan', c);
        if (a == 'bilty56edit') return openBiltyEditor(c);
        // a sample "photo" for the Crop step
        final rec = ui.PictureRecorder();
        final cv = ui.Canvas(rec);
        cv.drawRect(const ui.Rect.fromLTWH(0, 0, 900, 600), ui.Paint()..color = const ui.Color(0xFF8D9AA6));
        cv.drawRect(const ui.Rect.fromLTWH(140, 90, 620, 420), ui.Paint()..color = const ui.Color(0xFFFFFDF5));
        for (var i = 0; i < 9; i++) {
          cv.drawRect(ui.Rect.fromLTWH(180, 140 + i * 38.0, i.isEven ? 520 : 380, 12), ui.Paint()..color = const ui.Color(0xFF3B4A5A));
        }
        final img = await rec.endRecording().toImage(900, 600);
        final png = (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
        cropBilty(png);
      });
    case 'bilty45': // round 45: Edit of a challan – the Bilty photo box
      final h = challansOf(db).where((c) => c['status'] == 'Pending' && !truthy(c['direct'])).lastOrNull ?? challansOf(db).last;
      Future.delayed(const Duration(seconds: 2), () => openDoc('challan', init: h));
    case 'pprint45': // round 45: print preview of a purchase – Total Qty in bold
      final v = purchaseInvoices(db).where((x) => !truthy(x['pend']) && !truthy(x['rej'])).lastOrNull;
      if (v != null) Future.delayed(const Duration(seconds: 2), () => openPurchaseView({...v, 'lines': maps(v['lines'])}));
    case 'cprint45': // round 45: print preview of a challan – Total Qty in bold
      final h = challansOf(db).where((c) => c['status'] == 'Approved' && !truthy(c['ret'])).last;
      Future.delayed(const Duration(seconds: 2), () => openPrint(h, 'challan'));
    case 'perms28': // round 28: Users › Permissions of the manager – the new Products & Stock tick
      ctl.go('Users');
      Future.delayed(const Duration(seconds: 3), () => devPerms?.call('suresh'));
    case 'ledgerscr28': // round 28: that party's ledger on screen
      final c = challansOf(db).where((c) => stpOf(c) > 0).last;
      openPartyLedger(c['party']);
    case 'draft36': // round 36: picker Back keeps the products; the form left without saving comes back as a draft
      openDoc('challan');
      devDraft36();
    case 'pickback36': // round 36: … only the picker part (the form after Back on the picker)
      openDoc('challan');
      devDraft36(reopen: false);
    case 'setup36': // round 36: Account › Printing setup
      openPrintSetup();
    case 'print36': // round 36: the print preview with the paper dropdown (paper from Printing setup)
      final c = challansOf(db).where((c) => c['bill'] == 'GST' && c['status'] == 'Approved').lastOrNull ?? challansOf(db).last;
      openPrint(c, 'challan');
    case 'approved36': // round 36: Challans › Approved (phone: the ⋮ menu has Delete at the end)
      ctl.go('Challans', {'tab': 'approved'});
    case 'deleted36': // round 36: Challans › Deleted
      ctl.go('Challans', {'tab': 'deleted'});
    case 'detail36': // round 36: Challan details – the invoice-style product list
      final c = challansOf(db).where((c) => c['status'] == 'Approved' && maps(c['items']).length >= 3).lastOrNull ?? challansOf(db).last;
      openChallanNo(str(c['no']), id: str(c['id']), party: str(c['party']));
    case 'newchallan':
      openDoc('challan');
    // ── round 38 ──
    case 'disc38': // a new Tax challan with two products and a 10% discount
      openDoc('challan');
      Future.delayed(const Duration(milliseconds: 1500), devDiscount38);
    case 'approve38': // the approval of a pending challan of a customer who has an advance (not adjusted)
      final c = challansOf(db).where((h) => h['status'] == 'Pending' && advance(db, h['party'], billOf(h)) > 0.005).firstOrNull ??
          challansOf(db).where((h) => h['status'] == 'Pending').firstOrNull;
      if (c != null) openModal((ctx) => ApproveForm(c: c), title: 'Approve ${c['no']}');
    case 'move38': // Edit receipt with another customer picked
      final v = vouchersOf(db).where((v) => v['type'] == 'Receipt' && v['dr'] != v['cr'] && str(v['cr']).startsWith('P:')).last;
      final to = partiesOf(db).where((p) => p['type'] != 'Supplier' && 'P:${p['id']}' != v['cr']).first;
      openEditRcpt(rcptRow(v, allocations(db)), movTo: str(to['id']));
    case 'ge38': // General entry: one party pays three parties
      final ps = partiesOf(db).toList();
      final sups = ps.where((p) => p['type'] == 'Supplier').take(3).toList();
      ctl.go('General Entry', {});
      Future.delayed(const Duration(milliseconds: 600), () => openModal(
            (ctx) => AppCard(
              title: 'New general entry',
              ic: 'Repeat',
              child: GeneralEntryForm(devLines: [
                for (var i = 0; i < sups.length; i++) {'to': str(sups[i]['id']), 'amt': ['25000', '12000', '8000'][i]},
              ]),
            ),
            title: 'General entry (party to party)',
            page: true,
            wide: true,
          ));
    case 'expense38': // an expense opened from the list
      final v = vouchersOf(db).where((v) => v['type'] == 'Expense').last;
      openDetail('entry', v);
    case 'contra38': // a transfer (contra) opened from a ledger / day book
      final v = vouchersOf(db).where((v) => v['type'] == 'Contra').lastOrNull;
      if (v != null) openTxn({'type': 'Contra', 'id': v['id'], 'ref': v['ref']});
    case 'gegroup38': // a general entry that paid several parties
      final v = vouchersOf(db).where((v) => isGE(v) && RegExp(r'^GE-\d+-\d+$').hasMatch(str(v['ref']))).lastOrNull;
      if (v != null) openTxn({'type': 'Journal', 'id': v['id'], 'ref': v['ref']});
    case 'rcptdetail38': // a receipt's details (Edit / move button)
      final v = vouchersOf(db).where((v) => v['type'] == 'Receipt' && v['dr'] != v['cr']).last;
      openTxn({'type': 'Receipt', 'id': v['id'], 'ref': v['ref']});
    case 'multipick': // round 22: Add challan › product page with 3 products ticked (− qty +, Cancel / Add at the bottom)
      openDoc('challan');
      devMultiPick();
    case 'multiadd': // … and Add pressed: the products on the form with Qty / Rate only and Total Qty at the bottom
      openDoc('challan');
      devMultiPick(add: true);
      Future.delayed(const Duration(milliseconds: 5200), () {
        final p = partiesOf(store.db!)
            .where((p) => p['type'] != 'Supplier' && dueStop(store.db!, p['id']).isEmpty)
            .first;
        devSetParty(str(p['id']));
      });
    case 'negstock': // round 24: a new challan with a product that has no stock (qty 2) – allowed, stock goes negative
      openDoc('challan');
      devNegPick();
      Future.delayed(const Duration(milliseconds: 5500), () {
        final p = partiesOf(store.db!)
            .where((p) => p['type'] != 'Supplier' && dueStop(store.db!, p['id']).isEmpty)
            .first;
        devSetParty(str(p['id']));
      });
    case 'reopenqty': // round 24: 3 products added (qty 2, 3, 1), then the selection page opened again – it shows them
      openDoc('challan');
      devMultiPick(add: true);
      Future.delayed(const Duration(milliseconds: 6500), devReopenPicker);
    case 'tabskel': // round 24: Challans › next tab – the old rows give way to the skeleton while the new tab loads
      ctl.go('Challans');
      Future.delayed(const Duration(seconds: 4), () => devTabStep(1));
    case 'apierr': // round 24: a real error from the server, shown as it is
      Future.delayed(const Duration(seconds: 2), () async {
        try {
          await Api.categories.create({'name': ''});
        } on ApiError catch (e) {
          notify(e.message);
        }
      });
    case 'dcdetail': // round 22: Debtors & Creditors › ⋮ › Details of the first debtor
      final p = partiesOf(db).where((p) => p['type'] != 'Supplier').first;
      ctl.go('Debtors & Creditors');
      Future.delayed(const Duration(milliseconds: 1500), () => openDetail('debtor', p));
    case 'print':
      final c =
          challansOf(db).where((c) => stpOf(c) > 0).lastOrNull ??
          challansOf(db).where((c) => c['bill'] == 'GST').lastOrNull ??
          challansOf(db).last;
      openPrint(c, 'challan');
    case 'printsq':
      openPrint(
        challansOf(db).where((c) => maps(c['items']).any((i) => truthy(i['sqr']) && truthy(i['uu']))).last,
        'challan',
      );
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
          'id': uid('B'),
          'date': today(),
          'pid': pr['id'],
          'qty': 2,
          'amt': 200,
          'gst': 18,
          'tax': 36,
          'gd': myGd(d),
          'sup': sup['id'],
          'inv': uid('PI'),
          'invNo': nextNo(purchasesOf(d), 'PUR-${fy(today())}-', 'invNo'),
          'billNo': 'T-1',
          'mode': 'Multi',
          'pays': [
            {'m': 'credit', 'amt': 0},
          ],
          'bill': 'GST',
          'inter': false,
          'round': 0,
          'part': 0,
          'partMode': 'Cash',
          'part2': 0,
          'partMode2': 'Cash',
          'advAmt': 0,
          'advAmt2': 0,
          'paidNow': 0,
          'by': ctl.me?['name'],
          'pend': true,
        });
      });
    case 'acceptlast': // the admin's Accept on the newest pending purchase
      final v = purchaseInvoices(db).where((p) => truthy(p['pend']) && !truthy(p['rej'])).lastOrNull;
      if (v != null)
        store
            .save((d) => acceptPurchase(d, str(v['id'] ?? v['key']), str(ctl.me?['name'])))
            .then((ok) => trace('accept ${v['no']} ok=$ok'));
    case 'approveform': // the approval pop-up of the oldest pending GST challan (STP field)
      final c = challansOf(db).where((h) => h['status'] == 'Pending' && billOf(h) == 'GST').firstOrNull;
      if (c != null) openModal((ctx) => ApproveForm(c: c), title: 'Approve ${c['no']}');
    case 'approve46': // round 46: the approval with the dates – Collect payment now, approval date 2 days back
      final c = challansOf(db).where((h) => h['status'] == 'Pending' && billOf(h) == 'CASH').firstOrNull ??
          challansOf(db).where((h) => h['status'] == 'Pending').firstOrNull;
      if (c != null) {
        final d = ymd(DateTime.parse(today()).subtract(const Duration(days: 2)));
        openModal((ctx) => ApproveForm(c: c, devDate: str(c['date']).compareTo(d) > 0 ? str(c['date']) : d), title: 'Approve ${c['no']}');
      }
    case 'approvestp': // approve the oldest pending GST challan with STP = 40% of its total
      final c = challansOf(db).where((h) => h['status'] == 'Pending' && billOf(h) == 'GST').firstOrNull;
      if (c != null) {
        final s = r2(total(c) * .4);
        store
            .save((d) => approveChallan(d, c['id'], str(ctl.me?['name']), stp: s))
            .then((ok) => trace('approvestp ${c['no']} party=${c['party']} total=${total(c)} stp=$s ok=$ok'));
      }
    case 'gdquote':
      final pr = maps(db['products']).first, cu = partiesOf(db).where((p) => p['type'] != 'Supplier').first;
      store.up(
        (d) => (d['quotes'] as List).add({
          'id': uid('Q'),
          'no': nextNo(quotesOf(d), 'QT-'),
          'date': today(),
          'party': cu['id'],
          'bill': 'GST',
          'inter': false,
          'items': [
            {'pid': pr['id'], 'qty': 1, 'rate': 100, 'gst': 18},
          ],
          'status': 'Open',
        }),
      );
    case 'addrows': // round 14 (phone): new challan with the Add products sheet holding 3 products, the last without a rate
      openDoc('challan');
      Future.delayed(const Duration(milliseconds: 900), () => devFillSheet());
    case 'exclusive': // round 14: a new challan switched to Exclusive GST
      openDoc('challan');
      Future.delayed(const Duration(milliseconds: 900), () => devFillSheet(exclusive: true));
    case 'norate': // round 14: a pending GST challan with one product without a rate, then its approval pop-up
      final ps = productsOf(db).where((p) => stockQtyFast(db, p['id']) > 20).take(2).toList(),
          cu = partiesOf(db).where((p) => p['type'] != 'Supplier').first;
      final id = uid('H');
      store
          .save(
            (d) => (d['challans'] as List).add({
              'id': id,
              'no': nextNo(challansOf(d), billPrefix('GST', today())),
              'date': today(),
              'at': now(),
              'party': cu['id'],
              'bill': 'GST',
              'inter': false,
              'inc': true,
              'paid': 0,
              'status': 'Pending',
              'by': ctl.me?['name'],
              'items': [
                {'pid': ps[0]['id'], 'gd': myGd(d), 'qty': 4, 'rate': 1000, 'gst': 18},
                {'pid': ps[1]['id'], 'gd': myGd(d), 'qty': 6, 'rate': 0, 'gst': 18},
              ],
            }),
          )
          .then((_) {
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
    // ── round 21 ──
    case 'dcgroup': // Debtors & Creditors opened on one category
      ctl.go('Debtors & Creditors', {'group': 'Local Bikaner Dealer'});
    case 'dcledger': // Debtors & Creditors › a party's ledger pop-up › its PDF (must open above the pop-up)
      ctl.go('Debtors & Creditors', {'group': 'Local Bikaner Dealer'});
      final p = partiesOf(db).where((p) => partyGroup(p) == 'Local Bikaner Dealer').first;
      Future.delayed(const Duration(seconds: 3), () => openPartyLedger(p['id']));
      Future.delayed(
        const Duration(seconds: 6),
        () => openTablePdf('ledger-test', ['On top of the ledger pop-up'], const ['A'], const [
          ['1'],
        ]),
      );
    case 'dcpdf': // the Debtors & Creditors PDF of all categories / one category
    case 'dcpdf1':
      final g = a == 'dcpdf1' ? 'Local Bikaner Dealer' : '';
      Api.report('debtors-creditors', {'tab': 'all', 'page': 1, 'pageSize': 500, '_fix': 1}).then((r) {
        final rows = maps(r is Map ? r['rows'] : r)
            .where((x) => g.isEmpty || str(asMap(x['p'])['group']) == g)
            .toList();
        sharePdfBytes('Debtors-Creditors', (co, pp) => debtorsCreditorsPdfBytes(co, rows, group: g, paper: pp), share: false);
      });
    case 'partyledgerpdf': // the party ledger PDF (GST / Cash debit and credit columns)
      final p = partiesOf(db)
          .where(
            (p) =>
                p['type'] != 'Supplier' &&
                vouchersOf(db).where((v) => v['dr'] == 'P:${p['id']}' || v['cr'] == 'P:${p['id']}').length > 4,
          )
          .first;
      Api.report('ledger', {'account': 'P:${p['id']}', 'pageSize': 'all', 'order': 'asc'}).then((r) {
        final all = maps(asMap(r)['rows']);
        final cols = ledgerPdfCols(all);
        openTablePdf(
          'ledger',
          ['Company', 'Ledger: ${p['name']}'],
          LEDGER_PDF_HEAD,
          cols.rows,
          foot: ['', 'Total / closing', ...cols.totals, ''],
          right: const {2, 3, 4, 5, 6},
        );
      });
    case 'srtap': // Sales Register › tap the first bill → its Challan Details page
      ctl.go('Sales Register');
      Future.delayed(const Duration(seconds: 3), () {
        final c = challansOf(store.db!).where((c) => c['status'] == 'Approved' && !truthy(c['ret'])).last;
        openChallanNo(c['no']);
      });
    case 'ledgertap': // party ledger › tap the first sale → the Sales Challan
      final p = partiesOf(db)
          .where(
            (p) =>
                p['type'] != 'Supplier' &&
                challansOf(db).any((c) => eqId(c['party'], p['id']) && c['status'] == 'Approved'),
          )
          .first;
      openPartyLedger(p['id']);
      Future.delayed(const Duration(seconds: 3), () {
        final v = vouchersOf(store.db!).where((v) => v['type'] == 'Sale' && v['dr'] == 'P:${p['id']}').first;
        openTxn(v);
      });
    case 'stpcash': // print of an STP challan, cash part
      final c = challansOf(db).where((c) => stpOf(c) > 0).lastOrNull;
      if (c != null) openPrint(c, 'challan', part: 'cash');
    case 'ppdf35': // round 35: the PDF of a purchase with 151 product lines (all on the PDF, over several pages)
      final pi = purchaseInvoices(db).lastOrNull;
      if (pi != null) {
        final l0 = maps(pi['lines']).isNotEmpty ? maps(pi['lines']).first : <String, dynamic>{};
        final ps = productsOf(db).take(151).toList();
        openPurchaseView({
          ...pi,
          'src': 'script',
          'lines': [for (var k = 0; k < 151; k++) {...l0, 'pid': ps[k % ps.length]['id'], 'qty': 10 + k % 7}],
        });
      }
    case 'pform34': // round 34: New Debtor form – Company optional, Opening balance / Credit limit closed
      openModal((ctx) => PartyForm(kind: 'Debtor', save: (_) {}), title: 'New Debtor', page: true, wide: true);
    case 'gepick34': // round 34: General Entry › From party opens the party selection page
      ctl.go('General Entry');
      Future.delayed(const Duration(milliseconds: 1500), () => pickPartyPage(title: 'To party'));
    case 'party32': // round 32: New Challan › the customer selection page (Debtors and Creditors)
      openDoc('challan');
      Future.delayed(const Duration(milliseconds: 1500), () => pickPartyPage(title: 'Select customer', prefer: 'Customer'));
    case 'pdetail32': // round 32: a purchase invoice's details page
      final pi = purchaseInvoices(db).lastOrNull;
      if (pi != null) openDetail('purchase', pi);
    case 'chall31': // round 31: Challans › All
      ctl.go('Challans', {'tab': 'all'});
    case 'stpdetail31': // round 31: details of a Tax challan with a cash part – one challan, both parts, one Print
      final c = challansOf(db).where((c) => stpOf(c) > 0).lastOrNull;
      if (c != null) openDetail('challan', c);
    case 'stpgst':
      final c = challansOf(db).where((c) => stpOf(c) > 0).lastOrNull;
      if (c != null) openPrint(c, 'challan');
    case 'printro': // print of the newest challan with a round off and a narration
      final c = challansOf(db).where((c) => truthy(c['ro'])).lastOrNull;
      if (c != null) openPrint(c, 'challan');
    case 'detailro':
      final c = challansOf(db).where((c) => truthy(c['ro'])).lastOrNull;
      if (c != null) openDetail('challan', c);
    case 'duestop': // a new challan for a customer with a payment pending 45+ days
      final p = partiesOf(db).where((p) => dueStop(db, p['id']).isNotEmpty).first;
      openModal((ctx) => DocForm(kind: 'challan', init: null), title: 'New Challan', page: true, wide: true);
      Future.delayed(const Duration(milliseconds: 900), () => devSetParty(str(p['id'])));
    case 'duesave': // … and Save pressed
      final p = partiesOf(db).where((p) => dueStop(db, p['id']).isNotEmpty).first;
      openDoc('challan');
      Future.delayed(const Duration(milliseconds: 900), () {
        devFillSheet(n: 1, lastRate: '1234.65');
        devSetParty(str(p['id']));
      });
      Future.delayed(const Duration(milliseconds: 2500), devSave);
    case 'rosave': // a new cash challan saved with a narration (round off), then its details page
      final p = partiesOf(db).where((p) => p['type'] != 'Supplier' && dueStop(db, p['id']).isEmpty).first;
      openDoc('challan');
      Future.delayed(const Duration(milliseconds: 900), () {
        devFillSheet(n: 2, lastRate: '1234.65');
        devSetParty(str(p['id']), nar: 'Site delivery at Pawanpuri, rate as per phone talk', bill: 'CASH');
      });
      Future.delayed(const Duration(milliseconds: 2500), devSave);
      Future.delayed(const Duration(seconds: 7), () {
        final c = challansOf(store.db!).where((c) => truthy(c['ro'])).lastOrNull;
        if (c != null) openDetail('challan', c);
      });
    default:
      if (a.startsWith('detail:')) {
        final k = a.substring(7);
        final row = switch (k) {
          'challan' => challansOf(
            db,
          ).where((c) => c['status'] == 'Approved' && billOf(c) == 'GST' && !truthy(c['ret'])).last,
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

Future<void> _aiScript(List<String> steps) async {
  ctl.go('AI Assistant');
  final c = AiChat.i;
  await Future.delayed(const Duration(seconds: 2));
  for (final st in steps) {
    while (c.busy) {
      await Future.delayed(const Duration(milliseconds: 200));
    }
    await Future.delayed(const Duration(milliseconds: 600));
    if (st == '#yes') {
      c.confirmYes();
    } else if (st == '#confirm') {
      // round 57: press Confirm on the last challan form, with the values it shows
      final m = c.view.lastWhere((x) => x['cform'] != null, orElse: () => {});
      final fm = m['cform'] is Map<String, dynamic> ? m['cform'] as Map<String, dynamic> : <String, dynamic>{};
      final v = asMap(fm['_v']);
      if (v.isNotEmpty) {
        fm['_done'] = true;
        c.confirmChallan({...v, 'hi': fm['hi'] == true, 'items': [for (final l in maps(v['items'])) {...l, 'isNew': l['isNew'] == true}]});
      }
    } else if (st == '#final' || st.startsWith('#final+')) {
      // round 59: press Confirm on the last final form; '#final+<product>*<qty>' adds a product line first
      final m = c.view.lastWhere((x) => x['form'] is Map && asMap(x['form'])['final'] == true, orElse: () => {});
      if (m.isEmpty) continue;
      final fm = asMap(m['form']);
      final lines = [
        for (final f in maps(fm['fields']))
          if (f['type'] == 'items') ...maps(f['lines']).map((l) => {'product': l['product'], 'qty': l['qty'], 'rate': l['rate'], 'gst': l['gst']}),
      ];
      if (st.startsWith('#final+')) {
        final x = st.substring(7).split('*');
        lines.add({'product': x[0], 'qty': x.length > 1 ? x[1] : '1', 'rate': '', 'gst': ''});
      }
      fm['_done'] = true;
      c.confirmForm(fm, {
        'fields': {for (final f in maps(fm['fields'])) if (f['type'] != 'items') str(f['key']): str(f['value'])},
        'lines': lines,
      });
    } else if (st == '#doc') {
      // round 57: send the photo / PDF in PLY_DOC with no words (the AI works out it is a challan)
      // round 58: several files, comma separated, go as ONE message
      for (final p in str(Platform.environment['PLY_DOC']).split(',')) {
        final f = File(p);
        await c.devAttach(f.uri.pathSegments.last, await f.readAsBytes());
      }
      await Future.delayed(const Duration(milliseconds: 500));
      c.send('');
    } else if (st == '#cal') {
      AiChat.devPickDate?.call(); // round 58: the calendar of the date question
    } else {
      c.send(st);
    }
  }
  // round 37: PLY_STAGE=1 + PLY_DOC=<photo>: the photo waits above the message box (not sent) for the screenshot
  final doc = str(Platform.environment['PLY_DOC']);
  if (str(Platform.environment['PLY_STAGE']) == '1' && doc.isNotEmpty) {
    while (c.busy) {
      await Future.delayed(const Duration(milliseconds: 200));
    }
    for (final p in doc.split(',')) {
      final f = File(p);
      await c.devAttach(f.uri.pathSegments.last, await f.readAsBytes());
    }
  }
}
