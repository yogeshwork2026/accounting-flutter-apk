// Round 45: Approvals – a Manager's add / edit in Challan, Payment, Purchase, Sales, Receipt, Expense, Income, Transfer,
// General Entry, Product and Quotations waits here. Nothing of it is in the books (stock, balances, ledgers, reports)
// until the Admin approves it. The Admin approves or rejects; a Manager sees their own requests and can cancel one.
// New challans, sales and purchases keep their own "Pending approval" tab as before.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'entry_tabs.dart' show entryLines, pname0, editRequest, mainPart;
import 'doc.dart' show openDoc;
import '../core/store.dart' show DataLayer;
import 'party_areas.dart' show AreaList; // round 153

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
  // round 66: desktop page numbers
  int page = 1, pages = 1, total = 0;
  String _st = 'Pending';

  bool get admin => isAdmin(ctl.me);

  // ───────── round 153: new Area / Category requests (Create New on the party forms) ─────────
  bool _areaAsked = false;
  final Set<String> _areaBusy = {};
  void _areaRe() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    AreaList.changed.addListener(_areaRe);
  }

  @override
  void dispose() {
    AreaList.changed.removeListener(_areaRe);
    super.dispose();
  }

  Future<void> _areaDecide(M r, bool ok) async {
    final id = str(r['id']);
    setState(() => _areaBusy.add(id));
    try {
      notify(await AreaList.decide(id, ok), ok ? 'ok' : 'info');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not save');
    } finally {
      if (mounted) setState(() => _areaBusy.remove(id));
    }
  }

  /// the waiting categories: the Admin approves / rejects; a Manager sees their own
  Widget? _areaBox() {
    if (!_areaAsked) {
      _areaAsked = true;
      AreaList.load();
    }
    final me = str(ctl.me?['id']);
    final list = AreaList.pending().where((r) => admin || str(r['byId']) == me).toList();
    if (list.isEmpty) return null;
    return Container(
      key: const ValueKey('apprAreas'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: C.warnBg, border: Border.all(color: C.warn.withValues(alpha: .35)), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('New Area / Category · ${list.length} waiting', style: ts(size: 13.5, w: FontWeight.w700)),
        const SizedBox(height: 2),
        Text(admin ? 'Asked for on the party forms. Once approved, the category can be picked for any party.' : 'Your new categories – they can be picked once the Admin approves them.', style: ts(size: 12, color: C.mu)),
        const SizedBox(height: 6),
        for (final r in list)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text(str(r['name']), style: ts(w: FontWeight.w700)),
              Text('by ${str(r['by']).ifEmpty('–')}${truthy(r['at']) ? ' · ${_when(r['at'])}' : ''}', style: ts(size: 12, color: C.mu)),
              if (admin) ...[
                Btn.primary(_areaBusy.contains(str(r['id'])) ? '…' : 'Approve', key: ValueKey('areaOk-${r['id']}'), icon: 'Check', sm: true, onTap: _areaBusy.contains(str(r['id'])) ? null : () => _areaDecide(r, true)),
                Btn('Reject', key: ValueKey('areaNo-${r['id']}'), icon: 'X', sm: true, onTap: _areaBusy.contains(str(r['id'])) ? null : () => _areaDecide(r, false)),
              ] else
                toneTag('Waiting', 'warn'),
            ]),
          ),
      ]),
    );
  }

  Future<void> _approve(M b) async {
    if (str(b['module']) == 'general') {
      M? det;
      try {
        det = asMap(await Api.api('/approvals/${b['batch']}'));
      } catch (_) {}
      final parts = det != null ? maps(det['parts']) : <M>[];
      final data = parts.isNotEmpty ? asMap(parts.first['data']) : asMap(det?['entry']);
      final cr = maps(data['cr']), dr = maps(data['dr']);
      if (cr.isNotEmpty || dr.isNotEmpty) {
        final db = store.db ?? {};
        String lineDesc(M l) {
          final k = str(l['kind']);
          if (k == 'party') {
            final bl = str(l['bill']).toUpperCase() == 'GST' ? 'GST' : 'STP';
            return '${pname(db, l['to'])} ($bl)';
          }
          if (k == 'bank') return acc(db, l['acct']);
          return '${str(l['head'])} ($k)';
        }

        final totCr = sum(cr, (l) => n0(l['amt'])), totDr = sum(dr, (l) => n0(l['amt']));
        final ok = await showDialog<bool>(
          context: rootCtx,
          barrierColor: C.overlay,
          builder: (ctx) => ModalBox(
            title: 'Approve General Entry',
            maxWidth: 540,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text('Approve this general entry by ${str(b['by'])}?${truthy(data['date']) ? ' · ${fmtD(data['date'])}' : ''}', style: ts(size: 13, color: C.mu)),
              const SizedBox(height: 10),
              Text('Credit (Cr.) – To', style: ts(size: 12.5, w: FontWeight.w700, color: C.tx2)),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: C.hd, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(8)),
                child: Column(children: [
                  for (final l in cr)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(children: [Expanded(child: Text(lineDesc(l), style: ts(size: 13, w: FontWeight.w600))), Text(money(l['amt']), style: ts(size: 13, w: FontWeight.w700, color: C.bad))]),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              Text('Debit (Dr.) – By', style: ts(size: 12.5, w: FontWeight.w700, color: C.tx2)),
              const SizedBox(height: 4),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: C.hd, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(8)),
                child: Column(children: [
                  for (final l in dr)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(children: [Expanded(child: Text(lineDesc(l), style: ts(size: 13, w: FontWeight.w600))), Text(money(l['amt']), style: ts(size: 13, w: FontWeight.w700, color: C.acTx))]),
                    ),
                ]),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: Text('Total (Cr = Dr)', style: ts(size: 13, w: FontWeight.w700))),
                Text('${money(totCr)} = ${money(totDr)}', style: ts(size: 13.5, w: FontWeight.w700)),
              ]),
              if (truthy(data['nar'])) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Narration: ${str(data['nar'])}', style: ts(size: 12, color: C.mu))),
              const SizedBox(height: 6),
              Text('It is saved in the books now: balances and ledgers change.', style: ts(size: 12, color: C.mu)),
              const SizedBox(height: 12),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                Btn('Cancel', onTap: () => Navigator.of(ctx).pop(false)),
                const SizedBox(width: 8),
                Btn.primary('Approve', icon: 'Check', onTap: () => Navigator.of(ctx).pop(true)),
              ]),
            ]),
          ),
        );
        if (ok != true) return;
        await _act(b, 'approve', okMsg: 'Approved – saved in the books');
        return;
      }
    }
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

  // round 72: Edit and Delete on the Waiting tab (Admin) for Purchase, Receipt, Payment, Transfer and General Entry (and
  // Expense, Income, Quotation, which have the same forms). Round 87: Edit is now Alter (below). Delete drops the
  // request: nothing of it is saved.
  static const editable = {'purchase', 'receipt', 'payment', 'transfer', 'general', 'expense', 'income', 'quote'};

  // round 87: Alter – the Admin changes the request right here (the module's form opens over the Approvals page) and
  // saves it. The save changes the waiting request only (nothing goes into the books yet); then Approve saves it.
  Future<void> _alter(M b) async {
    final id = str(b['batch']);
    M? d;
    try {
      d = asMap(await Api.api('/approvals/$id'));
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not open this request');
      return;
    }
    if (!mounted) return;
    final module = str(b['module']);
    final before = Api.altered;
    var changed = false;
    // the module's own form where there is one (General Entry, Receipt, Payment, Transfer, Expense, Income, Purchase,
    // Quotation; Challan / Sale edits); every other request (Product, Customer, Supplier, Category, Opening …): its fields
    final main = mainPart(d) ?? <String, dynamic>{};
    // round 120: a challan / sale edit – that challan and its party's rows (every other form loads its own rows)
    if ((module == 'challan' || module == 'sales') && truthy(main['targetId'])) {
      if (!await store.need(ids: [main['targetId']])) return;
      final h0 = challansOf(store.db!).where((c) => eqId(c['id'], main['targetId'])).firstOrNull;
      if (h0 != null && !await store.need(parties: [h0['party']])) return;
      if (!mounted) return;
    }
    final challanEdit = (module == 'challan' || module == 'sales') && str(main['action']) == 'edit' &&
        str(main['kind']) != 'ai' && challansOf(store.db!).any((c) => eqId(c['id'], main['targetId']));
    if (editable.contains(module) || challanEdit) {
      Api.alters = id;
      try {
        if (challanEdit) {
          final h = challansOf(store.db!).firstWhere((c) => eqId(c['id'], main['targetId']));
          await openDoc(module == 'sales' || truthy(h['direct']) ? 'sale' : 'challan', init: {...h, ...asMap(main['data']), 'id': h['id']});
        } else {
          await editRequest(module, d, alter: true);
        }
        await DataLayer.whenSaved();
      } finally {
        Api.alters = null;
      }
      changed = Api.altered != before;
    } else {
      changed = await _editFields(b, d);
    }
    if (!mounted) return;
    setState(() => reload++);
    if (!changed) return; // closed without saving
    M nb = b;
    try {
      final r = await Api.api('/approvals/$id');
      if (r is Map && r.isNotEmpty) nb = {...b, ...asMap(r)};
    } catch (_) {}
    if (str(nb['status']) != 'Pending' || !mounted) return;
    notify('Request changed – approve it to save it in the books', 'ok');
    await _approve(nb);
  }

  /// round 88: the fields of a waiting request (any module), changed in place: PUT /approvals/:batch/parts/:seq
  Future<bool> _editFields(M b, M d) async {
    final parts = maps(d['parts']).where((p) => !truthy(p['minor'])).toList();
    if (parts.isEmpty) {
      notify('This request has nothing that can be edited');
      return false;
    }
    final p = parts.first;
    final ai = str(p['kind']) == 'ai';
    final data = asMap(ai ? p['args'] : p['data']);
    final keys = [
      for (final e in data.entries)
        if (!_SKIP.contains(e.key) && !e.key.startsWith('_') && (e.value == null || e.value is String || e.value is num || e.value is bool) && !str(e.value).startsWith('data:') &&
            !(e.key == 'cid' && data.containsKey('categoryId'))) // round 133: one Category box (categoryId and cid are the same)
          e.key,
    ];
    // round 133: the category of a product is picked by its NAME (the box showed the category id)
    final catKeys = {'categoryId', 'cid', if (str(b['module']) == 'product') ...['cat', 'category', 'subCategory']};
    final catOpts = [for (final c in catsOf(store.db ?? {})) [str(c['id']), catName(store.db ?? {}, c['id'])]]..sort((a, b) => a[1].toLowerCase().compareTo(b[1].toLowerCase()));
    if (keys.isEmpty) {
      notify('This request has no fields that can be edited here');
      return false;
    }
    final f = <String, String>{for (final k in keys) k: data[k] is bool ? (data[k] == true ? 'Yes' : 'No') : str(data[k])};
    final ok = await openModal<bool>(
      (ctx) => StatefulBuilder(
        builder: (ctx, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('${str(b['label'])} by ${str(b['by'])} – change what is needed, then Save. It keeps waiting until you approve it.', style: ts(size: 12.5, color: C.mu)),
          const SizedBox(height: 10),
          for (final k in keys)
            data[k] is bool
                ? Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(children: [
                      Expanded(child: Text(_LABELS[k] ?? _pretty(k), style: ts(size: 13, w: FontWeight.w600))),
                      Seg(v: f[k]!, c: (v) => set(() => f[k] = v), o: const [['Yes', 'Yes'], ['No', 'No']]),
                    ]),
                  )
                : catKeys.contains(k)
                    ? Fld(key: ValueKey('apCat-$k'), l: k == 'subCategory' ? 'Sub-category' : 'Category', v: f[k], o: catOpts, c: (v) => set(() => f[k] = v))
                    : Fld(l: _LABELS[k] ?? _pretty(k), v: f[k], t: data[k] is num ? 'number' : (k == 'date' || k.endsWith('Date')) ? 'date' : null, c: (v) => set(() => f[k] = v)),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            Btn('Cancel', onTap: () => Navigator.of(ctx).pop(false)),
            const SizedBox(width: 8),
            Btn.primary('Save', icon: 'Save', onTap: () => Navigator.of(ctx).pop(true)),
          ]),
        ]),
      ),
      title: 'Edit ${str(b['label']).toLowerCase()} request',
      maxWidth: 620,
    );
    if (ok != true) return false;
    final out = <String, dynamic>{...data};
    for (final k in keys) {
      final v = f[k]!.trim();
      if (data[k] is bool) {
        out[k] = v == 'Yes';
      } else if (data[k] is num) {
        out[k] = num.tryParse(v) ?? data[k];
      } else {
        out[k] = data[k] == null && v.isEmpty ? null : v;
      }
    }
    if (keys.contains('categoryId') && data.containsKey('cid')) out['cid'] = out['categoryId']; // round 133: kept the same
    try {
      await Api.api('/approvals/${str(b['batch'])}/parts/${n0(p['seq']).toInt()}', method: 'PUT', body: {'data': out});
      return true;
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not save the change');
      return false;
    }
  }

  Future<void> _delete(M b) async {
    if (!await askConfirm('Delete this request?\n\n${str(b['summary'])}\n\nNothing of it is saved in the books. ${str(b['by']).ifEmpty('The manager')} sees it as deleted.', title: 'Delete request', okText: 'Delete')) return;
    await _act(b, 'cancel', okMsg: 'Request deleted – nothing was saved');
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

  /// round 65: View on every request, in all four tabs – the request in full (what it saves, who sent it, what
  /// happened to it). Looking at it changes nothing.
  Future<void> _view(M b) => openApprovalDetail(b);

  Widget _actions(M b) {
    final id = str(b['batch']);
    final view = Btn('View', icon: 'Eye', sm: true, tip: 'View the full request', onTap: () => _view(b));
    if (str(b['status']) != 'Pending') return Wrap(spacing: 6, runSpacing: 6, children: [view]);
    if (working.contains(id)) return SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: C.ac));
    final ed = admin && editable.contains(str(b['module']));
    return Wrap(spacing: 6, runSpacing: 6, children: [
      view,
      // round 88: Edit next to View on EVERY waiting request (round 87's Alter, now for all modules)
      if (admin && str(b['action']) != 'delete') Btn('Edit', icon: 'Pencil', sm: true, tip: 'Change this request here, then approve it', onTap: () => _alter(b)),
      if (admin) Btn.primary('Approve', icon: 'Check', sm: true, onTap: () => _approve(b)),
      if (admin) Btn.bad('Reject', icon: 'X', sm: true, onTap: () => _reject(b)),
      if (ed) Btn.bad('Delete', icon: 'Trash', sm: true, tip: 'Delete this request (nothing is saved)', onTap: () => _delete(b)),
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
    // round 66 (desktop app): page numbers on all four tabs (Waiting, Approved, Rejected, All), with the "Show N" limit
    final paged = deskUi(context);
    final size = Pager.globalSize();
    if (status != _st) {
      _st = status;
      page = 1;
    }
    final key = jsonOf([status, reload, if (paged) ...[page, size]]);
    want('appr', key, () async {
      setS(() => busy = true);
      try {
        final r = await Api.api('/approvals', params: {'status': status, if (paged) 'page': page, if (paged) 'pageSize': size, if (paged) '_fix': 1});
        if (!still('appr', key)) return;
        if (!paged) {
          setS(() => rows = maps(r is Map ? r['rows'] : r));
        } else if (r is Map) {
          setS(() {
            rows = maps(r['rows']);
            total = n0(r['total']).toInt();
            pages = math.max(1, n0(r['pages']).toInt());
            page = n0(r['page']).toInt().clamp(1, pages);
          });
        } else {
          // an older server sends the whole list: the page is cut here
          final all = maps(r);
          setS(() {
            total = all.length;
            pages = math.max(1, (all.length / size).ceil());
            page = page.clamp(1, pages);
            rows = all.skip((page - 1) * size).take(size).toList();
          });
        }
      } catch (e) {
        notify(e is ApiError ? e.message : 'Could not load approvals');
      } finally {
        setS(() => busy = false);
      }
    });
    final phone = isPhone(context);
    final areas = status == 'Pending' || status == 'all' ? _areaBox() : null; // round 153: new categories waiting
    final intro = admin
        ? 'Changes made by Managers. Nothing here counts in stock, balances, ledgers or reports until you approve it.'
        : 'Your changes waiting for the admin. They count once the admin approves them.';
    // round 66 (phone APK): the four tabs share the whole row evenly, with no empty space at the right
    final filter = Seg(v: status, c: (v) => setState(() => status = v), o: _STATUS, fill: phone);
    if (phone) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(intro, style: ts(size: 12, color: C.mu)),
        const SizedBox(height: 8),
        filter,
        const SizedBox(height: 10),
        ?areas,
        if (busy && rows.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
        if (!busy && rows.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(status == 'Pending' ? 'Nothing is waiting for approval' : 'No requests', style: ts(color: C.mu)))),
        for (final b in rows)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
            // round 65: a tap anywhere on the card opens the request
            child: Material(
              color: Colors.transparent,
              child: InkWell(mouseCursor: kClick, 
                key: ValueKey('appr-card-${str(b['batch'])}'),
                borderRadius: BorderRadius.circular(12),
                onTap: () => _view(b),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text('${str(b['label'])} · ${str(b['action']) == 'add' ? 'New' : str(b['action']) == 'delete' ? 'Delete' : 'Edit'}', style: ts(size: 13, w: FontWeight.w700))),
                _status(b),
              ]),
              const SizedBox(height: 4),
              _detail(b),
              const SizedBox(height: 4),
              Text('${str(b['by'])} · ${_when(b['at'])}', style: ts(size: 11.5, color: C.mu)),
              Padding(padding: const EdgeInsets.only(top: 8), child: _actions(b)),
                  ]),
                ),
              ),
            ),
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
        ?areas,
        Tbl(
          loading: busy && rows.isEmpty,
          empty: status == 'Pending' ? 'Nothing is waiting for approval' : 'No requests',
          h: paged ? const ['S No', 'Sent', 'Module', 'Change', 'By', 'Status', ''] : const ['Sent', 'Module', 'Change', 'By', 'Status', ''],
          // round 65: a click anywhere on the row opens the request
          onRow: (i) => _view(rows[i]),
          rows: [
            for (final (i, b) in rows.indexed)
              [
                if (paged) sno(i, page, size),
                _when(b['at']),
                '${str(b['label'])} · ${str(b['action']) == 'add' ? 'New' : str(b['action']) == 'delete' ? 'Delete' : 'Edit'}',
                ConstrainedBox(constraints: const BoxConstraints(minWidth: 260, maxWidth: 520), child: _detail(b)),
                str(b['by']),
                _status(b),
                _actions(b),
              ],
          ],
        ),
        if (paged) Pager(page: page, pages: pages, total: total, onPage: (p) => setState(() => page = p)),
      ]),
    );
  }
}


// ───────────────────────── round 65: one request in full ─────────────────────────
String _whenAt(dynamic at) => truthy(at) ? '${fmtD(istYmd(at))} ${istTime(at)}' : '';

/// open the details of an approval request (any status). [b] is the row of the list; the full request comes from
/// GET /approvals/:batch (the list row is shown if that cannot be loaded).
Future<void> openApprovalDetail(M b) async {
  M d = b;
  try {
    final r = await Api.api('/approvals/${str(b['batch'])}');
    if (r is Map && r.isNotEmpty) d = {...b, ...asMap(r)};
  } catch (_) {
    // an older server, or the network: the list row still has the summary and what it would save
  }
  final act = str(d['action']) == 'add' ? 'New' : str(d['action']) == 'delete' ? 'Delete' : 'Edit';
  await openModal((ctx) => ApprovalDetail(d: d), title: '${str(d['label'])} · $act · ${_stText(str(d['status']))}', maxWidth: 820);
}

String _stText(String s) => s == 'Pending' ? 'Waiting for approval' : s;

/// voucher-like modules: their View uses the same lines as the module's own Pending tab
const _ENTRY_MODULES = {'payment', 'receipt', 'expense', 'income', 'opening', 'vouchers', 'general', 'quote'};

class ApprovalDetail extends StatelessWidget {
  final M d;
  const ApprovalDetail({super.key, required this.d});

  @override
  Widget build(BuildContext context) {
    final st = str(d['status']);
    final parts0 = maps(d['parts']);
    // the list row has parts without their data; the detail call adds data / now. Without parts, use the entry.
    final parts = parts0.any((p) => p['data'] is Map)
        ? parts0
        : [
            {'module': d['module'], 'action': d['action'], 'summary': d['summary'], 'status': st, 'data': d['entry'] ?? {}},
          ];
    final note = str(d['note']), err = str(d['error']);
    Widget kv(String k, String v, {Color? color}) => Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 120, child: Text(k, style: ts(size: 12.5, color: C.mu))),
            Expanded(child: Text(v.ifEmpty('–'), style: ts(size: 13, w: FontWeight.w600, color: color))),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Text(str(d['summary']), style: ts(w: FontWeight.w700, height: 1.35))),
        const SizedBox(width: 8),
        toneTag(st == 'Pending' ? 'Waiting' : st, st == 'Approved' ? 'ok' : st == 'Pending' ? 'warn' : 'bad'),
      ]),
      const SizedBox(height: 10),
      kv('Module', str(d['label']).ifEmpty(str(d['module']))),
      kv('Change', str(d['action']) == 'add' ? 'New entry' : str(d['action']) == 'delete' ? 'Delete' : 'Edit'),
      if (d['amount'] != null) kv('Amount', money(d['amount'])),
      kv('Sent by', str(d['by'])),
      kv('Sent on', _whenAt(d['at'])),
      if (truthy(d['decidedBy'])) kv('$st by', '${str(d['decidedBy'])} · ${_whenAt(d['decidedAt'])}'),
      if (note.isNotEmpty) kv('Note', note, color: C.warn),
      if (err.isNotEmpty) kv('Problem', err, color: C.bad),
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 6),
        child: Text(
          st == 'Pending'
              ? 'Not in the books until the admin approves it.'
              : st == 'Approved'
              ? 'Approved – saved in the books.'
              : st == 'Failed'
              ? 'The admin approved it but the server could not save it.'
              : 'Nothing of it was saved in the books.',
          style: ts(size: 12, color: C.mu),
        ),
      ),
      for (var i = 0; i < parts.length; i++) ...[
        const SizedBox(height: 8),
        _PartView(p: parts[i], n: parts.length > 1 ? i + 1 : 0),
      ],
      const SizedBox(height: 12),
      Align(alignment: Alignment.centerRight, child: Btn('Close', onTap: () => Navigator.of(context).pop())),
    ]);
  }
}

class _PartView extends StatelessWidget {
  final M p;
  final int n;
  const _PartView({required this.p, required this.n});

  @override
  Widget build(BuildContext context) {
    final module = str(p['module']);
    final data = asMap(p['data']), now = asMap(p['now']);
    final edit = str(p['action']) != 'add' && str(p['action']) != 'delete';
    final lines = approvalLines(module, data);
    final before = edit && now.isNotEmpty ? approvalLines(module, now) : <List<String>>[];
    final bMap = {for (final x in before) x[0]: x[1]};
    final items = maps(data['items']);
    final minor = truthy(p['minor']);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: C.hd, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(10)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(
            child: Text(
              '${n > 0 ? '$n. ' : ''}${str(p['summary']).ifEmpty(module)}${minor ? ' (follows the main change)' : ''}',
              style: ts(size: 13, w: FontWeight.w700),
            ),
          ),
          if (truthy(p['status'])) Text(_stText(str(p['status'])), style: ts(size: 11.5, color: C.mu)),
        ]),
        const SizedBox(height: 6),
        if (lines.isEmpty)
          Text('No more details were sent with this change.', style: ts(size: 12, color: C.mu))
        else
          Tbl(
            phoneTable: true,
            h: before.isNotEmpty ? const ['Field', 'Now', 'After approval'] : const ['Field', 'Value'],
            rows: [
              for (final x in lines)
                if (before.isNotEmpty)
                  [
                    Text(x[0], style: ts(color: C.mu)),
                    bMap[x[0]] ?? '–',
                    Text(x[1], style: ts(w: (bMap[x[0]] ?? '') != x[1] ? FontWeight.w700 : FontWeight.w400, color: (bMap[x[0]] ?? '') != x[1] ? C.warn : C.tx)),
                  ]
                else
                  [Text(x[0], style: ts(color: C.mu)), x[1]],
            ],
          ),
        if (items.isNotEmpty) ...[
          const SizedBox(height: 8),
          _itemsTable(items),
        ],
      ]),
    );
  }
}

Widget _itemsTable(List<M> items) {
  bool has(String k) => items.any((i) => truthy(i[k]));
  final db = store.db ?? {};
  final gd = has('gd'), unit = has('unit'), disc = has('disc') || has('discPct'), gst = has('gst'), amt = has('amt') || has('amount');
  return Tbl(
    phoneTable: true,
    h: ['S No', 'Product', if (gd) 'Godown', 'Qty', if (unit) 'Unit', 'Rate', if (disc) 'Disc', if (gst) 'GST %', if (amt) 'Amount'],
    rows: [
      for (var i = 0; i < items.length; i++)
        () {
          final x = items[i];
          final g = str(x['gd']);
          return [
            sno(i),
            str(x['name']).ifEmpty(pname0(x['pid'] ?? x['product'] ?? x['productId'])),
            if (gd) g.isEmpty ? '–' : str(godowns(db).where((y) => str(y['id']) == g).firstOrNull?['name']).ifEmpty(g),
            numStr(n0(x['qty'])),
            if (unit) str(x['unit']).ifEmpty('–'),
            money(x['rate']),
            if (disc) truthy(x['discPct']) ? '${numStr(n0(x['discPct']))}%' : (truthy(x['disc']) ? money(x['disc']) : '–'),
            if (gst) truthy(x['gst']) ? '${numStr(n0(x['gst']))}%' : '–',
            if (amt) money(x['amt'] ?? x['amount']),
          ];
        }(),
    ],
  );
}

const _SKIP = {
  'id', 'shopId', 'createdAt', 'updatedAt', 'stamp', 'minor', 'paidOnly', 'items', 'lines', 'froms', 'logo', 'logos', 'img', 'photo', 'image',
  'bilty', 'userId', 'createdBy', 'updatedBy', 'deleted', 'deletedAt', 'version',
};
const _LABELS = {
  'date': 'Date', 'no': 'Number', 'party': 'Party', 'supplier': 'Supplier', 'customer': 'Customer', 'bill': 'Account', 'inv': 'Invoice no',
  'invNo': 'Invoice no', 'invoice': 'Invoice no', 'ref': 'Reference', 'vno': 'Voucher no', 'amt': 'Amount', 'amount': 'Amount', 'total': 'Total',
  'paid': 'Paid', 'due': 'Due', 'taxable': 'Taxable', 'tax': 'GST', 'freight': 'Freight', 'disc': 'Discount (₹)', 'discPct': 'Discount %',
  'nar': 'Narration', 'note': 'Note', 'status': 'Status', 'mode': 'Mode', 'dr': 'Debit (to)', 'cr': 'Credit (from)', 'cat': 'Category', 'categoryId': 'Category', 'cid': 'Category', 'subCategory': 'Sub-category',
  'name': 'Name', 'code': 'Code', 'unit': 'Unit', 'rate': 'Rate', 'srate': 'Sale rate', 'prate': 'Purchase rate', 'gst': 'GST', 'hsn': 'HSN',
  'mobile': 'Mobile', 'phone': 'Phone', 'email': 'Email', 'city': 'City', 'address': 'Address', 'state': 'State', 'group': 'Area / group',
  'type': 'Type', 'gd': 'Godown', 'vehicle': 'Vehicle', 'transport': 'Transport', 'chq': 'Cheque no', 'against': 'Against', 'from': 'From',
  'to': 'To', 'head': 'Head', 'creditLimit': 'Credit limit', 'opening': 'Opening balance', 'pid': 'Product', 'qty': 'Qty', 'min': 'Minimum stock',
};
const _MONEY = {'amt', 'amount', 'total', 'paid', 'due', 'taxable', 'tax', 'freight', 'disc', 'rate', 'srate', 'prate', 'creditLimit', 'opening'};

/// every field of a request as label / value lines, in the app's words (party names, accounts, dates, ₹)
List<List<String>> approvalLines(String module, M v) {
  if (v.isEmpty) return const [];
  final db = store.db ?? {};
  final out = <List<String>>[];
  if (_ENTRY_MODULES.contains(module)) {
    try {
      out.addAll(entryLines(module, v));
    } catch (_) {}
  }
  final seen = {for (final x in out) x[0]};
  String val(String k, dynamic x) {
    if (x is bool) return x ? 'Yes' : 'No';
    if (k == 'date' || k.endsWith('Date') || k == 'dueOn') return fmtD(x);
    if (k == 'party' || k == 'supplier' || k == 'customer' || k == 'from' || k == 'to') return pname(db, x);
    if (k == 'dr' || k == 'cr') return acc(db, x);
    if (k == 'bill') return str(BILLS[x] ?? x);
    if (k == 'cat') return module == 'product' ? catName(db, x) : str(x);
    // round 133: a product's category by its name in View (the category id was shown)
    if (k == 'categoryId' || k == 'cid' || ((k == 'subCategory' || k == 'category') && module == 'product')) return catName(db, x).ifEmpty(str(x));
    if (k == 'pid') return pname0(x);
    if (k == 'gd') return str(godowns(db).where((y) => str(y['id']) == str(x)).firstOrNull?['name']).ifEmpty(str(x));
    if (_MONEY.contains(k)) return money(x);
    if (k == 'gst' || k == 'discPct') return '${numStr(n0(x))}%';
    return str(x);
  }

  for (final e in v.entries) {
    final k = e.key, x = e.value;
    if (_SKIP.contains(k) || k.startsWith('_') || x == null || x is Map || x is List) continue;
    if (str(x).trim().isEmpty) continue;
    final s = str(x);
    if (s.startsWith('data:')) continue;
    final label = _LABELS[k] ?? _pretty(k);
    if (seen.contains(label)) continue;
    seen.add(label);
    out.add([label, val(k, x)]);
  }
  final ls = maps(v['lines']);
  for (var i = 0; i < ls.length && module != 'general'; i++) {
    final l = ls[i];
    out.add(['Line ${i + 1}', [str(l['head']).ifEmpty(pname(db, l['to'] ?? l['party'])), if (truthy(l['amt'])) money(l['amt'])].where((t) => t.isNotEmpty).join(' · ')]);
  }
  return out;
}

String _pretty(String k) {
  final w = k.replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}').replaceAll('_', ' ');
  return w.isEmpty ? k : w[0].toUpperCase() + w.substring(1).toLowerCase();
}
