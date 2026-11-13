// Port of bankDetails.jsx: every bank / OD / UPI account with its balance, and the bank transaction ledger from /api/reports/bank-details.
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../app/ctl.dart';
import 'common.dart';
import 'details.dart' show openTxn;

class BankDetailsPage extends StatefulWidget {
  final PageArgs a;
  const BankDetailsPage(this.a, {super.key});
  @override
  State<BankDetailsPage> createState() => _BankDetailsPageState();
}

class _BankDetailsPageState extends State<BankDetailsPage> with Refetch {
  M get db => store.db!;
  M? get nav => widget.a.nav;
  late String bank = str(nav?['bankId']).ifEmpty('ALL');
  late M fl = {'from': str(nav?['from']), 'to': str(nav?['to'])};
  String type = 'ALL', search = '', _fk = '';
  dynamic page = 1;
  int? lastN;
  bool busy = true /* skeleton until the first load */;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1, 'summary': {}};
  /// round 13: full account details (holder, account no, IFSC, UPI id) by bank id, from /api/banks
  Map<String, M> details = {};
  final _txnKey = GlobalKey();

  /// round 13: picking a bank scrolls down to its transactions (phone and desktop)
  void pick(String id) {
    setState(() => bank = id);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _txnKey.currentContext;
      if (c != null && c.mounted) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic, alignment: 0.0);
    });
  }

  M get _q => {'bankId': bank == 'ALL' ? '' : bank, 'from': str(fl['from']), 'to': str(fl['to']), 'search': search, 'type': type == 'ALL' ? '' : type};
  String fmtBankVal(num v) => money(v.abs()) + (v < -0.005 ? ' Cr (OD used)' : '');

  Future<void> exportCsv() async {
    try {
      final res = await Api.report('bank-details', {..._q, 'pageSize': 'all'});
      final rows = maps(res is Map ? res['rows'] : data['rows']);
      csv('bank-details-${bank == 'ALL' ? 'all' : bank}', ['Date', 'Ref', 'Type', 'Bank Account', 'Particulars', 'Debit (Inflow)', 'Credit (Outflow)', 'Balance'],
          rows.map((x) => [x['date'], x['ref'], x['type'], x['bankName'], x['particulars'], x['debit'] ?? 0, x['credit'] ?? 0, x['balance'] ?? '']).toList());
    } catch (_) {
      notify('Could not export bank transactions');
    }
  }

  @override
  Widget build(BuildContext context) {
    final fk = jsonOf([bank, fl, type, search]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
      lastN = null;
    }
    page = keepPage(page);
    final key = jsonOf([fk, page == lastN ? 'last' : page]);
    want('bd', key, () async {
      setS(() => busy = true);
      try {
        final res = await Api.report('bank-details', {..._q, 'page': page, 'pageSize': 20});
        if (!still('bd', key) || res is! Map) return;
        final rows = res['rows'] is List ? res['rows'] : res['data'];
        setS(() {
          data = more(data, {'rows': rows ?? [], 'total': res['total'] ?? asList(rows).length, 'page': res['page'] ?? 1, 'pages': res['pages'] ?? 1, 'summary': res['summary'] ?? {}}, 20);
          if (page == 'last') page = lastN = n0(res['page'] ?? res['pages'] ?? 1).toInt();
        });
      } finally {
        if (mounted) setS(() => busy = false);
      }
    });
    want('bdAcc', '', () async {
      try {
        final l = await Api.banks.list();
        if (l is List) setS(() => details = {for (final b in maps(l)) str(b['id']).toLowerCase(): b});
      } catch (_) {/* the cards still show name and balance */}
    });
    M det(dynamic id) => details[str(id).toLowerCase()] ?? banks(db).where((x) => eqId(x['id'], id)).firstOrNull ?? const {};
    final sm = asMap(data['summary']);
    final sBanks = maps(sm['banks']).isNotEmpty
        ? maps(sm['banks'])
        : banks(db).map((b) => <String, dynamic>{'id': b['id'], 'name': acc(db, b['id']).ifEmpty(str(b['name'])), 'kind': str(b['kind']).ifEmpty('Bank'), 'balance': r2(bal(db, str(b['id']))), 'odLimit': b['odLimit']}).toList();
    final totalBal = sm['totalBalance'] != null ? n0(sm['totalBalance']) : r2(sum(sBanks, (b) => n0(b['balance'])));
    final rows = maps(data['rows']);
    final one = bank != 'ALL';
    final pg = page is int ? page as int : n0(data['page']).toInt().clamp(1, 1 << 30);

    Widget bankCard(M b) {
      final on = bank == b['id'], bb = n0(b['balance']), kind = str(b['kind']).ifEmpty('Bank');
      final d = det(b['id']);
      final lim = n0(b['odLimit'] ?? d['odLimit']);
      final holder = str(d['holder']).trim(), accNo = str(d['accountNo']).trim(), upi = str(d['upiId']).trim(), ifsc = str(d['ifsc']).trim();
      Widget line(String k, String v) => Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text.rich(TextSpan(children: [TextSpan(text: '$k  ', style: ts(size: 11.5, color: C.mu)), TextSpan(text: v, style: ts(size: 12.5, w: FontWeight.w600, color: C.tx2))]),
              maxLines: k == 'Holder' ? 2 : 1, overflow: TextOverflow.ellipsis));
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => on ? setState(() => bank = 'ALL') : pick(str(b['id'])),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(color: on ? C.acSoft : C.card, border: Border.all(color: on ? C.ac : C.bd, width: on ? 2 : 1), borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(child: Text(fmtBankName(b['name'], kind), style: ts(w: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis)),
              toneTag(kind, kind == 'OD' ? 'bad' : kind == 'UPI' ? 'info' : 'ok'),
            ]),
            // round 13: account holder and account number on every bank card
            line('Holder', holder.ifEmpty('–')),
            if (kind != 'UPI' || accNo.isNotEmpty) line('A/c No', accNo.ifEmpty('–')),
            if (upi.isNotEmpty) line('UPI', upi),
            if (ifsc.isNotEmpty && !isPhone(context)) line('IFSC', ifsc),
            const SizedBox(height: 8),
            Text(fmtBankVal(bb), style: ts(size: 18, w: FontWeight.w700, color: bb < -0.005 ? C.bad : C.tx)),
            if (kind == 'OD' && lim > 0)
              Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('OD limit ${money(lim)} · available ${money((bb + lim).clamp(0, double.infinity))}${bb < -0.005 ? ' · used ${money(-bb)}' : ''}', style: ts(size: 11.5, color: C.mu))),
            const SizedBox(height: 4),
            Text(on ? '✓ Showing transactions below' : 'Tap to see its transactions', style: ts(size: 11, color: C.mu)),
          ]),
        ),
      );
    }

    Color typeCol(String t) => t == 'Receipt' ? C.ok : t == 'Payment' ? C.bad : t == 'Contra' ? C.vio : C.tx2;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FilterBar(v: fl, c: (v) => setState(() => fl = v), children: [Btn('Export Excel', icon: 'Download', onTap: exportCsv)]),
      Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
        SizedBox(
            width: isPhone(context) ? double.infinity : 280,
            child: Fld(l: 'Bank account', ns: true, v: bank, c: (v) => v == 'ALL' ? setState(() => bank = v) : pick(v), o: [
              ['ALL', 'All bank accounts (${sBanks.length})'],
              ...sBanks.map((b) => [str(b['id']), fmtBankName(b['name'], str(b['kind']).ifEmpty('Bank'))])
            ])),
        Padding(padding: const EdgeInsets.only(bottom: 12), child: Btn('Manage Banks', icon: 'Plus', onTap: () => ctl.go('Settings', {'tab': 'banks'}))),
      ]),
      CardGrid(cols: 4, minW: 220, equal: true, children: [
        Stat(
            ic: 'Landmark',
            k: 'Total Bank Balance',
            v: fmtBankVal(totalBal),
            tone: totalBal < -0.005 ? 'bad' : 'ok',
            sub: sBanks.isEmpty ? 'No bank account added' : (sBanks.length == 1 ? '1 bank account active' : '${sBanks.length} bank accounts active'),
            on: () => pick('ALL')),
        ...sBanks.map(bankCard),
      ]),
      if (sBanks.isEmpty)
        Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(10)),
          child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 8, children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text('No bank accounts set up yet', style: ts(w: FontWeight.w700)),
              Text('Add your SBI, ICICI, Kotak OD, or PhonePe account in Settings.', style: ts(size: 12, color: C.mu)),
            ]),
            Btn.primary('Add Bank Account', icon: 'Plus', onTap: () => ctl.go('Settings', {'tab': 'banks'})),
          ]),
        ),
      const SizedBox(height: 14),
      AppCard(
        key: _txnKey,
        title: one ? 'Transactions · ${fmtBankName(sBanks.where((b) => eqId(b['id'], bank)).firstOrNull?['name'] ?? bank, str(sBanks.where((b) => eqId(b['id'], bank)).firstOrNull?['kind']).ifEmpty('Bank'))}' : 'Bank Transactions & Ledger',
        ic: 'Landmark',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 12, runSpacing: 8, alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Seg(v: type, c: (v) => setState(() => type = v), o: [
                  ['ALL', 'All (${n0(data['total']).toInt()})'],
                  ['Receipt', 'Receipts'],
                  ['Payment', 'Payments'],
                  ['Contra', 'Transfers'],
                ])),
            SearchIn(v: search, c: (v) => setState(() => search = v), ph: 'Search ref no, particulars, party...', maxWidth: 340),
          ]),
          const SizedBox(height: 10),
          Tbl(
            loading: busy,
            onRow: (i) => openTxn(rows[i]), // round 21: tap an entry to open what made it
            empty: sBanks.isEmpty ? 'No bank accounts configured yet. Please add your Bank, OD or UPI accounts in Settings.' : 'No transactions found for the selected bank account and filters.',
            h: ['S No', 'Date', 'Type', 'Bank Account', 'Particulars / Narration', 'Inflow (Dr)', 'Outflow (Cr)', if (one) 'Balance'],
            rows: [
              for (var i = 0; i < rows.length; i++)
                () {
                  final r = rows[i], t = str(r['type']);
                  return [
                    sno(i, pg, 20),
                    fmtD(r['date']),
                    Tag(t, fg: typeCol(t), bg: typeCol(t).withValues(alpha: .1), border: typeCol(t).withValues(alpha: .25)),
                    Text(str(r['bankName']).ifEmpty('–'), style: ts(w: FontWeight.w700)),
                    cut(str(r['particulars']).ifEmpty('–'), 300),
                    Text(n0(r['debit']) > 0 ? money(r['debit']) : '–', style: ts(color: n0(r['debit']) > 0 ? C.ok : C.tx)),
                    Text(n0(r['credit']) > 0 ? money(r['credit']) : '–', style: ts(color: n0(r['credit']) > 0 ? C.bad : C.tx)),
                    if (one) Text(r['balance'] != null ? fmtBankVal(n0(r['balance'])) : '–', style: ts(w: FontWeight.w600, color: n0(r['balance']) < -0.005 ? C.bad : C.tx)),
                  ];
                }(),
            ],
            foot: [
              '',
              'Total (${n0(data['total']).toInt()} entries)',
              '',
              '',
              '',
              Text(money(sm['totalDebit'] ?? sum(rows, (r) => n0(r['debit']))), style: ts(w: FontWeight.w700, color: C.ok)),
              Text(money(sm['totalCredit'] ?? sum(rows, (r) => n0(r['credit']))), style: ts(w: FontWeight.w700, color: C.bad)),
              if (one) '',
            ],
          ),
          Pager(page: pg, pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p), noLen: true),
        ]),
      ),
    ]);
  }
}
