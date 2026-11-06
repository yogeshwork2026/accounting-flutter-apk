// Port of ActivityPage / ActivityLog (dash.jsx): who did what, newest first, paged from /api/logs.
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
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
  bool busy = false;
  String _fk = '';

  String _time(dynamic at) {
    final d = DateTime.tryParse(str(at))?.toLocal();
    if (d == null) return '';
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '${pad(h, 2)}:${pad(d.minute, 2)} ${d.hour < 12 ? 'am' : 'pm'}';
  }

  @override
  Widget build(BuildContext context) {
    final fk = jsonOf([u, q, widget.from, widget.to]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
    }
    final key = jsonOf([page, fk]);
    want('logs', key, () async {
      setS(() => busy = true);
      try {
        final d = await Api.api('/logs', params: {'page': page, 'pageSize': 10, 'user': u, 'search': q, 'from': widget.from, 'to': widget.to});
        if (still('logs', key)) setS(() => data = listOf(d));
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
        Tbl(
          loading: busy,
          empty: 'No activity recorded',
          h: const ['Date & time', 'User', 'Role', 'Activity'],
          rows: [
            for (final l in rows)
              [
                Text.rich(TextSpan(children: [
                  TextSpan(text: fmtD(str(l['at']).length >= 10 ? str(l['at']).substring(0, 10) : l['at']), style: ts(w: FontWeight.w600)),
                  TextSpan(text: '  ${_time(l['at'])}', style: ts(size: 12, color: C.mu)),
                ])),
                Who(str(l['by'])),
                Tag(ROLES[l['role']] ?? str(l['role'])),
                ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560), child: Text(str(l['msg']), style: ts(height: 1.5))),
              ]
          ],
        ),
        Pager(page: n0(data['page']).toInt().clamp(1, 1 << 30), pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p)),
      ]),
    );
  }
}
