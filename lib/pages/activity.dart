// Port of ActivityPage / ActivityLog (dash.jsx): who did what, newest first, paged from /api/logs.
import 'package:flutter/material.dart';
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
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FilterBar(v: fl, c: (v) => setState(() => fl = v)),
        ActivityLog(from: str(fl['from']), to: str(fl['to'])),
      ]);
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
