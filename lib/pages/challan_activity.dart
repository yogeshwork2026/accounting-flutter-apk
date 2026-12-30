// Round 131: the life of one challan (Challan ⋮ › Activity) and Administration › WhatsApp Activity.
//
// Challan Activity – a timeline, oldest first and grouped by day: created (manually, by the AI Assistant, from the
// Pending Challan or SPH Orders group, from a quotation), sent for approval, edited (with every value before and after),
// approved, WhatsApp sent (with its state), rejected, deleted and restored – each with the user and the date and time.
// Tapping an entry opens everything kept with it: the AI conversation (the prompt, the AI's answers), the values the AI
// worked out, the group message that started it, the challan as it was saved, or the before / after comparison.
// The history is kept on the server in its own table, so it is still there after the challan is deleted.
//
// WhatsApp Activity – every WhatsApp message the software sent (Challan Approved, Birthday and Marriage Anniversary
// wishes), like a campaign log: type, party, number, challan, date and time, Sent / Failed / Pending, and who sent it.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:printing/printing.dart';

import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'assistant.dart' show showImagePreview;

/// Challan ⋮ › Activity: opens the challan's activity page
Future<void> openChallanActivity(M c) => openModal<void>(
      (ctx) => ChallanActivityView(id: str(c['id']), no: str(c['no'])),
      title: 'Activity · ${str(c['no']).ifEmpty('Challan')}',
      page: true,
      wide: true,
    );

// action → label, icon, colour
(String, String, Color) actionLook(String a, [M? data]) => switch (a) {
      'created' => ('Created', 'PlusCircle', C.info),
      'edited' => ('Edited', 'Pencil', C.warn),
      'approved' => ('Approved', 'CheckCircle', C.ok),
      'requested' => ('Sent for approval', 'Hourglass', C.warn),
      'rejected' => ('Rejected', 'XCircle', C.bad),
      'whatsapp' => (
          'WhatsApp ${str(data?['status']).ifEmpty('sent')}',
          'MessageCircle',
          str(data?['status']) == 'Failed' ? C.bad : str(data?['status']) == 'Pending' ? C.warn : C.ok
        ),
      'deleted' => ('Deleted', 'Trash', C.bad),
      'restored' => ('Restored', 'RotateCcw', C.info),
      _ => (a.isEmpty ? 'Activity' : a[0].toUpperCase() + a.substring(1), 'Activity', C.tx2),
    };

String _when(dynamic at) => [fmtD(istYmd(at)), istTime(at)].where((s) => s.isNotEmpty).join(' · ');

class ChallanActivityView extends StatefulWidget {
  final String id, no;
  const ChallanActivityView({super.key, required this.id, this.no = ''});
  @override
  State<ChallanActivityView> createState() => _ChallanActivityViewState();
}

class _ChallanActivityViewState extends State<ChallanActivityView> {
  M data = {};
  bool busy = true;
  String err = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      busy = true;
      err = '';
    });
    try {
      final d = await Api.challanActivity(widget.id);
      if (mounted) setState(() => data = asMap(d));
    } catch (e) {
      if (mounted) setState(() => err = e is ApiError ? e.message : 'Could not load the activity');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ch = asMap(data['challan']);
    final ev = maps(data['events']);
    // grouped by day (IST), oldest first – the life of the challan reads top to bottom
    final days = <String, List<M>>{};
    for (final e in ev) {
      days.putIfAbsent(istYmd(e['at']), () => []).add(e);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppCard(
        title: 'Challan ${str(ch['no']).ifEmpty(widget.no)}',
        ic: 'Receipt',
        action: Btn('Refresh', icon: 'RotateCcw', sm: true, onTap: busy ? null : _load),
        child: busy && data.isEmpty
            ? const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
            : err.isNotEmpty
                ? Padding(padding: const EdgeInsets.all(12), child: Text(err, style: ts(color: C.bad)))
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      if (str(ch['partyName']).isNotEmpty) Text(str(ch['partyName']), style: ts(w: FontWeight.w700)),
                      if (str(ch['status']).isNotEmpty && ch['deleted'] != true) statusTag(str(ch['status'])),
                      if (str(ch['bill']).isNotEmpty) billTag(str(ch['bill'])),
                      if (ch['deleted'] == true) Tag(ch['gone'] == true ? 'Removed' : 'Deleted', icon: 'Trash', fg: C.bad, bg: C.badBg, border: C.badBd),
                      if (str(ch['date']).isNotEmpty) Text(fmtD(ch['date']), style: ts(size: 12, color: C.mu)),
                      Text('${ev.length} ${ev.length == 1 ? 'entry' : 'entries'}', style: ts(size: 12, color: C.mu)),
                    ]),
                    if (ch['deleted'] == true)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text('This challan was deleted. Its history is kept.', style: ts(size: 12, color: C.mu)),
                      ),
                  ]),
      ),
      const SizedBox(height: 12),
      if (!busy && err.isEmpty && ev.isEmpty) const Empty(t: 'No activity yet', s: 'Nothing has been recorded for this challan.'),
      for (final d in days.entries)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: AppCard(
            title: fmtD(d.key),
            ic: 'Calendar',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < d.value.length; i++) _entry(d.value[i], last: i == d.value.length - 1, ch: ch),
            ]),
          ),
        ),
    ]);
  }

  Widget _entry(M e, {required bool last, required M ch}) {
    final dta = asMap(e['data']);
    final (label, icon, col) = actionLook(str(e['action']), dta);
    final src = str(e['sourceLabel']);
    final user = str(e['user']);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => openActivityEntry(e, ch),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // the timeline: a round icon and the line down to the next entry
          SizedBox(
            width: 38,
            child: Column(children: [
              Container(
                width: 30,
                height: 30,
                margin: const EdgeInsets.only(top: 6),
                decoration: BoxDecoration(color: col.withValues(alpha: .12), shape: BoxShape.circle, border: Border.all(color: col.withValues(alpha: .45))),
                alignment: Alignment.center,
                child: Ic(icon, size: 15, color: col),
              ),
              if (!last) Expanded(child: Container(width: 2, color: C.bdCard)),
            ]),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 6, 0, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(label, style: ts(w: FontWeight.w700, color: col)),
                  if (src.isNotEmpty && str(e['action']) != 'whatsapp') Tag(src, icon: _srcIcon(str(e['source']))),
                  Text(istTime(e['at']), style: ts(size: 12, color: C.mu)),
                ]),
                if (user.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('by $user${str(e['role']).isNotEmpty ? ' (${roleName(e['role'])})' : ''}', style: ts(size: 12, color: C.tx2)),
                  ),
                if (str(e['summary']).isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 4), child: Text(str(e['summary']), maxLines: 3, overflow: TextOverflow.ellipsis, style: ts(size: 13, height: 1.4))),
                // round 132: the original photo(s) / PDF the challan was made from, right on the entry
                if (originalFiles(asMap(e['data'])).isNotEmpty)
                  Padding(padding: const EdgeInsets.only(top: 6), child: OriginalFiles(challanId: str(ch['id']), files: originalFiles(asMap(e['data'])), compact: true)),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Tap for full details', style: ts(size: 11.5, color: C.info)),
                ),
              ]),
            ),
          ),
          Padding(padding: const EdgeInsets.only(top: 12), child: Ic('ChevronRight', size: 16, color: C.mu)),
        ]),
      ),
    );
  }
}

String _srcIcon(String s) => switch (s) {
      'ai' => 'Wand',
      'pending' || 'sph' => 'MessageCircle',
      'quotation' => 'FileText',
      'approvals' => 'CheckCircle',
      _ => 'User',
    };

/// the full details of one activity entry
Future<void> openActivityEntry(M e, M ch) {
  final (label, _, _) = actionLook(str(e['action']), asMap(e['data']));
  return openModal<void>((ctx) => ActivityEntryView(e: e, ch: ch), title: '$label · ${str(ch['no'])}', wide: true, page: phoneLayout);
}

class ActivityEntryView extends StatelessWidget {
  final M e, ch;
  const ActivityEntryView({super.key, required this.e, required this.ch});

  @override
  Widget build(BuildContext context) {
    final d = asMap(e['data']);
    final (label, icon, col) = actionLook(str(e['action']), d);
    final convo = maps(d['conversation']);
    final reply = (d['reply'] is List ? (d['reply'] as List).map(str).where((s) => s.isNotEmpty).toList() : <String>[]);
    final order = asMap(d['order']);
    final changes = asMap(d['changes']);
    final snap = asMap(d['challan']);
    final ex = asMap(d['extracted']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: col.withValues(alpha: .12), shape: BoxShape.circle),
          alignment: Alignment.center,
          child: Ic(icon, size: 18, color: col),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: ts(size: 16, w: FontWeight.w700, color: col)),
            Text(_when(e['at']), style: ts(size: 12, color: C.mu)),
          ]),
        ),
        if (str(e['sourceLabel']).isNotEmpty) Tag(str(e['sourceLabel']), icon: _srcIcon(str(e['source']))),
      ]),
      const SizedBox(height: 12),
      _kv([
        ['Challan', str(ch['no'])],
        if (str(ch['partyName']).isNotEmpty) ['Party', str(ch['partyName'])],
        ['User', str(e['user']).ifEmpty('—') + (str(e['role']).isNotEmpty ? ' (${roleName(e['role'])})' : '')],
        ['Date & time', _when(e['at'])],
        if (str(d['initiatedBy']).isNotEmpty) ['Started by', str(d['initiatedBy'])],
        if (str(d['okBy']).isNotEmpty) ['Approved by', str(d['okBy'])],
        if (str(d['approvedBy']).isNotEmpty) ['Approved on Approvals page by', str(d['approvedBy'])],
        if (str(d['quotation']).isNotEmpty) ['From quotation', str(d['quotation'])],
      ]),
      if (str(e['summary']).isNotEmpty) ...[
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(8)),
          child: SelectableText(str(e['summary']), style: ts(size: 13, height: 1.45)),
        ),
      ],
      // round 132: the original photo(s) / PDF the AI read to make this challan
      if (originalFiles(d).isNotEmpty) ...[
        const SizedBox(height: 12),
        _sec(originalFiles(d).every((f) => isPdfFile(f)) ? 'Original PDF' : originalFiles(d).every((f) => !isPdfFile(f)) ? 'Original photo${originalFiles(d).length > 1 ? 's' : ''}' : 'Original files', 'Paperclip'),
        OriginalFiles(challanId: str(ch['id']), files: originalFiles(d)),
      ],
      if (d['recorded'] == false)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Taken from the challan itself: it was made before activity tracking started, so no more detail was kept.', style: ts(size: 12, color: C.mu)),
        ),
      // the WhatsApp message
      if (str(e['action']) == 'whatsapp') ...[
        const SizedBox(height: 12),
        _sec('WhatsApp message', 'MessageCircle'),
        _kv([
          ['Status', str(d['status'])],
          ['Number', str(d['mobile'])],
          ['Template', str(d['template'])],
          if (str(d['error']).isNotEmpty) ['Reason', str(d['error'])],
          if (str(d['updatedAt']).isNotEmpty) ['Last update', _when(d['updatedAt'])],
        ]),
      ],
      // the group message that started it (Pending Challan / SPH Orders)
      if (order.isNotEmpty) ...[
        const SizedBox(height: 12),
        _sec('${str(order['group']).ifEmpty('Group')} message', 'MessageCircle'),
        _kv([
          ['Sent by', str(order['from'])],
          if (str(order['sentAt']).isNotEmpty) ['Sent at', _when(order['sentAt'])],
          if (str(order['dispatchedBy']).isNotEmpty) ['Dispatched by', str(order['dispatchedBy'])],
          if (str(order['file']).isNotEmpty) ['File', str(order['file'])],
        ]),
        if (str(order['text']).isNotEmpty) _bubble('user', str(order['text']), who: str(order['from'])),
      ],
      // the AI conversation: the prompt, the AI's answers, the confirmation
      if (convo.isNotEmpty) ...[
        const SizedBox(height: 12),
        _sec('AI conversation', 'Wand'),
        for (final m in convo) _bubble(str(m['role']), str(m['text']), who: str(m['role']) == 'user' ? str(e['user']).ifEmpty('User') : 'AI Assistant'),
      ] else if (reply.isNotEmpty) ...[
        const SizedBox(height: 12),
        _sec('AI response', 'Wand'),
        for (final r in reply) _bubble('ai', r, who: 'AI Assistant'),
      ],
      // what the AI worked out from the message
      if (ex.isNotEmpty) ...[
        const SizedBox(height: 12),
        _sec('Details the AI extracted', 'List'),
        _kv([for (final k in ex.entries) [_pretty(k.key), _val(k.value)]]),
      ],
      // the edit: every value before and after
      if (changes.isNotEmpty) ...[
        const SizedBox(height: 12),
        _sec('What changed', 'Pencil'),
        _changes(changes),
      ],
      // the challan as it was saved / deleted
      if (snap.isNotEmpty) ...[
        const SizedBox(height: 12),
        _sec(str(e['action']) == 'deleted' ? 'Challan when deleted' : 'Challan as created', 'Receipt'),
        _snapshot(snap),
      ],
    ]);
  }

  static String _pretty(String k) {
    const names = {'party': 'Party', 'bill': 'Account', 'date': 'Date', 'items': 'Products', 'driver': 'Driver', 'vehicle': 'Vehicle', 'nar': 'Narration', 'dlv': 'Delivery charge', 'disc': 'Discount', 'project': 'Project / site', 'inc': 'Rates include GST', 'status': 'Status'};
    return names[k] ?? k.replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}').replaceFirstMapped(RegExp(r'^.'), (m) => m[0]!.toUpperCase());
  }

  static String _val(dynamic v) {
    if (v is List) {
      return v.map((x) {
        if (x is Map) {
          final m = Map<String, dynamic>.from(x);
          final name = str(m['product'] ?? m['name'] ?? m['item']);
          final rest = [
            if (str(m['qty']).isNotEmpty) 'qty ${m['qty']}${str(m['unit']).isNotEmpty ? ' ${m['unit']}' : ''}',
            if (str(m['rate']).isNotEmpty) 'rate ${m['rate']}',
            if (str(m['gst']).isNotEmpty) 'GST ${m['gst']}%',
          ];
          return name.isNotEmpty ? '• $name${rest.isEmpty ? '' : ' – ${rest.join(', ')}'}' : '• ${jsonEncode(m)}';
        }
        return '• ${str(x)}';
      }).join('\n');
    }
    if (v is Map) return const JsonEncoder.withIndent('  ').convert(v);
    if (v is bool) return v ? 'Yes' : 'No';
    return str(v);
  }

  Widget _sec(String t, String ic) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [Ic(ic, size: 15, color: C.tx2), const SizedBox(width: 6), Text(t, style: ts(w: FontWeight.w700))]),
      );

  Widget _kv(List<List<String>> rows) => Container(
        decoration: BoxDecoration(border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(8)),
        child: Column(children: [
          for (var i = 0; i < rows.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: C.bdCard))),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 150, child: Text(rows[i][0], style: ts(size: 12.5, color: C.mu))),
                Expanded(child: SelectableText(rows[i][1].ifEmpty('—'), style: ts(size: 13, w: FontWeight.w600))),
              ]),
            ),
        ]),
      );

  Widget _bubble(String role, String text, {String who = ''}) {
    final me = role == 'user';
    return Align(
      alignment: me ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(11, 8, 11, 9),
          decoration: BoxDecoration(
            color: me ? C.infoBg : C.bg,
            border: Border.all(color: me ? C.infoBd : C.bdCard),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (who.isNotEmpty) Text(who, style: ts(size: 11, w: FontWeight.w700, color: me ? C.info : C.tx2)),
            SelectableText(text, style: ts(size: 13, height: 1.45)),
          ]),
        ),
      ),
    );
  }

  Widget _changes(M c) {
    final fields = maps(c['fields']);
    final items = asMap(c['items']);
    final added = maps(items['added']), removed = maps(items['removed']), changed = maps(items['changed']);
    Widget before(String s) => Text(s, style: ts(size: 13, color: C.bad).copyWith(decoration: TextDecoration.lineThrough));
    Widget after(String s) => Text(s, style: ts(size: 13, w: FontWeight.w700, color: C.ok));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (fields.isNotEmpty)
        Tbl(
          h: const ['Field', 'Before', 'After'],
          rows: [for (final f in fields) [Text(str(f['label']), style: ts(w: FontWeight.w600)), before(str(f['before'])), after(str(f['after']))]],
        ),
      if (changed.isNotEmpty) ...[
        const SizedBox(height: 8),
        Tbl(
          h: const ['Product', 'Change', 'Before', 'After'],
          rows: [
            for (final i in changed)
              for (final w in maps(i['what'])) [Text(str(i['product']), style: ts(w: FontWeight.w600)), str(w['label']), before(str(w['before'])), after(str(w['after']))]
          ],
        ),
      ],
      if (added.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('Products added', style: ts(size: 12.5, w: FontWeight.w700, color: C.ok)),
        for (final i in added) Text('+ ${str(i['product'])} × ${numStr(i['qty'])} @ ${money(i['rate'])}${n0(i['gst']) > 0 ? ' · GST ${numStr(i['gst'])}%' : ''}', style: ts(size: 13, color: C.ok)),
      ],
      if (removed.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('Products removed', style: ts(size: 12.5, w: FontWeight.w700, color: C.bad)),
        for (final i in removed) Text('− ${str(i['product'])} × ${numStr(i['qty'])} @ ${money(i['rate'])}', style: ts(size: 13, color: C.bad)),
      ],
      if (fields.isEmpty && added.isEmpty && removed.isEmpty && changed.isEmpty) Text('No values changed.', style: ts(size: 12, color: C.mu)),
    ]);
  }

  Widget _snapshot(M s) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _kv([
          ['Date', fmtD(s['date'])],
          ['Party', str(s['partyName'])],
          ['Account', str(s['bill']) == 'GST' ? 'GST (Tax challan)' : 'STP (Cash)'],
          ['Status', str(s['status'])],
          if (str(s['driver']).isNotEmpty) ['Driver', str(s['driver'])],
          if (str(s['vehicle']).isNotEmpty) ['Vehicle', str(s['vehicle'])],
          if (str(s['project']).isNotEmpty) ['Project / site', str(s['project'])],
          if (n0(s['dlv']) > 0) ['Delivery charge', money(s['dlv'])],
          if (n0(s['disc']) > 0) ['Discount', money(s['disc'])],
          if (str(s['nar']).isNotEmpty) ['Narration', str(s['nar'])],
          ['Total', money(s['total'])],
        ]),
        const SizedBox(height: 8),
        Tbl(
          h: const ['#', 'Product', 'Qty', 'Rate', 'GST %'],
          numCols: const {2, 3, 4},
          rows: [
            for (final i in maps(s['items'])) ['${i['line'] ?? ''}', str(i['product']), numStr(i['qty']) + (str(i['uu']).isNotEmpty ? ' (${numStr(i['uq'])} ${i['uu']})' : ''), money(i['rate']), '${numStr(i['gst'])}%']
          ],
        ),
      ]);
}

// ─────────────────────────── Administration › WhatsApp Activity ───────────────────────────

class WaActivityPage extends StatefulWidget {
  final PageArgs a;
  const WaActivityPage(this.a, {super.key});
  @override
  State<WaActivityPage> createState() => _WaActivityPageState();
}

class _WaActivityPageState extends State<WaActivityPage> with Refetch {
  String type = '', status = '', from = '', to = '', q = '';
  int page = 1;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1};
  bool busy = true;
  String _fk = '';

  Color _stCol(String s) => s == 'Failed' ? C.bad : s == 'Pending' ? C.warn : C.ok;
  String _typeIc(String k) => k == 'birthday' ? 'Cake' : k == 'anniversary' ? 'Heart' : k == 'statement' || k == 'weekly' ? 'FileText' : 'Receipt'; // round 133: statements

  @override
  Widget build(BuildContext context) {
    final fk = jsonOf([type, status, from, to, q]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
      data = {...data, 'page': 1, 'pages': 1};
    }
    page = keepPage(page);
    final key = jsonOf([page, fk]);
    want('wa', key, () async {
      setS(() => busy = true);
      try {
        final k = await pageKeeping(data, page, 25, (p, s) => Api.waActivity({'page': p, 'pageSize': s, 'type': type, 'status': status, 'from': from, 'to': to, 'search': q})); // round 178
        if (still('wa', key)) setS(() => data = k.into(data));
      } finally {
        setS(() => busy = false);
      }
    });
    final rows = maps(data['rows']);
    final sum = asMap(data['summary']);
    final phone = phoneLayout;
    // round 132: no second "WhatsApp Activity" heading or description inside the page (the page header has the title);
    // Sent · Failed · Pending in ONE row, each a button that filters the list (tap again for all)
    Widget count(String label, String st, num n, Color fg, String ic) {
      final on = status == st;
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => status = on ? '' : st),
          child: Container(
            padding: EdgeInsets.symmetric(vertical: phone ? 8 : 10, horizontal: phone ? 6 : 12),
            decoration: BoxDecoration(
              color: on ? fg.withValues(alpha: .12) : C.card,
              border: Border.all(color: on ? fg : C.bdCard, width: on ? 1.4 : 1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
                Ic(ic, size: 14, color: fg),
                const SizedBox(width: 5),
                Text('${n.toInt()}', style: ts(size: phone ? 17 : 19, w: FontWeight.w700, color: fg)),
              ]),
              const SizedBox(height: 2),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: ts(size: phone ? 11.5 : 12.5, color: C.tx2, w: FontWeight.w500)),
            ]),
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            count('Messages Sent', 'Sent', n0(sum['sent']), C.ok, 'CheckCircle'),
            const SizedBox(width: 8),
            count('Failed', 'Failed', n0(sum['failed']), n0(sum['failed']) > 0 ? C.bad : C.tx2, 'XCircle'),
            const SizedBox(width: 8),
            count('Pending', 'Pending', n0(sum['pending']), n0(sum['pending']) > 0 ? C.warn : C.tx2, 'Hourglass'),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            HScroll(thin: true, child: Seg(key: const ValueKey('waType'), v: type, c: (v) => setState(() => type = v), o: const [
              ['', 'All types'],
              ['challan', 'Challan Approved'],
              ['birthday', 'Birthday'],
              ['anniversary', 'Anniversary'],
              ['statement', 'Statement'], // round 133: Share Statement
              ['weekly', 'Weekly Statement'], // round 133: every Monday (round 169: 10:00 AM)
            ])),
            if (status.isNotEmpty) Btn('Show all ($status ×)', sm: true, onTap: () => setState(() => status = '')),
            Row(mainAxisSize: MainAxisSize.min, children: [
              DateBox(width: 140, v: from, clearable: true, c: (v) => setState(() => from = v)),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text('to', style: ts(color: C.mu))),
              DateBox(width: 140, v: to, clearable: true, c: (v) => setState(() => to = v)),
            ]),
            SizedBox(width: phone ? double.infinity : 260, child: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search party, number, challan')),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      AppCard(
        title: 'Messages',
        ic: 'List',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (phone)
            busy && rows.isEmpty
                ? const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
                : rows.isEmpty
                    ? const Empty(t: 'No WhatsApp messages', s: 'Nothing was sent for this filter.')
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final r in rows) _card(r)])
          else
            Tbl(
              loading: busy,
              empty: 'No WhatsApp messages for this filter',
              h: const ['Date & time', 'Type', 'Party', 'Number', 'Challan', 'Status', 'Sent by / activity'],
              onRow: (i) => _open(rows[i]),
              rows: [
                for (final r in rows)
                  [
                    Text.rich(TextSpan(children: [
                      TextSpan(text: fmtD(istYmd(r['at'])), style: ts(w: FontWeight.w600)),
                      TextSpan(text: '  ${istTime(r['at'])}', style: ts(size: 12, color: C.mu)),
                    ])),
                    Row(mainAxisSize: MainAxisSize.min, children: [Ic(_typeIc(str(r['kind'])), size: 14, color: C.tx2), const SizedBox(width: 5), Text(str(r['type']))]),
                    str(r['party']).ifEmpty('—'),
                    str(r['mobile']).ifEmpty('—'),
                    str(r['challanNo']).isEmpty ? '—' : Text(str(r['challanNo']), style: ts(w: FontWeight.w600, color: C.info)),
                    Tooltip(message: str(r['error']), child: Tag(str(r['status']), fg: _stCol(str(r['status'])))),
                    ConstrainedBox(constraints: const BoxConstraints(maxWidth: 260), child: Text([str(r['user']), str(r['activity'])].where((s) => s.isNotEmpty).join(' · ').ifEmpty('—'), style: ts(size: 12.5, color: C.tx2))),
                  ]
              ],
            ),
          Pager(page: n0(data['page']).toInt().clamp(1, 1 << 30), pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p)),
        ]),
      ),
    ]);
  }

  void _open(M r) {
    if (str(r['challanId']).isNotEmpty) {
      openChallanActivity({'id': r['challanId'], 'no': r['challanNo']});
    } else {
      openModal<void>(
        (ctx) => ActivityEntryView(
          e: {'action': 'whatsapp', 'at': r['at'], 'user': r['user'], 'summary': '${r['type']} to ${str(r['party']).ifEmpty('the party')}${str(r['activity']).isNotEmpty && str(r['ledger']).isNotEmpty ? ' · ${r['activity']}' : ''}', 'data': {'status': r['status'], 'mobile': r['mobile'], 'template': r['template'], 'error': r['error'], if (str(r['due']).isNotEmpty) 'outstanding': r['due']}},
          ch: {'no': str(r['type']), 'partyName': r['party']},
        ),
        title: str(r['type']),
        wide: true,
      );
    }
  }

  Widget _card(M r) {
    final st = str(r['status']);
    return InkWell(
      onTap: () => _open(r),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(color: C.card, border: Border.all(color: st == 'Failed' ? C.bad.withValues(alpha: .4) : C.bdCard), borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Ic(_typeIc(str(r['kind'])), size: 15, color: C.tx2),
            const SizedBox(width: 6),
            Expanded(child: Text(str(r['type']), style: ts(w: FontWeight.w700))),
            Tag(st, fg: _stCol(st)),
          ]),
          const SizedBox(height: 6),
          Text(str(r['party']).ifEmpty('—'), style: ts(w: FontWeight.w600)),
          Text([str(r['mobile']), if (str(r['challanNo']).isNotEmpty) 'Challan ${r['challanNo']}'].where((s) => s.isNotEmpty).join(' · '), style: ts(size: 12.5, color: C.tx2)),
          if (str(r['ledger']).isNotEmpty) Text(str(r['activity']), style: ts(size: 12.5, color: C.tx2)), // round 133: statement, period, outstanding
          Text('${_when(r['at'])}${str(r['user']).isNotEmpty ? ' · ${r['user']}' : ''}', style: ts(size: 12, color: C.mu)),
          if (str(r['error']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(str(r['error']), style: ts(size: 12, color: C.bad))),
        ]),
      ),
    );
  }
}

// ─────────────────────────── round 132: the original photo / PDF of a challan ───────────────────────────

/// the files a history entry names: the AI Assistant's (kept in Wasabi ai-scans/, by key) and the Pending Challan /
/// SPH Orders message's (kept in Wasabi orders/, by message id)
List<M> originalFiles(M d) => [
      for (final f in maps(d['files']))
        if (str(f['key']).isNotEmpty) {'ref': str(f['key']), 'name': str(f['name']).ifEmpty('File'), 'mime': str(f['mime'])},
      for (final f in maps(asMap(d['order'])['files']))
        if (str(f['id']).isNotEmpty) {'ref': 'order:${str(f['id'])}', 'name': str(f['name']).ifEmpty('File'), 'mime': str(f['mime'])},
    ];

bool isPdfFile(M f) => str(f['mime']).toLowerCase().contains('pdf') || str(f['name']).toLowerCase().endsWith('.pdf');

final Map<String, Uint8List> _origCache = {};
Future<Uint8List> originalFileBytes(String challanId, String ref) async {
  final k = '$challanId|$ref';
  final c = _origCache[k];
  if (c != null) return c;
  final r = await http
      .get(Uri.parse('${Api.base}/challans/${Uri.encodeComponent(challanId)}/activity/file?ref=${Uri.encodeQueryComponent(ref)}'), headers: {if (Api.getToken() != null) 'Authorization': 'Bearer ${Api.getToken()}'})
      .timeout(const Duration(seconds: 60));
  if (r.statusCode != 200) {
    var msg = 'The file could not be loaded (${r.statusCode})';
    try {
      final j = jsonDecode(r.body);
      if (j is Map && str(j['message']).isNotEmpty) msg = str(j['message']);
    } catch (_) {}
    throw ApiError(msg, status: r.statusCode);
  }
  if (_origCache.length > 20) _origCache.remove(_origCache.keys.first);
  return _origCache[k] = r.bodyBytes;
}

Future<void> openOriginalFile(BuildContext context, String challanId, M f) async {
  try {
    final b = await originalFileBytes(challanId, str(f['ref']));
    if (!context.mounted) return;
    if (isPdfFile(f) || (b.length > 4 && String.fromCharCodes(b.sublist(0, 4)) == '%PDF')) {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          appBar: AppBar(title: Text(str(f['name']).ifEmpty('PDF'), style: ts(size: 16, w: FontWeight.w600))),
          body: PdfPreview(
            build: (_) async => b,
            canChangePageFormat: false,
            canChangeOrientation: false,
            canDebug: false,
            pdfFileName: str(f['name']).replaceAll(RegExp(r'[^A-Za-z0-9._ -]+'), '-').ifEmpty('original.pdf'),
          ),
        ),
      ));
      return;
    }
    await showImagePreview(context, bytes: b, title: str(f['name']));
  } catch (e) {
    notify(e is ApiError ? e.message : 'Could not open the file: $e');
  }
}

class OriginalFiles extends StatelessWidget {
  final String challanId;
  final List<M> files;
  final bool compact;
  const OriginalFiles({super.key, required this.challanId, required this.files, this.compact = false});
  @override
  Widget build(BuildContext context) => Wrap(spacing: 8, runSpacing: 6, children: [
        for (var i = 0; i < files.length; i++)
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => openOriginalFile(context, challanId, files[i]),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: compact ? 8 : 10, vertical: compact ? 4 : 7),
              decoration: BoxDecoration(color: C.info.withValues(alpha: .08), border: Border.all(color: C.info.withValues(alpha: .35)), borderRadius: BorderRadius.circular(8)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Ic(isPdfFile(files[i]) ? 'FileText' : 'Image', size: compact ? 13 : 15, color: C.info),
                const SizedBox(width: 6),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: compact ? 170 : 240),
                  child: Text(
                    isPdfFile(files[i]) ? 'Open PDF${files.length > 1 ? ' ${i + 1}' : ''}' : 'View photo${files.length > 1 ? ' ${i + 1}' : ''}',
                    overflow: TextOverflow.ellipsis,
                    style: ts(size: compact ? 12 : 13, w: FontWeight.w600, color: C.info),
                  ),
                ),
              ]),
            ),
          ),
      ]);
}
