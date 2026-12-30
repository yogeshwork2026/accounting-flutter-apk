// Port of ChallanList / ApproveForm (pages.jsx): tabbed challan list (Pending approval › Approved › All) from the server,
// with approve (optionally collecting money), delete and cancel. Print, receipts, edit, return and payment edit come with
// the Challans stage (see PORT_CHECKLIST.md).
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/store.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'details.dart';
import 'common.dart';
import 'doc.dart' show openDoc;
import 'entry_tabs.dart' show PendingRequests;
import 'print.dart';
import 'list_tools.dart';
import 'challan_activity.dart' show openChallanActivity;
import 'payments.dart' show openCollectPayment; // round 169

String timeOf(M c) {
  if (!truthy(c['at'])) return '';
  return istTime(c['at']); // round 41: IST
}

String shortMsg(M db, M s) =>
    'Insufficient stock: ${prod(db, s['pid'])['name']}${godowns(db).length > 1 ? ' in ${godowns(db).firstWhere((g) => g['id'] == s['gd'], orElse: () => {'name': s['gd']})['name']}' : ''} (only ${numStr(n0(s['have']))} ${prod(db, s['pid'])['unit']} left)';

class ChallanList extends StatefulWidget {
  final M? nav;
  final String? defaultTab;
  final int pageSize;
  final String? from, to, party;
  final bool newBtn; // the dashboard shows New challan in its filter row instead
  /// round 14: the Sales page – Sale without challan entries (direct sales) instead of challans
  final bool sales;
  const ChallanList({
    super.key,
    this.nav,
    this.defaultTab,
    this.pageSize = 10,
    this.from,
    this.to,
    this.party,
    this.newBtn = true,
    this.sales = false,
  });
  @override
  State<ChallanList> createState() => _ChallanListState();
}

class _ChallanListState extends State<ChallanList> with Refetch {
  late String tab = widget.defaultTab ?? str(widget.nav?['tab']).ifEmpty('pending');
  M fl = {'from': '', 'to': '', 'party': ''}; // round 32: from / to / party
  String bf = ''; // round 32: '' | GST | CASH
  String q = '';
  int page = 1;
  int reload = 0;
  bool busy = true /* skeleton until the first load */;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1};
  String _fk = '';
  final Set<String> _gone = {}; // round 37: deleted here, hidden until the server list comes back
  final Set<String> _back = {}; // round 37: restored here, left out of the Deleted tab at once
  String _shownView = ''; // round 37: the tab / filters whose rows are on screen
  double? _keepAt; // round 71: the Pending list's scroll position when Approve was tapped
  int _shownPage = 0, _shownDv = -1, _shownReload = -1;

  // round 34: a filter brought from the Dashboard goes INTO the normal filter bar (dates, party, bill type), so it
  // shows like any other filter and can be changed or reset there – no separate text line
  M? get nav => null;
  M? _navSeen;


  @override
  Widget build(BuildContext context) {
    final db = store.db!;
    final me = ctl.me!;
    final admin = me['role'] == 'admin', ok = admin; // round 45: approving is the Admin's
    final wn = widget.nav;
    if (wn != null && !identical(wn, _navSeen)) {
      _navSeen = wn;
      if (str(wn['from']).isNotEmpty || str(wn['to']).isNotEmpty || str(wn['party']).isNotEmpty || str(wn['bill']).isNotEmpty) {
        fl = {'from': str(wn['from']), 'to': str(wn['to']), 'party': str(wn['party'])};
        bf = str(wn['bill']);
      }
    }
    // round 32: the page's own filters (date range, customer, bill type) – not on the Dashboard's embedded list
    final party = widget.party ?? nav?['party'] ?? (truthy(fl['party']) ? fl['party'] : null),
        from = widget.from ?? nav?['from'] ?? (truthy(fl['from']) ? fl['from'] : null),
        to = widget.to ?? nav?['to'] ?? (truthy(fl['to']) ? fl['to'] : null);
    final billF = nav?['bill'] ?? (bf.isEmpty ? null : bf);
    final fk = jsonOf([tab, q, from, to, party, billF]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
      // round 44: the old list's page count goes too – the phone's "load more" must not ask for page 2 of the new
      // tab before its page 1 has come (that answer was then dropped and the list stayed empty)
      data = {...data, 'page': 1, 'pages': 1};
    }
    // round 71: the Pending tab keeps the rows it has loaded after an approve / any save (they are fetched again below),
    // so the list does not shrink back to its first page and the screen stays where it was
    // round 178: every tab does that now (Approved, All, Sales…): an edit keeps the list as it was
    page = keepPage(page);
    final key = jsonOf([page, tab, q, reload, party, from, to, billF]);
    // the page number is left out: a list that loads more rows as it scrolls goes back to page 1 after a change,
    // and that is still a refresh of the same rows
    final view = jsonOf([tab, q, party, from, to, billF]);
    want('list', key, () async {
      // round 37: a refresh after an action (approve, cancel, delete, restore, a save anywhere) keeps the rows on screen
      // and swaps them when the new ones arrive – no skeleton, no flicker. Only a new tab / page / filter shows the loader.
      final dv = store.dataVersion, rl = reload;
      final refresh = view == _shownView && (page == _shownPage || dv != _shownDv || rl != _shownReload);
      if (!refresh) setS(() => busy = true);
      // round 71: where the Pending list was scrolled to (put back once the new rows are in)
      final pos = refresh ? Scrollable.maybeOf(context)?.position : null; // round 178: every tab
      final at = _keepAt ?? (pos != null && pos.hasPixels ? pos.pixels : null);
      final status = tab == 'all' || tab == 'deleted'
          ? null
          : tab == 'pending'
          ? 'Pending'
          : tab == 'approved'
          ? 'Approved'
          : tab;
      try {
        Future<M> one(int p) async => listOf(await Api.challans.list({
          'page': p,
          'pageSize': widget.pageSize,
          'status': status,
          'search': q,
          'party': party,
          'from': from,
          'to': to,
          'bill': billF,
          'direct': widget.sales ? 'true' : 'false',
          if (tab == 'deleted') 'deleted': 'true', // round 36
          // round 89: Pending is newest first too (the latest made challan at the top) – no 'order': 'oldest'
        }));
        M d;
        if (refresh && page > 1 && (scrollPaging || phoneLayout)) { // round 178: every tab, not only Pending
          // round 71: a refresh of a Pending list scrolled down: every page on screen again, in one swap
          final parts = await Future.wait([for (var p = 1; p <= page; p++) one(p)]);
          // round 178: the challans on screen keep their order (an edited one stays where it was)
          d = {...parts.last, 'page': 1, 'rows': keepRowOrder(maps(data['rows']), [for (final x in parts) ...maps(x['rows'])])};
          final ps = n0(parts.first['pageSize']).toInt();
          final pages = n0(parts.last['pages']).toInt();
          d = {...d, 'page': math.min(page, math.max(pages, 1)), if (ps > 0) 'pageSize': ps};
        } else {
          d = await one(page);
        }
        if (still('list', key)) setS(() {
          data = d['rows'] is List && refresh && page > 1 && (scrollPaging || phoneLayout) ? d : more(data, d);
          _shownView = view;
          _shownPage = page;
          _shownDv = dv;
          _shownReload = rl;
        });
        // round 71: back to the same place on the Pending list (no jump to the top after an approve)
        if (at != null && still('list', key)) {
          _keepAt = null;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final p = mounted ? Scrollable.maybeOf(context)?.position : null;
            if (p == null || !p.hasPixels) return;
            final y = at.clamp(0.0, p.maxScrollExtent);
            if ((p.pixels - y).abs() > 1) p.jumpTo(y);
          });
        }
        // round 31: the other tabs' first page is fetched quietly once, so switching tabs shows them at once
        // (round 37: not again after every action – that was 3 more calls each time)
        if (!refresh && page == 1 && q.trim().isEmpty && tab != 'deleted')
          for (final st in const ['Pending', 'Approved', null])
            if (st != status)
              Api.challans.list({
                'page': 1,
                'pageSize': widget.pageSize,
                'status': st,
                'search': q,
                'party': party,
                'from': from,
                'to': to,
                'bill': billF,
                'direct': widget.sales ? 'true' : 'false',
              }).ignore();
      } finally {
        if (still('list', key)) setS(() => busy = false);
      }
    });

    final sm = asMap(data['summary']);
    final pendingCount = sm['pending'] ?? challansOf(db).where((c) => c['status'] == 'Pending').length;
    final approvedCount = sm['approved'] ?? challansOf(db).where((c) => c['status'] == 'Approved').length;
    final allCount = sm['all'] ?? challansOf(db).length;
    final deletedCount = n0(sm['deleted']).toInt(); // round 36
    final delTab = tab == 'deleted' && admin;
    // round 37: a challan just approved / cancelled / deleted here leaves its tab at once (the book on this device
    // already has the change); the server list that follows replaces the rows without a loader
    final localSt = {for (final c in challansOf(db)) str(c['id']): str(c['status'])};
    final list = maps(data['rows']).where((r) {
      if (tab == 'deleted') return !_back.contains(str(r['id']));
      if (tab != 'pending' && tab != 'approved') return true;
      final st = localSt[str(r['id'])];
      if (st == null) return !_gone.contains(str(r['id']));
      return tab == 'pending' ? st == 'Pending' : st != 'Cancelled';
    }).toList();
    final showPaid = tab == 'approved' || tab == 'all';

    final phone = isPhone(context);
    final kind = widget.sales ? 'sale' : 'challan', word = widget.sales ? 'sale' : 'challan';
    Future<void> newChallan() async {
      await openDoc(kind);
      _refetch();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // round 47: row 1 Filter · All / Tax / Cash · Share; row 2 Search · PDF · New; row 3 the tabs (the same on every
        // list page). The period and the customer are picked from the filter icon.
        // round 65: the desktop app shows the two-row bar (All / Tax / Cash · Share · PDF, then Search · period · New)
        if (widget.newBtn || phone)
          ...listTop(
            context,
            showFilter: widget.newBtn,
            filter: FilterBar(
            v: fl,
            c: (v) => setState(() => fl = v),
            parties: partiesOf(db).toList(),
            defaults: const {'from': '', 'to': '', 'party': ''},
            extraActive: bf.isNotEmpty,
            onResetExtra: () => setState(() => bf = ''),
            filterFirst: true,
            lead: Seg(
              v: bf,
              c: (v) => setState(() => bf = v),
              o: billOpts(const [
                ['', 'All'],
                ['GST', 'Tax'],
                ['CASH', 'STP'],
              ], bf),
            ),
            children: [shareBtn(() => _pdf(share: true))],
          ),
            search: SearchIn(
              v: q,
              c: (v) => setState(() => q = v),
              ph: 'Search number / party / made by / vehicle',
              maxWidth: 1000,
            ),
            buttons: [if (widget.newBtn) pdfSq(_pdf)],
            onNew: widget.newBtn ? newChallan : null,
            newLabel: 'New $word',
            oneRow: true, // round 138: one row on the desktop app
          ),
        TabsBar(
          v: tab,
          c: (v) => setState(() => tab = v),
          o: [
            ['pending', '${phone ? 'Pending' : 'Pending approval'} ($pendingCount)', 'Clock'],
            ['approved', 'Approved ($approvedCount)', 'CheckCircle'],
            ['all', 'All ($allCount)', 'Receipt'],
            // round 36: challans the admin deleted – kept 7 days, can be restored as Pending
            if (admin) ['deleted', 'Deleted ($deletedCount)', 'Trash'],
          ],
        ),
        const SizedBox(height: 4),
        if (delTab)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'Deleted ${word}s stay here for 7 days, then they are removed for good. Restore puts one back in Pending approval – its stock and balances change again only when it is approved.',
              style: ts(size: Z.fsXs, color: C.mu),
            ),
          ),
        // round 46: a Manager's edit of an approved challan / sale waits for the admin – listed on the Pending tab too
        if (tab == 'pending') PendingRequests(module: widget.sales ? 'sales' : 'challan', compact: true),
        if (tab == 'pending' && !ok)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              'These ${word}s are waiting for the admin. Stock and party balance change only after approval.',
              style: ts(size: Z.fsXs, color: C.mu),
            ),
          ),
        () {
          final h = <dynamic>[
            'S No',
            'No',
            'Date & time',
            'Party',
            'Bill',
            delTab ? 'Deleted by' : 'Made by',
            'Total',
            if (showPaid) ...['Received', 'Due'],
            if (admin && !delTab) 'Profit',
            'Status',
            '',
          ];
          var rows = [for (var i = 0; i < list.length; i++) delTab ? _delRow(db, list[i], i) : _row(db, list[i], i, admin, ok, showPaid)];
          // round 138 (desktop app, Challans page): no Challan No, Total or Profit column (the eye button is gone too,
          // a click on the row opens the challan). Sales keeps them.
          var hh = h;
          if (_slim) {
            final drop = {for (var j = 0; j < h.length; j++) if (const {'No', 'Total', 'Profit'}.contains(h[j])) j};
            hh = [for (var j = 0; j < h.length; j++) if (!drop.contains(j)) h[j]];
            rows = [for (final r in rows) [for (var j = 0; j < r.length; j++) if (!drop.contains(j)) r[j]]];
          }
          return Tbl(
            loading: busy,
            empty: 'No ${word}s found',
            // round 142: the list keeps its place when it loads again – after an approval (the challan leaves Pending,
            // the next one stays where it was), a new challan at the top, a change made on another phone
            ids: [for (final c in list) str(c['id'])],
            view: view,
            h: hh,
            // round 18: tapping anywhere on a challan / sale opens its Details page
            onRow: (i) => openDetail(truthy(maps(list)[i]['direct']) ? 'sale' : 'challan', maps(list)[i]),
            rows: rows,
          );
        }(),
        Pager(
          page: n0(data['page']).toInt().clamp(1, 1 << 30),
          pages: n0(data['pages']).toInt(),
          total: n0(data['total']).toInt(),
          onPage: (p) => setState(() => page = p),
        ),
      ],
    );
  }

  /// round 31: received on the cash part of each Tax challan (worked out once per change of the book)
  static (int, Map<String, double>)? _sp;
  static Map<String, double> _stpPaid(M db) {
    final v = store.dataVersion;
    if (_sp == null || _sp!.$1 != v) _sp = (v, stpPaidOf(db));
    return _sp!.$2;
  }

  /// round 138: the desktop Challans page leaves out the eye (View) button and the No / Total / Profit columns
  bool get _slim => !widget.sales && deskUi(context);

  List<dynamic> _row(M db, M c, int i, bool admin, bool ok, bool showPaid) {
    final retOf = truthy(c['ret']) ? challansOf(db).where((h) => h['id'] == c['ret']).firstOrNull ?? (truthy(c['retNo']) ? {'no': c['retNo']} : null) : null;
    final profit = c['profit'] != null ? n0(c['profit']) : profitOf(db, c);
    // round 31: a Tax challan with a cash (STP) part is one challan: total = GST bill + cash part, received and due
    // count both parts
    final cp = stpOf(c) > 0 && !Api.gstOnly ? calc(c).stp : 0.0; // round 92: GST mode – the GST bill only
    final gT = n0(c['total'] ?? total(c));
    final tAll = r2(gT + cp);
    // round 117: the server sends stpPaid with the row (the list opens before the whole book is in)
    final paidAll = r2(n0(c['paid']) + (cp > 0 ? (c.containsKey('stpPaid') && !store.full ? n0(c['stpPaid']) : (_stpPaid(db)[str(c['id'])] ?? 0)) : 0));
    final dueAll = cp > 0 ? (c['status'] == 'Approved' ? r2(tAll - paidAll) : 0.0) : n0(c['due'] ?? due(c));
    return [
      sno(i, n0(data['page']).toInt().clamp(1, 1 << 30), n0(data['pageSize'] ?? widget.pageSize).toInt()),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: str(c['no']),
                  style: ts(w: FontWeight.w600),
                ),
                if (truthy(c['ret']))
                  TextSpan(
                    text: ' · return of ${retOf?['no'] ?? c['ret']}',
                    style: ts(size: Z.fsXs, color: C.mu),
                  ),
                if (truthy(c['direct']) && truthy(c['paperNo']))
                  TextSpan(
                    text: ' · paper no ${c['paperNo']}',
                    style: ts(size: Z.fsXs, color: C.mu),
                  ),
              ],
            ),
          ),
          if (truthy(c['project'])) Text('Project: ${c['project']}', style: ts(size: Z.fsXs, color: C.mu)), // round 57
          if (truthy(c['vehicle']))
            Text(
              '${c['vehicle']}${truthy(c['driver']) ? ' · ${c['driver']}' : ''}',
              style: ts(size: Z.fsXs, color: C.mu),
            ),
          // round 21: the narration of the challan
          if (truthy(c['nar']))
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: Text(
                str(c['nar']),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: ts(size: Z.fsXs, color: C.tx2).copyWith(fontStyle: FontStyle.italic),
              ),
            ),
        ],
      ),
      Text.rich(
        TextSpan(
          children: [
            TextSpan(text: str(c['date'])),
            if (truthy(c['at']))
              TextSpan(
                text: ' ${timeOf(c)}',
                style: ts(size: Z.fsXs, color: C.mu),
              ),
          ],
        ),
      ),
      partyWho(db, c['party'], str(c['partyName']).ifEmpty(pname(db, c['party'])), row: c), // round 21: red when due 30+ days
      cp > 0
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                billTag(billOf(c)),
                Text(
                  'GST ${money(gT)} + STP ${money(cp)}',
                  style: ts(size: Z.fsXs, color: C.mu, w: FontWeight.w600),
                ),
              ],
            )
          : billTag(billOf(c)),
      truthy(c['by']) ? Who(str(c['by'])) : Text('–', style: ts(color: C.mu)),
      money(tAll),
      if (showPaid) ...[
        truthy(c['ret']) ? '–' : money(paidAll),
        truthy(c['ret']) ? '–' : money(dueAll),
      ],
      if (admin)
        maps(c['items']).any((i) => !(n0(i['rate']) > 0))
            ? Text(
                'Rate pending',
                style: ts(size: Z.fsXs, color: C.warn, w: FontWeight.w600),
              ) // round 14
            : NumCell(
                Text(
                  money(profit),
                  style: ts(color: profit < 0 ? C.bad : C.ok, w: FontWeight.w600),
                ),
              ),
      truthy(c['ret'])
          ? Tag('Return', icon: 'RotateCcw', fg: C.bad, bg: C.badBg, border: C.badBd)
          : statusTag(str(c['status'])),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          if (!_slim) detailBtn(truthy(c['direct']) ? 'sale' : 'challan', c), // round 14 (round 138: not on the desktop Challans page)
          Btn(
            'Print',
            icon: 'Printer',
            sm: true,
            onTap: () async {
              if (await store.need(parties: [c['party']])) openPrint(challansOf(store.db!).where((h) => eqId(h['id'], c['id'])).firstOrNull ?? c, 'challan');
            },
          ),
          // round 47: Share – the same paper as Print, sent as a PDF
          Btn(
            'Share',
            icon: 'Share2',
            sm: true,
            tip: 'Share as PDF',
            onTap: () async {
              if (await store.need(parties: [c['party']])) shareDoc(() => openPrint(challansOf(store.db!).where((h) => eqId(h['id'], c['id'])).firstOrNull ?? c, 'challan'));
            },
          ),
          // round 131: the challan's whole history (created, edited, approved, WhatsApp, deleted)
          Btn('Activity', icon: 'History', sm: true, tip: 'Activity – who made, edited, approved and sent it', onTap: () => openChallanActivity(c)),
          // round 45: only the Admin approves. A Manager edits / deletes with the Edit / Delete ticks of Challan (or Sales
          // for a sale without challan); an edit of an approved one waits on the Approvals page.
          if (admin && c['status'] == 'Pending') ...[
            Btn.primary('Approve', icon: 'Check', sm: true, onTap: () => _approve(db, c)),
            Btn('Edit', icon: 'Pencil', sm: true, onTap: () => _edit(c, false)),
            Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => _del(db, c)),
          ],
          if (!admin && !truthy(c['ret'])) ...[
            if (canMod(ctl.me, _mod(c), 'e') && c['status'] != 'Cancelled')
              Btn('Edit', icon: 'Pencil', sm: true, tip: c['status'] == 'Approved' ? 'Your change waits for the admin\'s approval' : null, onTap: () => _edit(c, c['status'] == 'Approved')),
            if (canMod(ctl.me, _mod(c), 'd')) Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => _del(db, c)),
          ],
          if (admin && c['status'] == 'Approved' && !truthy(c['ret'])) ...[
            Btn('Edit', icon: 'Pencil', sm: true, tip: 'Edit this approved challan', onTap: () => _edit(c, true)),
            Btn(
              // round 169: not the same as Collect Payment – this one changes or deletes the receipts already applied to
              // this challan (amount, mode, cheque no); the name now says so
              'Edit Payments',
              icon: 'IndianRupee',
              sm: true,
              tip: 'Change or delete the money already received on this challan',
              onTap: () async {
                if (!await store.need(parties: [c['party']])) return; // round 119: this party's rows only
                final h = challansOf(store.db!).where((z) => eqId(z['id'], c['id'])).firstOrNull;
                if (h == null) return;
                final r = await openModal<bool>(
                  (ctx) => ChallanPayEdit(c: h),
                  title: 'Payments received · ${c['no']}',
                  wide: true,
                );
                if (r == true) _refetch();
              },
            ),
          ],
          // round 169: Collect Payment – the Receipt form filled with this challan, its party and the amount due; the
          // receipt is linked to the challan (it clears this challan first)
          if (c['status'] == 'Approved' && !truthy(c['ret']) && canCreate(ctl.me, store.db, 'receipt'))
            Btn('Collect Payment', icon: 'Wallet', sm: true, tip: 'Receive money for this challan', onTap: () async {
              await openCollectPayment(c);
              _refetch();
            }),
          if (admin && live(c) && !truthy(c['ret']))
            Btn(
              'Return',
              icon: 'RotateCcw',
              sm: true,
              onTap: () async {
                if (!await store.need(parties: [c['party']])) return; // round 119
                final h = challansOf(store.db!).where((z) => eqId(z['id'], c['id'])).firstOrNull ?? c;
                final r = await openModal<bool>(
                  (ctx) => ReturnForm(c: h),
                  title: 'Sale return · ${c['no']}',
                  wide: true,
                );
                if (r == true) _refetch();
              },
            ),
          if (admin && live(c))
            truthy(c['ret'])
                ? Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => _del(db, c))
                : Btn.bad('Cancel', icon: 'Ban', sm: true, onTap: () => _cancel(db, c)),
          // round 36: the admin can delete an approved (or cancelled) challan too – it goes to the Deleted tab
          if (admin && c['status'] != 'Pending' && !truthy(c['ret'])) Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => _del(db, c)),
        ],
      ),
    ];
  }

  /// round 47: PDF / Share of every challan (sale) that matches the filters and the tab on screen
  Future<void> _pdf({bool share = false}) async {
    final db = store.db!;
    final party = truthy(fl['party']) ? str(fl['party']) : '', from = str(fl['from']), to = str(fl['to']);
    final status = tab == 'pending' ? 'Pending' : tab == 'approved' ? 'Approved' : null;
    var rows = <M>[];
    try {
      rows = await fetchAll(Api.challans.list, {
        if (status != null) 'status': status,
        if (q.trim().isNotEmpty) 'search': q.trim(),
        if (party.isNotEmpty) 'party': party,
        if (from.isNotEmpty) 'from': from,
        if (to.isNotEmpty) 'to': to,
        if (bf.isNotEmpty) 'bill': bf,
        'direct': widget.sales ? 'true' : 'false',
        if (tab == 'deleted') 'deleted': 'true',
      });
    } catch (e) {
      return notify(e is ApiError ? e.message : 'Could not load the list');
    }
    final f = ListFilter.of(fl, q: q, bill: bf);
    final tabName = switch (tab) { 'pending' => 'Pending approval', 'approved' => 'Approved', 'deleted' => 'Deleted (last 7 days)', _ => 'All' };
    await listPdf(
      widget.sales ? 'Sales' : 'Challans',
      f.lines(db, tab: tabName),
      const ['Date', 'No', 'Party', 'Bill', 'Status', 'Total', 'Received', 'Due'],
      [
        for (final c in rows)
          [
            str(c['date']),
            str(c['no']),
            str(c['partyName']).ifEmpty(pname(db, c['party'])),
            str(BILLS[billOf(c)] ?? billOf(c)),
            tab == 'deleted' ? 'Deleted' : str(c['status']),
            n0(c['total'] ?? total(c)),
            n0(c['paid']),
            c['status'] == 'Approved' ? n0(c['due'] ?? due(c)) : 0,
          ],
      ],
      share: share,
    );
  }

  String _mod(M c) => truthy(c['direct']) || str(c['no']).toUpperCase().startsWith('SALE-') ? 'sales' : 'challan';

  Future<void> _edit(M c, bool approved) async {
    // round 78: a save still on its way finishes first, so the form opens with the latest data of the challan
    await DataLayer.whenSaved();
    if (!await store.need(parties: [c['party']])) return; // round 119: the form needs this party's rows
    final db = store.db!;
    final h = challansOf(db).where((z) => eqId(z['id'], c['id'])).firstOrNull;
    if (h == null) return notify('Reload the page and try again');
    if (approved && challansOf(db).any((r) => live(r) && eqId(r['ret'], c['id'])))
      return notify('This challan has a sale return. Delete the return first, then edit the challan.');
    await openDoc(widget.sales || truthy(h['direct']) ? 'sale' : 'challan', init: h);
    _refetch();
  }

  /// round 37: after an action the store already says "data changed" once, which reloads this list once. Only when
  /// nothing changed in the store (the action did not touch the book) is the list asked again here.
  /// round 78: the list is always loaded again once the save has reached the server. Before, a save bumped the store
  /// first (the list reloaded at once, before the server had the change) and no second load followed, so the Pending
  /// list kept the old amount / lines until the page was opened again.
  void _refetch() async {
    await DataLayer.whenSaved();
    await Future<void>.delayed(Duration.zero);
    Api.clearCache();
    setS(() => reload++);
    ctl.fetchAlerts();
  }

  Future<void> _approve(M db, M c) async {
    if (!await store.need(parties: [c['party']])) return; // round 119
    db = store.db!;
    // round 24: approving is not stopped by the stock – it may go below zero
    final ci = creditIssue(db, c['party'], total(c));
    if (ci.isNotEmpty &&
        !await askConfirm(
          '${pname(db, c['party'])}: $ci\n\nApprove anyway?',
          title: 'Credit Limit Warning',
          danger: false,
        ))
      return;
    final h = challansOf(store.db!).where((x) => x['id'] == c['id']).firstOrNull;
    if (h == null) return notify('This challan is not loaded yet — please refresh the page');
    // round 71: remember where the Pending list is, so the refresh after the approval comes back to it
    final sp = Scrollable.maybeOf(context)?.position;
    if (tab == 'pending' && sp != null && sp.hasPixels) _keepAt = sp.pixels;
    var edit = false;
    final done = await openModal<bool>(
      (ctx) => ApproveForm(
        c: h,
        // round 70: the admin reviews the challan here and can change any detail (rate, GST Inclusive / Exclusive …)
        onEdit: () {
          edit = true;
          Navigator.of(ctx).pop(false);
        },
      ),
      title: 'Approve ${truthy(h['direct']) ? 'sale' : 'challan'} ${c['no']}',
      maxWidth: 560,
    );
    if (done == true) _refetch();
    if (done != true && !edit) _keepAt = null; // closed without approving: nothing to come back to
    if (edit) {
      await _edit(h, false);
      // back to the approval with the changed challan (when it is still waiting)
      final n = challansOf(store.db!).where((x) => eqId(x['id'], c['id'])).firstOrNull;
      if (n != null && n['status'] == 'Pending' && mounted) await _approve(store.db!, n);
    }
  }

  /// round 36: the admin deletes a challan. A Pending / Approved one goes to the Deleted tab (7 days): the server takes
  /// its sale entries out of the books in the same step and the book leaves it out, so its stock comes back and every
  /// balance is updated at once – nothing is added to the stock by hand, so it can never count twice. A sale return is
  /// removed for good, as before.
  Future<void> _del(M db, M c) async {
    if (!canMod(ctl.me, _mod(c), 'd')) return notify(NO_ACCESS);
    if (!await store.need(parties: [c['party']])) return; // round 119: its sale returns are in its party's rows
    db = store.db!;
    final ret = truthy(c['ret']), what = ret ? 'sale return' : truthy(c['direct']) ? 'sale' : 'challan';
    if (!ret && challansOf(db).any((r) => live(r) && eqId(r['ret'], c['id'])))
      return notify('This challan has a sale return. Delete the return first.');
    final approved = c['status'] == 'Approved';
    if (!await askConfirm(
      'Delete $what ${c['no']} of ${pname(db, c['party'])}?\n\n${ret ? 'The return and its entries are removed.' : [
          if (approved) 'Its products go back into stock and its amount comes off the party\'s balance.',
          if (approved && n0(c['paid']) > 0) 'Money received against it stays with the party as advance.',
          'It stays in the Deleted tab for 7 days, where the admin can restore it (it comes back as Pending).',
        ].join(' ')}',
      title: 'Delete $what',
    ))
      return;
    try {
      // round 37: one delete call, then one reload of the book; every page refreshes once from that
      await store.action(() async {
        if (truthy(c['id'])) await Api.challans.remove(str(c['id']));
      });
      setS(() {
        _gone.add(str(c['id']));
        _back.remove(str(c['id']));
      });
      notify(ret ? 'Done – ${c['no']} deleted' : 'Done – ${c['no']} moved to the Deleted tab');
      ctl.fetchAlerts();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not delete challan');
    }
  }

  /// round 36: put a deleted challan back – as Pending (it waits for approval again)
  Future<void> _restore(M c) async {
    if (ctl.me?['role'] != 'admin') return notify('Only the admin can restore challans');
    if (!await askConfirm('Restore ${c['no']} of ${str(c['partyName']).ifEmpty(pname(store.db!, c['party']))}? It comes back in Pending approval.', title: 'Restore', danger: false)) return;
    try {
      final r = await store.action(() => Api.api('/challans/${c['id']}/restore', method: 'POST', body: const {}));
      setS(() {
        _back.add(str(c['id']));
        _gone.remove(str(c['id']));
      });
      final no = r is Map ? str(r['no']) : '';
      notify(no.isNotEmpty && no != str(c['no']) ? 'Restored as $no (number ${c['no']} was used meanwhile) – it is in Pending approval' : 'Restored – ${c['no']} is in Pending approval');
      ctl.fetchAlerts();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not restore challan');
    }
  }

  /// round 36: a row of the Deleted tab
  List<dynamic> _delRow(M db, M c, int i) {
    final at = DateTime.tryParse(str(c['deletedAt'])), purge = DateTime.tryParse(str(c['purgeOn']));
    final left = purge == null ? 0 : (purge.difference(DateTime.now()).inHours / 24).ceil().clamp(0, 7);
    final when = at == null ? '' : '${fmtD(istYmd(c['deletedAt']))} ${timeOf({'at': c['deletedAt']})}';
    return [
      sno(i, n0(data['page']).toInt().clamp(1, 1 << 30), n0(data['pageSize'] ?? widget.pageSize).toInt()),
      Text(str(c['no']), style: ts(w: FontWeight.w600)),
      Text(fmtD(str(c['date']))),
      partyWho(db, c['party'], str(c['partyName']).ifEmpty(pname(db, c['party'])), row: c),
      billTag(billOf(c)),
      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(str(c['deletedBy']).ifEmpty('Admin'), style: ts(w: FontWeight.w600)),
        if (when.isNotEmpty) Text(when, style: ts(size: Z.fsXs, color: C.mu)),
      ]),
      money(n0(c['total'])),
      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(truthy(c['deletedFrom']) ? 'Was ${c['deletedFrom']}' : 'Deleted', style: ts(w: FontWeight.w600, color: C.bad)),
        Text(left <= 1 ? 'Removed within a day' : 'Removed in $left days', style: ts(size: Z.fsXs, color: C.mu)),
      ]),
      Wrap(spacing: 6, runSpacing: 4, children: [
        if (!_slim) detailBtn(truthy(c['direct']) ? 'sale' : 'challan', c),
        // round 47: Print and Share on the Deleted tab too
        Btn('Print', icon: 'Printer', sm: true, onTap: () => openPrint(c, 'challan')),
        Btn('Share', icon: 'Share2', sm: true, tip: 'Share as PDF', onTap: () => shareDoc(() => openPrint(c, 'challan'))),
        Btn('Activity', icon: 'History', sm: true, tip: 'Activity – the history is kept after a delete', onTap: () => openChallanActivity(c)), // round 131
        Btn.primary('Restore', icon: 'RotateCcw', sm: true, onTap: () => _restore(c)),
      ]),
    ];
  }

  Future<void> _cancel(M db, M c) async {
    if (!await store.need(parties: [c['party']])) return; // round 119
    db = store.db!;
    if (challansOf(db).any((r) => live(r) && r['ret'] == c['id']))
      return notify('This challan has a sale return. Delete the return first.');
    if (!await askConfirm(
      'Cancel ${c['no']}? A reversing entry will be posted and its stock comes back.${n0(c['paid']) > 0 ? ' Money received against it stays with the party as advance.' : ''}',
    ))
      return;
    store.upSlice((d) {
      final t = maps(d['challans']).where((h) => eqId(h['id'], c['id'])).firstOrNull;
      if (t != null) {
        t['status'] = 'Cancelled';
      } else {
        (d['challans'] as List).add({...c, 'status': 'Cancelled'});
      }
      for (final v in saleEntries(c, true)) {
        (d['vouchers'] as List).add(v);
      }
    });
    notify('Done – ${c['no']} cancelled');
    _refetch();
  }
}

/// approve a pending challan; optionally collect money right away (a receipt in the challan's GST / Cash account)
class ApproveForm extends StatefulWidget {
  final M c;
  /// screenshots only: start on "Collect payment now" with this approval date
  final String? devDate;
  /// round 70: "Edit details" – closes the approval and opens the challan form (rates, GST Inclusive / Exclusive …)
  final VoidCallback? onEdit;
  const ApproveForm({super.key, required this.c, this.devDate, this.onEdit});
  @override
  State<ApproveForm> createState() => _ApproveFormState();
}

class _ApproveFormState extends State<ApproveForm> {
  late final M db = store.db!;
  late final M c = widget.c;
  late final String b = billOf(c), acct = b == 'GST' ? 'GST' : 'STP';
  late double tot0, left0, used0;
  late final double advBefore, cashAdv;
  String how = 'keep';
  String? advTxt;
  late M f;
  bool _amtTouched = false;

  /// round 46: the approval date and the date the money was received (both today by default)
  late String okDate = str(widget.c['date']).compareTo(today()) > 0 ? str(widget.c['date']) : today();
  String? payDate;
  String get payOn => payDate ?? okDate;

  /// round 14: lines saved without a rate – the admin types them here before approving
  late final List<int> noRate = [
    for (var i = 0; i < maps(c['items']).length; i++)
      if (!(n0(maps(c['items'])[i]['rate']) > 0)) i,
  ];
  final Map<int, String> rateTxt = {};

  /// round 14: the admin types the GST bill amount; the rest of the challan goes to the party's Cash account
  /// (this is the old "STP" split, entered the other way round – stored the same way, so older bills do not change)
  String gstTxt = '';
  bool get canStp => b == 'GST' && ctl.me?['role'] == 'admin' && !Api.gstOnly; // round 91: the STP part is set in GST + STP view
  double get gstAmt => r2(num0(gstTxt).toDouble());
  double get stp => canStp && gstTxt.trim().isNotEmpty && gstAmt > 0 && gstAmt < tot0 - 0.005 ? r2(tot0 - gstAmt) : 0;
  double get tot => r2(tot0 - stp);
  double get used => math.min(used0, tot);
  double get left => r2(tot - used);

  /// the stored rate (per base unit, before GST) for what the admin typed on line [i]
  double _rateOf(M it, double typed) {
    final g = truthy(c['inc']) && b == 'GST' ? 1 + n0(it['gst']) / 100 : 1;
    final perAlt = n0(it['uq']) > 0 && n0(it['qty']) > 0 ? n0(it['uq']) / n0(it['qty']) : 1;
    return r8(typed / g * perAlt);
  }

  /// the challan as it will be approved: typed rates filled in
  M get filled {
    final items = maps(c['items']);
    return {
      ...c,
      'items': [
        for (var i = 0; i < items.length; i++)
          noRate.contains(i)
              ? (Map<String, dynamic>.from(items[i])
                  ..['rate'] = _rateOf(items[i], num0(rateTxt[i]).toDouble())
                  ..remove('sqr'))
              : items[i],
      ],
    };
  }

  void _work() {
    final t = deepCopy(db) as M;
    final list = t['challans'] as List;
    final k = list.indexWhere((h) => eqId(h['id'], c['id']));
    if (k >= 0) list[k] = deepCopy(filled);
    approveChallan(t, c['id'], '');
    settle(t);
    final after = challansOf(t).where((h) => h['id'] == c['id']).firstOrNull ?? <String, dynamic>{};
    tot0 = after.isEmpty ? 0 : total(after);
    left0 = after.isEmpty ? 0 : due(after);
    used0 = r2(tot0 - left0);
  }

  @override
  void initState() {
    super.initState();
    advBefore = advance(db, c['party'], b);
    cashAdv = advance(db, c['party'], 'CASH');
    _work();
    f = {'amt': left > 0 ? numStr(left) : '', 'mode': 'Cash', 'chq': '', 'note': ''};
    if (widget.devDate != null) {
      okDate = widget.devDate!;
      how = 'collect';
    }
  }

  void _rerun() {
    _work();
    if (!_amtTouched || how == 'collect') f['amt'] = left > 0 ? numStr(left) : '';
  }

  Timer? _deb;
  @override
  void dispose() {
    _deb?.cancel();
    super.dispose();
  }

  bool get ratesMissing => noRate.any((i) => !(num0(rateTxt[i]) > 0));

  @override
  Widget build(BuildContext context) {
    final modes = [
      ...moneyAccts(db).map((a) => [a, accOpt(db, a)]),
      ['Cheque', 'Cheque (in hand)'],
    ];
    final amt = r2(num0(f['amt']).toDouble());
    final amtE = how == 'collect'
        ? (!(amt > 0)
              ? 'Enter the amount received'
              : amt > left + 0.005
              ? 'Cannot be more than the remaining ${money(left)}'
              : '')
        : '';
    // round 38: the advance is never used by itself – only when "Adjust from advance" is picked here
    final advMax = r2(math.min(advBefore, left));
    final adjAmt = r2(num0(advTxt ?? numStr(advMax)).toDouble());
    final adjE = how == 'adjust'
        ? (!(adjAmt > 0)
              ? 'Enter the amount to adjust'
              : adjAmt > advMax + 0.005
              ? 'Cannot be more than ${money(advMax)}'
              : '')
        : '';
    final stpE = gstTxt.trim().isEmpty
        ? ''
        : !(gstAmt > 0)
        ? 'Enter a valid amount'
        : gstAmt > tot0 + 0.005
        ? 'Cannot be more than the challan total ${money(tot0)}'
        : '';
    final fc = filled, items = maps(fc['items']);
    // what the GST bill and the cash part come to (the same split the challan stores as STP)
    final split = calc({...fc, if (stp > 0) 'stp': stp});
    final remain = how == 'adjust' && adjE.isEmpty ? r2(left - adjAmt) : left;
    // round 46: the approval date is from the challan date up to today; the money is received on or after it
    final cd = str(c['date']), td = cd.compareTo(today()) > 0 ? cd : today();
    final dateE = okDate.isEmpty
        ? 'Select the approval date'
        : okDate.compareTo(cd) < 0
        ? 'Cannot be before the challan date ${fmtD(cd)}'
        : okDate.compareTo(td) > 0
        ? 'Cannot be after today'
        : '';
    final payE = how != 'collect'
        ? ''
        : payOn.isEmpty
        ? 'Select the date the payment was received'
        : payOn.compareTo(okDate) < 0
        ? 'Cannot be before the approval date ${fmtD(okDate)}'
        : payOn.compareTo(td) > 0
        ? 'Cannot be after today'
        : '';
    Future<void> go() async {
      if (ratesMissing)
        return notify(
          'Enter the rate for ${noRate.where((i) => !(num0(rateTxt[i]) > 0)).length == 1 ? 'the product' : 'every product'} without a rate before approving this challan',
        );
      if (stpE.isNotEmpty) return notify(stpE);
      if (how == 'adjust' && adjE.isNotEmpty) return notify(adjE);
      if (dateE.isNotEmpty) return notify(dateE);
      if (how == 'collect') {
        if (payE.isNotEmpty) return notify(payE);
        if (amtE.isNotEmpty) return notify(amtE);
        if (f['mode'] == 'Cheque' && str(f['chq']).trim().isEmpty) return notify('Enter the cheque number');
      }
      // round 144: ask before the WhatsApp message and PDF go to the party (only when WhatsApp after approval is on).
      // Closing the question (X / Back) approves nothing.
      var sendWa = false;
      if (approvalWhatsappOn()) {
        final a = await askApprovalWhatsapp(pname(store.db!, c['party']));
        if (a == null || !mounted) return;
        sendWa = a;
      }
      var rno = '', ano = '';
      final cid = str(c['id']);
      store.upSlice((d) {
        if (noRate.isNotEmpty) {
          final h = challansOf(d).firstWhere((x) => eqId(x['id'], c['id']));
          h['items'] = deepCopy(fc['items']);
        }
        approveChallan(d, c['id'], str(ctl.me?['name']), stp: stp, on: okDate);
        if (how == 'collect' && amt > 0) {
          rno = nextNo(maps(d['vouchers']).where((v) => v['type'] == 'Receipt').toList(), 'RCP-', 'ref');
          (d['vouchers'] as List).add({
            ...V(
              'Receipt',
              f['mode'],
              'P:${c['party']}',
              amt,
              str(f['note']).trim().ifEmpty('Received on approval of ${c['no']}'),
              rno,
              b,
            ),
            'date': payOn,
            if (str(f['chq']).trim().isNotEmpty) 'chq': str(f['chq']).trim(),
            'forCh': cid, // round 169: money received on approval clears this challan (not the oldest one)
          });
        }
        // round 38: an "Advance adjustment" entry (no money moves) uses that much of the party's advance on this challan
        if (how == 'adjust' && adjAmt > 0) {
          ano = nextNo(maps(d['vouchers']).where((v) => v['type'] == 'Receipt').toList(), 'RCP-', 'ref');
          final dt = okDate;
          (d['vouchers'] as List).add({
            ...V('Receipt', 'P:${c['party']}', 'P:${c['party']}', adjAmt, 'Advance adjusted on ${c['no']}', ano, b),
            'date': dt,
            'forCh': cid, // round 169: the advance is used on this challan
          });
        }
      }).then((_) {
        // round 108: WhatsApp to the party – only after the server has saved the approval (not when it waits for the Admin)
        // round 144: only when the Admin chose Yes on the question
        if (sendWa && !DataLayer.lastFailed && !DataLayer.lastQueued) sendApprovalWhatsapp(cid);
      });
      notify(
        '${truthy(c['direct']) ? 'Sale' : 'Challan'} ${c['no']} approved successfully${stp > 0 ? ' · GST bill ${money(tot)}, ${money(stp)} to STP account' : ''}${ano.isNotEmpty ? ' · ${money(adjAmt)} adjusted from $acct advance ($ano)' : ''}${rno.isNotEmpty ? ' · received ${money(amt)} ($rno)' : ''}',
        'ok',
      );
      Navigator.of(context).pop(true);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.onEdit != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Review the challan. To change a rate${b == 'GST' ? ', GST ${truthy(c['inc']) ? 'Inclusive' : 'Exclusive'}' : ''} or any other detail, edit it first.',
                    style: ts(size: Z.fsSm, color: C.mu),
                  ),
                ),
                const SizedBox(width: 8),
                Btn('Edit details', icon: 'Pencil', sm: true, onTap: widget.onEdit),
              ],
            ),
          ),
        if (noRate.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            decoration: BoxDecoration(
              color: C.warnBg,
              border: Border.all(color: C.warnBd),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Ic('AlertTriangle', size: 15, color: C.warn),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Rate missing for ${noRate.length == 1 ? '1 product' : '${noRate.length} products'}. Enter the rate before approving this challan.',
                        style: ts(size: Z.fsSm, w: FontWeight.w700, color: C.warn),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                for (final i in noRate)
                  () {
                    final it = items[i], p = prod(db, it['pid']);
                    final unit = str(it['uu']).ifEmpty(str(p['unit']).ifEmpty('unit'));
                    final q = truthy(it['uq']) ? n0(it['uq']) : n0(it['qty']);
                    final r = num0(rateTxt[i]).toDouble();
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 26),
                            child: Text(
                              '${p['name'] ?? 'Product'} · ${numStr(q)} $unit${r > 0 ? ' = ${money(r2(q * r * (truthy(c['inc']) || b != 'GST' ? 1 : 1 + n0(it['gst']) / 100)))}' : ''}',
                              style: ts(size: Z.fsSm),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 200,
                          child: Fld(
                            l: 'Rate per $unit${b == 'GST' ? (truthy(c['inc']) ? ' (incl. GST)' : ' (excl. GST)') : ''}',
                            t: 'number',
                            req: true,
                            v: rateTxt[i] ?? '',
                            c: (v) {
                              rateTxt[i] = v;
                              // the totals are worked out on a copy of the whole book: once typing pauses, not on every key
                              _deb?.cancel();
                              _deb = Timer(const Duration(milliseconds: 300), () => setState(_rerun));
                            },
                          ),
                        ),
                      ],
                    );
                  }(),
              ],
            ),
          ),
        if (canStp)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Fld(
                  l: 'GST bill amount (₹)',
                  t: 'number',
                  v: gstTxt,
                  e: stpE,
                  c: (v) => setState(() {
                    gstTxt = v;
                    if (how == 'collect' && left > 0) f['amt'] = numStr(left);
                  }),
                  ph: numStr(tot0),
                  hint:
                      'Leave empty to bill the whole ${money(tot0)} with GST. A smaller amount: the rest goes to the STP account.',
                ),
                if (stp > 0 && stpE.isEmpty && !Api.gstOnly)
                  Container(
                    margin: const EdgeInsets.only(top: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: C.infoBg,
                      border: Border.all(color: C.infoBd),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'GST bill ${money(split.total)} = taxable ${money(split.taxable)} + GST ${money(split.tax)}. STP account ${money(stp)} (challan ${money(tot0)} − GST bill).${cashAdv > 0.005 ? ' ${money(math.min(cashAdv, stp))} of the STP part is covered by the STP advance.' : ''}',
                      style: ts(size: Z.fsXs, color: C.info, w: FontWeight.w600),
                    ),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Fld(
              l: 'Approval date',
              t: 'date',
              minDate: Api.entryMinDate, // round 101
              req: true,
              v: okDate,
              e: dateE,
              c: (v) => setState(() => okDate = v),
              width: 200,
              hint: 'Today by default · the challan is dated ${fmtD(cd)}',
            ),
          ),
        ),
        Totals([
          ['${pname(db, c['party'])} · $acct account', billTag(b)],
          ['Challan total', money(tot0)],
          if (stp > 0 && stpE.isEmpty) ...[
            ['GST bill amount', money(tot)],
            ['  of which GST', money(split.tax)],
            ['STP account (rest)', money(stp)],
          ],
          [
            '$acct advance with the party',
            Text(
              money(advBefore),
              style: ts(w: FontWeight.w600, color: C.ok),
            ),
          ],
          if (used > 0.005) ['Already received (same day)', money(used)],
          if (how == 'adjust' && adjE.isEmpty) ['Adjusted from advance', money(adjAmt)],
          [
            'Remaining receivable',
            Text(
              money(remain),
              style: ts(size: 14, w: FontWeight.w600, color: remain > 0.005 ? C.bad : C.ok),
            ),
            true,
          ],
        ]),
        const SizedBox(height: 4),
        if (left > 0.005) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: Seg(
              v: how,
              c: (v) => setState(() => how = v),
              o: [
                const ['keep', 'Keep as outstanding'],
                const ['collect', 'Collect payment now'],
                if (advMax > 0.005) const ['adjust', 'Adjust from advance'],
              ],
            ),
          ),
          if (how == 'adjust')
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Fld(
                l: 'Amount to adjust from advance (₹)',
                height: Z.hPay,
                t: 'number',
                req: true,
                e: adjE,
                v: advTxt ?? numStr(advMax),
                c: (v) => setState(() => advTxt = v),
                width: 260,
                hint: 'Advance ${money(advBefore)} · up to ${money(advMax)}',
              ),
            ),
          if (how == 'collect')
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  Fld(
                    l: 'Amount received (₹)',
                    height: Z.hPay,
                    t: 'number',
                    req: true,
                    e: amtE,
                    v: f['amt'],
                    c: (v) => setState(() {
                      f['amt'] = v;
                      _amtTouched = true;
                    }),
                    width: 170,
                  ),
                  Fld(
                    l: 'Received on',
                    t: 'date',
                    minDate: Api.entryMinDate, // round 101
                    req: true,
                    v: payOn,
                    e: payE,
                    c: (v) => setState(() => payDate = v),
                    width: 170,
                  ),
                  Fld(
                    l: 'Received in',
                    height: Z.hPay,
                    req: true,
                    ns: true,
                    v: f['mode'],
                    c: (v) => setState(() => f['mode'] = v),
                    o: modes,
                    hint: 'Goes to the $acct account of the party',
                    width: 220,
                  ),
                  if (f['mode'] == 'Cheque')
                    Fld(l: 'Cheque no', req: true, v: f['chq'], c: (v) => setState(() => f['chq'] = v), width: 150),
                  Fld(
                    l: 'Note (optional)',
                    v: f['note'],
                    c: (v) => setState(() => f['note'] = v),
                    ph: 'UPI ref / remarks (optional)',
                    width: 220,
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              how == 'keep'
                  ? '${money(left)} stays as outstanding receivable in the $acct account.${advBefore > 0.005 ? ' The advance of ${money(advBefore)} is not adjusted.' : ''}'
                  : how == 'adjust'
                  ? (adjAmt < left - 0.005 && adjAmt > 0 ? '${money(r2(left - adjAmt))} will stay outstanding.' : '')
                  : amt < left - 0.005 && amt > 0
                  ? '${money(r2(left - amt))} will stay outstanding.'
                  : '',
              style: ts(size: Z.fsXs, color: C.mu),
            ),
          ),
        ] else
          Text(
            '✓ Already fully received — nothing to collect.',
            style: ts(size: Z.fsXs, color: C.ok),
          ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Btn('Cancel', onTap: () => Navigator.of(context).pop(false)),
            const SizedBox(width: 8),
            Btn.primary(
              'Approve${how == 'collect' && amt > 0 ? ' & receive ${money(amt)}' : ''}',
              icon: 'Check',
              onTap: ratesMissing ? null : go,
            ),
          ],
        ),
      ],
    );
  }
}

/// sale return of an approved challan: goods back to stock, amount credited to the party's GST / Cash account
class ReturnForm extends StatefulWidget {
  final M c;
  const ReturnForm({super.key, required this.c});
  @override
  State<ReturnForm> createState() => _ReturnFormState();
}

class _ReturnFormState extends State<ReturnForm> {
  M get db => store.db!;
  M get c => widget.c;
  late final Map<int, double> done = returnedQty(db, c);
  final q = <int, String>{};
  String date = today();

  List<List<num>> get lines => q.entries.where((e) => n0(e.value) > 0).map((e) => <num>[e.key, n0(e.value)]).toList();

  @override
  Widget build(BuildContext context) {
    final its = maps(c['items']);
    final amt = calc({
      ...c,
      'dlv': 0,
      'items': lines.map((l) => {...its[l[0].toInt()], 'qty': l[1]}).toList(),
    }).total;
    void save() {
      if (lines.isEmpty) return notify('Enter the quantity coming back');
      if (date.isEmpty) return notify('Select the date');
      if (date.compareTo(str(c['date'])) < 0) return notify('Return date cannot be before the challan date');
      final over = lines
          .where((l) => l[1] > r4(n0(its[l[0].toInt()]['qty']) - (done[l[0].toInt()] ?? 0)) + 1e-9)
          .firstOrNull;
      if (over != null) return notify('More than sold for ${prod(db, its[over[0].toInt()]['pid'])['name']}');
      var no = '';
      final ls = lines;
      store.upSlice((d) {
        final t = challansOf(d).where((h) => eqId(h['id'], c['id'])).firstOrNull ?? c;
        no = str(makeReturn(d, t, ls, date, str(ctl.me?['name']))['no']);
      });
      notify('Saved sale return $no of ${money(amt)} against ${c['no']}');
      Navigator.of(context).pop(true);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          "${pname(db, c['party'])} · ${BILLS[billOf(c)]} · ${c['date']}. Returned goods go back to stock; the amount is credited to the party's ${billOf(c) == 'GST' ? 'GST' : 'STP'} account.",
          style: ts(size: Z.fsXs, color: C.mu),
        ),
        const SizedBox(height: 10),
        Tbl(
          h: const ['Product', 'Sold', 'Returned before', 'Return now (base unit)', 'Rate'],
          rows: [
            for (var n = 0; n < its.length; n++)
              () {
                final i = its[n], p = prod(db, i['pid']), left = r4(n0(i['qty']) - (done[n] ?? 0));
                return [
                  str(p['name']),
                  '${numStr(i['qty'])} ${p['unit']}',
                  '${numStr(done[n] ?? 0)} ${p['unit']}',
                  SizedBox(
                    width: 140,
                    child: Fld(
                      l: '',
                      t: 'number',
                      v: q[n] ?? '',
                      ph: 'max ${numStr(left)}',
                      c: (v) => setState(() => q[n] = v),
                      noCheck: true,
                    ),
                  ),
                  money(i['rate']),
                ];
              }(),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            SizedBox(
              width: 200,
              child: Fld(l: 'Return date', t: 'date', minDate: Api.entryMinDate, req: true, v: date, c: (v) => setState(() => date = v)),
            ),
            SizedBox(
              width: 260,
              child: Totals([
                ['Credit to party', money(amt), true],
              ]),
            ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn.primary('Save sale return', icon: 'Save', onTap: save),
        ),
      ],
    );
  }
}

/// money received on an approved challan, edited by the admin: change / remove receipts that cleared it or add new ones
class ChallanPayEdit extends StatefulWidget {
  final M c;
  const ChallanPayEdit({super.key, required this.c});
  @override
  State<ChallanPayEdit> createState() => _ChallanPayEditState();
}

class _ChallanPayEditState extends State<ChallanPayEdit> {
  M get db => store.db!;
  M get c => widget.c;
  late final String b = billOf(c), acct = b == 'GST' ? 'GST' : 'STP';
  late List<M> rows;
  final add = <M>[];

  @override
  void initState() {
    super.initState();
    final al = allocations(db);
    final mine = vouchersOf(db).where(
      (v) =>
          v['type'] == 'Receipt' &&
          v['cr'] == 'P:${c['party']}' &&
          v['bill'] == b &&
          (al[str(v['id'])] ?? []).any((z) => z['c'] is Map && z['adj'] == null && eqId(z['c']['id'], c['id'])),
    );
    rows = mine
        .map(
          (v) => <String, dynamic>{
            'id': v['id'],
            'ref': v['ref'],
            'date': v['date'],
            'mode': v['dr'],
            'chq': str(v['chq']),
            'amt': numStr(v['amt']),
            'del': false,
            'lock': truthy(v['dep']),
            'other': (al[str(v['id'])] ?? [])
                .where((z) => !(z['c'] is Map && eqId(z['c']['id'], c['id'])))
                .map(
                  (z) => truthy(z['ob'])
                      ? 'opening'
                      : truthy(z['ge'])
                      ? 'general entry'
                      : str((z['c'] as Map?)?['no']),
                )
                .where((s) => s.isNotEmpty)
                .toList(),
          },
        )
        .toList();
  }

  void apply(M d) {
    for (final r in rows) {
      final v = vouchersOf(d).where((z) => eqId(z['id'], r['id'])).firstOrNull;
      if (v == null || truthy(r['lock'])) continue;
      if (truthy(r['del']) || !(n0(r['amt']) > 0)) {
        d['vouchers'] = vouchersOf(d).where((z) => !eqId(z['id'], r['id'])).toList();
        continue;
      }
      v['amt'] = r2(n0(r['amt']));
      v['dr'] = r['mode'];
      if (r['mode'] == 'Cheque') {
        v['chq'] = str(r['chq']).trim();
      } else {
        v.remove('chq');
      }
    }
    for (final a in add.where((a) => n0(a['amt']) > 0)) {
      final rno = nextNo(vouchersOf(d).where((v) => v['type'] == 'Receipt').toList(), 'RCP-', 'ref');
      (d['vouchers'] as List).add({
        ...V(
          'Receipt',
          a['mode'],
          'P:${c['party']}',
          r2(n0(a['amt'])),
          str(a['note']).trim().ifEmpty('Received for ${c['no']}'),
          rno,
          b,
        ),
        'date': str(a['date']).ifEmpty(today()),
        if (a['mode'] == 'Cheque' && str(a['chq']).trim().isNotEmpty) 'chq': str(a['chq']).trim(),
        'forCh': str(c['id']), // round 169: money added on this challan's Payments clears this challan
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final modes = [
      ...moneyAccts(db).map((a) => [a, accOpt(db, a)]),
      ['Cheque', 'Cheque (in hand)'],
    ];
    final t = deepCopy(db) as M;
    apply(t);
    settle(t);
    final after = challansOf(t).where((h) => eqId(h['id'], c['id'])).firstOrNull ?? c,
        tot = total(c),
        adv = advance(t, c['party'], b);
    final bad = [
      ...rows
          .where((r) => !truthy(r['del']) && !truthy(r['lock']))
          .map(
            (r) =>
                r['mode'] == 'Cheque' && str(r['chq']).trim().isEmpty ? 'Enter the cheque number of ${r['ref']}' : '',
          ),
      for (var i = 0; i < add.length; i++)
        n0(add[i]['amt']) > 0 && add[i]['mode'] == 'Cheque' && str(add[i]['chq']).trim().isEmpty
            ? 'Enter the cheque number of new payment ${i + 1}'
            : '',
    ].where((s) => s.isNotEmpty).firstOrNull;
    void save() {
      if (bad != null) return notify(bad);
      store.upSlice(apply);
      notify('Payments of ${c['no']} saved · received ${money(n0(after['paid']))}, due ${money(due(after))}', 'ok');
      Navigator.of(context).pop(true);
    }

    void setR(int i, String k, dynamic v) => setState(() => rows[i] = {...rows[i], k: v});
    void setA(int i, String k, dynamic v) => setState(() => add[i] = {...add[i], k: v});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '${pname(db, c['party'])} · $acct account · challan total ${money(tot)}. Receipts of this account clear the oldest dues first, so a change here can also move what other challans of ${pname(db, c['party'])} show as paid.',
          style: ts(size: Z.fsXs, color: C.mu),
        ),
        const SizedBox(height: 10),
        Tbl(
          empty: 'No payment received on this challan yet',
          h: const ['Receipt', 'Date', 'Received in', 'Amount (₹)', 'Also clears', ''],
          rows: [
            for (var i = 0; i < rows.length; i++)
              () {
                final r = rows[i], del = truthy(r['del']), lock = truthy(r['lock']);
                return [
                  Text(
                    str(r['ref']).ifEmpty('–'),
                    style: ts(
                      w: FontWeight.w600,
                      color: del ? C.mu : null,
                    ).copyWith(decoration: del ? TextDecoration.lineThrough : null),
                  ),
                  str(r['date']),
                  lock
                      ? Text('${acc(db, r['mode'])} (deposited cheque)', style: ts(color: C.mu))
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Select(v: str(r['mode']), c: (v) => setR(i, 'mode', v), o: modes, ns: true, width: 170, height: Z.hPay),
                            if (r['mode'] == 'Cheque') ...[
                              const SizedBox(width: 6),
                              SizedBox(
                                width: 110,
                                child: Fld(
                                  l: '',
                                  v: r['chq'],
                                  ph: 'Cheque no',
                                  c: (v) => setR(i, 'chq', v),
                                  noCheck: true,
                                ),
                              ),
                            ],
                          ],
                        ),
                  lock
                      ? money(n0(r['amt']))
                      : SizedBox(
                          width: 120,
                          child: Fld(
                            l: '',
                            t: 'number',
                            v: r['amt'],
                            dis: del,
                            c: (v) => setR(i, 'amt', v),
                            noCheck: true,
                          ),
                        ),
                  (r['other'] as List).isEmpty
                      ? '–'
                      : Text(
                          (r['other'] as List).join(', '),
                          style: ts(size: Z.fsXs, color: C.mu),
                        ),
                  lock
                      ? Text(
                          'edit on the Receipt page',
                          style: ts(size: Z.fsXs, color: C.mu),
                        )
                      : Btn(
                          del ? 'Keep' : 'Remove',
                          icon: del ? null : 'Trash',
                          sm: true,
                          onTap: () => setR(i, 'del', !del),
                        ),
                ];
              }(),
          ],
        ),
        for (var i = 0; i < add.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.end,
              children: [
                SizedBox(
                  width: 160,
                  child: Fld(l: 'New payment ${i + 1} (₹)', height: Z.hPay, t: 'number', v: add[i]['amt'], c: (v) => setA(i, 'amt', v)),
                ),
                SizedBox(
                  width: 190,
                  child: Fld(l: 'Received in', height: Z.hPay, ns: true, v: add[i]['mode'], c: (v) => setA(i, 'mode', v), o: modes),
                ),
                if (add[i]['mode'] == 'Cheque')
                  SizedBox(
                    width: 140,
                    child: Fld(l: 'Cheque no', req: true, v: add[i]['chq'], c: (v) => setA(i, 'chq', v)),
                  ),
                SizedBox(
                  width: 170,
                  child: Fld(l: 'Date', t: 'date', minDate: Api.entryMinDate, v: add[i]['date'], c: (v) => setA(i, 'date', v)),
                ),
                SizedBox(
                  width: 200,
                  child: Fld(l: 'Note (optional)', v: add[i]['note'], c: (v) => setA(i, 'note', v), ph: 'UPI ref / remarks'),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Btn.bad('', icon: 'Trash', tip: 'Remove', onTap: () => setState(() => add.removeAt(i))),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Btn(
            'Add payment',
            icon: 'Plus',
            onTap: () => setState(
              () => add.add({
                'amt': due(after) > 0 ? numStr(r2(due(after))) : '',
                'mode': 'Cash',
                'chq': '',
                'date': today(),
                'note': '',
              }),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Totals([
          ['Received on this challan (after saving)', money(n0(after['paid']))],
          [
            'Still due',
            Text(
              money(due(after)),
              style: ts(size: 14, w: FontWeight.w600, color: due(after) > 0.005 ? C.bad : C.ok),
            ),
            true,
          ],
          if (adv > 0.005)
            [
              '$acct advance of ${pname(db, c['party'])}',
              Text(
                money(adv),
                style: ts(w: FontWeight.w600, color: C.ok),
              ),
            ],
        ]),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Btn('Cancel', onTap: () => Navigator.of(context).pop(false)),
            const SizedBox(width: 8),
            Btn.primary('Save payments', icon: 'Save', onTap: save),
          ],
        ),
      ],
    );
  }
}

/// round 27: "Filter: Today (14 Nov 2026) · Party …" above a list opened from a Dashboard card, with Clear
String rangeLabel(String from, String to) {
  String? preset;
  for (final k in const [
    ['today', 'Today'],
    ['month', 'This month'],
    ['last', 'Last month'],
    ['fy', 'This financial year'],
  ]) {
    final r = range(k[0]);
    if (r[0] == from && r[1] == to) {
      preset = k[1];
      break;
    }
  }
  final dates = from.isEmpty && to.isEmpty
      ? 'All dates'
      : from == to
      ? fmtD(from)
      : '${from.isEmpty ? 'Start' : fmtD(from)} – ${to.isEmpty ? 'today' : fmtD(to)}';
  return preset == null ? dates : '$preset · $dates';
}


/// round 108: after a challan is approved, the server sends the MSG91 WhatsApp template with the challan PDF to the
/// party's mobile. The PDF is the one the app prints. Sent once per challan (the server checks).
/// Round 111: fire and forget – the app hands the PDF over and never waits for MSG91 or shows a message about it;
/// the server sends in the background and writes the result to the WhatsApp API log. The approval is never affected.
final Set<String> _waBusy = {};

/// round 144: is WhatsApp after approval on? (Settings › WhatsApp Message Settings › "Challan approved" ticked, set up
/// on the server, and allowed by the Super Admin) – only then is the Admin asked.
bool approvalWhatsappOn() {
  final co = firstSettings(store.db) ?? {};
  return !(co['waAuto'] == false || co['waReady'] == false || co['waAllowed'] == false);
}

/// round 144: between 9:00 PM and 9:00 AM (India time) the server keeps the message until 9:00 AM
bool waNightNow([DateTime? now]) {
  final t = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 5, minutes: 30));
  return t.hour >= 21 || t.hour < 9;
}

/// round 144: "Do you want to send the WhatsApp message and PDF to the party?" → true Yes, false No, null closed
Future<bool?> askApprovalWhatsapp(String party, {DateTime? now}) {
  final night = waNightNow(now);
  return showDialog<bool>(
    context: rootCtx,
    barrierColor: C.overlay,
    builder: (ctx) => ModalBox(
      title: 'Send WhatsApp?',
      maxWidth: 440,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 6, 0, 6),
            child: Text(
              'Do you want to send the WhatsApp message and PDF to the party?',
              key: const ValueKey('waAskText'),
              style: ts(size: 14, w: FontWeight.w600, height: 1.5),
            ),
          ),
          if (party.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(party, style: ts(size: 13, color: C.mu)),
            ),
          if (night)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'It is between 9:00 PM and 9:00 AM: the message and PDF will be sent at 9:00 AM.',
                key: const ValueKey('waAskNight'),
                style: ts(size: 13, color: C.warn),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Btn('No', key: const ValueKey('waAskNo'), onTap: () => Navigator.of(ctx).pop(false)),
              const SizedBox(width: 10),
              Btn.primary('Yes', key: const ValueKey('waAskYes'), icon: 'Send', onTap: () => Navigator.of(ctx).pop(true)),
            ],
          ),
        ],
      ),
    ),
  );
}

Future<void> sendApprovalWhatsapp(String id) async {
  if (!approvalWhatsappOn()) return;
  if (!_waBusy.add(id)) return; // Approve pressed twice on this device
  try {
    final ch = challansOf(store.db!).where((x) => eqId(x['id'], id)).firstOrNull;
    if (ch == null || ch['status'] != 'Approved') return;
    final bytes = await buildDocPdf(store.db!, ch, 'challan', await coNow(), share: true); // round 132: a Mixed challan goes in the Cash challan style
    await Api.challanWhatsapp(id, base64Encode(bytes)); // the server answers at once (202)
  } catch (e) {
    trace('approval WhatsApp: $e'); // log only – no toast
  } finally {
    _waBusy.remove(id);
  }
}
