// Round 153: the Area / Category of a party – a dropdown of the approved categories, with Create New.
//
// The list: the categories the parties already have (approved by being used) + the new ones the Admin approved.
// Create New → a name and Create: the category goes to Approvals › New Area / Category and cannot be picked until the
// Admin approves it (round 154: the Admin's own new category too – it is no longer made at once). A waiting one shows in the list
// greyed with "waiting for Admin approval"; picking it says "This category has not yet been approved by the Admin."
// Used by the manual Debtor / Creditor form and the AI Assistant's party form (the same list from the server).
import 'package:flutter/material.dart';
import '../app/ctl.dart' show ctl, store;
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

const pendingAreaMsg = 'This category has not yet been approved by the Admin.';
const _pendingKey = '__pending__:';
const createNewKey = '__new__';

String _k(String s) => s.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// the list from the server: { approved: [names], pending: [{name, by, byId}], rejected: [...] }
class AreaList {
  static M? last;
  static final changed = ValueNotifier<int>(0);

  /// the categories the parties of the book have (used until the server answers, and by an older server)
  static List<String> _inUse() {
    final db = store.db;
    if (db == null) return [];
    final n = <String, (String, int)>{};
    for (final p in partiesOf(db)) {
      final a = str(p['group'] ?? p['area']).trim();
      if (a.isEmpty) continue;
      final x = n[_k(a)];
      n[_k(a)] = (x?.$1 ?? a, (x?.$2 ?? 0) + 1);
    }
    final l = n.values.toList()..sort((a, b) => b.$2 != a.$2 ? b.$2.compareTo(a.$2) : a.$1.toLowerCase().compareTo(b.$1.toLowerCase()));
    return [for (final x in l) x.$1];
  }

  static List<String> approved() {
    final out = <String>[..._inUse()];
    final seen = {for (final a in out) _k(a)};
    for (final a in asList(last?['approved'])) {
      if (seen.add(_k(str(a)))) out.add(str(a));
    }
    return out;
  }

  static List<M> pending() {
    final ap = {for (final a in approved()) _k(a)};
    return maps(last?['pending']).where((r) => !ap.contains(_k(str(r['name'])))).toList();
  }

  static bool isPending(String name) => pending().any((r) => _k(str(r['name'])) == _k(name));

  /// '' when [name] may be picked, else why not
  static String problem(String name) {
    if (name.trim().isEmpty) return '';
    if (approved().any((a) => _k(a) == _k(name))) return '';
    if (isPending(name)) return pendingAreaMsg;
    if (maps(last?['rejected']).any((r) => _k(str(r['name'])) == _k(name))) return 'The category "$name" was rejected by the Admin. Pick another one.';
    // the server's list not loaded yet / an older server: no block here (the server checks on save)
    return last == null ? '' : '"$name" is a new category. Use Create New to send it to the Admin for approval.';
  }

  static Future<M?> load() async {
    try {
      final r = asMap(await Api.api('/party-areas'));
      if (r.isNotEmpty) {
        last = r;
        changed.value++;
      }
    } catch (_) {/* an older server: the categories in use only */}
    return last;
  }

  /// Create New → (name to use now or '', message). Round 154: every new one waits for the Admin's approval.
  static Future<(String, String)> create(String name) async {
    final r = asMap(await Api.api('/party-areas', method: 'POST', body: {'name': name.trim()}));
    final list = asMap(r['list']);
    if (list.isNotEmpty) {
      last = list;
      changed.value++;
    }
    final ok = str(r['status']) == 'Approved';
    return (ok ? str(r['name']) : '', str(r['message']).ifEmpty(ok ? 'Category created' : 'Sent to the Admin for approval'));
  }

  /// the Admin's answer on the Approvals page
  static Future<String> decide(String id, bool approve) async {
    final r = asMap(await Api.api('/party-areas/$id/${approve ? 'approve' : 'reject'}', method: 'POST', body: const {}));
    final list = asMap(r['list']);
    if (list.isNotEmpty) {
      last = list;
      changed.value++;
    }
    return str(r['message']);
  }
}

/// the dropdown options of the AI form / any list: approved names, then the waiting ones (marked)
List<List<String>> areaOptions({bool withPending = true}) => [
      for (final a in AreaList.approved()) [a, a],
      if (withPending)
        for (final r in AreaList.pending()) ['$_pendingKey${str(r['name'])}', '${str(r['name'])} · waiting for Admin approval'],
    ];

bool isPendingOption(String v) => v.startsWith(_pendingKey);

/// the Area / Category field of the party form: dropdown + Create New
class AreaPicker extends StatefulWidget {
  final String v;
  final ValueChanged<String> c;
  final String? e;
  final bool req;
  final String label;
  const AreaPicker({super.key, required this.v, required this.c, this.e, this.req = true, this.label = 'Area / category'});
  @override
  State<AreaPicker> createState() => _AreaPickerState();
}

class _AreaPickerState extends State<AreaPicker> {
  bool open = false, busy = false;
  String name = '', msg = '';
  bool msgBad = false;
  void _say(String m, bool bad) {
    msg = m;
    msgBad = bad;
  }

  @override
  void initState() {
    super.initState();
    AreaList.changed.addListener(_re);
    AreaList.load();
  }

  @override
  void dispose() {
    AreaList.changed.removeListener(_re);
    super.dispose();
  }

  void _re() {
    if (mounted) setState(() {});
  }

  Future<void> _create() async {
    final n = name.trim();
    if (n.isEmpty) return setState(() => _say('Type the name of the new category', true));
    final same = AreaList.approved().where((a) => _k(a) == _k(n)).firstOrNull;
    if (same != null) {
      widget.c(same);
      return setState(() {
        open = false;
        name = '';
        _say('"$same" already exists – picked it for you', false);
      });
    }
    if (AreaList.isPending(n)) return setState(() => _say(pendingAreaMsg, true));
    setState(() => busy = true);
    try {
      final (use, m) = await AreaList.create(n);
      if (!mounted) return;
      if (use.isNotEmpty) widget.c(use);
      notify(m, use.isNotEmpty ? 'ok' : 'info');
      setState(() {
        open = false;
        name = '';
        _say(use.isNotEmpty ? '' : m, false);
      });
    } catch (e) {
      if (mounted) setState(() => _say(e is ApiError ? e.message : 'Could not send the category', true));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.v.trim();
    final opts = areaOptions();
    // a party whose category is not in the list (older data): it stays shown as it is
    if (v.isNotEmpty && !opts.any((o) => _k(o[0]) == _k(v))) opts.insert(0, [v, v]);
    final pick = AreaList.problem(v);
    final err = (widget.e ?? '').isNotEmpty ? widget.e : (pick.isNotEmpty ? pick : null);
    final admin = isAdmin(ctl.me);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Fld(
        key: const ValueKey('areaPick'),
        l: widget.label,
        req: widget.req,
        ns: true,
        e: err,
        v: v,
        o: opts,
        ph: 'Select category',
        hint: err == null ? 'Pick an existing category, or Create New below' : null,
        c: (x) {
          if (isPendingOption(x)) {
            notify(pendingAreaMsg, 'warn');
            setState(() => _say(pendingAreaMsg, true));
            return;
          }
          setState(() => msg = '');
          widget.c(x);
        },
      ),
      if (!open)
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Btn('Create New', key: const ValueKey('areaNew'), icon: 'Plus', sm: true, tip: isAdmin(ctl.me) ? 'A new Area / Category – sent to Approvals; approve it there to use it' : 'A new Area / Category – sent to the Admin for approval', onTap: () => setState(() {
                  open = true;
                  msg = '';
                })),
          ),
        )
      else
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Fld(
                key: const ValueKey('areaNewName'),
                l: 'New category name',
                v: name,
                c: (x) => setState(() => name = x),
                ph: 'e.g. Churu Dealer',
                autoFocus: true,
                onEnter: _create,
                hint: admin ? 'Goes to Approvals – approve it there to use it' : 'Goes to the Admin for approval',
              ),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Btn.primary(busy ? 'Creating…' : 'Create', key: const ValueKey('areaCreate'), icon: 'Plus', onTap: busy ? null : _create),
            ),
            const SizedBox(width: 4),
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Btn(null, icon: 'X', tip: 'Close', onTap: busy ? null : () => setState(() {
                    open = false;
                    name = '';
                    msg = '';
                  })),
            ),
          ]),
        ),
      if (msg.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(msg, key: const ValueKey('areaMsg'), style: ts(size: 12, color: msgBad ? C.bad : C.mu, w: FontWeight.w600))),
    ]);
  }
}
