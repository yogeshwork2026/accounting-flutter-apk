// Round 159: the View screen of one Activity Log entry – who, when, which page / module, what was done, and the
// record's details kept with the log: the deleted record, the values before and after an edit (and what changed), the
// new record of a create, a message that was edited or deleted. The server keeps this copy in the log itself, so it
// stays readable after the record is edited again or deleted.
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

/// the action of an entry as shown on the list and the View screen
const ACTION_NAME = {
  'login': 'Login',
  'logout': 'Logout',
  'view': 'Page view',
  'create': 'Create',
  'edit': 'Edit',
  'delete': 'Delete',
  'restore': 'Restore',
  'other': 'Other',
};

/// the colour of an action tag
(Color, Color, Color) actionColors(String a) => switch (a) {
      'create' => (C.ok, C.okBg, C.okBd),
      'edit' => (C.info, C.infoBg, C.infoBd),
      'delete' => (C.bad, C.badBg, C.badBd),
      'restore' => (C.ok, C.okBg, C.okBd),
      'login' || 'logout' => (C.warn, C.warnBg, C.warnBd),
      _ => (C.tx2, C.mutedBg, C.bdIn),
    };

class ActionTag extends StatelessWidget {
  final String action;
  const ActionTag(this.action, {super.key});
  @override
  Widget build(BuildContext context) {
    final (fg, bg, bd) = actionColors(action);
    return Tag(ACTION_NAME[action] ?? 'Other', fg: fg, bg: bg, border: bd);
  }
}

/// opens the View screen of a log row (the list's row: id, at, by, role, msg, action …)
Future<void> openActivityView(M row) => openModal(
      (ctx) => ActivityView(row: row),
      title: 'Activity details',
      maxWidth: 820,
      page: phoneLayout,
    );

class ActivityView extends StatefulWidget {
  final M row;
  const ActivityView({super.key, required this.row});
  @override
  State<ActivityView> createState() => _ActivityViewState();
}

class _ActivityViewState extends State<ActivityView> {
  M? full;
  String err = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = str(widget.row['id']);
    if (id.isEmpty) return setState(() => full = widget.row);
    try {
      final d = asMap(await Api.api('/logs/${Uri.encodeComponent(id)}'));
      if (mounted) setState(() => full = d.isEmpty ? widget.row : d);
    } catch (e) {
      if (mounted) setState(() => err = e is ApiError ? e.message : 'Could not load the details');
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = full ?? widget.row;
    final d = asMap(r['details']);
    final action = str(r['action']).ifEmpty('other');
    final before = asMap(d['before']), after = asMap(d['after']), changes = asMap(d['changes']);
    final also = maps(d['also']);
    final fields0 = d['fields'] is List ? d : const <String, dynamic>{}; // login: the device
    return Padding(
      padding: const EdgeInsets.all(4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        // ── who, when, what ──
        _box(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            ActionTag(action),
            if (str(r['module']).isNotEmpty) Tag(str(r['module'])),
            if (truthy(d['pending'])) Tag('Waiting for approval', fg: C.warn, bg: C.warnBg, border: C.warnBd),
            if (truthy(d['approved'])) Tag('Approved request', fg: C.ok, bg: C.okBg, border: C.okBd),
            if (str(d['via']).isNotEmpty) Tag('Via ${str(d['via'])}'),
          ]),
          const SizedBox(height: 10),
          Text(str(r['msg']).ifEmpty('—'), style: ts(size: 15, w: FontWeight.w600, height: 1.4)),
          const SizedBox(height: 10),
          _kv('User', [str(r['by']).ifEmpty('System'), if (str(r['role']).isNotEmpty) roleName(r['role'])].join(' · ')),
          _kv('Date & time', '${fmtD(istYmd(r['at']))}  ${istTime(r['at'])}'),
          if (str(r['page']).isNotEmpty) _kv('Page', str(r['page'])),
          if (str(r['module']).isNotEmpty) _kv('Module', str(r['module'])),
          if (str(r['record']).isNotEmpty) _kv('Record', str(r['record'])),
        ])),
        if (full == null && err.isEmpty)
          const Padding(padding: EdgeInsets.all(20), child: Center(child: Spinner()))
        else if (err.isNotEmpty)
          Padding(padding: const EdgeInsets.all(12), child: Text(err, style: ts(color: C.bad)))
        else if (d.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              action == 'view' || action == 'login' || action == 'logout'
                  ? 'No more details for this activity.'
                  : 'This entry was recorded before full details were kept (older versions only saved the message above).',
              style: ts(color: C.mu),
            ),
          )
        else ...[
          if (fields0.isNotEmpty) _section('Details', _record(fields0)),
          if (changes.isNotEmpty) _section('What changed', _changes(changes)),
          if (action == 'delete' && before.isNotEmpty) _section('Deleted record (as it was)', _record(before), tone: C.badBg),
          if (action != 'delete' && before.isNotEmpty && after.isNotEmpty) ...[
            _section('Before', _record(before)),
            _section(truthy(d['pending']) ? 'After (as asked, waiting for approval)' : 'After', _record(after)),
          ] else if (after.isNotEmpty)
            _section(action == 'create' ? (truthy(d['pending']) ? 'New record (as asked, waiting for approval)' : 'New record') : 'Record', _record(after), tone: action == 'create' ? C.okBg : null)
          else if (action != 'delete' && before.isNotEmpty)
            _section('Record', _record(before)),
          if (also.isNotEmpty)
            _section(
              'Also changed in this save',
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final a in also) _also(a)]),
            ),
        ],
      ]),
    );
  }

  Widget _box(Widget child, {Color? tone}) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: tone ?? C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(10)),
        child: child,
      );

  Widget _section(String title, Widget body, {Color? tone}) => _box(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: ts(size: 13.5, w: FontWeight.w700)),
          const SizedBox(height: 8),
          body,
        ]),
        tone: tone,
      );

  Widget _kv(String k, String v, {Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: phoneLayout ? 110 : 170, child: Text(k, style: ts(size: 12.5, color: C.mu))),
          Expanded(child: SelectableText(v.isEmpty ? '—' : v, style: ts(size: 13, color: color))),
        ]),
      );

  /// a record: its fields, then its product lines
  Widget _record(M rec) {
    final fields = rec['fields'] is List ? (rec['fields'] as List) : const [];
    final items = asMap(rec['items']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final f in fields)
        if (f is List && f.length >= 2) _kv(str(f[0]), str(f[1])),
      if (items.isNotEmpty) ...[
        const SizedBox(height: 8),
        _table([for (final c in (items['cols'] as List? ?? const [])) str(c)], [
          for (final row in (items['rows'] as List? ?? const []))
            if (row is List) [for (final c in row) str(c)]
        ]),
        if (n0(items['more']) > 0) Padding(padding: const EdgeInsets.only(top: 6), child: Text('… ${n0(items['more']).toInt()} more lines', style: ts(size: 12, color: C.mu))),
      ],
    ]);
  }

  /// the changes of an edit: field – before – after, then the product lines added / removed / changed
  Widget _changes(M ch) {
    final fields = ch['fields'] is List ? (ch['fields'] as List) : const [];
    final items = ch['items'] is List ? (ch['items'] as List) : const [];
    final cols = [for (final c in (ch['cols'] as List? ?? const [])) str(c)];
    final lineCols = cols.length > 2 ? cols.sublist(2).join(' · ') : 'Qty · Rate · GST % · Amount';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (fields.isNotEmpty)
        _table(const ['Field', 'Before', 'After'], [
          for (final f in fields)
            if (f is List && f.length >= 3) [str(f[0]), str(f[1]), str(f[2])]
        ], colors: const [null, 'bad', 'ok']),
      if (items.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text('Product lines ($lineCols)', style: ts(size: 12.5, w: FontWeight.w600, color: C.tx2)),
        const SizedBox(height: 6),
        _table(const ['Change', 'Product', 'Before', 'After'], [
          for (final f in items)
            if (f is List && f.length >= 4) [str(f[0]), str(f[1]), str(f[2]), str(f[3])]
        ], colors: const [null, null, 'bad', 'ok']),
      ],
      if (fields.isEmpty && items.isEmpty) Text('Nothing changed', style: ts(color: C.mu)),
    ]);
  }

  Widget _also(M a) {
    final ch = asMap(a['changes']), rec = asMap(a['after']).isNotEmpty ? asMap(a['after']) : asMap(a['before']);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.bdCard)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [ActionTag(str(a['action'])), const SizedBox(width: 8), Expanded(child: Text(str(a['message']), style: ts(size: 13, w: FontWeight.w600)))]),
        if (ch.isNotEmpty) ...[const SizedBox(height: 8), _changes(ch)] else if (rec.isNotEmpty) ...[const SizedBox(height: 8), _record(rec)],
      ]),
    );
  }

  /// a small table that scrolls sideways on a phone
  Widget _table(List<String> head, List<List<String>> rows, {List<String?>? colors}) {
    Color? colOf(int i) {
      final c = colors != null && i < colors.length ? colors[i] : null;
      return c == 'bad' ? C.bad : c == 'ok' ? C.ok : null;
    }

    final t = Table(
      defaultColumnWidth: const IntrinsicColumnWidth(),
      border: TableBorder.all(color: C.bdCard, width: 1),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: BoxDecoration(color: C.mutedBg),
          children: [for (final h in head) Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6), child: Text(h, style: ts(size: 12, w: FontWeight.w700, color: C.tx2)))],
        ),
        for (final r in rows)
          TableRow(children: [
            for (var i = 0; i < head.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 320),
                  child: SelectableText(i < r.length ? r[i] : '', style: ts(size: 12.5, color: colOf(i))),
                ),
              ),
          ]),
      ],
    );
    return VFirst(child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: t)); // round 164
  }
}
