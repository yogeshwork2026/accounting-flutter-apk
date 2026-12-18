// Round 133: Share Statement on WhatsApp – from the ⋮ menu of Debtors & Creditors, Debtors and Creditors.
//
// Step 1 – the parties: All Parties (every party of the list the page shows: its category / tab / filters) or Custom
//          Parties (tick the ones to send to, with a search).
// Step 2 – the statement: GST, STP or GST + STP (STP only in the GST + STP view), and the period From – To (the last
//          90 days by default). Only the chosen ledger(s) and their entries are in the statement; the CURRENT total
//          outstanding of those ledger(s) is always sent with it, whatever the dates.
// Send → POST /api/statements/share. The server makes each party's PDF and sends it through MSG91 (template "Share
// Statement" in Settings › WhatsApp); every message is listed on Administration › WhatsApp Activity.
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../app/ctl.dart' show ctl;
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

/// a party for the picker: {id, name, mobile, group}
typedef StatementParties = Future<List<M>> Function();

/// the ⋮ item that opens the Share Statement window
PopupMenuItem<String> shareStatementItem() => PopupMenuItem<String>(
      key: const ValueKey('shareStatement'),
      value: 'statement',
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Ic('Send', size: 16, color: C.tx2),
        const SizedBox(width: 10),
        Flexible(child: Text('Share Statement (WhatsApp)', style: ts(), overflow: TextOverflow.ellipsis)),
      ]),
    );

/// a small ⋮ button with Share Statement (Debtors / Creditors pages)
class StatementMenu extends StatelessWidget {
  final String title;
  final StatementParties load;
  const StatementMenu({super.key, required this.title, required this.load});
  @override
  Widget build(BuildContext context) => !shopModOn(ctl.me, 'statement') // round 140: Share Statement turned off for the shop
      ? const SizedBox.shrink()
      : Tooltip(
        message: 'More',
        child: Material(
          color: C.card,
          borderRadius: BorderRadius.circular(10),
          child: PopupMenuButton<String>(
            key: const ValueKey('partiesMore'),
            tooltip: '',
            position: PopupMenuPosition.under,
            constraints: const BoxConstraints(minWidth: 240),
            onSelected: (v) {
              if (v == 'statement') openShareStatement(title: title, load: load);
            },
            itemBuilder: (_) => [shareStatementItem()],
            child: Container(
              width: Z.hIn,
              height: Z.hIn,
              alignment: Alignment.center,
              decoration: BoxDecoration(border: Border.all(color: C.bdIn), borderRadius: BorderRadius.circular(10)),
              child: Ic('MoreVertical', size: 18, color: C.tx2),
            ),
          ),
        ),
      );
}

Future<void> openShareStatement({required String title, required StatementParties load}) => openModal<void>(
      (ctx) => _ShareStatement(title: title, load: load, close: () => Navigator.of(ctx).pop()),
      title: 'Share Statement – $title',
      maxWidth: 620,
    );

/// round 133 (update): Share Statement of ONE party (the ⋮ menu of a party on Debtors & Creditors, Debtors, Creditors) –
/// straight to GST / STP / GST + STP and the period. [party]: {id, name, mobile}
Future<void> openPartyStatement(M party) => openModal<void>(
      (ctx) => _ShareStatement(title: str(party['name']), load: () async => [party], single: true, close: () => Navigator.of(ctx).pop()),
      title: 'Share Statement – ${str(party['name'])}',
      maxWidth: 560,
    );

/// the party ⋮ item / button: Share Statement on WhatsApp
Widget partyStatementBtn(M party, {bool sm = false}) => !shopModOn(ctl.me, 'statement') ? const SizedBox.shrink() : Btn('Share Statement', key: ValueKey('stOne-${party['id']}'), icon: 'Send', sm: sm, tip: 'Send the GST / STP statement PDF on WhatsApp', onTap: () => openPartyStatement(party));

class _ShareStatement extends StatefulWidget {
  final String title;
  final StatementParties load;
  final VoidCallback close;
  /// one party: no party step, Back is not shown
  final bool single;
  const _ShareStatement({required this.title, required this.load, required this.close, this.single = false});
  @override
  State<_ShareStatement> createState() => _ShareStatementState();
}

class _ShareStatementState extends State<_ShareStatement> {
  late int step = widget.single ? 2 : 1;
  String who = 'all'; // all | custom
  String ledger = 'GST';
  late String to = today(), from = addDays(today(), -90);
  String q = '';
  List<M>? parties;
  String err = '';
  bool sending = false;
  final Set<String> picked = {};

  @override
  void initState() {
    super.initState();
    widget.load().then((l) {
      if (!mounted) return;
      // each party once
      final seen = <String>{};
      setState(() => parties = [for (final p in l) if (str(p['id']).isNotEmpty && seen.add(str(p['id']))) p]);
    }).catchError((e) {
      if (mounted) setState(() => err = e is ApiError ? e.message : 'Could not load the parties');
    });
  }

  List<M> get chosen => who == 'all' ? (parties ?? []) : (parties ?? []).where((p) => picked.contains(str(p['id']))).toList();
  bool _hasMobile(M p) => str(p['mobile']).replaceAll(RegExp(r'\D'), '').length >= 10;

  Future<void> _send() async {
    final list = chosen;
    if (list.isEmpty) return notify('Pick at least one party');
    if (from.isEmpty || to.isEmpty || from.compareTo(to) > 0) return notify('Check the From and To dates');
    setState(() => sending = true);
    try {
      final r = asMap(await Api.api('/statements/share', method: 'POST', body: {
        'partyIds': [for (final p in list) str(p['id'])],
        'ledger': ledger,
        'from': from,
        'to': to,
      }));
      final n = n0(r['queued']).toInt();
      final nm = asList(r['noMobile']).length;
      notify(
          n > 0
              ? 'Sending the ${ledger == 'BOTH' ? 'GST + STP' : ledger} statement to $n part${n == 1 ? 'y' : 'ies'} on WhatsApp${nm > 0 ? ' · $nm without a mobile number' : ''}. See Administration › WhatsApp Activity.'
              : 'Nothing sent: ${nm == 1 ? 'the party has' : 'these parties have'} no WhatsApp number',
          n > 0 ? 'ok' : 'warn');
      widget.close();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not share the statements: $e');
      if (mounted) setState(() => sending = false);
    }
  }

  Widget _partyRow(M p) {
    final id = str(p['id']);
    final on = picked.contains(id);
    return InkWell(
      key: ValueKey('stParty-$id'),
      onTap: () => setState(() => on ? picked.remove(id) : picked.add(id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Checkbox(value: on, onChanged: (v) => setState(() => v == true ? picked.add(id) : picked.remove(id)), visualDensity: VisualDensity.compact),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(str(p['name']), style: ts(w: FontWeight.w600), overflow: TextOverflow.ellipsis),
              Text([str(p['mobile']).ifEmpty('No mobile'), str(p['group'])].where((s) => s.isNotEmpty).join(' · '), style: ts(size: 12, color: _hasMobile(p) ? C.mu : C.warn)),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _step1() {
    final all = parties ?? [];
    final ql = q.trim().toLowerCase();
    final shown = ql.isEmpty ? all : all.where((p) => '${p['name']} ${p['mobile']} ${p['group']} ${p['code']}'.toLowerCase().contains(ql)).toList();
    final noMob = all.where((p) => !_hasMobile(p)).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('1. Parties', style: ts(size: 13, w: FontWeight.w700, color: C.tx2)),
      const SizedBox(height: 6),
      Seg(key: const ValueKey('stWho'), v: who, c: (v) => setState(() => who = v), o: [
        ['all', parties == null ? 'All Parties' : 'All Parties · ${all.length}'],
        ['custom', 'Custom Parties${picked.isEmpty ? '' : ' (${picked.length})'}'],
      ]),
      const SizedBox(height: 8),
      if (err.isNotEmpty)
        Text(err, style: ts(color: C.bad))
      else if (parties == null)
        const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
      else if (who == 'all')
        Text(
          'The statement goes to every party of ${widget.title} (${all.length}).${noMob > 0 ? ' $noMob of them have no mobile number and are left out.' : ''}',
          style: ts(size: 12.5, color: C.mu),
        )
      else ...[
        Row(children: [
          Expanded(child: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search party / mobile / area')),
          const SizedBox(width: 8),
          Btn('All', sm: true, onTap: () => setState(() => picked.addAll([for (final p in shown) str(p['id'])]))),
          const SizedBox(width: 4),
          Btn('None', sm: true, onTap: () => setState(picked.clear)),
        ]),
        const SizedBox(height: 6),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .42),
          child: shown.isEmpty
              ? Padding(padding: const EdgeInsets.all(16), child: Text('No party found', textAlign: TextAlign.center, style: ts(color: C.mu)))
              : ListView.builder(shrinkWrap: true, itemCount: shown.length, itemBuilder: (_, i) => _partyRow(shown[i])),
        ),
      ],
      const SizedBox(height: 14),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        Btn('Cancel', onTap: widget.close),
        const SizedBox(width: 8),
        Btn.primary('Next', key: const ValueKey('stNext'), icon: 'ChevronRight', onTap: chosen.isEmpty ? null : () => setState(() => step = 2)),
      ]),
    ]);
  }

  Widget _step2() {
    final n = chosen.length;
    final one = widget.single && n == 1 ? chosen.first : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (widget.single && parties == null)
        const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator(minHeight: 2))
      else if (one != null)
        Text(
          _hasMobile(one) ? 'WhatsApp: ${str(one['mobile'])}' : 'This party has no mobile number – add it in the party details first.',
          style: ts(size: 12.5, color: _hasMobile(one) ? C.mu : C.warn, w: FontWeight.w600),
        )
      else
        Text('$n part${n == 1 ? 'y' : 'ies'} picked', style: ts(size: 12.5, color: C.mu)),
      const SizedBox(height: 10),
      Text('2. Ledger', style: ts(size: 13, w: FontWeight.w700, color: C.tx2)),
      const SizedBox(height: 6),
      Seg(key: const ValueKey('stLedger'), v: ledger, c: (v) => setState(() => ledger = v), o: [
        const ['GST', 'GST'],
        if (!Api.gstOnly) const ['STP', 'STP'],
        if (!Api.gstOnly) const ['BOTH', 'GST + STP'],
      ]),
      if (Api.gstOnly) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Switch to GST + STP view to share STP statements.', style: ts(size: 12, color: C.mu))),
      const SizedBox(height: 12),
      Text('3. Statement period', style: ts(size: 13, w: FontWeight.w700, color: C.tx2)),
      const SizedBox(height: 6),
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        DateBox(key: const ValueKey('stFrom'), width: 150, v: from, max: to, c: (v) => setState(() => from = v)),
        Text('to', style: ts(color: C.mu)),
        DateBox(key: const ValueKey('stTo'), width: 150, v: to, max: today(), c: (v) => setState(() => to = v)),
        Btn('Last 90 days', sm: true, onTap: () => setState(() {
              to = today();
              from = addDays(to, -90);
            })),
      ]),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: C.mutedBg, borderRadius: BorderRadius.circular(10)),
        child: Text(
          'Only the ${ledger == 'BOTH' ? 'GST and STP ledgers' : '$ledger ledger'} and ${ledger == 'BOTH' ? 'their' : 'its'} entries of this period are in the statement. The current total outstanding (as on today) of ${ledger == 'BOTH' ? 'GST + STP' : ledger} is always sent with it, whatever the dates.',
          style: ts(size: 12.5, color: C.tx2),
        ),
      ),
      const SizedBox(height: 14),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        widget.single ? Btn('Cancel', onTap: sending ? null : widget.close) : Btn('Back', icon: 'ChevronLeft', onTap: sending ? null : () => setState(() => step = 1)),
        const SizedBox(width: 8),
        Btn.primary(sending ? 'Sending…' : 'Send on WhatsApp', key: const ValueKey('stSend'), icon: 'Send', onTap: sending || chosen.isEmpty || (one != null && !_hasMobile(one)) ? null : _send),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) => step == 1 ? _step1() : _step2();
}
