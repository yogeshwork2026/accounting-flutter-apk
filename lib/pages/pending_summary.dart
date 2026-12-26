// Round 168: Party Ledger › ⋮ › Pending Summary – one page for one party: the GST / STP / Total balance cards, then
// the summary (total due, received so far, other adjustments, still pending, the last payment and its date, the
// current balance) and the list of what is still pending, date-wise (oldest first). The server works it out from the
// party's ledger: receipts / payments and every adjustment (returns, notes, general entries) clear the oldest dues first,
// each account on its own. GST mode shows only GST; GST + STP shows both, as on the Party Ledger. Tap a pending item to
// open it (the challan, purchase bill, opening …).
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'details.dart' show openTxn;

/// opens the Pending Summary of party [id]
Future<void> openPendingSummary(dynamic id, {String? name}) {
  final n = (name ?? '').trim();
  return openModal(
    (ctx) => PendingSummary(id: id, name: n),
    title: n.isEmpty ? 'Pending Summary' : 'Pending Summary: $n',
    maxWidth: 1000,
    page: true,
    ownScroll: true,
  );
}

/// "1,200 Dr" / "300 Cr"
String crdrOf(dynamic v) {
  final n = n0(v);
  return money(n.abs()) + (n > 0.005 ? ' Dr' : n < -0.005 ? ' Cr' : '');
}

class PendingSummary extends StatefulWidget {
  final dynamic id;
  final String name;
  const PendingSummary({super.key, required this.id, this.name = ''});
  @override
  State<PendingSummary> createState() => PendingSummaryState();
}

class PendingSummaryState extends State<PendingSummary> {
  M data = {};
  bool busy = true;
  String err = '';
  String acct = 'ALL'; // the card picked: GST, CASH (STP) or ALL
  int shown = 30;

  @override
  void initState() {
    super.initState();
    Api.bookView.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Api.bookView.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      busy = true;
      err = '';
    });
    try {
      final r = asMap(await Api.api('/reports/pending-summary', params: {'party': str(widget.id)}));
      if (!mounted) return;
      setState(() {
        data = r;
        if (Api.gstOnly && acct == 'CASH') acct = 'ALL';
      });
    } catch (e) {
      if (mounted) setState(() => err = e is ApiError ? e.message : 'Could not load the pending summary');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  bool get _sup => str(asMap(data['party'])['type']) == 'Supplier';

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    if (busy && data.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(40), child: Spinner()));
    if (err.isNotEmpty && data.isEmpty) {
      return Center(child: Padding(padding: const EdgeInsets.all(30), child: Column(mainAxisSize: MainAxisSize.min, children: [T(err, color: C.bad), gap(12), Btn('Try again', onTap: _load)])));
    }
    final b = asMap(data['balances']);
    final gstB = n0(b['gst']), cashB = n0(b['cash']), totB = Api.gstOnly ? gstB : n0(b['total']);
    final all = maps(data['items']);
    final items = all.where((x) => acct == 'ALL' || (acct == 'GST' ? str(x['bill']) == 'GST' : str(x['bill']) != 'GST')).toList();
    final pend = items.fold<double>(0, (s, x) => s + n0(x['pending']));
    return RefreshIndicator(
      onRefresh: _load,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.pixels > n.metrics.maxScrollExtent - 300 && shown < items.length) setState(() => shown += 30);
          return false;
        },
        child: ListView(
          key: const ValueKey('psList'),
          padding: EdgeInsets.fromLTRB(phone ? 12 : 18, 12, phone ? 12 : 18, 24),
          children: [
            _cards(gstB, cashB, totB, phone),
            gap(12),
            _summary(phone, totB),
            gap(14),
            Row(children: [
              Expanded(child: T('Pending list${acct == 'ALL' ? '' : acct == 'GST' ? ' · GST' : ' · STP'}', w: FontWeight.w700, size: 15)),
              T('${items.length} · ${money(pend)}', key: const ValueKey('psPendTotal'), w: FontWeight.w600, color: C.tx2),
            ]),
            gap(8),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 30),
                child: Center(child: T(n0(data['advance']) > 0.005 ? 'Nothing pending. ${_sup ? 'Paid in advance' : 'Advance received'}: ${money(data['advance'])}' : 'Nothing pending', key: const ValueKey('psEmpty'), color: C.mu)),
              )
            else
              for (final it in items.take(shown)) _row(it, phone),
          ],
        ),
      ),
    );
  }

  Widget _cards(double gstB, double cashB, double totB, bool phone) {
    Widget card(String k, String label, String ic, double v) {
      final on = acct == k;
      return Expanded(
        child: Material(
          key: ValueKey('psCard-$k'),
          elevation: 2,
          shadowColor: const Color(0x40101828),
          color: on ? C.acSoft : C.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: on ? C.ac : C.bdCard, width: on ? 1.6 : 1)),
          child: InkWell(
            mouseCursor: kClick,
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() {
              acct = k;
              shown = 30;
            }),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: phone ? 10 : 16, vertical: phone ? 10 : 14),
              child: Row(children: [
                if (!phone) ...[
                  Container(width: 38, height: 38, decoration: BoxDecoration(color: on ? C.card : C.acSoft, borderRadius: BorderRadius.circular(9)), alignment: Alignment.center, child: Ic(ic, size: 18, color: C.acIc)),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: phone ? 11.5 : 12.5, w: FontWeight.w600, color: on ? C.acTx : C.mu)),
                    const SizedBox(height: 3),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(crdrOf(v), style: ts(size: phone ? 15 : 18, w: FontWeight.w700, color: v > 0.005 ? kDr : v < -0.005 ? kCr : C.tx)),
                    ),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      );
    }

    final g = SizedBox(width: phone ? 8 : 12);
    return Row(children: [
      card('GST', 'GST balance', 'FileText', gstB),
      if (!Api.gstOnly) ...[g, card('CASH', 'STP balance', 'Banknote', cashB)],
      g,
      card('ALL', 'Total balance', 'Scale', totB),
    ]);
  }

  /// the figures of the whole party (both accounts in GST + STP, GST only in GST mode)
  Widget _summary(bool phone, double totB) {
    final last = asMap(data['lastPayment']);
    final sup = _sup;
    final cells = <(String, String, String, Color?)>[
      ('due', sup ? 'Total billed' : 'Total due', money(data['totalDue']), null),
      ('rec', sup ? 'Paid so far' : 'Received so far', money(data['received']), kCr),
      if (n0(data['adjusted']).abs() > 0.005) ('adj', 'Returns / adjustments', money(data['adjusted']), null),
      ('pend', 'Remaining pending', money(data['pending']), n0(data['pending']) > 0.005 ? C.bad : null),
      if (n0(data['advance']) > 0.005) ('adv', 'Advance', money(data['advance']), null),
      ('lastDate', sup ? 'Last payment made' : 'Last payment date', last.isEmpty ? '—' : fmtD(last['date']), null),
      ('lastAmt', 'Last payment amount', last.isEmpty ? '—' : money(last['amount']), null),
      ('bal', 'Current balance', crdrOf(totB), totB > 0.005 ? kDr : totB < -0.005 ? kCr : null),
    ];
    final w = phone ? (MediaQuery.of(context).size.width - 24 - 10) / 2 : 220.0;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12)),
      child: Wrap(spacing: 10, runSpacing: 10, children: [
        for (final c in cells)
          SizedBox(
            width: w,
            child: Column(key: ValueKey('ps-${c.$1}'), crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 12, color: C.mu, w: FontWeight.w600)),
              const SizedBox(height: 2),
              FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(c.$3, style: ts(size: 15.5, w: FontWeight.w700, color: c.$4 ?? C.tx))),
            ]),
          ),
      ]),
    );
  }

  Widget _row(M it, bool phone) {
    final days = n0(it['days']).toInt();
    final no = str(it['no']);
    final type = str(it['type']);
    final title = type == 'Opening' ? 'Opening balance' : [type == 'Sale' ? 'Challan' : type, if (no.isNotEmpty) no].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: C.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: C.bdCard)),
        child: InkWell(
          key: ValueKey('psItem-${it['id']}-${it['bill']}'),
          mouseCursor: kClick,
          borderRadius: BorderRadius.circular(12),
          onTap: type == 'Opening' ? null : () => openTxn({'id': it['id'], 'type': type, 'ref': no, if (it['ch'] != null) 'ch': it['ch'], 'partyId': widget.id}),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w700))),
                    if (!Api.gstOnly) ...[const SizedBox(width: 6), billTag(str(it['bill']) == 'GST' ? 'GST' : 'CASH')],
                  ]),
                  const SizedBox(height: 3),
                  Text('${fmtD(it['date'])} · $days day${days == 1 ? '' : 's'}', style: ts(size: 12, color: days >= 60 ? C.bad : C.mu)),
                  if (n0(it['paid']) > 0.005)
                    Text('Bill ${money(it['amount'])} · ${_sup ? 'paid' : 'received'} ${money(it['paid'])}', style: ts(size: 12, color: C.mu)),
                ]),
              ),
              const SizedBox(width: 8),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(money(it['pending']), style: ts(size: 15, w: FontWeight.w700, color: C.bad)),
                Text('pending', style: ts(size: 11, color: C.mu)),
              ]),
              if (type != 'Opening') ...[const SizedBox(width: 4), Ic('ChevronRight', size: 16, color: C.mu)],
            ]),
          ),
        ),
      ),
    );
  }
}
