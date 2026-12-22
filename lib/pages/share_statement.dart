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

/// round 155: [ledger] GST / STP / BOTH – the statement of that account only (Debtors & Creditors' GST Party / STP Party /
/// Both Party tab); the ledger choice is then fixed. null = the user picks it, as before.
Future<void> openShareStatement({required String title, required StatementParties load, String? ledger}) => openModal<void>(
      (ctx) => _ShareStatement(title: title, load: load, ledger: ledger, close: () => Navigator.of(ctx).pop()),
      title: 'Share Statement – $title',
      maxWidth: 620,
    );

/// round 133 (update): Share Statement of ONE party (the ⋮ menu of a party on Debtors & Creditors, Debtors, Creditors) –
/// straight to GST / STP / GST + STP and the period. [party]: {id, name, mobile}
Future<void> openPartyStatement(M party, {String? ledger}) => openModal<void>(
      (ctx) => _ShareStatement(title: str(party['name']), load: () async => [party], single: true, ledger: ledger, close: () => Navigator.of(ctx).pop()),
      title: 'Share Statement – ${str(party['name'])}',
      maxWidth: 560,
    );

/// the party ⋮ item / button: Share Statement on WhatsApp
Widget partyStatementBtn(M party, {bool sm = false, String? ledger}) => !shopModOn(ctl.me, 'statement') ? const SizedBox.shrink() : Btn('Share Statement', key: ValueKey('stOne-${party['id']}'), icon: 'Send', sm: sm, tip: 'Send the GST / STP statement PDF on WhatsApp', onTap: () => openPartyStatement(party, ledger: ledger));

class _ShareStatement extends StatefulWidget {
  final String title;
  final StatementParties load;
  final VoidCallback close;
  /// one party: no party step, Back is not shown
  final bool single;
  /// round 155: a fixed ledger (GST / STP / BOTH) – from the Debtors & Creditors tab
  final String? ledger;
  const _ShareStatement({required this.title, required this.load, required this.close, this.single = false, this.ledger});
  @override
  State<_ShareStatement> createState() => _ShareStatementState();
}

class _ShareStatementState extends State<_ShareStatement> {
  late int step = widget.single ? 2 : 1;
  String who = 'all'; // all | custom
  late final bool fixed = _fixedOk(widget.ledger);
  late String ledger = fixed ? widget.ledger! : 'GST';
  // GST mode can only send GST statements
  static bool _fixedOk(String? l) => l == 'GST' || (!Api.gstOnly && (l == 'STP' || l == 'BOTH'));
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
              ? 'Sending the ${ledger == 'BOTH' ? 'GST + STP' : ledger} statement to $n part${n == 1 ? 'y' : 'ies'} on WhatsApp${nm > 0 ? ' · $nm without a mobile number' : ''}.'
              : 'Nothing sent: ${nm == 1 ? 'the party has' : 'these parties have'} no WhatsApp number',
          n > 0 ? 'ok' : 'warn');
      // round 153: the window stays open and shows how the sending goes (sent / delivered / failed, with the reason)
      if (!mounted) return;
      setState(() {
        sending = false;
        batch = str(r['batch']);
        batchTotal = n0(r['parties']).toInt().clamp(list.length, 1 << 30);
        status = null;
        step = 3;
      });
      _poll();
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
      if (fixed)
        // round 155: the open GST Party / STP Party / Both Party tab decides the statement – not changed here
        Container(
          key: const ValueKey('stLedgerFixed'),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(10)),
          child: Text(
            '${ledger == 'BOTH' ? 'GST + STP' : ledger} statement (the ${ledger == 'GST' ? 'GST Party' : ledger == 'STP' ? 'STP Party' : 'Both Party'} tab)',
            style: ts(w: FontWeight.w600),
          ),
        )
      else
      Seg(key: const ValueKey('stLedger'), v: ledger, c: (v) => setState(() => ledger = v), o: [
        const ['GST', 'GST'],
        if (!Api.gstOnly) const ['STP', 'STP'],
        if (!Api.gstOnly) const ['BOTH', 'GST + STP'],
      ]),
      if (Api.gstOnly && !fixed) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Switch to GST + STP view to share STP statements.', style: ts(size: 12, color: C.mu))),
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

  // ───────── round 153: step 3 – the sending status ─────────
  String batch = '';
  int batchTotal = 0, _polls = 0;
  M? status;
  bool _polling = false;

  @override
  void dispose() {
    _polls = 1 << 20; // stops the polling
    super.dispose();
  }

  Future<void> _poll() async {
    if (_polling || batch.isEmpty) return;
    _polling = true;
    _polls = 0;
    try {
      // every 2 seconds while messages are still going (at most ~4 minutes); the server keeps sending after a close
      while (mounted && _polls < 120) {
        _polls++;
        try {
          final r = asMap(await Api.api('/statements/share/${Uri.encodeComponent(batch)}', params: {'total': batchTotal, 't': DateTime.now().millisecondsSinceEpoch})); // a fresh answer every time (no cached copy)
          if (!mounted) return;
          setState(() => status = r);
          if (r['done'] == true) break;
        } catch (_) {/* try again */}
        await Future.delayed(const Duration(seconds: 2));
      }
    } finally {
      _polling = false;
    }
  }

  Future<void> _retryFailed() async {
    final failed = maps(status?['rows']).where((r) => str(r['status']) == 'Failed').toList();
    final ids = {for (final r in failed) str(r['partyId'])};
    final again = (parties ?? []).where((p) => ids.contains(str(p['id'])) && _hasMobile(p)).toList();
    if (again.isEmpty) return notify('The failed parties have no valid WhatsApp number – add it in the party details first', 'warn');
    setState(() {
      who = 'custom';
      picked
        ..clear()
        ..addAll([for (final p in again) str(p['id'])]);
    });
    await _send();
  }

  Widget _step3() {
    final st = status;
    final rows = maps(st?['rows']);
    final failed = rows.where((r) => str(r['status']) == 'Failed').toList();
    final total = n0(st?['total']).toInt().clamp(batchTotal, 1 << 30);
    final sent = n0(st?['sent']).toInt(), del = n0(st?['delivered']).toInt() + n0(st?['read']).toInt(), pend = n0(st?['pending']).toInt();
    final done = st?['done'] == true;
    final pr = total == 0 ? 0.0 : ((total - (st == null ? total : pend)) / total).clamp(0.0, 1.0);
    Widget box(String k, int v, Color col, String key) => Expanded(
          child: Container(
            key: ValueKey(key),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(color: col.withValues(alpha: .08), borderRadius: BorderRadius.circular(9), border: Border.all(color: col.withValues(alpha: .3))),
            child: Column(children: [
              Text('$v', style: ts(size: 17, w: FontWeight.w800, color: col)),
              Text(k, style: ts(size: 11.5, color: C.tx2, w: FontWeight.w600), textAlign: TextAlign.center),
            ]),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text(done ? 'Finished – $total part${total == 1 ? 'y' : 'ies'}' : 'Sending to $total part${total == 1 ? 'y' : 'ies'}…', style: ts(size: 14, w: FontWeight.w700)),
      const SizedBox(height: 8),
      ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: st == null ? null : pr, minHeight: 6)),
      const SizedBox(height: 10),
      Row(children: [
        box('Sending', st == null ? total : pend, C.mu, 'stPend'),
        box('Sent', sent, C.acTx, 'stSent'),
        box('Delivered', del, C.ok, 'stDel'),
        box('Failed', failed.length, C.bad, 'stFail'),
      ]),
      if (failed.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text('Not sent', style: ts(size: 13, w: FontWeight.w700, color: C.bad)),
        const SizedBox(height: 4),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .3),
          child: ListView(shrinkWrap: true, children: [
            for (final r in failed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(padding: const EdgeInsets.only(top: 2), child: Icon(Icons.error_outline, size: 15, color: C.bad)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: str(r['name']).ifEmpty('Party'), style: ts(size: 12.5, w: FontWeight.w600)),
                      TextSpan(text: '${str(r['mobile']).isNotEmpty ? ' · ${str(r['mobile'])}' : ''} – ${str(r['error']).ifEmpty('failed')}', style: ts(size: 12, color: C.mu)),
                    ])),
                  ),
                ]),
              ),
          ]),
        ),
      ],
      const SizedBox(height: 8),
      Text(done ? 'Delivery (Delivered / Read) keeps updating on Administration › WhatsApp Activity.' : 'You can close this window – the messages keep going. Administration › WhatsApp Activity lists every message.', style: ts(size: 12, color: C.mu)),
      const SizedBox(height: 14),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        if (failed.isNotEmpty && done && !widget.single) ...[Btn('Send again to failed', key: const ValueKey('stRetry'), icon: 'RefreshCw', onTap: sending ? null : _retryFailed), const SizedBox(width: 8)],
        if (failed.isNotEmpty && done && widget.single) ...[Btn('Send again', key: const ValueKey('stRetry'), icon: 'RefreshCw', onTap: sending ? null : _send), const SizedBox(width: 8)],
        Btn.primary('Close', key: const ValueKey('stClose'), onTap: widget.close),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) => step == 1 ? _step1() : step == 2 ? _step2() : _step3();
}
