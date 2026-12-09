// Port of ActivityPage / ActivityLog (dash.jsx): who did what, newest first, paged from /api/logs.
import 'package:flutter/material.dart';
import 'dart:convert';
import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';

class ActivityPage extends StatefulWidget {
  final PageArgs a;
  const ActivityPage(this.a, {super.key});
  @override
  State<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends State<ActivityPage> {
  late M fl = widget.a.nav?['back'] != null
      ? {'from': str(widget.a.nav?['from']), 'to': str(widget.a.nav?['to'])}
      : {'from': range('month')[0], 'to': range('month')[1]};
  String tab = ''; // round 109: '' = Activity log · gst / whatsapp = the third-party API logs (Admin)
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (isAdmin(ctl.me))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Seg(v: tab, c: (v) => setState(() => tab = v), o: const [
                ['', 'Activity log', 'Activity'],
                ['gst', 'GST API log', 'FileText'],
                ['whatsapp', 'WhatsApp API log', 'Send'],
              ]),
            ),
          ),
        if (tab.isEmpty) ...[
          FilterBar(v: fl, c: (v) => setState(() => fl = v)),
          ActivityLog(from: str(fl['from']), to: str(fl['to'])),
        ] else
          ApiLogView(key: ValueKey(tab), api: tab),
      ]);
}

/// round 109: the GST / MSG91 WhatsApp API log – every request (endpoint and details), the answer (status, time, the
/// provider's message) and every failure, newest first. Written by the server with no keys and masked mobiles.
class ApiLogView extends StatefulWidget {
  final String api;
  const ApiLogView({super.key, required this.api});
  @override
  State<ApiLogView> createState() => _ApiLogViewState();
}

class _ApiLogViewState extends State<ApiLogView> {
  List<M> rows = [];
  bool busy = true;
  String err = '', only = '';
  final Set<int> open = {};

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
      final r = await Api.apiLogs(widget.api);
      final d = asMap(r is Map && r['data'] is Map ? r['data'] : r);
      if (mounted) setState(() => rows = maps(d['rows']));
    } catch (e) {
      if (mounted) setState(() => err = e is ApiError ? e.message : 'Could not load the log');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  static String _label(M l) {
    final ev = str(l['event']);
    if (ev == 'request') return 'Request';
    if (ev == 'cache') return 'From cache';
    if (ev == 'webhook') return 'Delivery report';
    if (ev == 'error') return 'Failed';
    return l['ok'] == false ? 'Unsuccessful' : 'Success';
  }

  @override
  Widget build(BuildContext context) {
    final gst = widget.api == 'gst';
    final shown = rows.where((l) => only.isEmpty || (only == 'bad' ? (l['ok'] == false || l['event'] == 'error') : l['event'] != 'request' && l['ok'] != false && l['event'] != 'error')).toList();
    return AppCard(
      title: gst ? 'GST API log' : 'WhatsApp (MSG91) API log',
      ic: gst ? 'FileText' : 'Send',
      action: Row(mainAxisSize: MainAxisSize.min, children: [
        Seg(v: only, c: (v) => setState(() => only = v), o: const [
          ['', 'All'],
          ['ok', 'Successful'],
          ['bad', 'Failed'],
        ]),
        const SizedBox(width: 8),
        Btn('Refresh', icon: 'RotateCcw', onTap: busy ? null : _load),
      ]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            gst
                ? 'Each GST number lookup: the request to the GST service, its answer (status, time, message) or the failure. "From cache" = the same GSTIN within 5 minutes, no call made.'
                : 'Each WhatsApp: the request to MSG91 (template and values), MSG91\'s answer and request id, and MSG91\'s delivery reports (sent / delivered / read / failed with the reason). "Success" here means MSG91 accepted the request; "Delivery report · delivered" means the customer got it.',
            style: ts(size: Z.fsXs, color: C.mu),
          ),
        ),
        if (err.isNotEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(err, style: ts(color: C.bad))),
        if (busy && rows.isEmpty)
          const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
        else if (shown.isEmpty && err.isEmpty)
          Padding(padding: const EdgeInsets.all(20), child: Text('Nothing logged yet', textAlign: TextAlign.center, style: ts(color: C.mu)))
        else
          for (var i = 0; i < shown.length; i++) _row(shown[i], i),
      ]),
    );
  }

  Widget _row(M l, int i) {
    final bad = l['ok'] == false || l['event'] == 'error';
    final req = l['event'] == 'request';
    final color = req ? C.tx2 : (bad ? C.bad : C.ok);
    final head = [
      if (str(l['method']).isNotEmpty) str(l['method']),
      if (str(l['url']).isNotEmpty) str(l['url']),
    ].join(' ');
    final facts = [
      if (str(l['gstin']).isNotEmpty) 'GSTIN ${l['gstin']}',
      if (str(l['challanNo']).isNotEmpty) 'Challan ${l['challanNo']}',
      if (l['status'] != null && str(l['status']).isNotEmpty) 'Status ${l['status']}',
      if (l['ms'] != null) '${l['ms']} ms',
      if (str(l['requestId']).isNotEmpty) 'Request id ${l['requestId']}',
      if (str(l['id']).isNotEmpty) 'Call #${l['id']}',
    ].join(' · ');
    final detail = <String, dynamic>{
      if (l['request'] != null) 'request': l['request'],
      if (l['response'] != null) 'response': l['response'],
    };
    final isOpen = open.contains(i);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(color: C.card, border: Border.all(color: bad ? C.bad.withValues(alpha: .35) : C.bdCard), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Tag(_label(l), fg: color),
          const SizedBox(width: 8),
          Text(fmtD(istYmd(l['at'])), style: ts(size: 12, w: FontWeight.w600, color: C.tx2)),
          Text('  ${istTime(l['at'])}', style: ts(size: 12, color: C.mu)),
          const Spacer(),
          if (detail.isNotEmpty) Btn(isOpen ? 'Hide details' : 'Details', onTap: () => setState(() => isOpen ? open.remove(i) : open.add(i))),
        ]),
        if (head.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: SelectableText(head, style: ts(size: 12, w: FontWeight.w600))),
        if (facts.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(facts, style: ts(size: 12, color: C.tx2))),
        if (str(l['error']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: SelectableText('Error: ${l['error']}', style: ts(size: 12, color: C.bad))),
        if (str(l['note']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(str(l['note']), style: ts(size: 12, color: C.mu))),
        if (isOpen)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(8)),
            child: SelectableText(const JsonEncoder.withIndent('  ').convert(detail), style: ts(size: 11.5).copyWith(fontFamily: 'monospace')),
          ),
      ]),
    );
  }
}

class ActivityLog extends StatefulWidget {
  final String from, to;
  const ActivityLog({super.key, required this.from, required this.to});
  @override
  State<ActivityLog> createState() => _ActivityLogState();
}

class _ActivityLogState extends State<ActivityLog> with Refetch {
  String u = '', q = '';
  int page = 1;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1};
  bool busy = true /* skeleton until the first load */;
  String _fk = '';

  // round 41: date and time in IST (before: the date was the UTC date and the time the device's own time zone)
  String _time(dynamic at) => istTime(at);

  @override
  Widget build(BuildContext context) {
    final fk = jsonOf([u, q, widget.from, widget.to]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
      // round 44: the old list's page count goes too – the phone's "load more" must not ask for page 2 of the new
      // tab before its page 1 has come (that answer was then dropped and the list stayed empty)
      data = {...data, 'page': 1, 'pages': 1};
    }
    page = keepPage(page);
    final key = jsonOf([page, fk]);
    want('logs', key, () async {
      setS(() => busy = true);
      try {
        final d = await Api.api('/logs', params: {'page': page, 'pageSize': 10, 'user': u, 'search': q, 'from': widget.from, 'to': widget.to});
        if (still('logs', key)) setS(() => data = more(data, listOf(d)));
      } finally {
        setS(() => busy = false);
      }
    });
    final rows = maps(data['rows']);
    return AppCard(
      title: 'Activity log',
      ic: 'Activity',
      action: Seg(v: u, c: (v) => setState(() => u = v), o: const [
        ['', 'Everyone'],
        ['admin', 'Administrator'],
        ['manager', 'Manager']
      ]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(padding: const EdgeInsets.only(bottom: 10), child: Align(alignment: Alignment.centerLeft, child: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search activity', maxWidth: 280))),
        // round 6 (phone): one tidy card per entry – user with the role on the right, date and time, then the activity in normal size
        if (phoneLayout)
          busy && rows.isEmpty
              ? Column(children: [for (var i = 0; i < 5; i++) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Row(children: [Skel(28, h: 28), SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Skel(140), Skel(220)]))]))])
              : rows.isEmpty
                  ? Padding(padding: const EdgeInsets.all(20), child: Text('No activity recorded', textAlign: TextAlign.center, style: ts(color: C.mu)))
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      for (final l in rows)
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                          decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Row(children: [
                              Expanded(child: Who(str(l['by']))),
                              const SizedBox(width: 8),
                              Tag(roleName(l['role'])),
                            ]),
                            const SizedBox(height: 6),
                            Row(children: [
                              Ic('Clock', size: 12, color: C.mu),
                              const SizedBox(width: 5),
                              Text(fmtD(istYmd(l['at'])), style: ts(size: 12, w: FontWeight.w600, color: C.tx2)),
                              Text('  ${_time(l['at'])}', style: ts(size: 12, color: C.mu)),
                            ]),
                            Container(height: 1, color: C.bdCard, margin: const EdgeInsets.symmetric(vertical: 8)),
                            Text(str(l['msg']), style: ts(size: 13, height: 1.45)),
                          ]),
                        ),
                    ])
        else
        Tbl(
          loading: busy,
          empty: 'No activity recorded',
          h: const ['Date & time', 'User', 'Role', 'Activity'],
          rows: [
            for (final l in rows)
              [
                Text.rich(TextSpan(children: [
                  TextSpan(text: fmtD(istYmd(l['at'])), style: ts(w: FontWeight.w600)),
                  TextSpan(text: '  ${_time(l['at'])}', style: ts(size: 12, color: C.mu)),
                ])),
                Who(str(l['by'])),
                Tag(roleName(l['role'])),
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: Text(str(l['msg']), style: ts(height: 1.5))),
              ]
          ],
        ),
        Pager(page: n0(data['page']).toInt().clamp(1, 1 << 30), pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p)),
      ]),
    );
  }
}
