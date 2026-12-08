// Port of bankDetails.jsx: every bank / OD / UPI account with its balance, and the bank transaction ledger from /api/reports/bank-details.
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../app/ctl.dart';
import 'common.dart';
import 'statement.dart' show openAccountStatement;
import '../ui/icons.dart';

class BankDetailsPage extends StatefulWidget {
  final PageArgs a;
  const BankDetailsPage(this.a, {super.key});
  @override
  State<BankDetailsPage> createState() => _BankDetailsPageState();
}

class _BankDetailsPageState extends State<BankDetailsPage> with Refetch {
  M get db => store.db!;
  M? get nav => widget.a.nav;
  bool busy = true /* skeleton until the first load */;
  M sm = {};
  /// round 13: full account details (holder, account no, IFSC, UPI id) by bank id, from /api/banks
  Map<String, M> details = {};

  /// round 39: a bank's transactions open on a page of their own (the Account Statement table, with Share)
  void pick(String id) => openAccountStatement(id, fl: truthy(nav?['from']) ? {'from': str(nav?['from']), 'to': str(nav?['to'])} : null);

  @override
  void initState() {
    super.initState();
    // opened from elsewhere with a bank picked (e.g. a dashboard card): its statement opens at once
    final b = str(nav?['bankId']);
    if (b.isNotEmpty && b != 'ALL') WidgetsBinding.instance.addPostFrameCallback((_) => pick(b));
  }

  String fmtBankVal(num v) => money(v.abs()) + (v < -0.005 ? ' Cr (OD used)' : '');

  Future<void> exportBanks(List<M> sBanks) => csv('bank-balances', ['Bank account', 'Type', 'Holder', 'A/c No', 'IFSC', 'UPI', 'Money in', 'Money out', 'Balance'], [
        for (final b in sBanks)
          () {
            final d = details[str(b['id']).toLowerCase()] ?? const {};
            return [fmtBankName(b['name'], str(b['kind']).ifEmpty('Bank')), str(b['kind']).ifEmpty('Bank'), str(d['holder']), str(d['accountNo']), str(d['ifsc']), str(d['upiId']), n0(b['inTotal']), n0(b['outTotal']), n0(b['balance'])];
          }(),
      ]);

  @override
  Widget build(BuildContext context) {
    want('bd', '', () async {
      setS(() => busy = true);
      try {
        final res = await Api.report('bank-details', {'page': 1, 'pageSize': 1});
        if (res is Map) setS(() => sm = asMap(res['summary']));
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
    final sBanks = maps(sm['banks']).isNotEmpty
        ? maps(sm['banks'])
        : banks(db).map((b) => <String, dynamic>{'id': b['id'], 'name': acc(db, b['id']).ifEmpty(str(b['name'])), 'kind': str(b['kind']).ifEmpty('Bank'), 'balance': r2(bal(db, str(b['id']))), 'odLimit': b['odLimit']}).toList();
    final totalBal = sm['totalBalance'] != null ? n0(sm['totalBalance']) : r2(sum(sBanks, (b) => n0(b['balance'])));

    Widget bankCard(M b) {
      final bb = n0(b['balance']), kind = str(b['kind']).ifEmpty('Bank');
      final d = det(b['id']);
      final lim = n0(b['odLimit'] ?? d['odLimit']);
      final holder = str(d['holder']).trim(), accNo = str(d['accountNo']).trim(), upi = str(d['upiId']).trim(), ifsc = str(d['ifsc']).trim();
      Widget line(String k, String v) => Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text.rich(TextSpan(children: [TextSpan(text: '$k  ', style: ts(size: 11.5, color: C.mu)), TextSpan(text: v, style: ts(size: 12.5, w: FontWeight.w600, color: C.tx2))]),
              maxLines: k == 'Holder' ? 2 : 1, overflow: TextOverflow.ellipsis));
      return InkWell(mouseCursor: kClick, 
        borderRadius: BorderRadius.circular(12),
        onTap: () => pick(str(b['id'])),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(12)),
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
            const SizedBox(height: 6),
            Row(children: [
              Ic('BookMarked', size: 13, color: C.acTx),
              const SizedBox(width: 5),
              Text('Open statement', style: ts(size: 12, w: FontWeight.w600, color: C.acTx)),
            ]),
          ]),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(spacing: 10, runSpacing: 8, alignment: WrapAlignment.end, children: [
        Btn('Manage Banks', icon: 'Plus', onTap: () => ctl.go('Settings', {'tab': 'banks'})),
        Btn('Export PDF', icon: 'Download', onTap: () => exportBanks(sBanks)),
      ]),
      const SizedBox(height: 10),
      CardGrid(cols: 4, minW: 220, equal: true, children: [
        Stat(
            ic: 'Landmark',
            k: 'Total Bank Balance',
            v: fmtBankVal(totalBal),
            tone: totalBal < -0.005 ? 'bad' : 'ok',
            loading: busy && sm.isEmpty,
            sub: sBanks.isEmpty ? 'No bank account added' : (sBanks.length == 1 ? '1 bank account · tap for the statement' : '${sBanks.length} bank accounts · tap for the statement'),
            on: sBanks.isEmpty ? null : () => openAccountStatement('', title: 'Statement · All bank accounts')),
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
      if (sBanks.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text('Tap a bank to open its statement on a separate page. Share and Export PDF are on that page.', style: ts(size: Z.fsXs, color: C.mu)),
        ),
    ]);
  }
}
