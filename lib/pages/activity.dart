// Port of ActivityPage / ActivityLog (dash.jsx): who did what, newest first, paged from /api/logs.
import 'package:flutter/material.dart';
import 'dart:convert';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'activity_view.dart';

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
  // round 125: only the Activity log – the App / GST / WhatsApp API log tabs were taken away (the server still keeps
  // its API log files for support)
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FilterBar(v: fl, c: (v) => setState(() => fl = v)),
        ActivityLog(from: str(fl['from']), to: str(fl['to'])),
      ]);
}

/// round 114: every API call of the apps, last 12 hours – which address, when the request was sent and the answer came,
/// what was sent (no secrets, no files), how long it took, Success / Failed / Timeout and the error. The answer itself
/// is not kept (only its time). "All devices" is the server's log; "This device" is this app's own calls, with the
/// network time included (what the user waited) and the calls that never reached the server.
class AppApiLogView extends StatefulWidget {
  const AppApiLogView({super.key});
  @override
  State<AppApiLogView> createState() => _AppApiLogViewState();
}

class _AppApiLogViewState extends State<AppApiLogView> {
  String src = 'server', only = '', q = '';
  bool busy = true;
  String err = '';
  List<M> rows = [];
  M sum = {};
  int total = 0, slowMs = 3000;
  final Set<String> open = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (src == 'device') {
      setState(() {
        busy = false;
        err = '';
      });
      return;
    }
    setState(() {
      busy = true;
      err = '';
    });
    try {
      final got = await Future.wait([Api.appLogs(only: only, q: q), Api.appLogSummary()]);
      final d = asMap(got[0]);
      if (mounted) {
        setState(() {
          rows = maps(d['rows']);
          total = n0(d['total']).toInt();
          if (n0(d['slowMs']) > 0) slowMs = n0(d['slowMs']).toInt();
          sum = asMap(got[1]);
        });
      }
    } catch (e) {
      if (mounted) setState(() => err = e is ApiError ? e.message : 'Could not load the API log');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// this device's calls, filtered like the server's (newest first)
  List<M> get _deviceRows {
    final s = q.trim().toLowerCase();
    return [
      for (final r in Api.callLog.reversed)
        if ((only.isEmpty || (only == 'failed' ? r['status'] == 'Failed' : only == 'timeout' ? r['status'] == 'Timeout' : n0(r['ms']) >= slowMs)) && (s.isEmpty || str(r['endpoint']).toLowerCase().contains(s))) r,
    ];
  }

  /// the summary of this device's calls, in the shape the server gives
  M get _deviceSum {
    final m = <String, M>{};
    for (final r in Api.callLog) {
      final k = '${r['method']} ${str(r['endpoint']).split('?').first.replaceAll(RegExp(r'/[0-9a-fA-F-]{20,}'), '/:id')}';
      final x = m.putIfAbsent(k, () => {'route': k, 'calls': 0, 'total': 0, 'maxMs': 0, 'failed': 0, 'timeout': 0});
      x['calls'] = n0(x['calls']) + 1;
      x['total'] = n0(x['total']) + n0(r['ms']);
      if (n0(r['ms']) > n0(x['maxMs'])) x['maxMs'] = n0(r['ms']);
      if (r['status'] == 'Failed') x['failed'] = n0(x['failed']) + 1;
      if (r['status'] == 'Timeout') x['timeout'] = n0(x['timeout']) + 1;
    }
    final routes = [for (final x in m.values) {...x, 'avgMs': (n0(x['total']) / n0(x['calls'])).round()}]..sort((a, b) => n0(b['avgMs']).compareTo(n0(a['avgMs'])));
    final all = Api.callLog;
    return {
      'calls': all.length,
      'failed': all.where((r) => r['status'] == 'Failed').length,
      'timeout': all.where((r) => r['status'] == 'Timeout').length,
      'avgMs': all.isEmpty ? 0 : (all.fold<num>(0, (t, r) => t + n0(r['ms'])) / all.length).round(),
      'routes': routes,
    };
  }

  static String _hms(dynamic at) {
    final d = istOf(at);
    if (d == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${fmtD(ymd(d))} ${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  }

  static String _ms(dynamic v) {
    final n = n0(v);
    return n >= 1000 ? '${(n / 1000).toStringAsFixed(n >= 10000 ? 0 : 1)} s' : '${n.toInt()} ms';
  }

  Color _col(String st) => st == 'Success' ? C.ok : st == 'Timeout' ? C.warn : C.bad;

  @override
  Widget build(BuildContext context) {
    final device = src == 'device';
    final list = device ? _deviceRows : rows;
    final sm = device ? _deviceSum : sum;
    final routes = maps(sm['routes']);
    final phone = isPhone(context);
    final filters = Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
      Seg(
        key: const ValueKey('alSrc'),
        v: src,
        c: (v) {
          setState(() => src = v);
          _load();
        },
        o: const [
          ['server', 'All devices'],
          ['device', 'This device'],
        ],
      ),
      Seg(
        key: const ValueKey('alOnly'),
        v: only,
        c: (v) {
          setState(() => only = v);
          _load();
        },
        o: [
          const ['', 'All'],
          ['slow', 'Slow (${_ms(slowMs)}+)'],
          const ['failed', 'Failed'],
          const ['timeout', 'Timeout'],
        ],
      ),
      SizedBox(
        width: phone ? double.infinity : 240,
        child: SearchIn(
          v: q,
          ph: 'Search API (e.g. /challans)',
          c: (v) {
            setState(() => q = v);
            _load();
          },
        ),
      ),
      Btn('Refresh', icon: 'RotateCcw', onTap: busy ? null : _load),
    ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppCard(
        title: 'API calls – last 12 hours',
        ic: 'Zap',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(
            device
                ? 'The calls this app made, timed from the moment it asked until the answer arrived (network included). Calls that never reached the server (no internet, timeout) are here too.'
                : 'Every API call of the desktop and phone apps, timed on the server. The answer itself is not saved, only how long it took. Keys, passwords, tokens and files are never logged. Older than 12 hours is deleted automatically.',
            style: ts(size: Z.fsXs, color: C.mu),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 8, children: [
            Tag('${n0(sm['calls']).toInt()} calls', fg: C.tx2),
            Tag('Average ${_ms(sm['avgMs'])}', fg: C.tx2),
            Tag('${n0(sm['failed']).toInt()} failed', fg: n0(sm['failed']) > 0 ? C.bad : C.tx2),
            Tag('${n0(sm['timeout']).toInt()} timeout', fg: n0(sm['timeout']) > 0 ? C.warn : C.tx2),
          ]),
          const SizedBox(height: 10),
          Tbl(
            key: const ValueKey('alSummary'),
            loading: busy && sm.isEmpty,
            empty: 'No API calls in the last 12 hours',
            h: const ['API (slowest first)', 'Calls', 'Average', 'Slowest', 'Failed', 'Timeout'],
            numCols: const {1, 2, 3, 4, 5},
            onRow: (i) {
              setState(() => q = str(routes[i]['route']).split(' ').skip(1).join(' ').split('/:').first);
              _load();
            },
            rows: [
              for (final r in routes.take(40))
                [
                  str(r['route']),
                  '${n0(r['calls']).toInt()}',
                  Text(_ms(r['avgMs']), style: ts(w: FontWeight.w700, color: n0(r['avgMs']) >= slowMs ? C.bad : C.tx)),
                  _ms(r['maxMs']),
                  Text('${n0(r['failed']).toInt()}', style: ts(color: n0(r['failed']) > 0 ? C.bad : C.mu)),
                  Text('${n0(r['timeout']).toInt()}', style: ts(color: n0(r['timeout']) > 0 ? C.warn : C.mu)),
                ],
            ],
          ),
        ]),
      ),
      const SizedBox(height: 12),
      AppCard(
        title: device ? 'This device – calls' : 'All calls',
        ic: 'List',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          filters,
          const SizedBox(height: 10),
          if (err.isNotEmpty) Padding(padding: const EdgeInsets.all(12), child: Text(err, style: ts(color: C.bad))),
          if (busy && list.isEmpty)
            const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
          else if (list.isEmpty && err.isEmpty)
            Padding(padding: const EdgeInsets.all(20), child: Text('Nothing logged for this filter', textAlign: TextAlign.center, style: ts(color: C.mu)))
          else ...[
            if (!device && total > list.length) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('Showing the newest ${list.length} of $total', style: ts(size: 12, color: C.mu))),
            GrowList(key: ValueKey('al-$src-$only-$q-${list.length}'), count: list.length, item: (_, i) => _row(list[i])),
          ],
        ]),
      ),
    ]);
  }

  Widget _row(M l) {
    final st = str(l['status']).ifEmpty('Success');
    final id = '${l['id'] ?? ''}${l['at']}${l['endpoint']}';
    final isOpen = open.contains(id);
    final facts = [
      'Request ${_hms(l['at'])}',
      'Response ${_hms(l['endAt'])}',
      if (l['http'] != null) 'HTTP ${l['http']}',
      if (str(l['user']).isNotEmpty) str(l['user']),
      if (str(l['app']).isNotEmpty) str(l['app']),
    ].join(' · ');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(color: C.card, border: Border.all(color: st == 'Success' ? C.bdCard : _col(st).withValues(alpha: .4)), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Tag(st, fg: _col(st)),
          const SizedBox(width: 8),
          Expanded(child: SelectableText('${l['method']} ${l['endpoint']}', maxLines: 2, style: ts(size: 12, w: FontWeight.w600))),
          const SizedBox(width: 8),
          Text(_ms(l['ms']), style: ts(size: 12.5, w: FontWeight.w700, color: n0(l['ms']) >= slowMs ? C.bad : C.tx2)),
        ]),
        Padding(padding: const EdgeInsets.only(top: 4), child: Text(facts, style: ts(size: 11.5, color: C.mu))),
        if (str(l['query']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text('Query: ${l['query']}', style: ts(size: 11.5, color: C.mu))),
        if (str(l['error']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: SelectableText('Error: ${l['error']}', style: ts(size: 12, color: C.bad))),
        if (l['request'] != null) ...[
          Align(alignment: Alignment.centerLeft, child: LinkBtn(isOpen ? 'Hide request data' : 'Request data', onTap: () => setState(() => isOpen ? open.remove(id) : open.add(id)))),
          if (isOpen)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(8)),
              child: SelectableText(const JsonEncoder.withIndent('  ').convert(l['request']), style: ts(size: 11.5).copyWith(fontFamily: 'monospace')),
            ),
        ],
      ]),
    );
  }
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
  // round 159: uid – one user (a Manager) or '' for All users; act – the kind of action ('' = all)
  String uid = '', act = '', q = '';
  int page = 1;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1};
  bool busy = true /* skeleton until the first load */;
  String _fk = '';
  List<M> users = [];

  @override
  void initState() {
    super.initState();
    _loadUsers();
  }

  /// round 159: every Manager (and Admin) for the user filter
  Future<void> _loadUsers() async {
    try {
      final d = await Api.api('/logs/users');
      if (mounted) setState(() => users = maps(d is Map ? d['rows'] ?? d['data'] : d));
    } catch (_) {/* the filter shows All users only */}
  }

  // round 41: date and time in IST (before: the date was the UTC date and the time the device's own time zone)
  String _time(dynamic at) => istTime(at);

  static const _acts = [
    ['', 'All actions'],
    ['login,logout', 'Login / Logout'],
    ['view', 'Page views'],
    ['create', 'Create'],
    ['edit', 'Edit'],
    ['delete', 'Delete'],
    ['restore,other', 'Other actions'],
  ];

  /// the activity text with the page / module under it
  Widget _what(M l, {double size = 13}) {
    final sub = [
      if (str(l['page']).isNotEmpty) 'Page: ${str(l['page'])}',
      if (str(l['module']).isNotEmpty && str(l['action']) != 'view' && str(l['module']) != 'Login') str(l['module']),
    ].join(' · ');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(str(l['msg']), style: ts(size: size, height: 1.45)),
      if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub, style: ts(size: 11.5, color: C.mu))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final fk = jsonOf([uid, act, q, widget.from, widget.to]);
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
        // round 159: one page at a time from the server (20 rows), never the whole log
        final d = await Api.api('/logs', params: {'page': page, 'pageSize': 20, if (uid.isNotEmpty) 'uid': uid, if (act.isNotEmpty) 'action': act, 'search': q, 'from': widget.from, 'to': widget.to});
        if (still('logs', key)) setS(() => data = more(data, listOf(d)));
      } finally {
        setS(() => busy = false);
      }
    });
    final rows = maps(data['rows']);
    final mgr = users.where((u) => str(u['role']) == 'manager').toList(), oth = users.where((u) => str(u['role']) != 'manager').toList();
    // round 132: no "Activity log" heading inside the page – the page header already has the title
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search activity', maxWidth: 280),
            // round 159: one Manager's activity, or All users (the default); the list can be searched
            Select(
              v: uid,
              c: (v) => setState(() => uid = v),
              o: [
                for (final u in mgr) [str(u['id']), '${str(u['name'])} · Manager'],
                for (final u in oth) [str(u['id']), '${str(u['name'])} · ${roleName(u['role'])}'],
              ],
              blank: 'All users',
              width: phoneLayout ? 230 : 250,
            ),
            Select(v: act, c: (v) => setState(() => act = v), o: [for (final a in _acts.skip(1)) a], blank: 'All actions', width: phoneLayout ? 170 : 180),
          ]),
        ),
        // round 6 (phone): one tidy card per entry – user with the role on the right, date and time, then the activity in normal size
        if (phoneLayout)
          busy && rows.isEmpty
              ? Column(children: [for (var i = 0; i < 5; i++) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Row(children: [Skel(28, h: 28), SizedBox(width: 10), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Skel(140), Skel(220)]))]))])
              : rows.isEmpty
                  ? Padding(padding: const EdgeInsets.all(20), child: Text('No activity recorded', textAlign: TextAlign.center, style: ts(color: C.mu)))
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      for (final l in rows)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => openActivityView(l), // round 159: the View screen
                          child: Container(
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
                                Expanded(
                                  child: Text.rich(
                                    TextSpan(children: [
                                      TextSpan(text: fmtD(istYmd(l['at'])), style: ts(size: 12, w: FontWeight.w600, color: C.tx2)),
                                      TextSpan(text: '  ${_time(l['at'])}', style: ts(size: 12, color: C.mu)),
                                    ]),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                ActionTag(str(l['action']).ifEmpty('other')),
                              ]),
                              Container(height: 1, color: C.bdCard, margin: const EdgeInsets.symmetric(vertical: 8)),
                              _what(l),
                              const SizedBox(height: 6),
                              Align(alignment: Alignment.centerRight, child: LinkBtn('View', onTap: () => openActivityView(l))),
                            ]),
                          ),
                        ),
                    ])
        else
        Tbl(
          loading: busy,
          empty: 'No activity recorded',
          h: const ['Date & time', 'User', 'Role', 'Action', 'Activity', ''],
          onRow: (i) => openActivityView(rows[i]), // round 159: the View screen
          rows: [
            for (final l in rows)
              [
                Text.rich(TextSpan(children: [
                  TextSpan(text: fmtD(istYmd(l['at'])), style: ts(w: FontWeight.w600)),
                  TextSpan(text: '  ${_time(l['at'])}', style: ts(size: 12, color: C.mu)),
                ])),
                Who(str(l['by'])),
                Tag(roleName(l['role'])),
                ActionTag(str(l['action']).ifEmpty('other')),
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: _what(l, size: 13.5)),
                Btn('View', icon: 'Eye', sm: true, onTap: () => openActivityView(l)),
              ]
          ],
        ),
        Pager(page: n0(data['page']).toInt().clamp(1, 1 << 30), pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p)),
      ]),
    );
  }
}
