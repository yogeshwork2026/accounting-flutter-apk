// Port of bankDetails.jsx: every bank / OD / UPI account with its balance, and the bank transaction ledger from /api/reports/bank-details.
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../app/ctl.dart';
import 'common.dart';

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
  dynamic page = phoneLayout ? 1 : 'last';
  int? lastN;
  bool busy = true /* skeleton until the first load */;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1, 'summary': {}};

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
      page = phoneLayout ? 1 : 'last';
      lastN = null;
    }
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
      final lim = n0(b['odLimit'] ?? banks(db).where((x) => x['id'] == b['id']).firstOrNull?['odLimit']);
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() => bank = on ? 'ALL' : str(b['id'])),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(color: on ? C.acSoft : C.card, border: Border.all(color: on ? C.ac : C.bd, width: on ? 2 : 1), borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(child: Text(fmtBankName(b['name'], kind), style: ts(w: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis)),
              toneTag(kind, kind == 'OD' ? 'bad' : kind == 'UPI' ? 'info' : 'ok'),
            ]),
            const SizedBox(height: 6),
            Text(fmtBankVal(bb), style: ts(size: 18, w: FontWeight.w700, color: bb < -0.005 ? C.bad : C.tx)),
            if (kind == 'OD' && lim > 0)
              Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('OD limit ${money(lim)} · available ${money((bb + lim).clamp(0, double.infinity))}${bb < -0.005 ? ' · used ${money(-bb)}' : ''}', style: ts(size: 11.5, color: C.mu))),
            const SizedBox(height: 4),
            Text(on ? '✓ Showing transactions' : 'Tap to filter', style: ts(size: 11, color: C.mu)),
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
            child: Fld(l: 'Bank account', ns: true, v: bank, c: (v) => setState(() => bank = v), o: [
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
            on: () => setState(() => bank = 'ALL')),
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
        title: 'Bank Transactions & Ledger',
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
