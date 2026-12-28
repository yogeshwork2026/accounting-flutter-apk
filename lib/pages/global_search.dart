// Round 89 (desktop app and phone): one search over Challans, Receipts, Payments, Purchases and Bank – by party / bank name,
// number or amount. The Dashboard's filter row has a Search icon at its right end; it opens a search bar with the
// results under it. Every result says which module it is from, and a click opens that entry on its own page
// (Challans › the challan, Customer Payments › the receipt, Supplier Payments › the payment, Purchases › the bill,
// Bank Details › the bank's statement or the bank entry).
// Round 146 (desktop app): the first result is picked as soon as results show; ↑ / ↓ move the pick, Enter opens it,
// and the cursor stays in the search box (a click on a filter chip or the list never takes it away). STP (cash in hand)
// entries are found too (module "STP"), and receipts / payments by their STP / bank account. The whole book is loaded
// when the search opens, so entries of parties not opened yet are found as well.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app/ctl.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../ui/desk_keys.dart' show justWentBack;
import 'details.dart' show openDetail, needEntry;
import 'party_summary.dart' show openPartySummary;
import 'payments.dart' show rcptRow;
import 'statement.dart' show openAccountStatement;

/// the Search icon of the Dashboard's filter row (desktop app)
class GlobalSearchButton extends StatelessWidget {
  const GlobalSearchButton({super.key});
  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Search parties, challans, receipts, payments, purchases and bank',
    child: Material(
      color: C.card,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(mouseCursor: kClick, 
        key: const ValueKey('global-search'),
        borderRadius: BorderRadius.circular(10),
        onTap: () => openGlobalSearch(),
        child: Container(
          width: Z.hIn,
          height: Z.hIn,
          alignment: Alignment.center,
          decoration: BoxDecoration(border: Border.all(color: C.bdIn), borderRadius: BorderRadius.circular(10)),
          child: Ic('Search', size: 16, color: C.tx2),
        ),
      ),
    ),
  );
}

/// round 152 (desktop app): the search as it was when a result was opened – Esc on that result comes back to it
class _Kept {
  final String q, only;
  final int hi;
  const _Kept(this.q, this.only, this.hi);
}

Future<void> openGlobalSearch([String q = '', _Kept? kept]) => showDialog<void>(
  context: rootCtx,
  barrierColor: C.overlay,
  builder: (ctx) {
    // round 89: on a phone the search sits near the top, full width, and stays above the keyboard
    final phone = MediaQuery.sizeOf(ctx).width < 700;
    final kb = MediaQuery.viewInsetsOf(ctx).bottom;
    return Align(
    alignment: Alignment.topCenter,
    child: Padding(
      padding: phone ? EdgeInsets.only(top: MediaQuery.viewPaddingOf(ctx).top + 10, left: 10, right: 10, bottom: 10) : const EdgeInsets.only(top: 70, left: 24, right: 24, bottom: 24),
      child: Material(
        color: C.card,
        elevation: 12,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 760, maxHeight: math.max(200, MediaQuery.sizeOf(ctx).height - kb - (phone ? MediaQuery.viewPaddingOf(ctx).top + 30 : 110))),
          child: _GlobalSearch(init: kept?.q ?? q, kept: kept),
        ),
      ),
    ),
  );
  },
);

/// one search result
class SearchHit {
  final String module, page, no, name, date, sub;
  final double amount;
  final M row;
  const SearchHit({required this.module, required this.page, required this.no, required this.name, required this.date, required this.amount, required this.row, this.sub = ''});
}

const _MODULES = ['Party', 'Challan', 'Receipt', 'Payment', 'Purchase', 'Bank', 'STP']; // round 106: Party first; round 146: STP
const _ICON = {'Party': 'Users', 'Challan': 'Receipt', 'Sale': 'IndianRupee', 'Receipt': 'ArrowDownLeft', 'Payment': 'ArrowUpRight', 'Purchase': 'ShoppingCart', 'Bank': 'Landmark', 'STP': 'Banknote'};

/// round 146: the names a money account is found by – "STP" and "Cash" for the cash in hand, else the bank's name
List<String> _moneyNames(M db, dynamic a) => str(a) == 'Cash' ? const ['STP', 'Cash'] : [acc(db, a)];

String _amtKey(num v) {
  final d = v.abs().toDouble();
  return d == d.roundToDouble() ? d.toStringAsFixed(0) : d.toStringAsFixed(2);
}

/// how well [q] fits: 0 = not at all; higher is better. Name, number and amount are looked at.
int _score(String q, {required String no, required List<String> names, required num amount}) {
  final t = q.trim().toLowerCase();
  if (t.isEmpty) return 0;
  final n = no.toLowerCase();
  // the amount: "4000", "4,000", "₹4000.50"
  final numQ = t.replaceAll(RegExp(r'[₹,\s]|rs\.?'), '');
  if (RegExp(r'^\d+(\.\d+)?$').hasMatch(numQ)) {
    final a = _amtKey(amount), qv = double.tryParse(numQ) ?? -1;
    if ((amount.abs() - qv).abs() < 0.005) return 100;
    if (a.startsWith(numQ)) return 60;
  }
  if (n.isNotEmpty) {
    if (n == t) return 95;
    // "0012" finds GST-0012; "gst-12" finds GST-0012
    final digits = t.replaceAll(RegExp(r'[^0-9]'), '');
    if (n.contains(t)) return 80;
    if (digits.isNotEmpty && digits.length == t.replaceAll(RegExp(r'[\s\-#/]'), '').length) {
      final nd = n.replaceAll(RegExp(r'[^0-9]'), '');
      if (nd.isNotEmpty && int.tryParse(nd) == int.tryParse(digits)) return 85;
    }
  }
  final words = t.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  for (final nm in names) {
    final s = nm.toLowerCase();
    if (s.isEmpty) continue;
    if (s == t) return 90;
    if (s.startsWith(t)) return 75;
    if (s.contains(t)) return 70;
    if (words.length > 1 && words.every(s.contains)) return 65;
  }
  return 0;
}

/// every module's matches, best first (then the latest first), at most [per] of each module
Map<String, List<SearchHit>> searchBook(M db, String q, {int per = 25, Set<String>? pages}) {
  final out = <String, List<(int, SearchHit)>>{for (final m in _MODULES) m: []};
  bool can(String page) => pages == null || pages.contains(page);
  void add(String mod, int s, SearchHit h) {
    if (s > 0) out[mod]!.add((s, h));
  }

  // round 106: Parties (debtors / creditors) – by name, company, code, mobile or GST number; a click opens the ledger
  for (final p in partiesOf(db)) {
    final sup = p['type'] == 'Supplier';
    if (!can(sup ? 'Suppliers' : 'Customers')) continue;
    final name = str(p['name']);
    final s = _score(q, no: str(p['code']), names: [name, str(p['company']), str(p['mobile']), str(p['altMobile']), str(p['altMobile2']), str(p['gst'])], amount: double.nan);
    add('Party', s > 0 ? s + 3 : 0, SearchHit(
      module: 'Party',
      page: sup ? 'Suppliers' : 'Customers',
      no: str(p['code']),
      name: name,
      date: '',
      amount: double.nan,
      row: p,
      sub: [sup ? 'Creditor' : 'Debtor', if (str(p['mobile']).isNotEmpty) str(p['mobile']), str(p['gst']).isNotEmpty ? str(p['gst']).toUpperCase() : partyUrp(p) ? 'URP' : 'No GST number' /* round 169 */, if (str(p['company']).isNotEmpty && str(p['company']) != name) str(p['company'])].join(' · '),
    ));
  }
  // Challans (and sales without challan)
  if (can('Challans') || can('Sales')) {
    for (final c in challansOf(db)) {
      if (truthy(c['deleted']) || c['status'] == 'Cancelled') continue;
      final sale = truthy(c['direct']);
      if (!can(sale ? 'Sales' : 'Challans')) continue;
      final name = str(c['partyName']).ifEmpty(pname(db, c['party']));
      final amt = total(c);
      final s = _score(q, no: str(c['no']), names: [name, str(c['paperNo']), str(c['project'])], amount: amt);
      add('Challan', s, SearchHit(module: sale ? 'Sale' : 'Challan', page: sale ? 'Sales' : 'Challans', no: str(c['no']), name: name, date: str(c['date']), amount: amt, row: c, sub: str(c['status'])));
    }
  }
  final vs = vouchersOf(db);
  // Receipts
  if (can('Customer Payments')) {
    for (final v in vs) {
      if (v['type'] != 'Receipt' || (v['dr'] == v['cr'])) continue; // an advance adjusted is not a receipt of money
      final name = str(v['cr']).length > 2 ? pname(db, str(v['cr']).substring(2)) : '';
      final no = str(v['ref'] ?? v['vno']);
      final s = _score(q, no: no, names: [name, str(v['vno']), ..._moneyNames(db, v['dr'])], amount: n0(v['amt']));
      add('Receipt', s, SearchHit(module: 'Receipt', page: 'Customer Payments', no: no, name: name, date: str(v['date']), amount: n0(v['amt']).toDouble(), row: v, sub: acc(db, v['dr'])));
    }
  }
  // Payments
  if (can('Supplier Payments')) {
    for (final v in vs) {
      if (v['type'] != 'Payment' || (v['dr'] == v['cr'])) continue;
      final name = str(v['dr']).length > 2 && str(v['dr']).toUpperCase().startsWith('P:') ? pname(db, str(v['dr']).substring(2)) : acc(db, v['dr']);
      final no = str(v['vno']).ifEmpty(str(v['ref']));
      final s = _score(q, no: no, names: [name, str(v['ref']), ..._moneyNames(db, v['cr'])], amount: n0(v['amt']));
      add('Payment', s, SearchHit(module: 'Payment', page: 'Supplier Payments', no: no, name: name, date: str(v['date']), amount: n0(v['amt']).toDouble(), row: v, sub: acc(db, v['cr'])));
    }
  }
  // Purchases
  if (can('Purchases')) {
    for (final p in purchaseInvoices(db)) {
      final name = pname(db, p['sup']);
      final s = _score(q, no: str(p['no']), names: [name, str(p['billNo'])], amount: n0(p['total']));
      add('Purchase', s, SearchHit(module: 'Purchase', page: 'Purchases', no: str(p['no']), name: name, date: str(p['date']), amount: n0(p['total']).toDouble(), row: p, sub: truthy(p['billNo']) ? 'Bill ${p['billNo']}' : ''));
    }
  }
  // Bank: the bank accounts (name, account number) and the bank's own entries (transfers, expenses, incomes … on a bank)
  if (can('Bank Details')) {
    final bl = banks(db);
    final ids = {for (final b in bl) str(b['id']).toLowerCase(): b};
    for (final b in bl) {
      final name = fmtBankName(b['name'], str(b['kind']).ifEmpty('Bank'));
      final s = _score(q, no: str(b['accountNo']), names: [name, str(b['upiId']), str(b['ifsc'])], amount: double.nan);
      add('Bank', s > 0 ? s + 2 : 0, SearchHit(module: 'Bank', page: 'Bank Details', no: str(b['accountNo']).isEmpty ? '' : 'A/c ${b['accountNo']}', name: name, date: '', amount: double.nan, row: {'bankId': b['id']}, sub: 'Bank account'));
    }
    for (final v in vs) {
      final t = str(v['type']);
      if (t == 'Receipt' || t == 'Payment') continue; // listed under Receipt / Payment
      final b = ids[str(v['dr']).toLowerCase()] ?? ids[str(v['cr']).toLowerCase()];
      if (b == null) continue;
      final bank = fmtBankName(b['name'], str(b['kind']).ifEmpty('Bank'));
      final other = ids.containsKey(str(v['dr']).toLowerCase()) ? acc(db, v['cr']) : acc(db, v['dr']);
      final no = str(v['vno']).ifEmpty(str(v['ref']));
      final s = _score(q, no: no, names: [other, bank, str(v['nar'])], amount: n0(v['amt']));
      add('Bank', s, SearchHit(module: 'Bank', page: 'Bank Details', no: no, name: other.ifEmpty(bank), date: str(v['date']), amount: n0(v['amt']).toDouble(), row: v, sub: '${t.isEmpty ? 'Entry' : t} · $bank'));
    }
  }
  // round 146: STP (cash in hand) – every entry that moves money in or out of the STP account and is not a receipt /
  // payment (those are under Receipt / Payment): expenses, incomes, transfers, general entries, the opening balance …
  // Found by the other account (party, expense / income category, bank), number, narration, amount, or "STP" / "Cash".
  final stpPage = can('Ledger') ? 'Ledger' : can('Bank Details') ? 'Bank Details' : '';
  if (stpPage.isNotEmpty && !stpHidden()) {
    for (final v in vs) {
      final t = str(v['type']);
      if (t == 'Receipt' || t == 'Payment' || v['dr'] == v['cr']) continue;
      final dIn = str(v['dr']) == 'Cash', cIn = str(v['cr']) == 'Cash';
      if (!dIn && !cIn) continue;
      final oa = str(dIn ? v['cr'] : v['dr']);
      final other = (oa == 'Expense' || oa == 'Income') && truthy(v['cat']) ? '${v['cat']} (${oa.toLowerCase()})' : acc(db, oa);
      final no = str(v['vno']).ifEmpty(str(v['ref']));
      final s = _score(q, no: no, names: [other, str(v['cat']), str(v['ref']), str(v['nar']), 'STP', 'Cash'], amount: n0(v['amt']));
      add('STP', s, SearchHit(module: 'STP', page: stpPage, no: no, name: other.ifEmpty('STP'), date: str(v['date']), amount: n0(v['amt']).toDouble(), row: v, sub: '${dIn ? 'Into STP' : 'Out of STP'} · ${t.isEmpty ? 'Entry' : t}'));
    }
  }
  return {
    for (final e in out.entries)
      e.key: (e.value..sort((a, b) {
            final c = b.$1.compareTo(a.$1);
            return c != 0 ? c : b.$2.date.compareTo(a.$2.date);
          }))
          .take(per)
          .map((x) => x.$2)
          .toList(),
  };
}

/// opens the entry on its own page
Future<void> openHit(SearchHit h) async {
  if (store.db == null) return; // round 120: each page loads the rows it needs
  final current = ctl.tab;
  // round 106: a party → its ledger (over the page that is open); round 162: its Party Summary (the ledger is one tap
  // away there)
  if (h.module == 'Party') {
    return openPartySummary(h.row['id'], name: str(h.row['name']));
  }
  if (h.module == 'Bank' && h.row['bankId'] != null) {
    // a bank account: Bank Details with its statement open
    if (current == 'Bank Details') return openAccountStatement(str(h.row['bankId']));
    ctl.go('Bank Details', {'bankId': str(h.row['bankId'])});
    return;
  }
  if (h.module == 'STP' && h.page == 'Ledger') {
    // round 146: an STP entry opens over the STP ledger
    if (current != 'Ledger') ctl.go('Ledger', {'acct': 'Cash'});
  } else if (current != h.page) {
    ctl.go(h.page);
  }
  // the page is drawn first, then the entry opens over it
  await Future<void>.delayed(const Duration(milliseconds: 250));
  switch (h.module) {
    case 'Challan':
      return openDetail('challan', h.row);
    case 'Sale':
      return openDetail('sale', h.row);
    case 'Receipt':
      if (!await needEntry(h.row)) return; // round 120: the receipt and its customer
      return openDetail('receipt', rcptRow(h.row, allocations(store.db!)));
    case 'Payment':
      return openDetail('payment', h.row);
    case 'Purchase':
      return openDetail('purchase', {...h.row, 'lines': maps(h.row['lines'] ?? h.row['items'])}); // round 150: details, not the print view
    default:
      return openDetail('entry', h.row);
  }
}

class _GlobalSearch extends StatefulWidget {
  final String init;
  final _Kept? kept;
  const _GlobalSearch({this.init = '', this.kept});
  @override
  State<_GlobalSearch> createState() => _GlobalSearchState();
}

class _GlobalSearchState extends State<_GlobalSearch> {
  final tc = TextEditingController();
  final fn = FocusNode();
  final sc = ScrollController();
  Timer? _t;
  String q = '';
  String only = ''; // '' = every module
  Map<String, List<SearchHit>> res = {};
  /// round 146: the result the keyboard is on (the first one as soon as results show)
  int hi = 0;
  final _rowKeys = <int, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => fn.requestFocus());
    if (widget.init.isNotEmpty) {
      tc.text = widget.init;
      final k = widget.kept;
      if (k != null) {
        // round 152: back from a result – the same results, the same one picked, at once
        _now(widget.init, keepScroll: true);
        only = k.only;
        hi = k.hi.clamp(0, math.max(0, _shown.length - 1));
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _moveTo(hi);
        });
      } else {
        _run(widget.init);
      }
    }
    // round 146: the search looks through the whole book – only part of it is on the device until it is asked for
    if (!store.full) {
      store.addListener(_bookChanged);
      store.ensureFull();
    }
  }

  void _bookChanged() {
    if (!mounted) return;
    if (store.full) store.removeListener(_bookChanged);
    if (q.isNotEmpty) {
      _now(tc.text);
    } else {
      setState(() {});
    }
  }

  @override
  void dispose() {
    store.removeListener(_bookChanged);
    _t?.cancel();
    tc.dispose();
    fn.dispose();
    sc.dispose();
    super.dispose();
  }

  /// the search at once (also when Enter is pressed before the short typing pause is over)
  void _now(String v, {bool keepScroll = false}) {
    _t?.cancel();
    _t = null;
    final db = store.db;
    void set() {
      q = v.trim();
      res = q.isEmpty || db == null ? {} : searchBook(db, q, pages: ctl.allowed().toSet());
      hi = 0;
    }

    if (keepScroll) {
      set(); // from initState
      return;
    }
    setState(set);
    if (sc.hasClients) sc.jumpTo(0);
  }

  void _run(String v) {
    _t?.cancel();
    _t = Timer(const Duration(milliseconds: 200), () {
      if (mounted) _now(v);
    });
  }

  void _pick(SearchHit h) {
    final kept = _Kept(tc.text, only, hi);
    Navigator.of(context).pop();
    _openAndBack(h, kept);
  }

  /// round 152 (desktop app): the result opens over the page; when it is closed with Esc / Backspace (nothing else
  /// open, the same page) the search comes back with its results – Esc again closes the search
  static Future<void> _openAndBack(SearchHit h, _Kept kept) async {
    await openHit(h);
    if (!desktopApp || !justWentBack) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if ((navKey.currentState?.canPop() ?? false) || shellNavCanPop()) return;
      openGlobalSearch('', kept);
    });
  }

  List<SearchHit> get _shown {
    final mods = _MODULES.where((m) => (res[m] ?? const []).isNotEmpty);
    return [for (final m in mods) if (only.isEmpty || only == m) ...res[m]!];
  }

  /// round 146: the picked result is kept on the screen while ↑ / ↓ move it
  void _moveTo(int n) {
    final l = _shown;
    if (l.isEmpty) return;
    setState(() => hi = n.clamp(0, l.length - 1));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _rowKeys[hi]?.currentContext;
      if (c != null && c.mounted) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 80), alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      final c2 = _rowKeys[hi]?.currentContext;
      if (c2 != null && c2.mounted) Scrollable.ensureVisible(c2, duration: const Duration(milliseconds: 80), alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    });
  }

  /// round 146: keys of the search box – ↑ / ↓ (and Page Up / Down) move through the results, Enter opens the picked one
  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed || hw.isMetaPressed || hw.isAltPressed) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      if (e is KeyRepeatEvent) return KeyEventResult.handled;
      if (_t != null || tc.text.trim() != q) _now(tc.text);
      final l = _shown;
      if (l.isNotEmpty) _pick(l[hi.clamp(0, l.length - 1)]);
      return KeyEventResult.handled;
    }
    final l = _shown;
    if (l.isEmpty) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.arrowDown) {
      _moveTo(hi + 1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowUp) {
      _moveTo(hi - 1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.pageDown) {
      _moveTo(hi + 6);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.pageUp) {
      _moveTo(hi - 6);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _only(String m) {
    setState(() {
      only = m;
      hi = 0;
    });
    fn.requestFocus(); // round 146: a click on a chip keeps the cursor in the search box
  }

  @override
  Widget build(BuildContext context) {
    final mods = _MODULES.where((m) => (res[m] ?? const []).isNotEmpty).toList();
    final shown = _shown;
    if (hi >= shown.length) hi = shown.isEmpty ? 0 : shown.length - 1;
    final count = mods.fold<int>(0, (a, m) => a + res[m]!.length);
    final loadingBook = !store.full && store.fullErr.isEmpty;
    // round 146: a click anywhere in the search (chips, list, empty space) never takes the cursor out of the box
    return TextFieldTapRegion(
      child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
          child: Row(children: [
            Ic('Search', size: 18, color: C.mu),
            const SizedBox(width: 10),
            Expanded(
              child: Focus(
                onKeyEvent: _key,
                skipTraversal: true,
                canRequestFocus: false,
                child: TextField(
                  key: const ValueKey('global-search-input'),
                  controller: tc,
                  focusNode: fn,
                  style: ts(size: 15),
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: 'Search party, challan, receipt, payment, purchase, bank, STP – by name, number or amount',
                    hintStyle: ts(size: 14, color: C.mu),
                  ),
                  onChanged: _run,
                  // the phone keyboard's Search / Done key (the desktop Enter is handled above)
                  onSubmitted: (_) {
                    if (_t != null) _now(tc.text);
                    final l = _shown;
                    if (l.isNotEmpty) _pick(l[hi.clamp(0, l.length - 1)]);
                  },
                ),
              ),
            ),
            IconButton(tooltip: 'Close', icon: Ic('X', size: 18, color: C.tx2), onPressed: () => Navigator.of(context).pop()),
          ]),
        ),
        Container(height: 1, color: C.bdCard),
        if (loadingBook)
          Padding(
            key: const ValueKey('global-search-loading'),
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
            child: Row(children: [
              const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6)),
              const SizedBox(width: 8),
              Text('Loading all entries – more results will show in a moment…', style: ts(size: 12, color: C.mu)),
            ]),
          ),
        if (mods.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              _chip('All ($count)', only.isEmpty, () => _only('')),
              for (final m in mods) _chip('${_label(m)} (${res[m]!.length})', only == m, () => _only(m)),
            ]),
          ),
        Flexible(
          child: q.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(22),
                  child: Text('Type a party name, mobile or GST number (a party opens its ledger), a bank name, "STP", a number (GST-0012, RCP-0005, PAY-0003, PUR-0010) or an amount (4500).${desktopApp ? '\n↑ ↓ choose a result · Enter opens it · Esc closes' : ''}', style: ts(size: 13, color: C.mu), textAlign: TextAlign.center),
                )
              : shown.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(22),
                  child: Text(loadingBook ? 'Searching all entries…' : 'Nothing found for "$q"', style: ts(size: 13, color: C.mu), textAlign: TextAlign.center),
                )
              : ListView.separated(
                  controller: sc,
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
                  itemCount: shown.length,
                  separatorBuilder: (_, __) => Container(height: 1, color: C.bdCard, margin: const EdgeInsets.symmetric(horizontal: 6)),
                  itemBuilder: (_, i) => _row(shown[i], i),
                ),
        ),
      ],
    ),
    );
  }

  String _label(String m) => m == 'Challan' ? 'Challan' : m;

  Widget _chip(String t, bool on, VoidCallback tap) => InkWell(mouseCursor: kClick,
    canRequestFocus: false,
    borderRadius: BorderRadius.circular(999),
    onTap: tap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: on ? C.acSoft : C.mutedBg,
        border: Border.all(color: on ? C.ac : C.bdIn),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(t, style: ts(size: Z.fsXs, w: FontWeight.w600, color: on ? C.ac : C.tx2)),
    ),
  );

  Widget _row(SearchHit h, int i) {
    final on = i == hi;
    return Container(
      key: _rowKeys.putIfAbsent(i, () => GlobalKey()),
      decoration: BoxDecoration(
        color: on ? C.acSoft : null,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: on ? C.ac : Colors.transparent, width: 1.4),
      ),
      child: InkWell(mouseCursor: kClick,
      key: ValueKey('hit-${h.module}-${h.no}-${str(h.row['id'])}'),
      canRequestFocus: false, // round 146: the cursor stays in the search box; ↑ / ↓ pick the result
      borderRadius: BorderRadius.circular(8),
      onTap: () => _pick(h),
      onHover: (v) {
        if (v && hi != i) setState(() => hi = i);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        child: Row(children: [
          SizedBox(width: isPhone(context) ? 92 : 104, child: Align(alignment: Alignment.centerLeft, child: FittedBox(fit: BoxFit.scaleDown, child: Tag(h.module, icon: _ICON[h.module])))),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(h.name.ifEmpty('–'), style: ts(size: 14, w: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(
                [if (h.no.isNotEmpty) h.no, if (h.date.isNotEmpty) fmtD(h.date), if (h.sub.isNotEmpty) h.sub].join(' · '),
                style: ts(size: 12, color: C.mu),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ]),
          ),
          if (!h.amount.isNaN) Text(money(h.amount), style: ts(size: 14, w: FontWeight.w700)),
          const SizedBox(width: 6),
          Ic(on ? 'CornerDownLeft' : 'ChevronRight', size: 15, color: on ? C.ac : C.mu),
        ]),
      ),
    ),
    );
  }
}
