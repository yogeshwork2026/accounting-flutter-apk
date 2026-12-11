// Round 46: Pending / Approved / Deleted tabs on Receipt, Payment, Expense, Income, Transfer, General Entry and
// Quotations – the same three tabs as Challans and Purchases.
//
//   Pending   – a Manager's new entry or edit, waiting for the Admin (round 45 approvals). It is not in the books yet:
//               no balance, ledger, stock or report counts it. View, Edit, Print, and Approve / Reject (Admin) or
//               Cancel (the Manager who sent it). An Admin's edit saves it straight into the books (approved with the
//               Admin's changes); a Manager's edit sends it again as a new request.
//   Approved  – the entries in the books: the page's list as before (View, Edit, Delete, Print).
//   Deleted   – (Admin) entries deleted in the last 7 days, removed from the books. Restore puts the same entry back
//               (same date, accounts and amount). After 7 days they are removed for good by the server.
//
// Challans, Sales and Purchases keep their own tabs; a Manager's edit of an approved one is listed on their Pending tab
// too (QueuedRequests).
import 'package:flutter/material.dart';

import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/store.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'books.dart' show HeadEntryForm;
import 'common.dart';
import 'doc.dart' show openDoc;
import 'details.dart' show needEntry;
import 'payments.dart' show ReceiptForm, PaymentForm, openEditRcpt, openEditPay, openRcptView, openPayView, rcptRow;
import 'list_tools.dart';
import 'print.dart' show openPrint, openVoucherPrint, shareDoc;
import 'purchases.dart' show openPurchaseForm, needPurchase;
import 'statement.dart' show openBottomForm;
import 'transfers.dart' show TransferForm, GeneralEntryForm, geLinesOf, geFromsOf, geFromText, geLineText, geJLinesOf;

/// round 69: a Debit / Credit general entry (saved, or a request waiting for approval)
bool _isJ(M e) => truthy(e['journal']) || e['dr'] is List || e['cr'] is List;
String _jName(M db, M l) => switch (str(l['kind'])) {
      'party' => '${pname(db, l['to'])}${str(l['bill']).isEmpty ? '' : ' (${str(l['bill']).toUpperCase() == 'GST' ? 'GST' : 'STP'})'}', // round 70
      'bank' => acc(db, l['acct']),
      _ => '${str(l['head'])} (${l['kind']})',
    };

/// the modules that get these tabs, and the word for one entry
const ENTRY_TAB_WORD = {
  'receipt': 'receipt',
  'payment': 'payment',
  'expense': 'expense',
  'income': 'income',
  'transfer': 'transfer',
  'general': 'general entry',
  'quote': 'quotation',
};

Widget _twoLine(String a, String b) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(a),
      if (b.isNotEmpty) Text(b, style: ts(size: 11.5, color: C.mu)),
    ]);
String _when(dynamic at) => truthy(at) ? '${fmtD(istYmd(at))} ${istTime(at)}' : '';
String _days(dynamic purgeOn) {
  final t = DateTime.tryParse(str(purgeOn));
  if (t == null) return '';
  final d = t.difference(DateTime.now()).inHours / 24;
  final n = d.ceil().clamp(0, 7);
  return n <= 0 ? 'Removed today' : '$n day${n == 1 ? '' : 's'} left';
}

/// the Pending approval / Approved / All / Deleted tabs of a page ([approved] is the page itself). Round 47: the page
/// draws the tabs under its own search row (EntryTabs.of(context).bar) and shows the tab's list with its own
/// filters, so the filters, PDF and Share work the same on every tab – the same layout as the Challans page.
class EntryTabs extends StatefulWidget {
  final String module;
  final Widget approved;
  final M? nav;
  const EntryTabs({super.key, required this.module, required this.approved, this.nav});
  @override
  State<EntryTabs> createState() => EntryTabsState();

  /// the tabs around this page (null: the page is used on its own, e.g. inside another page)
  static EntryTabsState? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_TabsScope>()?.s;
}

class _TabsScope extends InheritedWidget {
  final EntryTabsState s;
  final int gen;
  const _TabsScope({required this.s, required this.gen, required super.child});
  @override
  bool updateShouldNotify(_TabsScope old) => old.gen != gen;
}

class EntryTabsState extends State<EntryTabs> with Refetch {
  late String tab = const {'pending', 'deleted', 'all', 'approved'}.contains(str(widget.nav?['tab'])) ? str(widget.nav!['tab']) : 'approved';
  List<M> pend = [], del = [];
  bool pendBusy = true, delBusy = true;
  int reload = 0, _gen = 0;
  bool get admin => isAdmin(ctl.me);
  String get module => widget.module;
  String get word => ENTRY_TAB_WORD[module] ?? 'entry';

  void changed() => setS(() {
        reload++;
        _gen++;
      });
  void setTab(String t) {
    if (t == tab) return;
    setState(() {
      tab = t;
      _gen++;
    });
  }

  List<M> pending(ListFilter f) => pend.where((b) => pendMatch(module, b, f)).toList();
  List<M> deleted(ListFilter f) => del.where((r) => delMatch(r, f)).toList();

  /// row 3: the tabs with their counts (the Approved count is the page's own list total)
  Widget bar({required int approved, required ListFilter f}) {
    final p = pending(f).length, d = deleted(f).length;
    return TabsBar(
      v: tab,
      c: setTab,
      o: [
        ['pending', '${isPhone(context) ? 'Pending' : 'Pending approval'} ($p)', 'Clock'],
        ['approved', 'Approved ($approved)', 'CheckCircle'],
        ['all', 'All (${approved + p})', 'Receipt'],
        if (admin) ['deleted', 'Deleted ($d)', 'Trash'],
      ],
    );
  }

  /// the list of the Pending or Deleted tab (null on Approved / All: the page shows its own list; on All the
  /// pending ones come first, see [pendingOnAll])
  Widget? body(ListFilter f) {
    if (tab == 'pending') return PendingRequests(module: module, rows: pending(f), loading: pendBusy && pend.isEmpty, onChanged: changed);
    if (tab == 'deleted' && admin) return DeletedEntries(module: module, rows: deleted(f), loading: delBusy && del.isEmpty, onChanged: changed);
    return null;
  }

  /// the All tab: the pending entries above the approved ones (nothing when none waits)
  Widget pendingOnAll(ListFilter f) {
    if (tab != 'all') return const SizedBox.shrink();
    final l = pending(f);
    if (l.isEmpty) return const SizedBox.shrink();
    return PendingRequests(module: module, rows: l, onChanged: changed, compact: true);
  }

  /// the PDF / Share rows of the Pending, Deleted or All tab ([approved]: the page's approved rows as
  /// [date, no, party / details, amount])
  (List<String>, List<List<dynamic>>) pdf(ListFilter f, {List<List<dynamic>> approved = const []}) {
    const head = ['Date', 'No', 'Party / details', 'Amount', 'Status', 'By'];
    if (tab == 'deleted') {
      return (head, [for (final r in deleted(f)) [str(r['date']), str(r['no']), delWhat(r), r['amount'] == null ? '' : n0(r['amount']), 'Deleted', str(r['deletedBy'])]]);
    }
    final p = [for (final b in pending(f)) pendPdfRow(module, b)];
    if (tab == 'pending') return (head, p);
    return (head, [...p, for (final a in approved) [...a, 'Approved', '']]);
  }

  String get tabName => switch (tab) { 'pending' => 'Pending approval', 'deleted' => 'Deleted (last 7 days)', 'all' => 'All', _ => 'Approved' };

  @override
  Widget build(BuildContext context) {
    want('pend', '$reload/${store.dataVersion}', // round 104: also after a delete / save anywhere
         () async {
      try {
        final r = await Api.api('/approvals', params: {'status': 'Pending', 'module': module});
        setS(() {
          pend = maps(r is Map ? r['rows'] : r);
          _gen++;
        });
      } catch (_) {
      } finally {
        setS(() => pendBusy = false);
      }
    });
    if (admin) {
      want('del', '$reload/${store.dataVersion}', // round 104: a General Entry deleted from the list shows here at once
         () async {
        try {
          final r = await Api.api('/trash', params: {'module': module});
          setS(() {
            del = maps(r is Map ? r['rows'] : r);
            _gen++;
          });
        } catch (_) {
        } finally {
          setS(() => delBusy = false);
        }
      });
    }
    return _TabsScope(s: this, gen: _gen, child: widget.approved);
  }
}

/// the request's entry (what it would save)
M pendEntry(M b) => asMap(b['entry']);

/// the parties (P:id) an entry touches
List<String> entryParties(M e) => [
      for (final k in const ['dr', 'cr', 'from', 'to', 'party']) if (truthy(e[k])) str(e[k]),
      for (final l in maps(e['lines'])) if (truthy(l['to'])) str(l['to']),
    ];

bool pendMatch(String module, M b, ListFilter f) {
  final e = pendEntry(b);
  return f.match(
    date: str(e['date']).ifEmpty(str(b['at'])),
    parties: entryParties(e),
    bill: str(e['bill']),
    cat: str(e['cat']),
    text: [b['summary'], b['by'], e['ref'], e['vno'], e['no'], e['nar'], e['cat'], e['chq'], b['amount']].map(str).join(' '),
  );
}

bool delMatch(M r, ListFilter f) {
  final v = asMap(r['view']);
  return f.match(
    date: str(r['date']),
    parties: [str(r['party']), ...entryParties(v)],
    bill: str(v['bill']),
    cat: str(v['cat']),
    text: [r['no'], r['partyName'], v['nar'], v['cat'], r['amount'], r['deletedBy']].map(str).join(' '),
  );
}

/// party (or account / category) of an entry, for its row
String entryWho(String module, M e) {
  final db = store.db ?? {};
  String a(dynamic x) => truthy(x) ? acc(db, x) : '';
  return switch (module) {
    'receipt' => a(e['cr']),
    'payment' => a(e['dr']),
    'expense' || 'income' => str(e['cat']).ifEmpty(module == 'expense' ? 'Expense' : 'Income'),
    'transfer' => [a(e['cr']), a(e['dr'])].where((x) => x.isNotEmpty).join(' → '),
    // round 50: the lines can be parties and expense categories
    // round 68: From expense lines and income lines by their category
    'general' when _isJ(e) => 'Dr ${[for (final l in geJLinesOf(e).where((l) => l['side'] == 'dr')) _jName(db, l)].join(', ')} / Cr ${[for (final l in geJLinesOf(e).where((l) => l['side'] == 'cr')) _jName(db, l)].join(', ')}',
    'general' => [[for (final x in geFromsOf(e)) geFromText(db, x)].join(', '), [for (final l in geLinesOf(e)) geLineText(db, l)].join(', ')].where((x) => x.isNotEmpty).join(' → '),
    'quote' => pname(db, e['party']),
    _ => a(e['cr'] ?? e['dr']),
  };
}

String entryNo(M e) => str(e['vno'] ?? e['ref'] ?? e['no']);

List<dynamic> pendPdfRow(String module, M b) {
  final e = pendEntry(b);
  return [str(e['date']).ifEmpty(istYmd(b['at'])), entryNo(e), entryWho(module, e).ifEmpty(str(b['summary'])), b['amount'] == null ? '' : n0(b['amount']), str(b['action']) == 'add' ? 'Pending (new)' : 'Pending (edit)', str(b['by'])];
}

/// the party, or (an expense / income / transfer) its category or accounts and note, of a deleted entry
String delWhat(M r) {
  final v = asMap(r['view']);
  final db = store.db ?? {};
  final bits = <String>[
    if (truthy(r['partyName'])) str(r['partyName']),
    if (!truthy(r['partyName']) && str(v['type']) == 'Contra') '${acc(db, v['cr'])} → ${acc(db, v['dr'])}',
    if (!truthy(r['partyName']) && truthy(v['cat'])) str(v['cat']),
    if (truthy(v['nar'])) str(v['nar']),
  ];
  return bits.isEmpty ? '–' : bits.join(' · ');
}

// ───────────────────────── Pending ─────────────────────────

/// a Manager's requests of one module that wait for the Admin (the Admin sees everyone's, a Manager their own).
/// [compact]: the short list on the Pending tab of Challans / Sales / Purchases (shown only when there is one).
/// Round 47: [rows] given (the Pending / All tab of a page): those rows, filtered by the page; otherwise they are loaded
/// here. Every row has the same ⋮ menu as a challan on a phone (View, Edit, Print, Share, Approve, Reject, Delete).
class PendingRequests extends StatefulWidget {
  final String module;
  final VoidCallback? onChanged;
  final bool compact;
  final List<M>? rows;
  final bool loading;
  const PendingRequests({super.key, required this.module, this.onChanged, this.compact = false, this.rows, this.loading = false});
  @override
  State<PendingRequests> createState() => _PendingRequestsState();
}

class _PendingRequestsState extends State<PendingRequests> with Refetch {
  List<M> own = [];
  List<M> get rows => widget.rows ?? own;
  bool ownBusy = true;
  bool get busy => widget.rows != null ? widget.loading : ownBusy;
  int reload = 0;
  final Set<String> working = {};
  bool get admin => isAdmin(ctl.me);
  String get word => ENTRY_TAB_WORD[widget.module] ?? (widget.module == 'purchase' ? 'purchase' : widget.module == 'sales' ? 'sale' : 'challan');
  bool get full => ENTRY_TAB_WORD.containsKey(widget.module); // View / Edit / Print with the module's own forms
  // round 72: Edit also opens a Manager's waiting purchase edit in the Purchase form
  bool get canEdit => full || widget.module == 'purchase';

  void _changed() {
    setS(() => reload++);
    widget.onChanged?.call();
  }

  Future<void> _act(M b, String what, {M? body, required String okMsg}) async {
    final id = str(b['batch']);
    setState(() => working.add(id));
    try {
      await Api.api('/approvals/$id/$what', method: 'POST', body: body ?? {});
      notify(okMsg, 'ok');
      if (what == 'approve') await store.up();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not $what this $word');
    } finally {
      if (mounted) setState(() => working.remove(id));
      _changed();
    }
  }

  Future<void> _approve(M b) async {
    if (widget.module == 'general') {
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
        await _act(b, 'approve', okMsg: 'Approved – saved in the books. It is on the Approved tab now.');
        return;
      }
    }
    if (!await askConfirm('Approve this $word by ${str(b['by'])}?\n\n${str(b['summary'])}\n\nIt is saved in the books now: balances and ledgers change.', title: 'Approve', okText: 'Approve', danger: false)) return;
    await _act(b, 'approve', okMsg: 'Approved – saved in the books. It is on the Approved tab now.');
  }

  Future<void> _reject(M b) async {
    final note = await askPrompt('Why is it rejected? (optional – ${str(b['by'])} sees this note)', title: 'Reject $word', placeholder: 'Reason', okText: 'Reject');
    if (note == null) return;
    await _act(b, 'reject', body: {'note': note.trim()}, okMsg: 'Rejected – nothing was saved');
  }

  Future<void> _cancel(M b) async {
    if (!await askConfirm('Delete this request?\n\n${str(b['summary'])}\n\nNothing of it was saved in the books.', title: 'Delete request', okText: 'Delete')) return;
    await _act(b, 'cancel', okMsg: 'Request deleted – nothing was saved');
  }

  Future<M?> _detail(M b) async {
    try {
      return asMap(await Api.api('/approvals/${b['batch']}'));
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not open this request');
      return null;
    }
  }

  Future<void> _view(M b) async {
    final d = await _detail(b);
    if (d == null || !mounted) return;
    await openModal((ctx) => RequestView(d: d, module: widget.module), title: '${str(d['label'])} · ${str(d['action']) == 'add' ? 'new' : 'edit'} · waiting for approval', maxWidth: 720);
  }

  Future<void> _print(M b, {bool share = false}) async {
    final d = await _detail(b);
    if (d == null) return;
    final m = mainPart(d);
    if (m == null) return notify('Nothing to print');
    Future<void> go() => printEntry(widget.module, {...asMap(m['now']), ...asMap(m['data'])}, parts: maps(d['parts']), pending: true);
    await (share ? shareDoc(go) : go());
  }

  Future<void> _edit(M b) async {
    final d = await _detail(b);
    if (d == null || !mounted) return;
    Api.replaces = str(b['batch']);
    try {
      await editRequest(widget.module, d);
    } finally {
      Api.replaces = null;
      await DataLayer.whenSaved();
      _changed();
    }
  }

  Widget _actions(M b) {
    final id = str(b['batch']);
    if (working.contains(id)) return SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: C.ac));
    final mine = str(b['userId']) == str(ctl.me?['id']);
    final edit = canEdit && (admin || mine) && str(b['action']) != 'delete';
    return Wrap(spacing: 6, runSpacing: 6, children: [
      Btn('View', icon: 'Eye', sm: true, onTap: () => _view(b)),
      if (edit) Btn('Edit', icon: 'Pencil', sm: true, onTap: () => _edit(b)),
      if (full) Btn('Print', icon: 'Printer', sm: true, onTap: () => _print(b)),
      if (full) Btn('Share', icon: 'Share2', sm: true, tip: 'Share as PDF', onTap: () => _print(b, share: true)),
      if (admin) Btn.primary('Approve', icon: 'Check', sm: true, onTap: () => _approve(b)),
      if (admin) Btn.bad('Reject', icon: 'X', sm: true, onTap: () => _reject(b)),
      // round 72: the Admin can Delete a waiting request too (nothing of it is saved)
      if (admin || mine) Btn.bad('Delete', icon: 'Trash', sm: true, tip: 'Delete this request (nothing was saved)', onTap: () => _cancel(b)),
    ]);
  }

  Widget _what(M b) {
    final parts = maps(b['parts']);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(str(b['summary']), style: ts(w: FontWeight.w600, height: 1.35)),
      if (parts.length > 1)
        for (final p in parts.skip(1).where((p) => !truthy(p['minor'])))
          Padding(padding: const EdgeInsets.only(top: 2), child: Text('+ ${str(p['summary'])}', style: ts(size: 12, color: C.mu))),
      if (truthy(b['error'])) Padding(padding: const EdgeInsets.only(top: 3), child: Text(str(b['error']), style: ts(size: 12, color: C.bad))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.rows == null) {
      final key = jsonOf([widget.module, reload]);
      want('list', key, () async {
        setS(() => ownBusy = true);
        try {
          final r = await Api.api('/approvals', params: {'status': 'Pending', 'module': widget.module});
          if (still('list', key)) setS(() => own = maps(r is Map ? r['rows'] : r));
        } catch (e) {
          if (!widget.compact) notify(e is ApiError ? e.message : 'Could not load the pending ${word}s');
        } finally {
          setS(() => ownBusy = false);
        }
      });
    }
    final l = rows;
    if (widget.compact && l.isEmpty) return const SizedBox();
    final list = Tbl(
      pageRows: true, // round 66: page numbers on the desktop app
      loading: busy && l.isEmpty,
      empty: 'Nothing waiting for approval',
      h: const ['Date', 'No', 'Party', 'Details', 'Amount', 'By', 'Status', ''],
      cardKeys: const ['No', 'Date', 'By', 'Status'],
      onRow: (i) => _view(l[i]),
      rows: [
        for (final b in l)
          () {
            final e = pendEntry(b);
            final who = full ? entryWho(widget.module, e) : '';
            return [
              _twoLine(fmtD(str(e['date']).ifEmpty(istYmd(b['at']))), 'sent ${_when(b['at'])}'),
              Text(entryNo(e).ifEmpty(str(b['action']) == 'add' ? 'New' : '–'), style: ts(w: FontWeight.w600)),
              who.isEmpty ? str(b['by']) : who,
              ConstrainedBox(constraints: const BoxConstraints(minWidth: 200, maxWidth: 420), child: _what(b)),
              b['amount'] == null ? '–' : money(b['amount']),
              Who(str(b['by'])),
              toneTag(str(b['action']) == 'add' ? 'Pending · new' : 'Pending · edit', 'warn', icon: 'Clock'),
              _actions(b),
            ];
          }(),
      ],
    );
    if (widget.compact) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: AppCard(
          title: widget.rows != null
              ? 'Waiting for approval (${l.length})'
              : admin
              ? 'Edits waiting for your approval (${l.length})'
              : 'Your edits waiting for the admin (${l.length})',
          ic: 'Clock',
          child: list,
        ),
      );
    }
    final intro = admin
        ? 'New ${word}s and edits made by Managers. They are not in the books (balances, ledgers, reports) until you approve them.'
        : 'Your new ${word}s and edits waiting for the admin. They count once the admin approves them.';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(intro, style: ts(size: Z.fsXs, color: C.mu))),
      isPhone(context) ? list : AppCard(child: list),
    ]);
  }
}

/// the main call of a request (not the small follow-ups such as a challan's paid figure)
M? mainPart(M d) {
  final parts = maps(d['parts']);
  return parts.where((p) => !truthy(p['minor'])).firstOrNull ?? parts.firstOrNull;
}

/// what a request would save, as label / value lines (with what is saved now, for an edit)
class RequestView extends StatelessWidget {
  final M d;
  final String module;
  const RequestView({super.key, required this.d, required this.module});

  @override
  Widget build(BuildContext context) {
    final m = mainPart(d) ?? {};
    final data = asMap(m['data']), now = asMap(m['now']);
    final edit = str(m['action']) != 'add';
    final a = entryLines(module, data, parts: maps(d['parts'])), b = edit && now.isNotEmpty ? entryLines(module, now) : <List<String>>[];
    final bMap = {for (final x in b) x[0]: x[1]};
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text(str(d['summary']), style: ts(w: FontWeight.w600)),
      Padding(padding: const EdgeInsets.only(top: 2, bottom: 10), child: Text('Sent by ${str(d['by'])} · ${_when(d['at'])} · not in the books until it is approved', style: ts(size: 12, color: C.mu))),
      Tbl(
        phoneTable: true,
        h: edit && b.isNotEmpty ? const ['', 'Now', 'After approval'] : const ['Field', 'Value'],
        rows: [
          for (final x in a)
            if (edit && b.isNotEmpty)
              [
                Text(x[0], style: ts(color: C.mu)),
                bMap[x[0]] ?? '–',
                Text(x[1], style: ts(w: (bMap[x[0]] ?? '') != x[1] ? FontWeight.w700 : FontWeight.w400, color: (bMap[x[0]] ?? '') != x[1] ? C.warn : C.tx)),
              ]
            else
              [Text(x[0], style: ts(color: C.mu)), x[1]],
        ],
      ),
      if (module == 'quote' && maps(data['items']).isNotEmpty) ...[
        const SizedBox(height: 10),
        Tbl(
          phoneTable: true,
          h: const ['Product', 'Qty', 'Rate'],
          rows: [for (final i in maps(data['items'])) [pname0(i['pid'] ?? i['product']), numStr(n0(i['qty'])), money(i['rate'])]],
        ),
      ],
      const SizedBox(height: 10),
      Align(alignment: Alignment.centerRight, child: Btn('Close', onTap: () => Navigator.of(context).pop())),
    ]);
  }
}

String pname0(dynamic pid) {
  final db = store.db;
  if (db == null) return str(pid);
  return str(productsOf(db).where((p) => eqId(p['id'], pid)).firstOrNull?['name']).ifEmpty(str(pid));
}

/// label / value lines of an entry (app format) – the View and the Print of the Pending and Deleted tabs
List<List<String>> entryLines(String module, M v, {List<M> parts = const []}) {
  final db = store.db ?? {};
  String a(dynamic x) => truthy(x) ? acc(db, x) : '–';
  if (module == 'general' && _isJ(v)) {
    // round 69: the Credit lines, then the Debit lines, each with its amount
    final ls = geJLinesOf(v), t = r2(sum(ls.where((l) => l['side'] == 'dr'), (l) => n0(l['amt'])));
    return [
      ['Date', fmtD(v['date'])],
      if (truthy(v['no'])) ['Entry no', str(v['no'])],
      for (final (i, l) in ls.where((l) => l['side'] == 'cr').indexed) ['${i + 1}. Credit (Cr) – To', '${_jName(db, l)} · ${money(n0(l['amt']))}'],
      for (final (i, l) in ls.where((l) => l['side'] == 'dr').indexed) ['${i + 1}. Debit (Dr) – By', '${_jName(db, l)} · ${money(n0(l['amt']))}'],
      ['Total', 'Dr ${money(t)} = Cr ${money(t)}'],
      if (truthy(v['bill'])) ['Account', str(BILLS[v['bill']] ?? v['bill'])],
      if (truthy(v['cat'])) ['Group', str(v['cat'])],
      ['Narration', str(v['nar']).ifEmpty('–')],
    ];
  }
  if (module == 'general') {
    // round 60: the From parties on top, then the To parties / expenses, each with its amount
    final lines = geLinesOf(v), fs = geFromsOf(v);
    final tot = lines.length > 1 ? r2(sum(lines, (l) => n0(l['amt']))) : n0(v['amt']);
    return [
      ['Date', fmtD(v['date'])],
      if (truthy(v['no'])) ['Entry no', str(v['no'])],
      if (fs.length > 1)
        for (var i = 0; i < fs.length; i++) ['${i + 1}. From ${fs[i]['kind'] == 'expense' ? 'expense' : 'party'}', '${geFromText(db, fs[i])} · ${money(n0(fs[i]['amt']))}']
      else if (fs.length == 1 && fs.first['kind'] == 'expense')
        ['From expense', geFromText(db, fs.first)]
      else
        ['From party', pname(db, v['from'])],
      ['Amount', money(truthy(v['amt']) ? v['amt'] : tot)],
      if (lines.length > 1)
        for (var i = 0; i < lines.length; i++)
          [
            '${i + 1}. ${lines[i]['kind'] == 'expense' ? 'Expense' : lines[i]['kind'] == 'income' ? 'Income' : 'To party'}',
            '${lines[i]['kind'] == 'expense' || lines[i]['kind'] == 'income' ? str(lines[i]['head']) : pname(db, lines[i]['to'])} · ${money(n0(lines[i]['amt']))}',
          ]
      else if (lines.isNotEmpty)
        lines.first['kind'] == 'expense' ? ['Expense', str(lines.first['head'])] : lines.first['kind'] == 'income' ? ['Income', str(lines.first['head'])] : ['To party', pname(db, lines.first['to'])],
      if (truthy(v['bill'])) ['Account', str(BILLS[v['bill']] ?? v['bill'])],
      if (truthy(v['cat'])) ['Group', str(v['cat'])],
      ['Narration', str(v['nar']).ifEmpty('–')],
    ];
  }
  if (module == 'quote') {
    return [
      ['Date', fmtD(v['date'])],
      if (truthy(v['no'])) ['Quotation no', str(v['no'])],
      ['Party', pname(db, v['party'])],
      ['Bill', str(BILLS[v['bill']] ?? v['bill'])],
      ['Items', '${maps(v['items']).length}'],
      ['Total', money(v['total'] ?? total(v))],
    ];
  }
  final t = str(v['type']);
  final payRows = parts.where((p) => asMap(p['data'])['type'] == 'Payment').map((p) => asMap(p['data'])).toList();
  return [
    ['Date', fmtD(v['date'])],
    if (truthy(v['ref'] ?? v['vno'])) [t == 'Payment' ? 'Voucher no' : 'Number', str(t == 'Payment' ? (v['vno'] ?? v['ref']) : (v['ref'] ?? v['vno']))],
    if (t == 'Receipt') ...[
      ['Received from', a(v['cr'])],
      ['Received in', a(v['dr'])],
    ] else if (t == 'Payment') ...[
      ['Paid to', a(v['dr'])],
      if (payRows.length > 1) for (final p in payRows) ['Paid from', '${a(p['cr'])} · ${money(p['amt'])}'] else ['Paid from', a(v['cr'])],
      if (truthy(v['against'])) ['Against', v['against'] == 'INV' ? 'Invoice ${str(v['ref'])}' : v['against'] == 'OB' ? 'Opening balance' : 'On account'],
    ] else if (t == 'Expense') ...[
      ['Category', str(v['cat']).ifEmpty('–')],
      ['Paid from', a(v['cr'])],
    ] else if (t == 'Income') ...[
      ['Category', str(v['cat']).ifEmpty('–')],
      ['Received in', a(v['dr'])],
    ] else if (t == 'Contra') ...[
      ['From account', a(v['cr'])],
      ['To account', a(v['dr'])],
    ],
    ['Amount', money(payRows.length > 1 ? sum(payRows, (p) => n0(p['amt'])) : n0(v['amt']))],
    if (truthy(v['bill'])) ['Account', str(BILLS[v['bill']] ?? v['bill'])],
    if (truthy(v['chq'])) ['Cheque no', str(v['chq'])],
    ['Narration', str(v['nar']).ifEmpty('–')],
  ];
}

/// print an entry of these modules (Pending: the request as it would be saved; Deleted: the entry as it was)
Future<void> printEntry(String module, M v, {List<M> parts = const [], bool pending = false, bool deleted = false}) async {
  // round 119: a receipt's paper shows what it cleared – its customer's rows; the other papers need no book
  if (module == 'receipt' && !await store.need(parties: [str(v['cr']).replaceFirst(RegExp('^P:', caseSensitive: false), '')])) return;
  final db = store.db!;
  if (module == 'receipt') return openRcptView(rcptRow(v, allocations(db)));
  if (module == 'payment') return openPayView(v);
  if (module == 'quote') return openPrint({...v, 'status': str(v['status']).ifEmpty('Open')}, 'quote');
  final lines = entryLines(module, v, parts: parts);
  final title = switch (module) { 'expense' => 'EXPENSE VOUCHER', 'income' => 'INCOME VOUCHER', 'transfer' => 'TRANSFER VOUCHER', _ => 'GENERAL ENTRY' };
  final no = str(v['no'] ?? v['ref'] ?? v['vno']);
  final party = module == 'general' ? pname(db, v['from']) : '';
  return openVoucherPrint(
    name: no.ifEmpty(title.toLowerCase().replaceAll(' ', '-')),
    title: title,
    tag: pending ? 'WAITING FOR APPROVAL' : deleted ? 'DELETED' : str(BILLS[v['bill']] ?? '').toUpperCase(),
    meta: [
      if (no.isNotEmpty) ['No', no],
      ['Date', fmtD(v['date'])],
    ],
    partyLbl: module == 'general' ? 'Paid by' : 'Details',
    partyLines: module == 'general' ? [party] : [for (final l in lines.where((l) => l[0] != 'Date' && l[0] != 'Amount' && l[0] != 'Narration')) '${l[0]}: ${l[1]}'],
    sideLbl: 'Narration',
    sideLines: [str(v['nar']).ifEmpty('–')],
    head: module == 'general' ? ['', ''] : null,
    rows: module == 'general' ? [for (final l in lines.where((l) => l[0] != 'Date' && l[0] != 'Narration')) [l[0], l[1]]] : const [],
    amount: n0(v['amt']),
    sign: 'Authorised signature',
  );
}

/// open the module's own form filled with the request. Saving it closes the request (Api.replaces): the Admin's save
/// goes straight into the books, a Manager's is sent again for approval.
/// round 87: [alter] – the Approvals page's Alter: the save changes the waiting request (Api.alters), it is approved after
Future<void> editRequest(String module, M d, {bool alter = false}) async {
  final m = mainPart(d);
  if (m == null) return;
  final data = asMap(m['data']), now = asMap(m['now']);
  final add = str(m['action']) == 'add';
  final target = str(m['targetId']);
  // a new entry: the form makes a new one (no id); an edit: the saved entry with the requested changes
  final M v = add ? ({...data}..remove('id')) : {...now, ...data, 'id': target};
  // round 120: only the rows the form works on – the purchase and its supplier, the entry and its parties, the
  // quotation's party (each form loads a party picked on it by itself)
  final ok = switch (module) {
    'purchase' => await needPurchase({'key': target, 'id': target, 'sup': data['sup'] ?? now['sup']}),
    'quote' => await store.need(parties: [if (truthy(v['party'])) v['party'], if (truthy(now['party'])) now['party']]),
    _ => await needEntry({...now, ...data, 'id': add ? '' : target}),
  };
  if (!ok) return;
  final word = ENTRY_TAB_WORD[module] ?? module;
  final title = alter
      ? 'Alter ${add ? 'new ' : ''}$word · ${str(d['by']).ifEmpty('request')} (then approve)'
      : add
      ? 'Edit new $word (waiting for approval)'
      : 'Edit $word (waiting for approval)';
  switch (module) {
    // round 72: a Manager's edit of a purchase – the Purchase form with the requested values over the saved purchase
    case 'purchase':
      if (target.isEmpty || purchaseInvoices(store.db!).every((p) => p['key'] != target)) return notify('This purchase is not there any more');
      await openPurchaseForm(init: {'key': target, 'id': target}, over: data, title: alter ? title : 'Edit purchase (waiting for approval)');
    case 'expense' || 'income':
      await openBottomForm(title, (ctx, close) => HeadEntryForm(kind: module == 'income' ? 'Income' : 'Expense', init: v, onSaved: (_) => close(), onCancel: close));
    case 'transfer':
      await openBottomForm(title, (ctx, close) => TransferForm(init: v, onSaved: close, onCancel: close));
    case 'general':
      await openBottomForm(title, (ctx, close) => GeneralEntryForm(init: v, onSaved: (_) => close(), onCancel: close));
    case 'quote':
      await openDoc('quote', init: v);
    case 'receipt':
      if (add) {
        final cr = str(v['cr']);
        await openModal(
          (ctx) => ReceiptForm(
            init: {
              'party': cr.startsWith('P:') ? cr.substring(2) : '',
              'bill': str(v['bill']).ifEmpty('GST'),
              'date': str(v['date']).ifEmpty(today()),
              'amt': numStr(n0(v['amt'])),
              'mode': str(v['dr']).ifEmpty('Cash'),
              'chq': str(v['chq']),
              'note': str(v['nar']),
            },
            done: () => Navigator.of(ctx).pop(),
          ),
          title: title,
          maxWidth: 760,
        );
      } else {
        await openEditRcpt(rcptRow(v, allocations(store.db!)));
      }
    case 'payment':
      if (add) {
        final dr = str(v['dr']);
        final pays = maps(d['parts']).map((p) => asMap(p['data'])).where((x) => x['type'] == 'Payment').toList();
        await openModal(
          (ctx) => PaymentForm(
            init: {
              'party': dr.startsWith('P:') ? dr.substring(2) : '',
              'date': str(v['date']).ifEmpty(today()),
              'against': v['against'] == 'INV' && truthy(v['ref'])
                  ? 'I:${v['ref']}'
                  : v['against'] == 'OB'
                  ? 'OB:${str(v['bill']).ifEmpty('GST')}'
                  : 'ACC',
              'bill': str(v['bill']).ifEmpty('GST'),
              'rows': [for (final p in (pays.isEmpty ? [v] : pays)) <String, dynamic>{'m': str(p['cr']), 'amt': numStr(n0(p['amt']))}],
              'chq': str(v['chq']),
              'note': str(v['nar']),
            },
            done: () => Navigator.of(ctx).pop(),
          ),
          title: title,
          maxWidth: 760,
        );
      } else {
        await openEditPay(v);
      }
  }
}

// ───────────────────────── Deleted ─────────────────────────

/// entries of one module deleted in the last 7 days (Admin); Restore puts one back in the books. Round 47: the rows come
/// from the page's tabs (filtered by the page); the same ⋮ menu on a phone (View, Print, Share, Restore).
class DeletedEntries extends StatefulWidget {
  final String module;
  final VoidCallback? onChanged;
  final List<M> rows;
  final bool loading;
  const DeletedEntries({super.key, required this.module, this.onChanged, this.rows = const [], this.loading = false});
  @override
  State<DeletedEntries> createState() => _DeletedEntriesState();
}

class _DeletedEntriesState extends State<DeletedEntries> {
  final Set<String> working = {};
  String get word => ENTRY_TAB_WORD[widget.module] ?? 'entry';

  Future<void> _restore(M r) async {
    if (!await askConfirm('Restore $word ${str(r['no']).ifEmpty('')} of ${money(r['amount'])}?\n\nIt goes back into the books as it was: balances and ledgers count it again.', title: 'Restore', okText: 'Restore', danger: false)) return;
    final id = str(r['id']);
    setState(() => working.add(id));
    try {
      final res = await Api.api('/trash/$id/restore', method: 'POST', body: {});
      final m = asMap(res);
      notify(m['moved'] == true ? 'Restored as ${m['no']} – its old number was used meanwhile' : 'Restored – it is on the Approved tab again', 'ok');
      await store.up();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not restore');
    } finally {
      if (mounted) setState(() => working.remove(id));
      widget.onChanged?.call();
    }
  }

  void _view(M r) => openModal(
        (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('Deleted by ${str(r['deletedBy']).ifEmpty('–')} · ${_when(r['deletedAt'])} · ${_days(r['purgeOn'])}', style: ts(size: 12, color: C.bad)),
          const SizedBox(height: 8),
          Tbl(phoneTable: true, h: const ['Field', 'Value'], rows: [for (final x in entryLines(widget.module, asMap(r['view']))) [Text(x[0], style: ts(color: C.mu)), x[1]]]),
          const SizedBox(height: 10),
          Align(alignment: Alignment.centerRight, child: Btn('Close', onTap: () => Navigator.of(ctx).pop())),
        ]),
        title: 'Deleted $word ${str(r['no'])}',
        maxWidth: 640,
      );

  Widget _actions(M r) {
    if (working.contains(str(r['id']))) return SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: C.ac));
    final hasView = asMap(r['view']).isNotEmpty;
    return Wrap(spacing: 6, runSpacing: 6, children: [
      if (hasView) Btn('View', icon: 'Eye', sm: true, onTap: () => _view(r)),
      if (hasView) Btn('Print', icon: 'Printer', sm: true, onTap: () => printEntry(widget.module, asMap(r['view']), deleted: true)),
      if (hasView) Btn('Share', icon: 'Share2', sm: true, tip: 'Share as PDF', onTap: () => shareDoc(() => printEntry(widget.module, asMap(r['view']), deleted: true))),
      Btn.primary('Restore', icon: 'RotateCcw', sm: true, onTap: () => _restore(r)),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.rows;
    final note = Text('Deleted ${word}s stay here for 7 days, then they are removed for good. They are not in the books. Restore puts one back exactly as it was.', style: ts(size: Z.fsXs, color: C.mu));
    final list = Tbl(
      pageRows: true, // round 66: page numbers on the desktop app
      loading: widget.loading,
      empty: 'Nothing deleted in the last 7 days',
      h: const ['No', 'Date', 'Party', 'Amount', 'Deleted by', 'Removed for good', 'Status', ''],
      cardKeys: const ['No', 'Date', 'Deleted by', 'Removed for good'],
      onRow: (i) => asMap(l[i]['view']).isNotEmpty ? _view(l[i]) : null,
      rows: [
        for (final r in l)
          [
            Text(str(r['no']).ifEmpty('–'), style: ts(w: FontWeight.w600)),
            fmtD(r['date']),
            ConstrainedBox(constraints: const BoxConstraints(maxWidth: 320), child: Text(delWhat(r), maxLines: 2, overflow: TextOverflow.ellipsis)),
            r['amount'] == null ? '–' : money(r['amount']),
            _twoLine(str(r['deletedBy']).ifEmpty('–'), _when(r['deletedAt'])),
            Text(_days(r['purgeOn']), style: ts(color: C.bad)),
            toneTag('Deleted', 'bad', icon: 'Trash'),
            _actions(r),
          ],
      ],
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(padding: const EdgeInsets.only(bottom: 8), child: note),
      isPhone(context) ? list : AppCard(child: list),
    ]);
  }
}

// ───────────────────────── round 47: the ⋮ actions of an approved Expense / Income / Transfer / General entry row ─────────────────────────

/// the saved entry behind a row of the Expense / Income / Transfer / General Entry list: ('voucher', the voucher) or
/// ('general', the general entry); null when it is not found
Future<(String, M)?> bookEntry(M r) async {
  if (!await needEntry(r)) return null; // round 119: the entry and its parties' rows
  final db = store.db;
  if (db == null) return null;
  Future<M?> ge({String id = '', String no = ''}) async {
    try {
      if (id.isNotEmpty) {
        final g = await Api.transfers.get(id);
        if (g is Map) return asMap(g);
      }
      if (no.isNotEmpty) {
        final l = await Api.transfers.list({'search': no, 'page': 1, 'pageSize': 20});
        return maps(l is Map ? l['rows'] : l).where((x) => str(x['no']) == no).firstOrNull;
      }
    } catch (_) {}
    return null;
  }

  if (str(r['src']) == 'general') {
    final g = await ge(id: str(r['id']));
    return g == null ? null : ('general', g);
  }
  final v = vouchersOf(db).where((x) => eqId(x['id'], r['id'])).firstOrNull;
  // a "Party to Expense" general entry shows in the expense list: its actions are those of the general entry
  if (v == null || isGE(v) || str(r['ref']).startsWith('GE-')) {
    final g = await ge(no: str(r['ref'] ?? r['no']));
    if (g != null) return ('general', g);
    return v == null ? null : ('voucher', v);
  }
  return ('voucher', v);
}

String _bookModule(String kind, M v) => switch (str(v['type'])) {
      'Expense' => 'expense',
      'Income' => 'income',
      'Contra' => 'transfer',
      _ => kind,
    };

/// Print or Share (as PDF) the voucher of a row
Future<void> bookPrint(M r, {bool share = false}) async {
  final e = await bookEntry(r);
  if (e == null) return notify('This entry was not found – reload the page');
  Future<void> go() => e.$1 == 'general' ? printEntry('general', e.$2) : printEntry(_bookModule('', e.$2), e.$2);
  await (share ? shareDoc(go) : go());
}

/// Edit a row's entry with its own form
Future<void> bookEdit(M r, VoidCallback done) async {
  final e = await bookEntry(r);
  if (e == null) return notify('This entry was not found – reload the page');
  final v = e.$2;
  if (e.$1 == 'general') {
    await openBottomForm('Edit general entry ${v['no']}', (ctx, close) => GeneralEntryForm(init: v, onSaved: (_) => close(), onCancel: close));
  } else if (str(v['type']) == 'Contra') {
    await openBottomForm('Edit transfer', (ctx, close) => TransferForm(init: v, onSaved: close, onCancel: close));
  } else {
    final t = str(v['type']);
    await openBottomForm('Edit ${t.toLowerCase()}', (ctx, close) => HeadEntryForm(kind: t, init: v, onSaved: (_) => close(), onCancel: close));
  }
  await DataLayer.whenSaved();
  done();
}

/// Delete a row's entry (it goes to the Deleted tab for 7 days)
Future<void> bookDelete(M r, VoidCallback done) async {
  final e = await bookEntry(r);
  if (e == null) return notify('This entry was not found – reload the page');
  final v = e.$2, ge = e.$1 == 'general';
  final what = ge ? 'general entry ${v['no']}' : '${str(v['type']) == 'Contra' ? 'transfer' : str(v['type']).toLowerCase()} ${str(v['ref'])}'.trim();
  if (!await askConfirm('Delete this $what of ${money(v['amt'])}?\n\nIt is taken out of the books now and stays in the Deleted tab for 7 days, where the admin can restore it.', title: 'Delete', okText: 'Delete')) return;
  try {
    if (ge) {
      await Api.transfers.remove(str(v['id']));
    } else {
      await Api.vouchers.trash(str(v['id']));
    }
    notify('Deleted – it is in the Deleted tab for 7 days', 'ok');
    await store.up();
    done();
  } catch (x) {
    notify(x is ApiError ? x.message : 'Could not delete');
  }
}
