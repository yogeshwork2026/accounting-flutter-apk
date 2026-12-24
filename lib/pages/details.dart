// Round 14: a Details page for Challans, Sales, Quotations, Debtors, Creditors, Products, Receipts and Payments.
// Opens as a full page (phone and desktop) from the "Details" button of each list: everything about the record on one
// screen, with its lines, totals, money received / paid and recent history, and buttons to print or open the ledger.
import 'challan_activity.dart' show openChallanActivity;
import 'package:flutter/material.dart';

import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../ui/desk_keys.dart' show backPages, entryPages;
import 'common.dart';
import 'doc.dart' show docTotals, openDoc;
import 'parties.dart' show openPartyLedger;
import 'party_summary.dart' show openPartySummary;
import 'bilty.dart' show viewBilty, openBiltyEditor, canBilty;
import 'entry_tabs.dart' show printEntry;
import 'challans.dart' show ReturnForm;
import 'payments.dart' show duplicateMoneyVoucher, modeText, openRcptView, openPayView, supAgainst, rcptRow, openEditRcpt, openEditPay, openDeposit, deleteReceipt, deletePayment, convertMoneyVoucher;
import 'books.dart' show HeadEntryForm;
import 'statement.dart' show openBottomForm;
import 'transfers.dart' show TransferForm, GeneralEntryForm;
import 'print.dart' show openPrint, shareDoc;
import 'purchases.dart' show openPurchaseView, payBreakdown, payLabel, openPurchaseForm, needPurchase;
import '../core/store.dart' show DataLayer;

/// kind: challan | sale | quote | debtor | creditor | product | receipt | payment
/// round 119: load an entry (by id) and the rows of the parties on its two sides
Future<bool> needEntry(M row) async {
  String acct(dynamic a) {
    final s = str(a);
    return s.length > 2 && s.substring(0, 2).toUpperCase() == 'P:' ? s.substring(2) : '';
  }

  final id = str(row['id']);
  if (!await store.need(ids: [if (id.isNotEmpty) id], parties: [acct(row['dr']), acct(row['cr']), str(row['partyId'])])) return false;
  final v = vouchersOf(store.db!).where((x) => eqId(x['id'], id)).firstOrNull;
  return v == null || await store.need(parties: [acct(v['dr']), acct(v['cr'])]);
}

/// round 119: the party whose rows a detail page works on ('' = it needs the whole book)
String detailParty(String kind, M row) {
  String acct(dynamic a) {
    final s = str(a);
    return s.length > 2 && s.substring(0, 2).toUpperCase() == 'P:' ? s.substring(2) : '';
  }

  return switch (kind) {
    'challan' || 'sale' || 'quote' => str(row['party']),
    'debtor' || 'creditor' => str(row['id']),
    'receipt' => str(row['party']).ifEmpty(acct(row['cr'] ?? asMap(row['v'])['cr'])),
    'purchase' => str(row['sup']),
    'payment' => acct(row['dr']),
    _ => '',
  };
}

Future<void> openDetail(String kind, M row) async {
  // round 119: a challan, quotation, party, receipt, payment or purchase needs only its party's rows
  final pty = detailParty(kind, row);
  // round 150: a loader while its rows come; a second click meanwhile is ignored
  final ok = await Opening.run(kind == 'debtor' || kind == 'creditor' ? 'party' : kind == 'entry' ? 'entry' : kind, () async {
    if (!await (kind == 'purchase' ? needPurchase(row) : pty.isNotEmpty ? store.need(parties: [pty]) : kind == 'entry' ? needEntry(row) : Future.value(true))) return false;
    // round 120: a product's latest sales and purchases come from the server (its stock is already right on the phone)
    if (kind == 'product' && !store.full && truthy(row['id'])) {
      try {
        final r = asMap(await Api.api('/data', params: {'part': 'product', 'id': str(row['id'])}));
        if (r['part'] == 'product') row = {...row, '_recent': r};
      } catch (_) {}
    }
    return true;
  });
  if (!ok) return;
  final t = switch (kind) {
    'challan' => 'Challan ${row['no']}',
    'sale' => 'Sale ${row['no']}',
    'quote' => 'Quotation ${row['no']}',
    'debtor' => 'Debtor · ${row['name']}',
    'creditor' => 'Creditor · ${row['name']}',
    'product' => 'Product · ${row['name']}',
    'receipt' => 'Receipt ${row['no'] ?? row['ref'] ?? ''}',
    'purchase' => 'Purchase ${row['no'] ?? ''}',
    'entry' => '${entryLabel(row)} ${str(row['vno'] ?? row['ref'] ?? row['no'])}'.trim(),
    _ => 'Payment ${row['vno'] ?? row['ref'] ?? ''}',
  };
  return openModal(
    (ctx) => DetailPage(kind: kind, row: row),
    title: t,
    page: true,
    wide: true,
  );
}

/// round 127: the challan behind a ledger entry – by its id, else by its number – and only one of [party] (the ledger's
/// party) when that is given. Another party's challan with the same number is never the answer.
M? partyChallan(Iterable<M> l, {dynamic id, dynamic no, dynamic party}) {
  final pty = str(party).replaceFirst(RegExp(r'^P:', caseSensitive: false), ''), n = str(no).replaceAll(RegExp(r'\s*\(STP\)$'), '').trim();
  bool mine(M x) => pty.isEmpty || eqId(x['party'], pty);
  if (str(id).isNotEmpty) {
    final c = l.where((x) => eqId(x['id'], id)).firstOrNull;
    if (c != null && mine(c)) return c;
  }
  return n.isEmpty ? null : l.where((x) => str(x['no']) == n && mine(x)).firstOrNull;
}

/// round 127: the purchase bill behind a ledger entry – supplier bill numbers repeat across suppliers, so the ledger's
/// supplier [sup] picks it (a bill with no supplier – bought for cash – is the only other one it can be)
M? supplierBill(Iterable<M> l, dynamic ref, dynamic sup) {
  final s0 = str(sup).replaceFirst(RegExp(r'^P:', caseSensitive: false), ''), same = l.where((i) => str(i['no']) == str(ref).trim()).toList();
  if (s0.isEmpty) return same.firstOrNull;
  return same.where((i) => eqId(i['sup'], s0)).firstOrNull ?? same.where((i) => !truthy(i['sup'])).firstOrNull;
}

/// round 21: open the Challan Details page of a challan / sale from its number (or id). Looks in the book first, then
/// asks the server, so it works from the Sales Register, ledgers and reports.
/// Round 36: the id wins; then the number is matched together with the party ([party]: the ledger's party) – two
/// challans of different parties could carry the same number (made on two phones at the same moment), and the first
/// one with that number used to open, i.e. another party's challan.
Future<void> openChallanNo(dynamic no, {dynamic id, dynamic party}) async {
  final pty = str(party).replaceFirst(RegExp(r'^P:', caseSensitive: false), '');
  // round 119: the party's rows (a challan found on the server opens with its own party's rows, see openDetail)
  if (pty.isNotEmpty && !await store.need(parties: [pty])) return;
  final db = store.db!, n = str(no).replaceAll(RegExp(r'\s*\(STP\)$'), '').trim();
  // round 127: from a party's ledger only that party's challan opens – never another party's challan with that number
  bool mine(M? x) => x == null || pty.isEmpty || eqId(x['party'], pty);
  M? byNo(List<M> l) => partyChallan(l, no: n, party: pty);
  M? c = partyChallan(challansOf(db), id: id, no: n, party: pty);
  if (c == null && id != null && str(id).isNotEmpty) {
    try {
      final r = await Api.challans.get(str(id));
      if (r is Map && r['id'] != null && r['deleted'] != true && mine(asMap(r))) c = asMap(r);
    } catch (_) {}
  }
  if (c == null && n.isNotEmpty) {
    try {
      final r = await Api.challans.list({'search': n, 'page': 1, 'pageSize': 10, if (pty.isNotEmpty) 'party': pty});
      c = byNo(maps(r is Map ? (r['rows'] ?? r['data']) : r));
    } catch (_) {}
  }
  if (c == null) return notify(n.isEmpty ? 'This entry has no challan to open' : pty.isNotEmpty ? 'Challan $n of this party was not found' : 'Challan $n was not found');
  await openDetail(truthy(c['direct']) ? 'sale' : 'challan', c);
}

/// round 36: the party of a ledger / day book entry (the P: side of a sale or sale return)
String _partyOfEntry(M? v) {
  if (v == null) return '';
  for (final k in ['dr', 'cr']) {
    final a = str(v[k]);
    if (a.toUpperCase().startsWith('P:')) return a.substring(2);
  }
  return str(v['party']);
}

/// round 127: the party whose ledger the entry was tapped in (PartyLedger passes it as partyId), else the entry's own party
String _ledgerParty(M row, M? v) => str(row['partyId']).replaceFirst(RegExp(r'^P:', caseSensitive: false), '').ifEmpty(_partyOfEntry(v ?? row));

/// round 21: tapping a ledger / day book entry opens what made it – the challan (a sale opens the Sales Challan),
/// the receipt, the payment voucher or the purchase invoice
Future<void> openTxn(M row) async {
  // round 119: the entry itself, then its party's rows (no whole book)
  // round 150: with a loader; a second click meanwhile is ignored
  final type = str(row['type']), ref = str(row['ref']).trim();
  M? found;
  if (!await Opening.run('entry', () async {
    if (!await needEntry(row)) return false;
    found = vouchersOf(store.db!).where((x) => eqId(x['id'], row['id'])).firstOrNull;
    // a receipt / payment not in the app's book is read from the server – it still opens its details page
    if (found == null && (type == 'Receipt' || type == 'Payment')) found = await _ledgerVoucher(row);
    return true;
  })) {
    return;
  }
  final db = store.db!, v = found;
  switch (type) {
    case 'Sale' || 'Sale Return':
      return openChallanNo(ref, id: row['ch'] ?? v?['ch'], party: _ledgerParty(row, v));
    case 'Receipt':
      if (v == null) break;
      return openDetail('receipt', rcptRow(v, allocations(db)));
    case 'Payment':
      if (v == null) break;
      return openDetail('payment', v);
    case 'Purchase':
      // round 127: supplier bill numbers repeat across suppliers – the ledger's supplier picks the right one
      final sup = _ledgerParty(row, v);
      final pi = supplierBill(purchaseInvoices(db), ref, sup);
      // round 150: its details page (as on the Purchases page), not the print view
      if (pi != null) return openDetail('purchase', {...pi, 'lines': maps(pi['lines'] ?? pi['items'])});
    default:
      // a challan number in the reference opens that challan (e.g. an STP or general entry against a challan)
      if (RegExp(r'^(SALE-)?(GST|CASH)-').hasMatch(ref)) return openChallanNo(ref, party: _ledgerParty(row, v));
      // round 38: an expense, income, transfer (contra), general entry or journal opens its own details
      if (type != 'Opening') {
        var e = v ?? (truthy(row['dr']) || truthy(row['cr']) ? row : null);
        if (e == null && truthy(row['id'])) {
          try {
            final r = await Api.vouchers.get(str(row['id']));
            if (r is Map && (truthy(r['dr']) || truthy(r['cr']))) e = asMap(r);
          } catch (_) {}
        }
        if (e != null) return openDetail('entry', {...e, if (!truthy(e['type'])) 'type': type});
      }
  }
  if (type == 'Opening') return notify('Opening balance – there is no challan behind this entry');
  notify('Nothing more to open for this ${type.isEmpty ? 'entry' : type.toLowerCase()}');
}

/// round 87: the Admin's Edit on a Party Ledger entry. The entry's own edit form opens (a receipt, payment, purchase,
/// expense, income or transfer; a challan / sale or a general entry opens its details, with their own Edit button).
/// Everything saved meanwhile waits on the Approvals page (Api.viaApproval): the ledger changes only when the Admin
/// approves it there, through the same save code, so every balance is worked out again as for any other save.
Future<void> editLedgerTxn(M row) async {
  if (_ledgerEditing) return; // a second tap while the first one is opening
  _ledgerEditing = true;
  try {
    await DataLayer.whenSaved();
    if (!await needEntry(row)) return; // round 120: the entry and its parties – not the whole book
    await _editLedgerTxn(row);
  } finally {
    _ledgerEditing = false;
  }
}

bool _ledgerEditing = false;

/// round 88: the entry behind a ledger line – from the app's book, else from the server (round 87 looked only in the
/// app's book, so an entry not loaded there did nothing on Edit)
Future<M?> _ledgerVoucher(M row) async {
  final v = vouchersOf(store.db!).where((x) => eqId(x['id'], row['id'])).firstOrNull;
  if (v != null) return v;
  if (!truthy(row['id'])) return null;
  try {
    final r = await Api.vouchers.get(str(row['id']));
    if (r is Map && r['id'] != null) return asMap(r);
  } catch (_) {}
  return null;
}

Future<void> _editLedgerTxn(M row) async {
  final db = store.db!, type = str(row['type']), ref = str(row['ref']).trim();
  if (type == 'Opening') return notify('Opening balance – change it on the party (Edit party) or Payments › Opening Balance');
  Api.viaApproval = true;
  try {
    // Sale / Sale Return → the Sale (or Challan) edit page, as on the Sales / Challans page
    if (type == 'Sale' || type == 'Sale Return' || RegExp(r'^(SALE-)?(GST|CASH)-').hasMatch(ref)) {
      final v = await _ledgerVoucher(row);
      final chId = str(row['ch']).ifEmpty(str(v?['ch']));
      // round 127: only the ledger party's own challan – a number match of another party's challan opened that
      // party's details for editing
      final pty = _ledgerParty(row, v);
      bool mine(M? z) => z != null && (pty.isEmpty || eqId(z['party'], pty));
      M? h = partyChallan(challansOf(db), id: chId, no: ref, party: pty);
      if (h == null && chId.isNotEmpty) {
        try {
          final r = await Api.challans.get(chId);
          if (r is Map && r['id'] != null && r['deleted'] != true && mine(asMap(r))) h = asMap(r);
        } catch (_) {}
      }
      if (h == null && ref.isNotEmpty) {
        try {
          final r = await Api.challans.list({'search': ref, 'page': 1, 'pageSize': 10, if (pty.isNotEmpty) 'party': pty});
          h = partyChallan(maps(r is Map ? (r['rows'] ?? r['data']) : r), no: ref, party: pty);
        } catch (_) {}
      }
      if (h == null) return notify(pty.isNotEmpty ? 'The challan / sale behind this entry is not this party\'s – it was not opened' : 'The challan / sale behind this entry was not found');
      if (!await store.need(parties: [h['party']])) return; // round 120: its party's rows (returns, payments)
      if (challansOf(store.db!).any((r) => truthy(r['ret']) && eqId(r['ret'], h!['id']) && !truthy(r['deleted']))) {
        return notify('This challan has a sale return. Delete the return first, then edit the challan.');
      }
      return await openDoc(truthy(h['direct']) || ref.toUpperCase().startsWith('SALE-') ? 'sale' : 'challan', init: h);
    }
    // Purchase → the Purchase edit page (the same form as Purchases › Edit)
    if (type == 'Purchase' || ref.toUpperCase().startsWith('PUR-')) {
      M? pi;
      // round 127: the same supplier bill number can be used by two suppliers – the ledger's supplier picks it
      final v = await _ledgerVoucher(row);
      final sup = _ledgerParty(row, v);
      M? pick(List<M> l) => supplierBill(l, ref, sup);
      try {
        final r = await Api.purchases.list({'search': ref, 'page': 1, 'pageSize': 10});
        pi = pick(maps(r is Map ? (r['rows'] ?? r['data']) : r));
      } catch (_) {}
      pi ??= pick(purchaseInvoices(db));
      if (pi == null) return notify('Purchase $ref was not found');
      final ls = maps(pi['items'] ?? pi['lines']);
      return await openPurchaseForm(init: {...pi, 'key': pi['id'] ?? pi['key'], 'lines': ls});
    }
    // General entry (GE-…) → the General Entry form
    if (ref.toUpperCase().startsWith('GE-')) {
      final v = await _ledgerVoucher(row);
      M? g = v?['ge'] is Map ? asMap(v!['ge']) : null;
      if (g == null) {
        try {
          final r = await Api.transfers.list({'search': ref, 'page': 1, 'pageSize': 20});
          g = maps(r is Map ? r['rows'] : r).where((x) => str(x['no']) == ref).firstOrNull;
        } catch (_) {}
      }
      if (g == null) return notify('General entry $ref was not found');
      final ge = g;
      return await openBottomForm('Edit general entry $ref', (ctx, close) => GeneralEntryForm(init: ge, onSaved: (_) => close(), onCancel: close));
    }
    final v = await _ledgerVoucher(row);
    if (v == null) return notify('This ${type.isEmpty ? 'entry' : type.toLowerCase()} was not found – pull down to reload and try again');
    switch (str(v['type']).ifEmpty(type)) {
      case 'Receipt':
        return await openEditRcpt(rcptRow(v, allocations(db)));
      case 'Payment':
        return await openEditPay(v);
      case 'Expense' || 'Income':
        final t = str(v['type']).ifEmpty(type);
        return await openBottomForm('Edit ${t.toLowerCase()}', (ctx, close) => HeadEntryForm(kind: t, init: v, onSaved: (_) => close(), onCancel: close));
      case 'Contra':
        return await openBottomForm('Edit transfer', (ctx, close) => TransferForm(init: v, onSaved: close, onCancel: close));
    }
    // anything else (a journal …): its details, with their own Edit
    await openTxn(row);
  } finally {
    await DataLayer.whenSaved();
    Api.viaApproval = false;
  }
}

/// round 131: the module a ledger line belongs to (for the Delete tick of Users › Permissions)
String ledgerModOf(M row) {
  final type = str(row['type']), ref = str(row['ref']).trim().toUpperCase();
  if (type == 'Sale' || type == 'Sale Return' || RegExp(r'^(SALE-)?(GST|CASH)-').hasMatch(ref)) return ref.startsWith('SALE-') ? 'sales' : 'challan';
  if (type == 'Purchase' || ref.startsWith('PUR-')) return 'purchase';
  if (ref.startsWith('GE-')) return 'general';
  return switch (type) { 'Receipt' => 'receipt', 'Payment' => 'payment', 'Expense' => 'expense', 'Income' => 'income', 'Contra' => 'transfer', _ => 'general' };
}

/// round 131: Delete next to Edit on the Party Ledger – the Admin, or a user with the Delete tick of that module.
/// Never the opening balance line (it is changed on the party).
bool canDeleteLedger(M row) => str(row['type']) != 'Opening' && truthy(row['id'] ?? row['ref']) && (isAdmin(ctl.me) || canMod(ctl.me, ledgerModOf(row), 'd'));

bool _ledgerDeleting = false;

/// round 131: delete the entry behind a Party Ledger line (challan / sale, purchase, receipt, payment, expense, income,
/// transfer, general entry) after a confirmation; the ledger and every balance load again after it
Future<void> deleteLedgerTxn(M row) async {
  if (_ledgerDeleting) return;
  _ledgerDeleting = true;
  try {
    await DataLayer.whenSaved();
    if (!canDeleteLedger(row)) return notify(NO_ACCESS);
    if (!await needEntry(row)) return;
    await _deleteLedgerTxn(row);
  } finally {
    _ledgerDeleting = false;
  }
}

Future<void> _deleteLedgerTxn(M row) async {
  final db = store.db!, type = str(row['type']), ref = str(row['ref']).trim();
  if (type == 'Opening') return notify('Opening balance – change it on the party (Edit party) or Payments › Opening Balance');
  Future<bool> ask(String what, String note) => askConfirm('Delete $what?\n\n$note', title: 'Delete entry', okText: 'Delete');
  Future<void> run(Future<dynamic> Function() f, String done) async {
    try {
      await store.action(f);
      notify(done, 'ok');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not delete');
    }
  }

  // challan / sale / sale return
  if (type == 'Sale' || type == 'Sale Return' || RegExp(r'^(SALE-)?(GST|CASH)-').hasMatch(ref)) {
    final v = await _ledgerVoucher(row);
    final chId = str(row['ch']).ifEmpty(str(v?['ch']));
    final pty = _ledgerParty(row, v);
    M? h = partyChallan(challansOf(db), id: chId, no: ref, party: pty);
    if (h == null && chId.isNotEmpty) {
      try {
        final r = await Api.challans.get(chId);
        if (r is Map && r['id'] != null && r['deleted'] != true && (pty.isEmpty || eqId(r['party'], pty))) h = asMap(r);
      } catch (_) {}
    }
    if (h == null) return notify('The challan / sale behind this entry was not found');
    final c = h;
    if (!await store.need(parties: [c['party']])) return;
    final ret = truthy(c['ret']), what = ret ? 'sale return' : truthy(c['direct']) ? 'sale' : 'challan';
    if (!ret && challansOf(store.db!).any((r) => live(r) && eqId(r['ret'], c['id']))) return notify('This challan has a sale return. Delete the return first.');
    if (!await ask('$what ${c['no']} of ${money(total(c))}',
        '${c['status'] == 'Approved' ? 'Its products go back into stock and its amount comes off the party\'s balance. ' : ''}It stays in the Deleted tab for 7 days, where the admin can restore it.')) return;
    return run(() => Api.challans.remove(str(c['id'])), 'Done – ${c['no']} deleted');
  }
  // purchase
  if (type == 'Purchase' || ref.toUpperCase().startsWith('PUR-')) {
    final v = await _ledgerVoucher(row);
    final sup = _ledgerParty(row, v);
    M? pi;
    try {
      final r = await Api.purchases.list({'search': ref, 'page': 1, 'pageSize': 10});
      pi = supplierBill(maps(r is Map ? (r['rows'] ?? r['data']) : r), ref, sup);
    } catch (_) {}
    pi ??= supplierBill(purchaseInvoices(db), ref, sup);
    if (pi == null) return notify('Purchase $ref was not found');
    final p = pi;
    if (!await ask('purchase ${str(p['no']).ifEmpty(ref)} of ${money(p['total'])}', 'Its products come out of stock and its amount comes off the supplier\'s balance. It stays in the Deleted tab for 7 days.')) return;
    return run(() => Api.purchases.remove(str(p['id'] ?? p['key'])), 'Done – purchase ${str(p['no']).ifEmpty(ref)} deleted');
  }
  // general entry
  if (ref.toUpperCase().startsWith('GE-')) {
    final v = await _ledgerVoucher(row);
    M? g = v?['ge'] is Map ? asMap(v!['ge']) : null;
    if (g == null) {
      try {
        final r = await Api.transfers.list({'search': ref, 'page': 1, 'pageSize': 20});
        g = maps(r is Map ? r['rows'] : r).where((x) => str(x['no']) == ref).firstOrNull;
      } catch (_) {}
    }
    if (g == null) return notify('General entry $ref was not found');
    final ge = g;
    if (!await ask('general entry $ref', 'All its lines are deleted together. It stays in the Deleted tab for 7 days.')) return;
    return run(() => Api.transfers.remove(str(ge['id'])), 'Done – $ref deleted');
  }
  final v = await _ledgerVoucher(row);
  if (v == null) return notify('This ${type.isEmpty ? 'entry' : type.toLowerCase()} was not found – pull down to reload and try again');
  switch (str(v['type']).ifEmpty(type)) {
    case 'Receipt':
      await deleteReceipt(rcptRow(v, allocations(db)));
      return;
    case 'Payment':
      await deletePayment(v);
      return;
  }
  final t = str(v['type']).ifEmpty(type);
  final lbl = t == 'Contra' ? 'transfer' : t.toLowerCase();
  if (!await ask('this $lbl${str(v['ref']).isNotEmpty ? ' ${v['ref']}' : ''} of ${money(v['amt'])}', 'It is taken out of the books now and stays in the Deleted tab for 7 days.')) return;
  return run(() => Api.vouchers.trash(str(v['id'])), 'Done – $lbl deleted');
}

/// round 38: a card (or a total) opens this page: the entries behind it, each one tappable to its own details
Future<void> openListPage(
  String title, {
  String sub = '',
  required List<String> h,
  required List<List<dynamic>> rows,
  List<VoidCallback?>? taps,
  List<dynamic>? foot,
  String empty = 'Nothing to show',
  bool closeFirst = false,
}) => openModal(
  (ctx) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (sub.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            sub,
            style: ts(size: Z.fsSm, color: C.mu),
          ),
        ),
      AppCard(
        child: Tbl(h: h, rows: rows, foot: foot, empty: empty, onRow: taps == null
            ? null
            : (i) {
                if (i >= taps.length || taps[i] == null) return;
                if (closeFirst) Navigator.of(ctx).pop();
                taps[i]!.call();
              }),
      ),
      const SizedBox(height: 12),
      Align(
        alignment: Alignment.centerRight,
        child: Btn('Close', icon: 'X', onTap: () => Navigator.of(ctx).pop()),
      ),
    ],
  ),
  title: title,
  page: true,
  wide: true,
);

/// round 38: entries (receipts, payments, expenses, transfers, journals …) – a tap opens each one
Future<void> openVoucherList(String title, List<M> vs, {String sub = ''}) {
  final db = store.db!;
  String party(M v) => str(v['cr']).startsWith('P:')
      ? acc(db, v['cr'])
      : str(v['dr']).startsWith('P:')
      ? acc(db, v['dr'])
      : '${acc(db, v['cr'])} → ${acc(db, v['dr'])}';
  return openListPage(
    title,
    sub: sub.isNotEmpty ? sub : '${vs.length} entr${vs.length == 1 ? 'y' : 'ies'} · tap one to open it',
    h: const ['Date', 'Type', 'No', 'Party / account', 'Note', 'Amount'],
    rows: [
      for (final v in vs) [fmtD(v['date']), entryLabel(v), str(v['vno']).ifEmpty(str(v['ref'])).ifEmpty('–'), party(v), cut(str(v['nar']).ifEmpty('–'), 200), money(v['amt'])],
    ],
    taps: [
      for (final v in vs) () => openTxn({...v, 'type': v['type'], 'id': v['id'], 'ref': v['ref']}),
    ],
    foot: ['', '', '', '', 'Total', money(sum(vs, (v) => n0(v['amt'])))],
    empty: 'No entries',
  );
}

/// round 38: every receipt / payment that matches the page filter (all pages, not just the loaded ones)
Future<void> openFilteredVouchers(String title, String type, M fl, String gf, String q, {M extra = const {}, bool Function(M v)? keep}) async {
  final db = store.db!; // round 120: the entries come from the server (the phone's rows only if that fails)
  List<M> rows;
  try {
    final all = <M>[];
    for (var pg = 1; pg <= 50; pg++) {
      final d = listOf(
        await Api.vouchers.list({
          'type': type,
          'page': pg,
          'pageSize': 200,
          if (truthy(fl['from'])) 'from': fl['from'],
          if (truthy(fl['to'])) 'to': fl['to'],
          if (truthy(fl['party'])) 'account': 'P:${fl['party']}',
          if (gf != 'ALL') 'bill': gf,
          if (q.isNotEmpty) 'search': q,
          ...extra,
        }),
      );
      all.addAll(maps(d['rows']));
      if (maps(d['rows']).length < 200 || all.length >= n0(d['total'])) break;
    }
    final loc = {for (final v in vouchersOf(db)) str(v['id']): v};
    rows = all.map((v) => truthy(v['dr']) ? v : (loc[str(v['id'])] ?? v)).toList();
  } catch (_) {
    rows = vouchersOf(db)
        .where(
          (v) =>
              v['type'] == type &&
              (!truthy(fl['from']) || str(v['date']).compareTo(str(fl['from'])) >= 0) &&
              (!truthy(fl['to']) || str(v['date']).compareTo(str(fl['to'])) <= 0) &&
              (!truthy(fl['party']) || v['dr'] == 'P:${fl['party']}' || v['cr'] == 'P:${fl['party']}') &&
              (gf == 'ALL' || v['bill'] == gf),
        )
        .toList();
  }
  return openVoucherList(title, keep == null ? rows : rows.where(keep).toList());
}

/// round 38: challans / sales – a tap opens the challan details
Future<void> openChallanList(String title, List<M> cs, {String sub = ''}) {
  final db = store.db!;
  return openListPage(
    title,
    sub: sub.isNotEmpty ? sub : '${cs.length} bill${cs.length == 1 ? '' : 's'} · tap one to open it',
    h: const ['No', 'Date', 'Party', 'Bill', 'Total', 'Received', 'Due'],
    rows: [
      for (final c in cs)
        [str(c['no']), fmtD(c['date']), str(c['partyName']).ifEmpty(pname(db, c['party'])), billTag(billOf(c)), money(c['total'] ?? total(c)), money(c['paid']), money(c['due'] ?? due(c))],
    ],
    taps: [for (final c in cs) () => openChallanNo(c['no'], id: c['id'], party: c['party'])],
    foot: ['', '', '', 'Total', money(sum(cs, (c) => n0(c['total'] ?? total(c)))), money(sum(cs, (c) => n0(c['paid']))), money(sum(cs, (c) => n0(c['due'] ?? due(c))))],
    empty: 'No bills',
  );
}

/// round 38: parties with an amount each – a tap opens the party's ledger
Future<void> openPartyList(String title, List<M> ps, double Function(M p) amt, {String sub = '', String col = 'Amount', bool all = false}) {
  final l = ps.map((p) => (p, amt(p))).where((e) => all || e.$2.abs() > 0.005).toList()..sort((a, b) => b.$2.compareTo(a.$2));
  return openListPage(
    title,
    sub: sub.isNotEmpty ? sub : '${l.length} part${l.length == 1 ? 'y' : 'ies'} · tap one to open the ledger',
    h: ['Party', 'Type', 'Mobile', 'Area', col],
    rows: [
      for (final e in l) [str(e.$1['name']), e.$1['type'] == 'Supplier' ? 'Creditor' : 'Debtor', str(e.$1['mobile']).ifEmpty('–'), str(e.$1['group'] ?? e.$1['area']).ifEmpty('–'), money(e.$2)],
    ],
    taps: [for (final e in l) () => openPartyLedger(e.$1['id'])],
    foot: ['', '', '', 'Total', money(sum(l, (e) => e.$2))],
    empty: 'No parties',
  );
}

/// round 38: purchase invoices – a tap opens the invoice
Future<void> openPurchaseList(String title, List<M> pis, {String sub = ''}) {
  final db = store.db!;
  return openListPage(
    title,
    sub: sub.isNotEmpty ? sub : '${pis.length} invoice${pis.length == 1 ? '' : 's'} · tap one to open it',
    h: const ['Invoice', 'Date', 'Supplier', 'Supplier bill', 'Total', 'Paid', 'Due'],
    rows: [
      for (final i in pis)
        [str(i['no']), fmtD(i['date']), truthy(i['sup']) ? pname(db, i['sup']) : 'STP purchase', str(i['billNo']).ifEmpty('–'), money(i['total']), money(i['paid']), money(i['bal'])],
    ],
    taps: [for (final i in pis) () => openDetail('purchase', {...i, 'lines': maps(i['lines'] ?? i['items'])})], // round 150: its details
    foot: ['', '', '', 'Total', money(sum(pis, (i) => n0(i['total']))), money(sum(pis, (i) => n0(i['paid']))), money(sum(pis, (i) => n0(i['bal'])))],
    empty: 'No invoices',
  );
}

/// round 38: the name of an entry type shown on its details page
String entryLabel(M v) => switch (str(v['type'])) {
  'Expense' => 'Expense',
  'Income' => 'Income',
  'Contra' => 'Transfer (contra)',
  'Journal' => isGE(v) ? 'General entry' : 'Journal',
  final t => t.ifEmpty('Entry'),
};

/// the "Details" button used in every list
Widget detailBtn(String kind, M row) => Btn('Details', icon: 'Eye', sm: true, tip: 'Open the details page', onTap: () => openDetail(kind, row));

class DetailPage extends StatefulWidget {
  final String kind;
  final M row;
  const DetailPage({super.key, required this.kind, required this.row});
  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> with Refetch {
  M get db => store.db!;
  String get kind => widget.kind;
  // round 148: the receipt / payment on show, for F5 / F6 (convert it, Tally style)
  static _DetailPageState? _money;
  M? _mv;

  @override
  void initState() {
    super.initState();
    backPages.add(this); // round 150: Backspace goes back
    entryPages.add(this); // round 150: Page Up / Page Down – the entry above / below in the list
  }

  @override
  void dispose() {
    backPages.remove(this);
    entryPages.remove(this);
    if (_top == this) _top = null;
    if (_money == this) _money = null;
    super.dispose();
  }

  /// F5 on a receipt → payment, F6 on a payment → receipt (only when this page is the top one)
  static bool convertKey(String fkey) {
    final s = _money;
    if (s == null || !s.mounted || s._mv == null || s.ctlBusy) return false;
    if (ModalRoute.of(s.context)?.isCurrent != true) return false;
    final rc = s.kind == 'receipt';
    if ((fkey == 'F5') != rc) return false; // F5 converts a receipt, F6 a payment
    final v = s._mv!;
    if (v['id'] == null || !canMod(ctl.me, rc ? 'receipt' : 'payment', 'd') || !canMod(ctl.me, rc ? 'payment' : 'receipt', 'a')) {
      notify(NO_ACCESS);
      return true;
    }
    s.ctlBusy = true;
    convertMoneyVoucher(v, fromReceipt: rc).then((ok) {
      if (!s.mounted) return;
      s.ctlBusy = false;
      if (ok) Navigator.of(s.context).pop();
    });
    return true;
  }

  bool ctlBusy = false;
  List<M> hist = [], hist2 = [];
  bool busy = true;
  String from = '', to = ''; // round 17: date filter of a party's challans / purchases
  int n2 = 0;
  int _hp = 0, _hps = 1; // round 160: the page of the party's challans / purchases loaded so far, and how many pages
  bool _hMore = false; // round 160: a next page is loading
  double _hSum = 0; // round 160: the total of every challan / purchase in the dates (from the server's summary)
  static const _hPer = 20;
  int _sp = 1, _bp = 1; // round 135: page of the product's sales / purchases

  M get doc {
    final id = widget.row['id'];
    if (kind == 'quote') return quotesOf(db).where((x) => eqId(x['id'], id)).firstOrNull ?? widget.row;
    if (kind == 'challan' || kind == 'sale') return challansOf(db).where((x) => eqId(x['id'], id)).firstOrNull ?? widget.row;
    if (kind == 'debtor' || kind == 'creditor') return partiesOf(db).where((x) => eqId(x['id'], id)).firstOrNull ?? widget.row;
    if (kind == 'product') return {...widget.row, ...productsOf(db).where((x) => eqId(x['id'], id)).firstOrNull ?? const {}};
    if (kind == 'purchase') return {...widget.row, ...?purchaseInvoices(db).where((x) => str(x['no']) == str(widget.row['no'])).firstOrNull};
    final v = widget.row['v'] is Map ? asMap(widget.row['v']) : widget.row;
    return vouchersOf(db).where((x) => eqId(x['id'], v['id'])).firstOrNull ?? v;
  }

  @override
  Widget build(BuildContext context) {
    final d = doc;
    // recent history from the server (works even when the phone keeps only part of the book)
    want('hist', '$kind|${d['id']}|$from|$to', () async {
      setS(() => busy = true);
      try {
        if (kind == 'debtor' || kind == 'creditor') {
          // round 17: no recent entries; the party's challans (debtor) / purchases (creditor), filtered by date
          // round 160: 20 at a time – the next 20 come as you scroll down (never every challan at once)
          await _histPage(d, 1);
        }
      } catch (_) {
        /* the page still shows what the app has */
      } finally {
        setS(() => busy = false);
      }
    });
    final body = switch (kind) {
      'challan' || 'sale' || 'quote' => _doc(d),
      'debtor' || 'creditor' => _party(d),
      'product' => _product(d),
      'purchase' => _purchase(d),
      'entry' => _entry(d),
      _ => _voucher(d),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        body,
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerRight,
          child: Btn('Close', icon: 'X', onTap: () => Navigator.of(context).pop()),
        ),
      ],
    );
  }

  // ───────── building blocks ─────────
  Widget _head(String title, String sub, List<Widget> tags, List<Widget> actions, {String ic = 'FileText', Color? tc}) {
    _top = this;
    _acts = [for (final b in actions.whereType<Btn>()) if (b.onTap != null) ((b.label ?? '').toLowerCase(), b.onTap!)];
    return _head0(title, sub, tags, actions, ic: ic, tc: tc);
  }

  // round 148 (Tally keys on a details page): Alt + P print, Alt + W share (WhatsApp), Alt + D delete, Alt + E edit
  static _DetailPageState? _top;
  List<(String, VoidCallback)> _acts = const [];
  static bool actKey(String what) {
    final s = _top;
    if (s == null || !s.mounted || ModalRoute.of(s.context)?.isCurrent != true) return false;
    bool has(String l, List<String> w) => w.any((x) => l == x || l.startsWith('$x ') || l.endsWith(' $x') || l.contains(' $x '));
    final words = switch (what) {
      'print' => const ['print', 'voucher'],
      'share' => const ['share'],
      'delete' => const ['delete'],
      'edit' => const ['edit', 'edit / move'],
      'duplicate' => const ['duplicate'],
      'return' => const ['return'],
      _ => const <String>[],
    };
    final a = s._acts.where((x) => has(x.$1, words)).firstOrNull;
    if (a == null) return false;
    a.$2();
    return true;
  }

  Widget _head0(String title, String sub, List<Widget> tags, List<Widget> actions, {String ic = 'FileText', Color? tc}) => AppCard(
    child: Wrap(
      spacing: 14,
      runSpacing: 10,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(12)),
              alignment: Alignment.center,
              child: Ic(ic, size: 20, color: C.acTx),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: ts(size: 18, w: FontWeight.w700, color: tc),
                  ),
                  if (sub.isNotEmpty)
                    Text(
                      sub,
                      style: ts(size: Z.fsSm, color: C.mu),
                    ),
                  if (tags.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Wrap(spacing: 6, runSpacing: 4, children: tags),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (actions.isNotEmpty) Wrap(spacing: 8, runSpacing: 6, children: actions),
      ],
    ),
  );

  /// round 17: every section is a card that stays closed until it is tapped
  Widget _kv(String title, List<List<dynamic>> rows, {String ic = 'Info'}) {
    final shown = rows.where((r) => r[1] != null && !(r[1] is String && (r[1] as String).trim().isEmpty)).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: FoldCard(
        title: title,
        ic: ic,
        sub: '${shown.length} item${shown.length == 1 ? '' : 's'}',
        child: LayoutBuilder(
          builder: (_, cs) {
            final cols = cs.maxWidth > 900
                ? 4
                : cs.maxWidth > 560
                ? 3
                : 2;
            final w = (cs.maxWidth - (cols - 1) * 14) / cols;
            return Wrap(
              spacing: 14,
              runSpacing: 12,
              children: [
                for (final r in shown)
                  SizedBox(
                    width: w,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          str(r[0]).toUpperCase(),
                          style: ts(size: 10.5, w: FontWeight.w600, color: C.mu, ls: .4),
                        ),
                        const SizedBox(height: 3),
                        r[1] is Widget ? r[1] as Widget : Text(str(r[1]), style: ts(w: FontWeight.w600)),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _sec(String title, Widget child, {String ic = 'List', Widget? action, String? sub}) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: FoldCard(title: title, ic: ic, action: action, sub: sub, child: child),
  );

  Widget _stats(List<Widget> s) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: CardGrid(cols: 4, children: s),
  );

  String _who(dynamic party) {
    final p = partyById(db, party);
    return p == null ? str(party) : [p['name'], if (truthy(p['company']) && p['company'] != p['name']) p['company']].join(' · ');
  }

  // ───────── round 32: purchase invoice ─────────
  Widget _purchase(M v) {
    final gst = v['bill'] == 'GST';
    final ls = maps(v['lines'] ?? v['items']);
    final b = payBreakdown(db, v);
    final st = truthy(v['rej']) ? 'Rejected' : (truthy(v['pend']) ? 'Pending' : 'Accepted');
    final taxable = r2(sum(ls, (l) => n0(l['amt']))), tax = r2(sum(ls, (l) => n0(l['tax'])));
    final total = v['total'] != null ? n0(v['total']) : r2(taxable + tax + n0(v['round']));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(
          str(v['no']),
          '${fmtD(v['date'])} · ${truthy(v['sup']) ? _who(v['sup']) : str(v['supName']).ifEmpty('Cash purchase')}',
          [billTag(str(v['bill'])), statusTag(st == 'Accepted' ? 'Approved' : st)],
          [
            Btn('Print', icon: 'Printer', onTap: () => openPurchaseView({...v, 'lines': ls})),
            if (truthy(v['sup'])) Btn('Party ledger', icon: 'BookMarked', onTap: () => openPartyLedger(v['sup'])),
            // round 135: Edit opens the purchase form with this invoice loaded (as Purchases › Edit)
            if (_canEditPurchase(v)) Btn('Edit', icon: 'Pencil', onTap: () => _editPurchase(v, ls)),
            // round 159: the purchase's Bilty photo, as on a challan
            if (truthy(v['bilty']))
              Btn('View Bilty', icon: 'Camera', onTap: () => viewBilty({'id': str(v['key']), 'no': str(v['no']), 'bilty': true, '_purchase': true}))
            else if (canBilty({'_purchase': true}))
              Btn('Add Bilty', icon: 'Camera', onTap: () => openBiltyEditor({'id': str(v['key']), 'no': str(v['no']), '_purchase': true})),
          ],
          ic: 'ShoppingCart',
        ),
        _kv('Details', [
          ['Invoice no', str(v['no'])],
          ['Date', fmtD(v['date'])],
          ['Supplier', truthy(v['sup']) ? pname(db, v['sup']) : str(v['supName']).ifEmpty('STP purchase')],
          ['Supplier bill no', str(v['billNo'])],
          ['Bill', gst ? 'GST bill (with tax)' : 'STP bill (no tax)'],
          ['Status', st],
          ['Made by', str(v['by'])],
          if (truthy(v['okBy'])) [st == 'Rejected' ? 'Rejected by' : 'Accepted by', str(v['okBy'])],
          ['Payment', payLabel(db, v)],
          // round 159: the Freight amount and the Other expenses apart (dlv holds both, frt is the Freight)
          if (n0(v['frt']) > 0) ['Freight amount', '${money(v['frt'])}${gst && n0(v['dlvGst']) > 0 ? ' + ${numStr(n0(v['dlvGst']))}% GST' : ''}'],
          if (r2(n0(v['dlv']) - n0(v['frt'])) > 0) ['Other expenses', '${money(r2(n0(v['dlv']) - n0(v['frt'])))}${gst && n0(v['dlvGst']) > 0 ? ' + ${numStr(n0(v['dlvGst']))}% GST' : ''}'],
          if (n0(v['disc']) > 0 || n0(v['discPct']) > 0)
            [truthy(v['claim']) ? 'Claim' : 'Discount', n0(v['discPct']) > 0 ? '${numStr(n0(v['discPct']))}%' : money(v['disc'])],
          if (n0(v['stp']) > 0) ['STP for party', '${money(v['stp'])} (STP account, not part of bill)'],
          if (truthy(v['nar'])) ['Narration', str(v['nar'])],
        ]),
        _sec(
          'Products (${ls.length})',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // round 36: invoice-style lines (rate = amount / quantity, before GST)
              InvoiceLines(
                rateHead: gst ? 'Rate (excl. GST)' : 'Rate',
                lines: [
                  for (final l in ls)
                    () {
                      final pr = prod(db, l['pid']), q = n0(l['qty']);
                      return InvLine(
                        name: str(pr['name']).ifEmpty('Product'),
                        label: productLabel(db, pr, gst: gst ? n0(l['gst']) : null),
                        qty: '${numStr(q)} ${str(pr['unit'])}',
                        rate: q != 0 ? '${money(r2(n0(l['amt']) / q))}/${str(pr['unit']).ifEmpty('unit')}' : '',
                        amount: money(n0(l['amt'])),
                        extra: gst && n0(l['tax']) > 0 ? '+ GST ${money(n0(l['tax']))}' : '',
                      );
                    }(),
                ],
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 340),
                  child: Totals([
                    if (totalQtyText(db, ls).isNotEmpty) totalQtyRow(totalQtyText(db, ls)), // round 44 / 45: bold, first
                    if (n0(v['discPct']) > 0 || n0(v['disc']) > 0)
                      truthy(v['claim'])
                          ? ['Claim', n0(v['discPct']) > 0 ? '+ ${numStr(n0(v['discPct']))}%' : '+ ${money(v['disc'])}']
                          : ['Discount', n0(v['discPct']) > 0 ? '${numStr(n0(v['discPct']))}%' : '− ${money(v['disc'])}'],
                    if (n0(v['frt']) > 0) ['Freight', money(v['frt'])], // round 159
                    if (r2(n0(v['dlv']) - n0(v['frt'])) > 0) ['Other expenses', money(r2(n0(v['dlv']) - n0(v['frt'])))],
                    [gst ? 'Taxable value' : 'Sub total', money(taxable)],
                    // round 101: CGST + SGST (same state) or IGST (other state), freight GST included
                    if (gst) ...() {
                      final t = r2(tax + purchaseDlvTax(v));
                      return truthy(v['inter'])
                          ? [
                              ['IGST', money(t)],
                            ]
                          : [
                              ['CGST', money(r2(t / 2))],
                              ['SGST', money(r2(t - r2(t / 2)))],
                            ];
                    }(),
                    if (n0(v['round']).abs() > 0.004) ['Round off', money(n0(v['round']))],
                    ['Total', money(total), true],
                    if (n0(v['stp']) > 0) ['STP for party (not in bill)', money(v['stp'])],
                  ]),
                ),
              ),
            ],
          ),
          ic: 'Package',
        ),
        _sec(
          'Payment',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final l in (b['lines'] as List).cast<List>())
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(child: Text(str(l[0]))),
                      Text(
                        money(l[1]),
                        style: ts(w: FontWeight.w600, color: C.ok),
                      ),
                    ],
                  ),
                ),
              if ((b['lines'] as List).isEmpty) Text('Nothing paid yet (credit).', style: ts(color: C.mu)),
              const Divider(),
              Row(
                children: [
                  Expanded(
                    child: Text('Balance payable', style: ts(w: FontWeight.w700)),
                  ),
                  Text(
                    money(r2((total - n0(b['paid'])).clamp(0, double.infinity))),
                    style: ts(w: FontWeight.w700, color: total - n0(b['paid']) > 0.005 ? C.bad : C.ok),
                  ),
                ],
              ),
            ],
          ),
          ic: 'Wallet',
        ),
      ],
    );
  }

  // ───────── round 135: Edit from the details page ─────────
  /// a challan / sale: the Admin edits any one not cancelled (an approved one's edit follows the same rules as the
  /// list); a Manager / staff with the Edit tick of Challan (or Sales) – the change of an approved one waits for approval
  bool _canEditDoc(M c) {
    if (kind == 'quote' || truthy(c['deleted']) || truthy(c['ret']) || c['status'] == 'Cancelled' || ctl.me == null) return false;
    if (isAdmin(ctl.me)) return true;
    final mod = truthy(c['direct']) || str(c['no']).toUpperCase().startsWith('SALE-') ? 'sales' : 'challan';
    return !isGodown(ctl.me) && canMod(ctl.me, mod, 'e');
  }

  Future<void> _editDoc(M c) async {
    await DataLayer.whenSaved(); // a save on its way finishes first, so the form has the latest challan
    if (!await store.need(parties: [c['party']])) return;
    final db = store.db!;
    final h = challansOf(db).where((z) => eqId(z['id'], c['id'])).firstOrNull;
    if (h == null) return notify('Reload the page and try again');
    if (h['status'] == 'Approved' && challansOf(db).any((r) => live(r) && eqId(r['ret'], h['id'])))
      return notify('This challan has a sale return. Delete the return first, then edit the challan.');
    await openDoc(truthy(h['direct']) || kind == 'sale' ? 'sale' : 'challan', init: h);
    await DataLayer.whenSaved();
    if (mounted) setState(() {});
  }

  /// a purchase invoice: not a rejected one; the Admin, or a user with the Edit tick of Purchase
  bool _canEditPurchase(M v) => !truthy(v['rej']) && ctl.me != null && (isAdmin(ctl.me) || (!isGodown(ctl.me) && canMod(ctl.me, 'purchase', 'e')));

  Future<void> _editPurchase(M v, List<M> ls) async {
    await DataLayer.whenSaved();
    await openPurchaseForm(init: {...v, 'key': v['key'] ?? v['id'], 'lines': ls});
    await DataLayer.whenSaved();
    if (mounted) setState(() {});
  }

  // ───────── challan / sale / quotation ─────────
  Widget _doc(M c) {
    final q = kind == 'quote', b = billOf(c), gst = b == 'GST', inc = gst && truthy(c['inc']);
    final k = calc(c), items = maps(c['items']), p = partyById(db, c['party']) ?? {};
    final ok = !q && c['status'] == 'Approved', pay = ok && !truthy(c['ret']) ? challanPayments(db, c) : null;
    final noRate = items.where((i) => !(n0(i['rate']) > 0)).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(
          str(c['no']),
          '${fmtD(c['date'])} · ${_who(c['party'])}${truthy(c['nar']) ? '\nNarration: ${c['nar']}' : ''}',
          [
            billTag(b),
            if (truthy(c['deleted'])) toneTag('Deleted', 'bad', icon: 'Trash') else statusTag(str(c['status'])),
            if (truthy(c['direct'])) toneTag('Without challan', 'info'),
            if (noRate > 0) toneTag('Rate pending · $noRate', 'warn', icon: 'AlertTriangle'),
          ],
          [
            // round 31: one print for the whole challan (GST bill and cash part together)
            Btn('Print', icon: 'Printer', onTap: () => openPrint(c, q ? 'quote' : 'challan')),
            // round 149: Share (WhatsApp) and Sale return here too, as on the list (Alt + W / Ctrl + F8)
            Btn('Share', icon: 'Share2', tip: 'Share as PDF (Alt + W)', onTap: () => shareDoc(() => openPrint(c, q ? 'quote' : 'challan'))),
            if (!q && isAdmin(ctl.me) && live(c) && !truthy(c['ret']) && !truthy(c['deleted']) && c['id'] != null)
              Btn('Return', icon: 'RotateCcw', tip: 'Sale return – credit note (Ctrl + F8)', onTap: () async {
                if (!await store.need(parties: [c['party']])) return;
                if (!mounted) return;
                final h = challansOf(store.db!).where((z) => eqId(z['id'], c['id'])).firstOrNull ?? c;
                final r = await openModal<bool>((ctx) => ReturnForm(c: h), title: 'Sale return · ${c['no']}', wide: true);
                if (r == true) store.up();
              }),
            if (truthy(c['party'])) Btn('Party ledger', icon: 'BookMarked', onTap: () => openPartyLedger(c['party'])),
            // round 160: the party's summary (sales / purchases month-wise, what it bought) beside its ledger
            if (truthy(c['party'])) Btn('Party Summary', icon: 'PieChart', onTap: () => openPartySummary(c['party'], name: str(c['partyName']))),
            // round 135: Edit opens the challan / sale form with this one loaded (as on the Challans / Sales list)
            if (_canEditDoc(c)) Btn('Edit', icon: 'Pencil', onTap: () => _editDoc(c)),
            if (!q) Btn('Activity', icon: 'History', onTap: () => openChallanActivity(c)), // round 131
            // round 45/56: the bilty photo – View Bilty (with Share) and Edit Bilty, or Add Bilty when there is none yet
            // round 154: a quotation's bilty too
            if (truthy(c['bilty'])) Btn('View Bilty', icon: 'Eye', onTap: () => viewBilty(c, changed: () => setState(() {}))),
            if (!truthy(c['deleted']) && (!q || c['status'] == 'Open') && canBilty(c))
              Btn(truthy(c['bilty']) ? 'Edit Bilty' : 'Add Bilty', icon: truthy(c['bilty']) ? 'Pencil' : 'Camera', onTap: () => openBiltyEditor(c, changed: () => setState(() {}))),
          ],
          ic: q
              ? 'FileText'
              : truthy(c['direct'])
              ? 'IndianRupee'
              : 'Receipt',
        ),
        _kv('Details', [
          [
            q
                ? 'Quotation no'
                : truthy(c['direct'])
                ? 'Sale no'
                : 'Challan no',
            str(c['no']),
          ],
          ['Date', fmtD(c['date'])],
          ['Customer', str(p['name']).ifEmpty(pname(db, c['party']))],
          ['Mobile', str(p['mobile'])],
          ['Alternative mobile', [str(p['altMobile']), str(p['altMobile2'])].where((x) => x.isNotEmpty).join(', ')], // round 98
          ['GSTIN', str(p['gst'])],
          ['Bill', gst ? 'Tax (GST)' : 'STP'],
          if (gst && (!noIgst || truthy(c['inter']))) ['Supply', truthy(c['inter']) ? 'Inter-state (IGST)' : 'Intra-state (CGST + SGST)'], // round 103: desktop – shown only for an older IGST bill
          if (gst) ['Rates', inc ? 'Inclusive of GST' : 'Exclusive of GST'],
          ['Status', str(c['status'])],
          ['Made by', str(c['by'])],
          if (truthy(c['okBy'])) ['Approved by', '${c['okBy']}${truthy(c['okOn']) ? ' · ${fmtD(c['okOn'])}' : ''}'],
          if (truthy(c['project'])) ['Project', str(c['project'])], // round 57
          ['Vehicle', str(c['vehicle'])],
          ['Driver', str(c['driver'])],
          ['Paper no', str(c['paperNo'])],
          if (dlvOf(c) > 0) ['Freight amount', '${money(dlvOf(c))}${dlvGstOf(c) > 0 ? ' + ${numStr(dlvGstOf(c))}% GST' : ''}'],
          if (truthy(c['nar'])) ['Narration', str(c['nar'])],
          if (stpOf(c) > 0 && !Api.gstOnly) ['GST bill + STP part', // round 92: not in GST mode
            '${money(k.total)} + ${money(k.stp)} = ${money(r2(k.total + k.stp))}'],
        ]),
        _sec(
          'Products (${items.length})',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // round 36: invoice-style lines – product, its label (category / code), quantity, rate and amount
              InvoiceLines(
                rateHead: 'Rate${gst ? (inc ? ' (incl. GST)' : ' (excl. GST)') : ''}',
                lines: [
                  for (final it in items)
                    () {
                      final pr = prod(db, it['pid']), r = n0(it['rate']);
                      final rate = inc ? r * (1 + n0(it['gst']) / 100) : r;
                      final amt = n0(it['qty']) * r * (gst ? 1 + n0(it['gst']) / 100 : 1);
                      return InvLine(
                        name: str(pr['name']).ifEmpty('Product'),
                        label: productLabel(db, pr, gst: gst ? n0(it['gst']) : null),
                        qty: qtyText(pr, it),
                        rate: r > 0 ? '${money(rate)}/${str(truthy(it['uu']) ? it['uu'] : pr['unit']).ifEmpty('unit')}' : '',
                        ratePending: !(r > 0),
                        amount: money(amt),
                      );
                    }(),
                  if (dlvOf(c) > 0 && !truthy(c['ret']))
                    InvLine(
                      name: 'Freight amount',
                      label: dlvGstOf(c) > 0 && gst ? 'GST ${numStr(dlvGstOf(c))}%' : '',
                      qty: '1',
                      rate: money(dlvOf(c)),
                      amount: money(dlvOf(c) * (gst ? 1 + dlvGstOf(c) / 100 : 1)),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              docTotals(k, b, truthy(c['inter']), inc, q ? '' : totalQtyText(db, items)), // round 45: Total Qty first, bold
            ],
          ),
          ic: 'Package',
        ),
        if (pay != null)
          _sec(
            'Money received',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (maps(pay['rows']).isEmpty) Text('Nothing received yet.', style: ts(color: C.mu)),
                for (final r in maps(pay['rows']))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(child: Text(str(r['label']))),
                        Text(
                          money(r['amt']),
                          style: ts(w: FontWeight.w600, color: C.ok),
                        ),
                      ],
                    ),
                  ),
                const Divider(),
                Row(
                  children: [
                    Expanded(
                      child: Text('Balance due', style: ts(w: FontWeight.w700)),
                    ),
                    Text(
                      money(pay['due']),
                      style: ts(w: FontWeight.w700, color: n0(pay['due']) > 0.005 ? C.bad : C.ok),
                    ),
                  ],
                ),
                // round 150: after an edit lowered a paid challan, the money over its total stays with the party
                if (!q && truthy(c['party']) && advance(db, c['party']) > 0.005)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      key: const ValueKey('partyAdvance'),
                      children: [
                        Expanded(child: Text('Party advance (credit)', style: ts(color: C.mu))),
                        Text(money(advance(db, c['party'])), style: ts(w: FontWeight.w600, color: C.ok)),
                      ],
                    ),
                  ),
              ],
            ),
            ic: 'IndianRupee',
          ),
      ],
    );
  }

  // ───────── debtor / creditor ─────────
  Widget _party(M p) {
    final cust = kind == 'debtor', id = p['id'];
    double o(String b) => outstanding(db, id, b);
    final adv = advance(db, id), ci = cust ? creditIssue(db, id) : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(
          str(p['name']),
          [str(p['company']), str(p['code'])].where((x) => x.isNotEmpty).join(' · '),
          [
            toneTag(cust ? 'Debtor (customer)' : 'Creditor (supplier)', cust ? 'ok' : 'warn'),
            // round 106: GST registered (its GSTIN) or URP – Unregistered Person
            partyUrp(p) ? toneTag('URP · Unregistered', 'warn') : toneTag('GST registered', 'ok', icon: 'CheckCircle'),
            // round 131: 30 days orange, more than 40 red, more than 50 blinking, 60 locked (Debtors and Creditors)
            if (dueStop(db, id).isNotEmpty)
              Blink(child: toneTag('Due ${dueAge(db, id)} days · account locked', 'bad', icon: 'Lock'))
            else if (dueLevel(db, id) == 'blink')
              Blink(child: toneTag('${cust ? 'Payment due' : 'Bill unpaid'} ${dueAge(db, id)} days', 'bad', icon: 'AlertTriangle'))
            else if (dueLevel(db, id) == 'red')
              toneTag('${cust ? 'Payment due' : 'Bill unpaid'} ${dueAge(db, id)} days', 'bad', icon: 'Clock')
            else if (dueLevel(db, id) == 'orange')
              toneTag('${cust ? 'Payment due' : 'Bill unpaid'} ${dueAge(db, id)} days', 'warn', icon: 'Clock'),
          ],
          [Btn('Ledger', icon: 'BookMarked', onTap: () => openPartyLedger(id)), Btn('Party Summary', icon: 'PieChart', onTap: () => openPartySummary(id, name: str(p['name'])))], // round 160
          ic: cust ? 'Users' : 'Truck',
          tc: dueTone(dueLevel(db, id)),
        ),
        if (ci.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: C.badBg,
              border: Border.all(color: C.badBd),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Ic('AlertTriangle', size: 14, color: C.bad),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    ci,
                    style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.bad),
                  ),
                ),
              ],
            ),
          ),
        _stats([
          Stat(ic: 'Clock', k: cust ? 'GST receivable' : 'GST payable', v: money(o('GST')), tone: o('GST') > 0.005 ? 'bad' : null, on: () => _billsOpen(p, cust, 'GST')),
          Stat(ic: 'Banknote', k: cust ? 'STP receivable' : 'STP payable', v: money(o('CASH')), tone: o('CASH') > 0.005 ? 'bad' : null, on: () => _billsOpen(p, cust, 'CASH')),
          Stat(ic: 'Wallet', k: 'Advance', v: money(adv), tone: adv > 0.005 ? 'ok' : null, on: () => openPartyLedger(id)),
          if (cust)
            Stat(ic: 'Scale', k: 'Credit limit', v: n0(p['creditLimit']) > 0 ? money(p['creditLimit']) : 'No limit', sub: n0(p['creditDays']) > 0 ? '${numStr(n0(p['creditDays']))} days' : null, on: () => openPartyLedger(id)),
        ]),
        _kv('Details', [
          ['Code', str(p['code'])],
          ['Name', str(p['name'])],
          // round 106: GST number, company name and URP status
          ['GST number', str(p['gst']).toUpperCase().ifEmpty('Not entered')],
          ['GST status', partyUrp(p) ? 'URP – Unregistered Person' : 'Registered · state code ${str(p['gst']).substring(0, 2)}'],
          ['Company', str(p['company'])],
          ['Mobile', str(p['mobile'])],
          ['Alternative mobile', [str(p['altMobile']), str(p['altMobile2'])].where((x) => x.isNotEmpty).join(', ')], // round 98
          ['PAN', str(p['pan']).ifEmpty(str(p['gst']).length == 15 ? str(p['gst']).substring(2, 12).toUpperCase() : '')],
          ['Email', str(p['email'])],
          ['Area / group', str(p['group'] ?? p['area'])],
          ['Address', str(p['address'])],
          ['State', str(p['state'])],
          ['Pincode', str(p['pincode'])],
          ['City / Outer', str(p['loc'])],
          ['Date of birth', truthy(p['dob']) ? fmtD(str(p['dob'])) : ''], // round 82
          ['Anniversary', truthy(p['anniversary']) ? fmtD(str(p['anniversary'])) : ''],
        ]),
        _partyDocs(cust),
      ],
    );
  }

  /// round 38: a receivable / payable card opens the bills of that account still not fully paid
  void _billsOpen(M p, bool cust, String b) {
    final nm = str(p['name']);
    if (cust) {
      final cs = challansOf(db).where((c) => eqId(c['party'], p['id']) && billOf(c) == b && due(c) > 0.005).toList();
      if (cs.isEmpty) {
        openPartyLedger(p['id']);
        return;
      }
      openChallanList('$nm · ${BILLS[b] ?? b} bills due', cs);
    } else {
      final pis = purchaseInvoices(db).where((i) => eqId(i['sup'], p['id']) && str(i['bill']) == b && n0(i['bal']) > 0.005).toList();
      if (pis.isEmpty) {
        openPartyLedger(p['id']);
        return;
      }
      openPurchaseList('$nm · ${BILLS[b] ?? b} invoices due', pis);
    }
  }

  /// round 160: one page (20) of the party's challans / purchases in the dates; page 1 starts the list again
  Future<void> _histPage(M d, int page) async {
    final key = '$kind|${d['id']}|$from|$to';
    final f = {if (from.isNotEmpty) 'from': from, if (to.isNotEmpty) 'to': to, 'page': page, 'pageSize': _hPer};
    final b = asMap(kind == 'debtor' ? await Api.challans.list({'party': d['id'], 'direct': 'false', ...f}) : await Api.purchases.list({'supplier': d['id'], ...f}));
    if (key != '$kind|${doc['id']}|$from|$to') return; // the dates changed meanwhile
    final rows = maps(b['rows'] ?? b['data'] ?? b);
    setS(() {
      hist2 = page <= 1 ? rows : [...hist2, ...rows];
      n2 = n0(b['total'] ?? rows.length).toInt();
      _hp = n0(b['page'] ?? page).toInt();
      _hps = n0(b['pages'] ?? 1).toInt();
      final sm = asMap(b['summary']);
      if (page <= 1) _hSum = n0(sm['total'] ?? sm['amount'] ?? -1).toDouble();
    });
  }

  Future<void> _histMore(int page) async {
    if (_hMore) return;
    _hMore = true;
    try {
      await _histPage(doc, page);
    } catch (_) {
      notify('Could not load more');
    } finally {
      _hMore = false;
    }
  }

  /// round 17: the party's challans (debtor) or purchases (creditor) with a From / To date filter
  /// round 160: From and To on ONE row (also on a phone), 20 at a time with more as you scroll
  Widget _partyDocs(bool cust) {
    final shown = hist2;
    Widget dateF(String l, String v, void Function(String) c) => Fld(l: l, t: 'date', v: v, c: (x) => setState(() => c(x)), noCheck: true);
    final filter = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 200), child: dateF('From', from, (x) => from = x))),
        const SizedBox(width: 8),
        Expanded(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 200), child: dateF('To', to, (x) => to = x))),
        if (from.isNotEmpty || to.isNotEmpty) ...[
          const SizedBox(width: 6),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: IconBtn('X', tip: 'Clear the dates', onTap: () => setState(() => from = to = '')),
          ),
        ],
        if (!isPhone(context)) const Spacer(),
      ],
    );
    final range = from.isEmpty && to.isEmpty ? 'All dates' : '${from.isEmpty ? 'Start' : fmtD(from)} – ${to.isEmpty ? 'today' : fmtD(to)}';
    final list = busy
        ? const Loader()
        : shown.isEmpty
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(cust ? 'No challans in these dates.' : 'No purchases in these dates.', style: ts(color: C.mu)),
          )
        : cust
        ? Tbl(
            h: const ['No', 'Date', 'Bill', 'Total', 'Status', ''],
            rows: [
              for (final c in shown)
                [Text(str(c['no']), style: ts(w: FontWeight.w600)), fmtD(c['date']), billTag(billOf(c)), money(c['total'] ?? total(c)), statusTag(str(c['status'])), detailBtn('challan', c)],
            ],
            onRow: (i) => openDetail(truthy(shown[i]['direct']) ? 'sale' : 'challan', shown[i]),
          )
        : Tbl(
            h: const ['Invoice', 'Date', 'Supplier bill', 'Bill', 'Total', 'Status'],
            rows: [
              for (final v in shown)
                [
                  Text(str(v['no']), style: ts(w: FontWeight.w600)),
                  fmtD(v['date']),
                  str(v['billNo']).ifEmpty('–'),
                  billTag(billOf(v)),
                  money(v['total']),
                  statusTag(
                    truthy(v['rej'])
                        ? 'Rejected'
                        : truthy(v['pend'])
                        ? 'Pending'
                        : 'Approved',
                  ),
                ],
            ],
            onRow: (i) => _openPurchaseRow(shown[i]),
          );
    final tot = _hSum >= 0 && n2 > shown.length ? _hSum : sum(shown, (c) => n0(c['total'] ?? (cust ? total(c) : 0)));
    return _sec(
      cust ? 'Challans' : 'Purchases',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          filter,
          const SizedBox(height: 10),
          if (!busy && shown.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                n2 > shown.length
                    ? '${shown.length} of $n2 ${cust ? 'challan' : 'purchase'}s shown${_hSum >= 0 ? ' · ${money(tot)}' : ''}'
                    : '${shown.length} ${cust ? 'challan' : 'purchase'}${shown.length == 1 ? '' : 's'} · ${money(tot)}',
                style: ts(size: Z.fsSm, color: C.tx2, w: FontWeight.w600),
              ),
            ),
          list,
          if (!busy && n2 > 0) MoreOnScroll(page: _hp, pages: _hps, total: n2, onPage: _histMore),
        ],
      ),
      ic: cust ? 'Receipt' : 'ShoppingCart',
      sub: busy ? range : '$range · ${n2 > 0 ? n2 : shown.length} ${cust ? 'challan' : 'purchase'}${(n2 > 0 ? n2 : shown.length) == 1 ? '' : 's'}',
    );
  }

  /// round 38: a purchase line / invoice row opens its purchase invoice
  /// round 135: the invoice is loaded first (its supplier's rows and the invoice itself) when the phone does not have it
  /// yet – before, a purchase not in the phone's part of the book said "could not be found" – and it opens the
  /// Purchase details page (with Edit)
  Future<void> _openPurchaseRow(M x) async {
    final key = truthy(x['key']) ? str(x['key']) : (truthy(x['inv']) ? str(x['inv']) : 'L${str(x['id'])}');
    M? find() => purchaseInvoices(store.db!).where((i) => str(i['key']) == key || (truthy(x['no'] ?? x['invNo']) && str(i['no']) == str(x['no'] ?? x['invNo']) && (!truthy(x['sup']) || eqId(i['sup'], x['sup'])))).firstOrNull;
    var inv = find();
    if (inv == null) {
      if (!await needPurchase({'key': truthy(x['inv']) ? x['inv'] : x['id'], 'sup': x['sup']})) return;
      inv = find();
    }
    if (inv == null) return notify('This purchase could not be found');
    openDetail('purchase', inv);
  }

  /// round 135: page numbers under the product's sales / purchases (10 a page)
  static const _per = 10;
  Widget _pageBar(int page, int pages, int total, void Function(int) go) {
    if (pages <= 1) return const SizedBox();
    final from = (page - 1) * _per + 1, to = (page * _per).clamp(0, total);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 6,
        children: [
          Text('$from–$to of $total · page $page / $pages', style: ts(size: Z.fsSm, color: C.mu)),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Btn('Previous', icon: 'ArrowLeft', sm: true, onTap: page > 1 ? () => go(page - 1) : null),
              const SizedBox(width: 6),
              Btn('Next', icon: 'ChevronRight', sm: true, onTap: page < pages ? () => go(page + 1) : null),
            ],
          ),
        ],
      ),
    );
  }

  // ───────── product ─────────
  Widget _product(M p) {
    final id = p['id'], G = godowns(db), unit = str(p['unit']).ifEmpty('unit');
    final st = p['stock'] != null ? n0(p['stock']) : stockQtyFast(db, id), a = p['avgCost'] != null ? n0(p['avgCost']) : avg(db, id);
    // round 135: the whole history, newest first, 10 rows a page (from the server when the book is not on the phone)
    final rc = p['_recent'] is Map ? asMap(p['_recent']) : null;
    final sales = <(M, M)>[];
    if (rc != null && rc['sales'] is List) {
      for (final r in maps(rc['sales'])) sales.add((r, r));
    } else {
      for (final c in rc != null ? maps(rc['challans']) : challansOf(db)) {
        if (c['status'] != 'Approved' || truthy(c['ret']) || truthy(c['deleted'])) continue;
        for (final i in maps(c['items'])) {
          if (eqId(i['pid'], id)) sales.add((c, i));
        }
      }
      sales.sort((a, b) => str(b.$1['date']).compareTo(str(a.$1['date'])));
    }
    final buys = rc != null && rc['buys'] is List
        ? maps(rc['buys'])
        : ((rc != null ? maps(rc['purchases']) : purchasesOf(db)).where((x) => eqId(x['pid'], id) && !truthy(x['adj'])).toList()..sort((a, b) => str(b['date']).compareTo(str(a['date']))));
    double rateOf(M x) => x['rate'] != null ? n0(x['rate']) : (n0(x['qty']) != 0 ? r2(n0(x['amt']) / n0(x['qty'])) : 0);
    final sPages = (sales.length / _per).ceil(), bPages = (buys.length / _per).ceil();
    final sp = _sp.clamp(1, sPages < 1 ? 1 : sPages), bp = _bp.clamp(1, bPages < 1 ? 1 : bPages);
    final salesPg = sales.skip((sp - 1) * _per).take(_per).toList(), buysPg = buys.skip((bp - 1) * _per).take(_per).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(
          str(p['name']),
          [str(p['code']), catName(db, p['cid'])].where((x) => x.isNotEmpty).join(' · '),
          [if (st <= 0) toneTag('Out of stock', 'bad') else if (st <= 5) toneTag('Low stock', 'warn')],
          [],
          ic: 'Package',
        ),
        _stats([
          Stat(ic: 'Package', k: 'In stock', v: '${numStr(st)} $unit', tone: st <= 0 ? 'bad' : null, on: () => _stockByGodown(p, unit, a)),
          Stat(ic: 'IndianRupee', k: 'Selling price', v: n0(p['sell']) > 0 ? money(p['sell']) : '–', on: () => _salesOf(p)),
          Stat(ic: 'Scale', k: 'Average cost', v: a > 0 ? money(a) : '–', on: () => _buysOf(p)),
          Stat(ic: 'Wallet', k: 'Stock value', v: money(r2(st * a)), on: () => _stockByGodown(p, unit, a)),
        ]),
        _kv('Details', [
          ['Code', str(p['code'])],
          ['Name', str(p['name'])],
          ['Category', catName(db, p['cid'])],
          ['Unit', unit],
          ['HSN', str(p['hsn'])],
          ['GST', '${numStr(n0(p['gst'] ?? 18))}%'],
          if (n0(p['sqft']) > 0) ['Sq.ft per $unit', numStr(n0(p['sqft']))],
          if (truthy(p['alt'])) ['Other unit', '1 ${p['alt']} = ${numStr(n0(p['af']))} $unit'],
          if (n0(p['obQty']) > 0) ['Opening stock', '${numStr(n0(p['obQty']))} $unit @ ${money(p['obRate'])}'],
        ]),
        if (G.length > 1)
          _sec(
            'Stock by godown',
            Tbl(
              h: const ['Godown', 'Stock'],
              rows: [
                for (final g in G) [str(g['name']), '${numStr(stockQtyFast(db, id, str(g['id'])))} $unit'],
              ],
            ),
            ic: 'Layers',
          ),
        _sec(
          'Recent sales',
          sales.isEmpty
              ? Text('No approved sales of this product yet.', style: ts(color: C.mu))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Tbl(
                      h: const ['Date', 'No', 'Customer', 'Qty', 'Rate'],
                      rows: [
                        for (final (c, i) in salesPg) [fmtD(c['date']), str(c['no']), pname(db, c['party']), '${numStr(n0(i['qty']))} $unit', money(i['rate'])],
                      ],
                      onRow: (k) => openDetail(truthy(salesPg[k].$1['direct']) ? 'sale' : 'challan', salesPg[k].$1),
                    ),
                    _pageBar(sp, sPages, sales.length, (n) => setState(() => _sp = n)),
                  ],
                ),
          ic: 'TrendingUp',
          sub: '${sales.length} sale${sales.length == 1 ? '' : 's'}',
        ),
        _sec(
          'Recent purchases',
          buys.isEmpty
              ? Text('No purchases of this product yet.', style: ts(color: C.mu))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Tbl(
                      h: const ['Date', 'Invoice', 'Supplier', 'Qty', 'Rate'],
                      rows: [
                        for (final x in buysPg) [fmtD(x['date']), str(x['invNo'] ?? x['inv']).ifEmpty('–'), pname(db, x['sup']), '${numStr(n0(x['qty']))} $unit', money(rateOf(x))],
                      ],
                      onRow: (k) => _openPurchaseRow(buysPg[k]),
                    ),
                    _pageBar(bp, bPages, buys.length, (n) => setState(() => _bp = n)),
                  ],
                ),
          ic: 'ShoppingCart',
          sub: '${buys.length} purchase${buys.length == 1 ? '' : 's'}',
        ),
      ],
    );
  }

  /// round 38: product cards – stock in each godown, every sale, every purchase
  void _stockByGodown(M p, String unit, double a) {
    final G = godowns(db);
    final rows = G.isEmpty ? [['All', '${numStr(stockQtyFast(db, p['id']))} $unit', money(r2(stockQtyFast(db, p['id']) * a))]] : [for (final g in G) [str(g['name']), '${numStr(stockQtyFast(db, p['id'], str(g['id'])))} $unit', money(r2(stockQtyFast(db, p['id'], str(g['id'])) * a))]];
    openListPage('${str(p['name'])} · stock', sub: 'Stock and value at average cost ${money(a)}', h: const ['Godown', 'Stock', 'Value'], rows: rows, empty: 'No godown');
  }

  void _salesOf(M p) {
    final cs = challansOf(db).where((c) => c['status'] == 'Approved' && !truthy(c['ret']) && maps(c['items']).any((i) => eqId(i['pid'], p['id']))).toList().reversed.toList();
    openListPage(
      '${str(p['name'])} · sales',
      sub: '${cs.length} approved bill${cs.length == 1 ? '' : 's'} · selling price ${n0(p['sell']) > 0 ? money(p['sell']) : '–'}',
      h: const ['Date', 'No', 'Customer', 'Qty', 'Rate'],
      rows: [
        for (final c in cs)
          for (final i in maps(c['items']).where((i) => eqId(i['pid'], p['id']))) [fmtD(c['date']), str(c['no']), pname(db, c['party']), numStr(n0(i['qty'])), money(i['rate'])],
      ],
      taps: [
        for (final c in cs)
          for (final _ in maps(c['items']).where((i) => eqId(i['pid'], p['id']))) () => openDetail(truthy(c['direct']) ? 'sale' : 'challan', c),
      ],
      empty: 'No approved sales of this product yet',
    );
  }

  void _buysOf(M p) {
    final bs = purchasesOf(db).where((x) => eqId(x['pid'], p['id']) && !truthy(x['adj'])).toList().reversed.toList();
    openListPage(
      '${str(p['name'])} · purchases',
      sub: '${bs.length} purchase${bs.length == 1 ? '' : 's'} · average cost ${avg(db, p['id']) > 0 ? money(avg(db, p['id'])) : '–'}',
      h: const ['Date', 'Invoice', 'Supplier', 'Qty', 'Rate'],
      rows: [for (final x in bs) [fmtD(x['date']), str(x['invNo'] ?? x['inv']).ifEmpty('–'), pname(db, x['sup']), numStr(n0(x['qty'])), money(x['rate'])]],
      taps: [for (final x in bs) () => _openPurchaseRow(x)],
      empty: 'No purchases of this product yet',
    );
  }

  // ───────── round 38: expense / income / transfer (contra) / general entry / journal ─────────
  Widget _entry(M v) {
    final type = str(v['type']), lbl = entryLabel(v), ge = isGE(v);
    final no = str(v['vno']).ifEmpty(str(v['ref']));
    String side(String k) {
      final a = str(v[k]);
      return a.toUpperCase().startsWith('P:') ? a.substring(2) : '';
    }

    final pDr = side('dr'), pCr = side('cr');
    // the other lines of a general entry that paid several parties (GE-0012-1, GE-0012-2 …)
    final m = RegExp(r'^(GE-\d+)-\d+$').firstMatch(no);
    final group = ge && m != null ? (vouchersOf(db).where((x) => isGE(x) && str(x['ref']).startsWith('${m.group(1)}-')).toList()..sort((a, b) => str(a['ref']).compareTo(str(b['ref'])))) : <M>[];
    // round 50: the lines of one split general entry (one GE number, one journal per line)
    final allSplit = ge && no.isNotEmpty ? geSplitOf(db, no) : <M>[];
    final split = allSplit.any(isJournalGE) ? allSplit : (ge && no.isNotEmpty ? geSplitOf(db, no, str(v['bill'])) : <M>[]);
    final isSplit = split.length > 1;
    final splitTotal = r2(sum(split, (x) => n0(x['amt'])));
    // round 60: one entry can have several From parties too; a To line taken from two From parties has two journals
    final sFrom = <String, double>{}, sTo = <String, M>{};
    for (final x in split) {
      sFrom[geFromKey(x)] = r2((sFrom[geFromKey(x)] ?? 0) + n0(x['amt'])); // round 68: a From expense by its category
      final k = isExpenseGE(x) ? 'E|${str(x['cat'])}' : isIncomeGE(x) ? 'I|${str(x['cat'])}' : str(x['dr']);
      final y = sTo[k];
      sTo[k] = y == null ? {...x} : {...y, 'amt': r2(n0(y['amt']) + n0(x['amt']))};
    }
    final toLs = sTo.values.toList();
    // round 69: a Debit / Credit entry – its Dr and Cr accounts, each with its amount
    final geRow = asMap(v['ge']);
    final geCr = maps(geRow['cr'] ?? v['cr']), geDr = maps(geRow['dr'] ?? v['dr']);
    final hasGeLines = ge && (geCr.isNotEmpty || geDr.isNotEmpty);
    final jv = hasGeLines || (ge && split.isNotEmpty && split.any(isJournalGE));
    final jDr = <String, double>{}, jCr = <String, double>{};
    double geTotal = splitTotal;
    bool geSplit = isSplit;
    if (hasGeLines) {
      String geLineName(M l) {
        final k = str(l['kind']);
        if (k == 'party') {
          final bl = str(l['bill']).toUpperCase() == 'GST' ? 'GST' : 'STP';
          return '${pname(db, l['to'])} ($bl)';
        }
        if (k == 'bank') return acc(db, l['acct']);
        return '${str(l['head'])} ($k)';
      }

      for (final l in geCr) {
        final nm = geLineName(l);
        jCr[nm] = r2((jCr[nm] ?? 0) + n0(l['amt']));
      }
      for (final l in geDr) {
        final nm = geLineName(l);
        jDr[nm] = r2((jDr[nm] ?? 0) + n0(l['amt']));
      }
      final tCr = r2(sum(geCr, (l) => n0(l['amt']))), tDr = r2(sum(geDr, (l) => n0(l['amt'])));
      geTotal = tCr > 0 ? tCr : tDr;
      geSplit = true;
    } else if (jv) {
      for (final x in split) {
        // round 70: a party line says which of its ledgers it went to (GST or Cash)
        String w(String a) => a.startsWith('P:') ? ' (${str(x['bill']).toUpperCase() == 'GST' ? 'GST' : 'STP'})' : '';
        final d = geAccName(db, str(x['dr']), x['cat']) + w(str(x['dr'])), c = geAccName(db, str(x['cr']), x['cat']) + w(str(x['cr']));
        jDr[d] = r2((jDr[d] ?? 0) + n0(x['amt']));
        jCr[c] = r2((jCr[c] ?? 0) + n0(x['amt']));
      }
    }
    final rows = <List<dynamic>>[
      ['Type', lbl],
      [type == 'Expense' || type == 'Income' ? 'Voucher no' : 'Entry no', no],
      ['Date', fmtD(v['date'])],
      [
        'Amount',
        Text(
          money(geSplit ? geTotal : v['amt']),
          style: ts(
            w: FontWeight.w700,
            color: type == 'Income'
                ? C.ok
                : type == 'Expense'
                ? C.bad
                : null,
          ),
        ),
      ],
      if (type == 'Expense') ...[
        ['Category', str(v['cat']).ifEmpty('–')],
        ['Paid from', acc(db, v['cr'])],
      ] else if (type == 'Income') ...[
        ['Category', str(v['cat']).ifEmpty('–')],
        ['Received in', acc(db, v['dr'])],
      ] else if (type == 'Contra') ...[
        ['From account', acc(db, v['cr'])],
        ['To account', acc(db, v['dr'])],
      ] else if (jv) ...[
        ['Credit (Cr) – To', [for (final e in jCr.entries) '${e.key} ${money(e.value)}'].join(', ')],
        ['Debit (Dr) – By', [for (final e in jDr.entries) '${e.key} ${money(e.value)}'].join(', ')],
      ] else if (ge && isSplit) ...[
        // round 60: the From parties and the To parties / expenses are in the tables below
        if (sFrom.length > 1) ['From parties / Expenses', '${sFrom.length} lines · see below'] else [isFromExpenseGE(v) ? 'From expense' : 'From party', geFromName(db, v)],
        ['To parties / Expenses / Income', '${toLs.length} line${toLs.length == 1 ? '' : 's'} · see below'],
      ] else if (ge) ...[
        [isFromExpenseGE(v) ? 'From expense' : 'From party', geFromName(db, v)],
        if (isExpenseGE(v)) ['Expense', str(v['cat']).ifEmpty('–')] else if (isIncomeGE(v)) ['Income', str(v['cat']).ifEmpty('–')] else ['To party', acc(db, v['dr'])],
      ] else ...[
        ['Debit', acc(db, v['dr'])],
        ['Credit', acc(db, v['cr'])],
      ],
      if (!jv && truthy(v['bill'])) ['Account', str(BILLS[v['bill']] ?? v['bill'])],
      ['Cheque no', str(v['chq'])],
      // round 50: a split entry shows its own narration (not the first line's journal text)
      ['Narration', isSplit ? str(v['nar']).split(' · ').skip(1).join(' · ') : str(v['nar'])],
      ['Entered by', str(v['by'])],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(
          no.ifEmpty(lbl),
          '${fmtD(v['date'])} · $lbl',
          [
            if (!jv && truthy(v['bill'])) billTag(str(v['bill'])),
            toneTag(
              money(geSplit ? geTotal : v['amt']),
              type == 'Income'
                  ? 'ok'
                  : type == 'Expense'
                  ? 'bad'
                  : 'info',
            ),
          ],
          [
            if (pCr.isNotEmpty) Btn('Ledger · ${pname(db, pCr)}', icon: 'BookMarked', onTap: () => openPartyLedger(pCr)),
            if (pDr.isNotEmpty && pDr != pCr && !isSplit) Btn('Ledger · ${pname(db, pDr)}', icon: 'BookMarked', onTap: () => openPartyLedger(pDr)),
            // round 39: edit / delete an expense, income, transfer or general entry here (its list rows open this page)
            // round 46: print an expense, income, transfer or general entry
            if (_entryPage(v) != null) Btn('Print', icon: 'Printer', onTap: () => _printEntry(v)),
            // round 148: the list's Share is here too (every action of a list row is on its details page)
            if (_entryPage(v) != null) Btn('Share', icon: 'Share2', tip: 'Share as PDF', onTap: () => shareDoc(() => _printEntry(v))),
            if (_entryPage(v) case final pg? when _canEdit(pg) && v['id'] != null) ...[
              if (canMod(ctl.me, _modOf(pg), 'e')) Btn('Edit', icon: 'Pencil', onTap: () => _editEntry(v)),
              if (canMod(ctl.me, _modOf(pg), 'd')) Btn.bad('Delete', icon: 'Trash', onTap: () => _deleteEntry(v)),
            ],
          ],
          ic: type == 'Expense'
              ? 'TrendingDown'
              : type == 'Income'
              ? 'TrendingUp'
              : type == 'Contra'
              ? 'ArrowLeftRight'
              : 'Repeat',
        ),
        _kv('Details', rows),
        // round 69: the Credit and Debit lines of a Dr / Cr entry
        if (jv)
          _sec(
            'Debit / Credit of $no',
            Tbl(
              h: const ['Side', 'Account', 'Debit', 'Credit'],
              numCols: const {2, 3},
              rows: [
                for (final e in jCr.entries) ['Cr – To', e.key, '', money(e.value)],
                for (final e in jDr.entries) ['Dr – By', e.key, money(e.value), ''],
              ],
              foot: ['', 'Total', money(geSplit ? geTotal : splitTotal), money(geSplit ? geTotal : splitTotal)],
            ),
            ic: 'Repeat',
          ),
        // round 60: the From parties of the entry, each with its amount
        if (!jv && isSplit && sFrom.length > 1)
          _sec(
            'From parties / Expenses of $no',
            Tbl(
              h: const ['#', 'From party / expense', 'Amount'],
              numCols: const {2},
              rows: [
                for (final (i, e) in sFrom.entries.indexed) ['${i + 1}', geFromKeyName(db, e.key), money(e.value)],
              ],
              foot: ['', 'From total', money(splitTotal)],
              onRow: (i) {
                final k = sFrom.keys.elementAt(i);
                if (k.toUpperCase().startsWith('P:')) openPartyLedger(k.substring(2));
              },
            ),
            ic: 'Users',
          ),
        // round 50: the complete distribution of a split general entry – each party and expense with its amount
        if (isSplit && !jv)
          _sec(
            'To parties / Expenses / Income of $no',
            Tbl(
              h: const ['#', 'To party / expense', 'Type', 'Amount'],
              numCols: const {3},
              rows: [
                for (var i = 0; i < toLs.length; i++)
                  [
                    '${i + 1}',
                    isExpenseGE(toLs[i]) ? str(toLs[i]['cat']).ifEmpty('Expense') : isIncomeGE(toLs[i]) ? str(toLs[i]['cat']).ifEmpty('Income') : acc(db, toLs[i]['dr']),
                    isExpenseGE(toLs[i]) ? 'Expense' : isIncomeGE(toLs[i]) ? 'Income' : 'Party',
                    money(toLs[i]['amt']),
                  ],
              ],
              foot: ['', sFrom.length > 1 ? 'To total' : 'Total from ${geFromName(db, v)}', '', money(splitTotal)],
              // a party line opens that party's ledger (only its own amount is there)
              onRow: (i) => isExpenseGE(toLs[i]) || isIncomeGE(toLs[i]) ? null : openPartyLedger(str(toLs[i]['dr']).substring(2)),
            ),
            ic: 'Users',
          ),
        if (group.length > 1)
          _sec(
            'All parties paid in ${m!.group(1)}',
            Tbl(
              h: const ['Line', 'Paid to', 'Amount'],
              rows: [
                for (final x in group) [str(x['ref']), acc(db, x['dr']), money(x['amt'])],
              ],
              foot: ['', 'Total from ${acc(db, v['cr'])}', money(sum(group, (x) => n0(x['amt'])))],
              onRow: (i) => eqId(group[i]['id'], v['id']) ? null : openDetail('entry', group[i]),
            ),
            ic: 'Users',
          ),
      ],
    );
  }

  /// round 39: may this login change entries of [page]? (a Godown user never edits; the server checks the same)
  bool _canEdit(String page) => ctl.me != null && !isGodown(ctl.me) && pagesOf(ctl.me!, db).contains(page);
  String _modOf(String page) => str(R45_MODULES.firstWhere((m) => (m[2] as List).contains(page), orElse: () => const ['', '', <String>[]]).first);

  /// the page an entry belongs to (null: not editable here, e.g. a journal or a cheque deposit)
  String? _entryPage(M v) => switch (str(v['type'])) {
        'Expense' => 'Expenses',
        'Income' => 'Incomes',
        'Contra' => v['cr'] == 'Cheque' || v['dr'] == 'Cheque' ? null : 'Transfer',
        _ => isGE(v) ? 'General Entry' : null,
      };

  /// the general entry (party to party) behind a journal line
  Future<M?> _geOf(M v) async {
    if (v['ge'] is Map) return asMap(v['ge']);
    try {
      final r = await Api.transfers.list({'search': str(v['ref']), 'page': 1, 'pageSize': 20});
      return maps(r is Map ? r['rows'] : r).where((x) => str(x['no']) == str(v['ref'])).firstOrNull;
    } catch (_) {
      return null;
    }
  }

  Future<void> _editEntry(M v) async {
    final t = str(v['type']);
    void done([_]) {
      store.up();
      if (mounted) Navigator.of(context).pop();
    }

    if (t == 'Expense' || t == 'Income') {
      await openBottomForm('Edit ${t.toLowerCase()}', (ctx, close) => HeadEntryForm(kind: t, init: v, onSaved: (_) => close(), onCancel: close));
      return done();
    }
    if (t == 'Contra') {
      await openBottomForm('Edit transfer', (ctx, close) => TransferForm(init: v, onSaved: close, onCancel: close));
      return done();
    }
    final g = await _geOf(v);
    if (g == null) return notify('This general entry was not found');
    await openBottomForm('Edit general entry ${g['no']}', (ctx, close) => GeneralEntryForm(init: g, onSaved: (_) => close(), onCancel: close));
    done();
  }

  /// round 46: the voucher print of an expense, income, transfer or general entry
  Future<void> _printEntry(M v) async {
    final t = str(v['type']);
    if (t == 'Expense' || t == 'Income' || t == 'Contra') return printEntry(t == 'Contra' ? 'transfer' : t.toLowerCase(), v);
    final g = await _geOf(v);
    if (g == null) return notify('This general entry was not found');
    return printEntry('general', g);
  }

  Future<void> _deleteEntry(M v) async {
    final t = str(v['type']), lbl = entryLabel(v);
    final sp = isGE(v) ? geSplitOf(db, str(v['ref']), str(v['bill'])) : <M>[];
    final whole = sp.length > 1 ? '\n\nAll ${sp.length} lines of this entry are deleted together.' : '';
    if (!await askConfirm('Delete this ${lbl.toLowerCase()} of ${money(sp.length > 1 ? r2(sum(sp, (x) => n0(x['amt']))) : v['amt'])}?$whole', title: 'Delete $lbl', okText: 'Delete')) return;
    try {
      if (t == 'Expense' || t == 'Income' || t == 'Contra') {
        await Api.vouchers.trash(str(v['id']));
      } else {
        final g = await _geOf(v);
        if (g == null) return notify('This general entry was not found');
        await Api.transfers.remove(str(g['id']));
      }
      notify('Deleted $lbl', 'ok');
      store.up();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not delete');
    }
  }

  // ───────── receipt / payment ─────────
  Widget _voucher(M v) {
    final rc = kind == 'receipt';
    _money = this;
    _mv = v;
    final partyAcc = rc ? str(v['cr']) : str(v['dr']), party = partyAcc.startsWith('P:') ? partyAcc.substring(2) : '';
    final p = partyById(db, party) ?? {};
    final no = str(rc ? (widget.row['no'] ?? v['ref'] ?? v['vno']) : (v['vno'] ?? v['ref']));
    final al = maps(widget.row['al']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _head(
          no.ifEmpty(rc ? 'Receipt' : 'Payment'),
          '${fmtD(v['date'])} · ${_who(party)}',
          [billTag(str(v['bill'])), toneTag(money(v['amt']), rc ? 'ok' : 'warn')],
          [
            Btn(rc ? 'Receipt voucher' : 'Payment voucher', icon: 'Printer', onTap: () => rc ? openRcptView(widget.row) : openPayView(v)),
            Btn('Share', icon: 'Share2', tip: 'Share as PDF', onTap: () => shareDoc(() => rc ? openRcptView(widget.row) : openPayView(v))), // round 148
            // round 38: edit the receipt here too, or move it to another customer
            // a Godown user never edits an entry (the server refuses it too)
            if (rc && v['id'] != null && ctl.me != null && !isGodown(ctl.me) && pagesOf(ctl.me!, db).contains('Customer Payments') && canMod(ctl.me, 'receipt', 'e'))
              Btn(
                'Edit / move',
                icon: 'Pencil',
                onTap: () async {
                  await openEditRcpt(rcptRow(v, allocations(db)));
                  if (mounted) Navigator.of(context).pop();
                },
              ),
            // round 39: the list rows have no buttons any more (they open this page), so edit / deposit / delete are here
            if (!rc && v['id'] != null && _canEdit('Supplier Payments') && canMod(ctl.me, 'payment', 'e'))
              Btn('Edit', icon: 'Pencil', onTap: () async {
                await openEditPay(v);
                if (mounted) Navigator.of(context).pop();
              }),
            if (rc && v['id'] != null && v['dr'] == 'Cheque' && !truthy(v['dep']) && _canEdit('Customer Payments'))
              Btn('Deposit', icon: 'Landmark', tip: 'Deposit this cheque in a bank', onTap: () async {
                await openDeposit(v);
                if (mounted) Navigator.of(context).pop();
              }),
            if (v['id'] != null && _canEdit(rc ? 'Customer Payments' : 'Supplier Payments') && canMod(ctl.me, rc ? 'receipt' : 'payment', 'd'))
              Btn.bad('Delete', icon: 'Trash', onTap: () async {
                final ok = rc ? await deleteReceipt({...widget.row, 'id': v['id'], 'v': v}) : await deletePayment(v);
                if (ok && mounted) Navigator.of(context).pop();
              }),
            if (party.isNotEmpty) Btn('Party ledger', icon: 'BookMarked', onTap: () => openPartyLedger(party)),
            // round 149 (Tally Alt + 2): the same receipt / payment once more – a new entry, filled in, keyboard on Save
            if (v['id'] != null && party.isNotEmpty && canMod(ctl.me, rc ? 'receipt' : 'payment', 'a'))
              Btn('Duplicate', icon: 'FileText', tip: 'A new ${rc ? 'receipt' : 'payment'} with the same details (Alt + 2)', onTap: () => duplicateMoneyVoucher(v, receipt: rc)),
            // round 148: F5 / F6 (Tally) – the same as a button
            if (v['id'] != null && party.isNotEmpty && canMod(ctl.me, rc ? 'receipt' : 'payment', 'd') && canMod(ctl.me, rc ? 'payment' : 'receipt', 'a'))
              Btn(rc ? 'Make payment (F5)' : 'Make receipt (F6)', icon: 'Repeat', tip: rc ? 'Turn this receipt into a payment: same party, amount and date; the receipt is deleted after the payment is saved' : 'Turn this payment into a receipt: same party, amount and date; the payment is deleted after the receipt is saved', onTap: () => convertKey(rc ? 'F5' : 'F6')),
          ],
          ic: rc ? 'ArrowDownLeft' : 'ArrowUpRight',
        ),
        _kv('Details', [
          [rc ? 'Receipt no' : 'Voucher no', no],
          ['Date', fmtD(v['date'])],
          [rc ? 'Received from' : 'Paid to', str(p['name']).ifEmpty(pname(db, party))],
          [
            'Amount',
            Text(
              money(v['amt']),
              style: ts(w: FontWeight.w700, color: rc ? C.ok : C.bad),
            ),
          ],
          ['Account', str(BILLS[v['bill']] ?? v['bill'])],
          [rc ? 'Received in' : 'Paid from', rc ? modeText(db, v) : acc(db, v['cr'])],
          ['Cheque no', str(v['chq'])],
          if (truthy(v['dep'])) ['Deposited', '${acc(db, v['depBank'])}${truthy(v['depOn']) ? ' · ${fmtD(v['depOn'])}' : ''}'],
          if (!rc) ['Against', supAgainst(v)],
          ['Narration', str(v['nar'])],
          ['Entered by', str(v['by'])],
        ]),
        if (al.isNotEmpty)
          _sec(
            'Bills cleared by this receipt',
            Tbl(
              h: const ['Bill', 'Date', 'Amount'],
              rows: [
                for (final a in al)
                  [
                    a['adjOf'] != null
                        ? '${str(a['what'])} (advance ${str(a['adjOf'])})'
                        : truthy(a['ge'])
                        ? 'General entry'
                        : truthy(a['ob'])
                        ? 'Opening balance'
                        : '${str(asMap(a['c'])['no'])}${a['adj'] != null ? ' (adjusted by ${a['adj']})' : ''}',
                    truthy(a['ob']) || truthy(a['ge']) || a['adjOf'] != null ? '–' : fmtD(asMap(a['c'])['date']),
                    money(a['amt']),
                  ],
              ],
              onRow: (i) {
                final a = al[i];
                if (a['adjOf'] != null) {
                  final src = vouchersOf(db).where((x) => str(x['ref']) == str(a['adjOf']) || eqId(x['id'], a['adjOf'])).firstOrNull;
                  if (src != null) {
                    openTxn(src);
                    return;
                  }
                }
                final c = asMap(a['c']);
                if (c.isNotEmpty && truthy(c['no'])) {
                  openChallanNo(c['no'], id: c['id'], party: c['party']);
                  return;
                }
                if (party.isNotEmpty) openPartyLedger(party);
              },
            ),
            ic: 'CheckCircle',
          ),
      ],
    );
  }
}

/// round 17: a card that shows only its title (and a short summary) until it is tapped; tap again to close
class FoldCard extends StatefulWidget {
  final String title, ic;
  final String? sub;
  final Widget? action;
  final Widget child;
  final bool open;
  const FoldCard({super.key, required this.title, required this.ic, this.sub, this.action, required this.child, this.open = true}); // round 19: open by default
  @override
  State<FoldCard> createState() => _FoldCardState();
}

class _FoldCardState extends State<FoldCard> {
  late bool open = widget.open;
  @override
  Widget build(BuildContext context) {
    final p = isPhone(context) ? 12.0 : Z.pad;
    return Container(
      decoration: BoxDecoration(
        color: C.card,
        border: Border.all(color: open ? C.ac.withValues(alpha: .45) : C.bdCard),
        borderRadius: BorderRadius.circular(12),
        boxShadow: C.sh,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: Colors.transparent,
            child: InkWell(mouseCursor: kClick, 
              onTap: () => setState(() => open = !open),
              child: Container(
                constraints: const BoxConstraints(minHeight: 52),
                padding: EdgeInsets.fromLTRB(p, 10, p - 2, 10),
                decoration: BoxDecoration(
                  border: open ? Border(bottom: BorderSide(color: C.bdCard)) : null,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(8)),
                      alignment: Alignment.center,
                      child: Ic(widget.ic, size: 15, color: C.acIc),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.title,
                            style: ts(size: Z.fs + 1.5, w: FontWeight.w600),
                          ),
                          if (!open)
                            Text(
                              widget.sub == null || widget.sub!.isEmpty ? 'Tap to see' : '${widget.sub} · tap to see',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: ts(size: Z.fsXs, color: C.mu),
                            ),
                        ],
                      ),
                    ),
                    if (open && widget.action != null) ...[widget.action!, const SizedBox(width: 6)],
                    AnimatedRotation(
                      turns: open ? .5 : 0,
                      duration: const Duration(milliseconds: 180),
                      child: Ic('ChevronDown', size: 18, color: C.mu),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            alignment: Alignment.topCenter,
            child: open ? Padding(padding: EdgeInsets.fromLTRB(p, 12, p, p), child: widget.child) : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

// ───────── round 36: invoice-style product lines (Challan Details and Purchase Details) ─────────
class InvLine {
  final String name, label, qty, rate, amount, extra;
  final bool ratePending;
  const InvLine({required this.name, this.label = '', required this.qty, required this.rate, required this.amount, this.extra = '', this.ratePending = false});
}

/// the small line under a product: its category (and sub-category), its code and, on a Tax bill, its GST %
String productLabel(M db, M pr, {double? gst}) =>
    [if (truthy(pr['cid'])) catName(db, pr['cid']), if (truthy(pr['code'])) str(pr['code']), if (gst != null) 'GST ${numStr(gst)}%'].where((x) => x.trim().isNotEmpty).join(' · ');

/// A clean invoice table: # · Product (name + label) · Qty · Rate · Amount. On a phone each product is one block:
/// the name and amount on the first line, the label under it, then "qty × rate".
class InvoiceLines extends StatelessWidget {
  final List<InvLine> lines;
  final String rateHead;
  const InvoiceLines({super.key, required this.lines, this.rateHead = 'Rate'});

  @override
  Widget build(BuildContext context) {
    final head = ts(size: 10.5, w: FontWeight.w700, color: C.mu, ls: .4);
    Widget cell(Widget w, double width, [TextAlign a = TextAlign.right]) => SizedBox(
      width: width,
      child: Align(alignment: a == TextAlign.right ? Alignment.topRight : Alignment.topLeft, child: w),
    );
    return LayoutBuilder(
      builder: (_, cs) {
        final wide = cs.maxWidth >= 560;
        final rows = <Widget>[];
        for (var i = 0; i < lines.length; i++) {
          final l = lines[i];
          final rateW = l.ratePending
              ? Text(
                  'Rate pending',
                  style: ts(size: Z.fsSm, color: C.warn, w: FontWeight.w600),
                )
              : Text(
                  l.rate,
                  style: ts(size: Z.fsSm, color: C.tx2),
                );
          final nameCol = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(l.name, style: ts(w: FontWeight.w600)),
              if (l.label.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    l.label,
                    style: ts(size: Z.fsXs, color: C.mu),
                  ),
                ),
            ],
          );
          rows.add(
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                border: i == 0 ? null : Border(top: BorderSide(color: C.bd)),
              ),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 30,
                          child: Text('${i + 1}', style: ts(color: C.mu)),
                        ),
                        Expanded(child: nameCol),
                        cell(Text(l.qty, textAlign: TextAlign.right, style: ts()), 120),
                        cell(rateW, 150),
                        cell(
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(l.amount, style: ts(w: FontWeight.w700)),
                              if (l.extra.isNotEmpty)
                                Text(
                                  l.extra,
                                  style: ts(size: Z.fsXs, color: C.mu),
                                ),
                            ],
                          ),
                          130,
                        ),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 24,
                          child: Text(
                            '${i + 1}.',
                            style: ts(color: C.mu, w: FontWeight.w600),
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(l.name, style: ts(w: FontWeight.w600)),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(l.amount, style: ts(w: FontWeight.w700)),
                                ],
                              ),
                              if (l.label.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    l.label,
                                    style: ts(size: Z.fsXs, color: C.mu),
                                  ),
                                ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(
                                            text: 'Qty ',
                                            style: ts(size: Z.fsXs, color: C.mu),
                                          ),
                                          TextSpan(
                                            text: l.qty,
                                            style: ts(size: Z.fsSm, w: FontWeight.w600),
                                          ),
                                          if (!l.ratePending) ...[
                                            TextSpan(
                                              text: '  ×  ',
                                              style: ts(size: Z.fsSm, color: C.mu),
                                            ),
                                            TextSpan(
                                              text: l.rate,
                                              style: ts(size: Z.fsSm, color: C.tx2),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (l.ratePending)
                                    Text(
                                      'Rate pending',
                                      style: ts(size: Z.fsXs, color: C.warn, w: FontWeight.w600),
                                    ),
                                  if (l.extra.isNotEmpty)
                                    Text(
                                      l.extra,
                                      style: ts(size: Z.fsXs, color: C.mu),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          );
        }
        return Container(
          decoration: BoxDecoration(
            border: Border.all(color: C.bd),
            borderRadius: BorderRadius.circular(12),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: C.hd,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: wide
                    ? Row(
                        children: [
                          SizedBox(width: 30, child: Text('#', style: head)),
                          Expanded(child: Text('PRODUCT', style: head)),
                          cell(Text('QTY', style: head), 120),
                          cell(Text(rateHead.toUpperCase(), style: head), 150),
                          cell(Text('AMOUNT', style: head), 130),
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: Text('PRODUCT · QTY × ${rateHead.toUpperCase()}', style: head, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                          Text('AMOUNT', style: head),
                        ],
                      ),
              ),
              if (lines.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: Text('No products', style: ts(color: C.mu)),
                ),
              ...rows,
            ],
          ),
        );
      },
    );
  }
}

/// round 148: F5 / F6 on an open receipt / payment details page – see [convertMoneyVoucher]
bool convertOpenMoneyVoucher(String fkey) => _DetailPageState.convertKey(fkey);

/// round 148: Alt + P / W / D / E on a details page – see [_DetailPageState.actKey]
bool detailActKey(String what) => _DetailPageState.actKey(what);
