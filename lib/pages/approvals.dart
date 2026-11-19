// Round 45: Approvals – a Manager's add / edit in Challan, Payment, Purchase, Sales, Receipt, Expense, Income, Transfer,
// General Entry, Product and Quotations waits here. Nothing of it is in the books (stock, balances, ledgers, reports)
// until the Admin approves it. The Admin approves or rejects; a Manager sees their own requests and can cancel one.
// New challans, sales and purchases keep their own "Pending approval" tab as before.
import 'package:flutter/material.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';

const _STATUS = [
  ['Pending', 'Waiting'],
  ['Approved', 'Approved'],
  ['Rejected', 'Rejected'],
  ['all', 'All'],
];

class ApprovalsPage extends StatefulWidget {
  final PageArgs a;
  const ApprovalsPage(this.a, {super.key});
  @override
  State<ApprovalsPage> createState() => _ApprovalsPageState();
}

class _ApprovalsPageState extends State<ApprovalsPage> with Refetch {
  String status = 'Pending';
  int reload = 0;
  bool busy = true;
  final Set<String> working = {};
  List<M> rows = [];

  bool get admin => isAdmin(ctl.me);

  Future<void> _approve(M b) async {
    if (!await askConfirm('Approve this change by ${str(b['by'])}?\n\n${str(b['summary'])}\n\nIt is saved in the books now: stock, balances and ledgers change.',
        title: 'Approve', okText: 'Approve', danger: false)) {
      return;
    }
    await _act(b, 'approve', okMsg: 'Approved – saved in the books');
  }

  Future<void> _reject(M b) async {
    final note = await askPrompt('Why is it rejected? (optional – ${str(b['by'])} sees this note)', title: 'Reject change', placeholder: 'Reason', okText: 'Reject');
    if (note == null) return;
    await _act(b, 'reject', body: {'note': note.trim()}, okMsg: 'Rejected – nothing was saved');
  }

  Future<void> _cancel(M b) async {
    if (!await askConfirm('Cancel this request?\n\n${str(b['summary'])}', title: 'Cancel request', okText: 'Cancel request')) return;
    await _act(b, 'cancel', okMsg: 'Request cancelled');
  }

  Future<void> _act(M b, String what, {M? body, required String okMsg}) async {
    final id = str(b['batch']);
    setState(() => working.add(id));
    try {
      await Api.api('/approvals/$id/$what', method: 'POST', body: body ?? {});
      notify(okMsg, 'ok');
      // the approved change is in the books now: load them again
      if (what == 'approve') await store.up();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not $what this change');
    } finally {
      if (mounted) {
        setState(() {
          working.remove(id);
          reload++;
        });
      }
    }
  }

  Widget _status(M b) {
    final s = str(b['status']);
    return toneTag(
      s == 'Pending'
          ? 'Waiting'
          : s == 'Cancelled'
          ? 'Cancelled'
          : s,
      s == 'Approved'
          ? 'ok'
          : s == 'Pending'
          ? 'warn'
          : 'bad',
    );
  }

  Widget _actions(M b) {
    final id = str(b['batch']);
    if (str(b['status']) != 'Pending') return const SizedBox();
    if (working.contains(id)) return SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: C.ac));
    return Wrap(spacing: 6, runSpacing: 6, children: [
      if (admin) Btn.primary('Approve', icon: 'Check', sm: true, onTap: () => _approve(b)),
      if (admin) Btn.bad('Reject', icon: 'X', sm: true, onTap: () => _reject(b)),
      if (!admin) Btn.bad('Cancel', icon: 'X', sm: true, onTap: () => _cancel(b)),
    ]);
  }

  String _when(dynamic at) => truthy(at) ? '${fmtD(istYmd(at))} ${istTime(at)}' : '';

  Widget _detail(M b) {
    final parts = maps(b['parts']);
    final note = str(b['note']), err = str(b['error']);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(str(b['summary']), style: ts(w: FontWeight.w600, height: 1.35)),
      if (parts.length > 1)
        for (final p in parts.skip(1).where((p) => !truthy(p['minor'])))
          Padding(padding: const EdgeInsets.only(top: 2), child: Text('+ ${str(p['summary'])}', style: ts(size: 12, color: C.mu))),
      if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text('Note: $note', style: ts(size: 12, color: C.warn))),
      if (err.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(err, style: ts(size: 12, color: C.bad))),
      if (truthy(b['decidedBy'])) Padding(padding: const EdgeInsets.only(top: 3), child: Text('${str(b['status'])} by ${str(b['decidedBy'])} · ${_when(b['decidedAt'])}', style: ts(size: 11.5, color: C.mu))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final key = jsonOf([status, reload]);
    want('appr', key, () async {
      setS(() => busy = true);
      try {
        final r = await Api.api('/approvals', params: {'status': status});
        if (still('appr', key)) setS(() => rows = maps(r is Map ? r['rows'] : r));
      } catch (e) {
        notify(e is ApiError ? e.message : 'Could not load approvals');
      } finally {
        setS(() => busy = false);
      }
    });
    final phone = isPhone(context);
    final intro = admin
        ? 'Changes made by Managers. Nothing here counts in stock, balances, ledgers or reports until you approve it.'
        : 'Your changes waiting for the admin. They count once the admin approves them.';
    final filter = Seg(v: status, c: (v) => setState(() => status = v), o: _STATUS);
    if (phone) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(intro, style: ts(size: 12, color: C.mu)),
        const SizedBox(height: 8),
        filter,
        const SizedBox(height: 10),
        if (busy && rows.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (!busy && rows.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(status == 'Pending' ? 'Nothing is waiting for approval' : 'No requests', style: ts(color: C.mu)))),
        for (final b in rows)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text('${str(b['label'])} · ${str(b['action']) == 'add' ? 'New' : str(b['action']) == 'delete' ? 'Delete' : 'Edit'}', style: ts(size: 13, w: FontWeight.w700))),
                _status(b),
              ]),
              const SizedBox(height: 4),
              _detail(b),
              const SizedBox(height: 4),
              Text('${str(b['by'])} · ${_when(b['at'])}', style: ts(size: 11.5, color: C.mu)),
              if (str(b['status']) == 'Pending') Padding(padding: const EdgeInsets.only(top: 8), child: _actions(b)),
            ]),
          ),
      ]);
    }
    return AppCard(
      title: admin ? 'Approvals' : 'My requests',
      ic: 'CheckCircle',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(intro, style: ts(size: 12.5, color: C.mu)),
        const SizedBox(height: 10),
        Align(alignment: Alignment.centerLeft, child: filter),
        const SizedBox(height: 10),
        Tbl(
          loading: busy && rows.isEmpty,
          empty: status == 'Pending' ? 'Nothing is waiting for approval' : 'No requests',
          h: const ['Sent', 'Module', 'Change', 'By', 'Status', ''],
          rows: [
            for (final b in rows)
              [
                _when(b['at']),
                '${str(b['label'])} · ${str(b['action']) == 'add' ? 'New' : str(b['action']) == 'delete' ? 'Delete' : 'Edit'}',
                ConstrainedBox(constraints: const BoxConstraints(minWidth: 260, maxWidth: 520), child: _detail(b)),
                str(b['by']),
                _status(b),
                _actions(b),
              ],
          ],
        ),
      ]),
    );
  }
}
