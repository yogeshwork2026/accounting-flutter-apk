// Port of kanakku.jsx: KPI tiles, the Debtors / Creditors KPI strip and the party overview shown on a ledger.
import 'package:flutter/material.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../app/ctl.dart' show store;
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'details.dart' show openPartyList, openVoucherList, openTxn;
import 'parties.dart' show openPartyLedger;

const _BILL_TYPES = ['Sale', 'Purchase', 'Sale Return', 'Purchase Return', 'Opening'];

class KTile extends StatelessWidget with TwoUp {
  final String ic, k, v;
  final String? sub;
  final String tone;
  final bool strip;
  /// round 38: a tap opens the entries behind the tile
  final VoidCallback? on;
  const KTile({super.key, required this.ic, required this.k, required this.v, this.sub, this.tone = 'blue', this.strip = false, this.on});
  @override
  Widget build(BuildContext context) {
    final w = _body(context);
    if (on == null) return w;
    return MouseRegion(cursor: SystemMouseCursors.click, child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: on, child: w));
  }

  Widget _body(BuildContext context) {
    final (bg, fg) = switch (tone) {
      'green' => (C.okBg, C.ok),
      'amber' => (C.warnBg, C.warn),
      'teal' => (const Color(0x2400BAD1), const Color(0xFF00BAD1)),
      'purple' => (C.acSoft2, C.acIc),
      'red' => (C.badBg, C.bad),
      _ => (C.acSoft, C.acIc),
    };
    if (isPhone(context)) {
      return Container(
        padding: const EdgeInsets.fromLTRB(11, 10, 11, 10),
        decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Container(width: 26, height: 26, decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)), alignment: Alignment.center, child: Ic(ic, size: 14, color: fg)),
            const SizedBox(width: 7),
            Expanded(child: Text(k, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 11.5, color: C.mu, w: FontWeight.w500))),
          ]),
          const SizedBox(height: 6),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(v, maxLines: 1, style: ts(size: 15.5, w: FontWeight.w700))),
          if (sub != null) Text(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 10.5, color: C.mu)),
        ]),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(10), boxShadow: strip ? C.sh : null),
      child: Row(children: [
        Container(width: 38, height: 38, decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(9)), alignment: Alignment.center, child: Ic(ic, size: 18, color: fg)),
        const SizedBox(width: 12),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(k, style: ts(size: 12, color: C.mu)),
          Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 16, w: FontWeight.w700)),
          if (sub != null) Text(sub!, style: ts(size: 11.5, color: C.mu)),
        ])),
      ]),
    );
  }
}

/// Debtors / Creditors list: KPI tiles (worked out from the book in memory)
class PartyKpis extends StatelessWidget {
  final M db;
  final String kind;
  /// round 20: the Area / category tab that is open ('' = all)
  final String group;
  /// round 117: the same four figures from the server (summary.kpi of the parties list) – shown until the whole book
  /// is in; a tap on a card waits for it (the lists behind the cards are worked out from it)
  final M? kpi;
  const PartyKpis({super.key, required this.db, required this.kind, this.group = '', this.kpi});
  @override
  Widget build(BuildContext context) {
    final sup = kind == 'Creditor' || kind == 'Supplier';
    // round 120: each card's list, worked out when it is tapped (every party's balance is right without the whole
    // book: the server's totals come with the masters)
    List<(M, double)> calc() => partiesOf(db)
        .where((p) => sup ? p['type'] == 'Supplier' : p['type'] != 'Supplier')
        .where((p) => group.isEmpty || str(p['group']).ifEmpty(str(p['area'])).trim() == group)
        .map((p) => (p, r2((sup ? -1 : 1) * partyBal(db, p['id'])))).toList();
    void open(int card) {
      final ps = calc();
      final due = ps.where((x) => x.$2 > 0.005).toList(), adv = ps.where((x) => x.$2 < -0.005).toList();
      switch (card) {
        case 0:
          openPartyList(sup ? 'Creditors' : 'Debtors', [for (final x in ps) x.$1], (p) => ps.firstWhere((x) => x.$1 == p).$2, col: 'Balance', all: true);
        case 1:
          openPartyList(sup ? 'Total payable' : 'Total receivable', [for (final x in due) x.$1], (p) => due.firstWhere((x) => x.$1 == p).$2, col: sup ? 'Payable' : 'Receivable');
        case 2:
          openPartyList(sup ? 'Advance paid' : 'Advance received', [for (final x in adv) x.$1], (p) => -adv.firstWhere((x) => x.$1 == p).$2, col: 'Advance');
        default:
          sup
              ? openPartyList('Settled creditors', [for (final x in ps.where((x) => x.$2.abs() <= 0.005)) x.$1], (p) => 0, col: 'Balance', all: true)
              : openPartyList('Over credit limit', [for (final x in ps.where((x) => n0(x.$1['creditLimit']) > 0 && x.$2 > n0(x.$1['creditLimit']))) x.$1], (p) => ps.firstWhere((x) => x.$1 == p).$2, col: 'Receivable', all: true);
      }
    }

    if (!store.full) {
      final k = kpi ?? const {};
      String v(String key, String Function(num n) f) => k[key] == null ? '…' : f(n0(k[key]));
      final n = n0(k['parties']), outer = n0(k['outer']), over = n0(k['over']), dueAmt = n0(k['due']);
      return Padding(
        padding: EdgeInsets.only(bottom: Z.gap),
        child: StatStrip([
          Stat(ic: 'FileText', k: sup ? 'Creditors' : 'Debtors', v: v('parties', (x) => '${x.toInt()}'), sub: outer > 0 ? '${(n - outer).toInt()} city · ${outer.toInt()} outer' : 'Accounts', on: () => open(0)),
          Stat(ic: 'Clock', k: sup ? 'Total payable' : 'Total receivable', v: v('due', money), tone: dueAmt > 0 ? 'bad' : null, sub: '${n0(k['dueN']).toInt()}${sup ? ' to pay' : ' with dues'}', on: () => open(1)),
          Stat(ic: 'Wallet', k: sup ? 'Advance paid' : 'Advance received', v: v('adv', money), tone: 'ok', sub: '${n0(k['advN']).toInt()} accounts', on: () => open(2)),
          Stat(
            ic: 'TrendingUp',
            k: sup ? 'Settled' : 'Over credit limit',
            v: v(sup ? 'settled' : 'over', (x) => '${x.toInt()}'),
            tone: !sup && over > 0 ? 'bad' : null,
            sub: sup ? 'Nothing due either way' : (over > 0 ? 'Need follow-up' : 'All within limit'),
            on: () => open(3),
          ),
        ]),
      );
    }
    final ps = calc(); // round 36: from each party's own entries (fast)
    final due = ps.where((x) => x.$2 > 0.005).toList(), adv = ps.where((x) => x.$2 < -0.005).toList();
    final out = r2(sum(due, (x) => x.$2));
    final city = ps.where((x) => x.$1['loc'] == 'Outer').length;
    final over = sup ? 0 : ps.where((x) => n0(x.$1['creditLimit']) > 0 && x.$2 > n0(x.$1['creditLimit'])).length;
    // round 34: one row of 4 small cards that moves left by itself when they don't all fit (same as Receipt / Day Book)
    return Padding(
      padding: EdgeInsets.only(bottom: Z.gap),
      child: StatStrip([
        Stat(ic: 'FileText', k: sup ? 'Creditors' : 'Debtors', v: '${ps.length}', sub: city > 0 ? '${ps.length - city} city · $city outer' : 'Accounts', on: () => openPartyList(sup ? 'Creditors' : 'Debtors', [for (final x in ps) x.$1], (p) => ps.firstWhere((x) => x.$1 == p).$2, col: 'Balance', all: true)),
        Stat(ic: 'Clock', k: sup ? 'Total payable' : 'Total receivable', v: money(out), tone: out > 0 ? 'bad' : null, sub: '${due.length}${sup ? ' to pay' : ' with dues'}', on: () => openPartyList(sup ? 'Total payable' : 'Total receivable', [for (final x in due) x.$1], (p) => due.firstWhere((x) => x.$1 == p).$2, col: sup ? 'Payable' : 'Receivable')),
        Stat(ic: 'Wallet', k: sup ? 'Advance paid' : 'Advance received', v: money(-sum(adv, (x) => x.$2)), tone: 'ok', sub: '${adv.length} accounts', on: () => openPartyList(sup ? 'Advance paid' : 'Advance received', [for (final x in adv) x.$1], (p) => -adv.firstWhere((x) => x.$1 == p).$2, col: 'Advance')),
        Stat(
          ic: 'TrendingUp',
          k: sup ? 'Settled' : 'Over credit limit',
          v: '${sup ? ps.length - due.length - adv.length : over}',
          tone: !sup && over > 0 ? 'bad' : null,
          sub: sup ? 'Nothing due either way' : (over > 0 ? 'Need follow-up' : 'All within limit'),
          on: () => sup
              ? openPartyList('Settled creditors', [for (final x in ps.where((x) => x.$2.abs() <= 0.005)) x.$1], (p) => 0, col: 'Balance', all: true)
              : openPartyList('Over credit limit', [for (final x in ps.where((x) => n0(x.$1['creditLimit']) > 0 && x.$2 > n0(x.$1['creditLimit']))) x.$1], (p) => ps.firstWhere((x) => x.$1 == p).$2, col: 'Receivable', all: true),
        ),
      ]),
    );
  }
}

/// Overview of one debtor / creditor: profile, KPIs, recent entries
class PartyOverview extends StatelessWidget {
  final M db;
  final dynamic id;
  const PartyOverview({super.key, required this.db, required this.id});
  @override
  Widget build(BuildContext context) {
    final p = partyById(db, id);
    if (p == null) return const SizedBox();
    final a = 'P:$id', sup = p['type'] == 'Supplier';
    final vs = ledgerVs(db, a).where((v) => v['type'] != 'Opening' || n0(v['amt']) != 0).toList();
    bool billed(M v) => _BILL_TYPES.contains(v['type']) && v['type'] != 'Opening' && (sup ? v['cr'] == a : v['dr'] == a);
    bool settled(M v) => !_BILL_TYPES.contains(v['type']) && (sup ? v['dr'] == a : v['cr'] == a);
    final tBilled = r2(sum(vs.where(billed), (v) => n0(v['amt']))), tSettled = r2(sum(vs.where(settled), (v) => n0(v['amt'])));
    final b = r2(bal(db, a)), due = sup ? -b : b;
    final dates = vs.map((v) => str(v['date'])).where((d) => d.isNotEmpty).toList()..sort();
    final last = dates.isEmpty ? null : dates.last;
    final recent = [...vs]..sort((x, y) {
        final c = str(y['date']).compareTo(str(x['date']));
        return c != 0 ? c : str(y['createdAt']).compareTo(str(x['createdAt']));
      });
    final meta = <List<String>>[
      if (truthy(p['mobile'])) ['Phone', str(p['mobile'])],
      if (truthy(p['area']) || truthy(p['city'])) ['MapPin', [p['area'], p['city']].where(truthy).map(str).join(', ')],
      if (truthy(p['gst'])) ['FileText', str(p['gst'])],
      if (last != null) ['Calendar', 'Last entry ${fmtD(last)}'],
    ];
    final cl = n0(p['creditLimit']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            border: Border.all(color: C.bdCard),
            borderRadius: BorderRadius.circular(10),
            gradient: LinearGradient(colors: [C.acSoft, C.card.withValues(alpha: 0)], stops: const [0, .6], begin: const Alignment(-1, -.4), end: const Alignment(1, .4)), boxShadow: C.sh),
          child: Wrap(spacing: 14, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Container(
              width: 52,
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), gradient: LinearGradient(colors: [C.logo, C.ac], begin: Alignment.topLeft, end: Alignment.bottomRight)),
              child: Text(initials(p['name']), style: ts(size: 18, w: FontWeight.w700, color: Colors.white)),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 180),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(str(p['name']), style: ts(size: 16, w: FontWeight.w700)),
                Text([p['code'], truthy(p['company']) && p['company'] != p['name'] ? p['company'] : ''].where(truthy).map(str).join(' · '), style: ts(color: C.mu)),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                  decoration: BoxDecoration(color: due > 0.005 ? C.warnBg : C.okBg, borderRadius: BorderRadius.circular(99)),
                  child: Text(
                      due > 0.005
                          ? '${sup ? 'Payable' : 'Receivable'} ${money(due)}'
                          : due < -0.005
                              ? 'Advance ${money(-due)}'
                              : 'Settled',
                      style: ts(size: 11.5, w: FontWeight.w600, color: due > 0.005 ? C.warn : C.ok)),
                ),
              ]),
            ),
            Wrap(spacing: 16, runSpacing: 6, children: [
              for (final m in meta)
                Row(mainAxisSize: MainAxisSize.min, children: [Ic(m[0], size: 13, color: C.tx2), const SizedBox(width: 5), Text(m[1], style: ts(color: C.tx2))]),
            ]),
          ]),
        ),
        const SizedBox(height: 12),
        CardGrid(cols: 4, gap: 12, minW: 190, equal: true, children: [
          KTile(ic: 'FileText', tone: 'blue', k: sup ? 'Total purchases' : 'Total sales', v: money(tBilled), sub: '${vs.where(billed).length} bills', on: () => openVoucherList('${str(p['name'])} · ${sup ? 'purchases' : 'sales'}', vs.where(billed).toList())),
          KTile(ic: 'Wallet', tone: 'green', k: sup ? 'Total paid' : 'Total received', v: money(tSettled), sub: '${vs.where(settled).length} entries', on: () => openVoucherList('${str(p['name'])} · ${sup ? 'paid' : 'received'}', vs.where(settled).toList())),
          KTile(ic: 'Clock', tone: due > 0.005 ? 'amber' : 'teal', k: 'Outstanding', v: money(due > 0 ? due : 0), sub: due < -0.005 ? 'Advance ${money(-due)}' : 'GST + STP accounts', on: () => openPartyLedger(id)),
          KTile(
              ic: 'TrendingUp',
              tone: 'purple',
              k: cl != 0 ? 'Credit limit' : 'Collection',
              v: cl != 0 ? money(cl) : (tBilled != 0 ? '${(tSettled / tBilled * 100).clamp(0, 100).round()}%' : '–'),
              sub: cl != 0 ? (due > cl ? 'Crossed' : 'Within limit') : (sup ? 'Paid of billed' : 'Received of billed'),
              on: () => openPartyLedger(id)),
        ]),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(10), boxShadow: C.sh),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Recent transactions', style: ts(size: 14, w: FontWeight.w700)),
            const SizedBox(height: 10),
            if (recent.isEmpty)
              Text('No entries yet', style: ts(color: C.mu))
            else
              for (final v in recent.take(5)) _recentRow(v, a, recent.take(5).last == v),
          ]),
        ),
      ]),
    );
  }

  Widget _recentRow(M v, String a, bool lastRow) {
    final dr = v['dr'] == a;
    final other = str(dr ? v['cr'] : v['dr']);
    final showOther = v['type'] != 'Opening' && other.isNotEmpty && !other.startsWith('P:') && !RegExp(r'^(Sales|Purchase)').hasMatch(other);
    // round 38: a recent transaction opens its details
    return InkWell(mouseCursor: kClick, onTap: () => openTxn(v), child: Container(
      padding: const EdgeInsets.symmetric(vertical: 7),
      decoration: BoxDecoration(border: lastRow ? null : Border(bottom: BorderSide(color: C.bd))),
      child: Row(children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: dr ? C.ac : C.ok, shape: BoxShape.circle)),
        const SizedBox(width: 10),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${v['type']}${truthy(v['ref']) ? ' · ${v['ref']}' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w600)),
          Text('${fmtD(v['date'])}${showOther ? ' · ${acc(db, other)}' : ''}', style: ts(size: 11.5, color: C.mu)),
        ])),
        Text('${money(v['amt'])} ${dr ? 'Dr' : 'Cr'}', style: ts(w: FontWeight.w600, color: dr ? C.acTx : C.ok)),
      ]),
    ));
  }
}
