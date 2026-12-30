import 'dart:math' as math;
// Port of daybook.jsx: every entry date-wise, newest first, in tabs Payment / Receipt / Sales / Purchase / General Entry (and All).
// Pick a Year, then a Month, then a Date — or a single date or a date range. Data comes from /api/reports/day-book.
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';
import 'details.dart' show openChallanNo, openTxn;

const _MON = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
const _TABS = [
  ['all', 'All', 'List'],
  ['payment', 'Payment', 'ArrowUpRight'],
  ['receipt', 'Receipt', 'ArrowDownLeft'],
  ['sales', 'Sales', 'Receipt'],
  ['purchase', 'Purchase', 'ShoppingCart'],
  ['general', 'General Entry', 'Repeat'],
];
String _p2(int n) => n.toString().padLeft(2, '0');
int _lastDay(String y, String m) =>
    DateTime(int.parse(y), int.parse(m) + 1, 0).day;
String _fmtLong(String d) {
  final t = DateTime.tryParse(d);
  return t == null ? d : DateFormat('EEE, d MMM y').format(t);
}

class DayBookPage extends StatefulWidget {
  final PageArgs a;
  const DayBookPage(this.a, {super.key});
  @override
  State<DayBookPage> createState() => _DayBookPageState();
}

class _DayBookPageState extends State<DayBookPage> with Refetch {
  M? get nav => widget.a.nav;
  final t0 = today();
  late String tab = str(nav?['tab']).ifEmpty('all');
  late String mode = truthy(nav?['date']) ? 'date' : 'browse';
  bool _modePicked = false; // round 146: a date mode was just picked – its date box takes the keyboard
  late String year = t0.substring(0, 4), month = t0.substring(5, 7), day = '';
  late String one = str(nav?['date']).ifEmpty(t0);
  late M rng = {'from': '${t0.substring(0, 8)}01', 'to': t0};
  String q = '', _fk = '';
  int page = 1;
  bool busy = true /* skeleton until the first load */;
  M data = {
    'rows': [],
    'total': 0,
    'page': 1,
    'pages': 1,
    'counts': {},
    'days': {},
    'years': [],
    'summary': {},
  };

  @override
  Widget build(BuildContext context) {
    final List<String> fr = mode == 'date'
        ? [one, one]
        : mode == 'range'
        ? [str(rng['from']), str(rng['to'])]
        : day.isNotEmpty
        ? [day, day]
        : month.isNotEmpty
        ? ['$year-$month-01', '$year-$month-${_p2(_lastDay(year, month))}']
        : ['$year-01-01', '$year-12-31'];
    final from = fr[0], to = fr[1];
    final size = Pager.globalSize();
    final fk = jsonOf([tab, from, to, q]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
      data = {
        ...data,
        'rows': [],
        'page': 1, // round 44: and no old page count, so "load more" waits for the new page 1
        'pages': 1,
      }; // round 7: a new filter shows the skeleton, not the old list
    }
    page = keepPage(page);
    final key = jsonOf([fk, page, size, year, mode]);
    want('list', key, () async {
      setS(() => busy = true);
      try {
        // round 178: after an edit the entries already shown load again in place (the list keeps its place)
        final k = await pageKeeping(data, page, size, (p, s) => Api.report('day-book', {
          'tab': tab,
          if (from.isNotEmpty) 'from': from,
          if (to.isNotEmpty) 'to': to,
          'year': mode == 'browse'
              ? year
              : (from.isNotEmpty ? from : t0).substring(0, 4),
          if (q.isNotEmpty) 'search': q,
          'page': p,
          'pageSize': s,
        }), order: false); // the Day Book's date groups follow the server's order
        if (still('list', key)) setS(() => data = k.into(data));
      } finally {
        if (still('list', key)) setS(() => busy = false);
      }
    });
    final days = asMap(data['days']), counts = asMap(data['counts']);
    int monthCount(String m) => days.entries
        .where((e) => e.key.length >= 7 && e.key.substring(5, 7) == m)
        .fold(0, (a, e) => a + n0(e.value).toInt());
    final years = {...asList(data['years']).map(str), year}.toList()
      ..sort((a, b) => b.compareTo(a));
    final label = mode == 'date'
        ? _fmtLong(one)
        : mode == 'range'
        ? '${str(rng['from']).ifEmpty('…')} to ${str(rng['to']).ifEmpty('…')}'
        : day.isNotEmpty
        ? _fmtLong(day)
        : month.isNotEmpty
        ? '${_MON[int.parse(month) - 1]} $year'
        : 'Year $year';
    final rows = maps(data['rows']);
    final total = n0(data['total']).toInt();
    final phone = isPhone(context);

    Widget chip(
      String top,
      String bottom, {
      required bool on,
      required bool has,
      bool today = false,
      required VoidCallback tap,
      double w = 78,
    }) => InkWell(mouseCursor: kClick, 
      onTap: tap,
      borderRadius: BorderRadius.circular(9),
      child: Container(
        width: w,
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        decoration: BoxDecoration(
          color: on ? C.ac : (has ? C.acSoft : C.card),
          border: Border.all(color: on ? C.ac : (today ? C.ac : C.bd)),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              top,
              style: ts(w: FontWeight.w700, color: on ? Colors.white : C.tx),
            ),
            Text(
              bottom,
              style: ts(
                size: 10.5,
                color: on ? Colors.white70 : (has ? C.acTx : C.mu),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );

    // round 7: the period filters – inline on desktop, in a bottom sheet on phone (changes apply at once)
    List<Widget> filterParts(
      void Function(void Function()) up, {
      bool sheet = false,
    }) => [
      Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.end,
        children: [
          HScroll(
            thin: true,
            child: Seg(
              v: mode,
              c: (v) => up(() => mode = v),
              o: const [
                ['browse', 'Year · Month · Date', 'Calendar'],
                ['date', 'Single date'],
                ['range', 'Date range'],
              ],
            ),
          ),
          if (mode == 'date')
            SizedBox(
              width: phone ? double.infinity : 180,
              child: Fld(
                l: 'Date',
                t: 'date',
                v: one,
                c: (v) => up(() => one = v.ifEmpty(t0)),
              ),
            ),
          if (mode == 'range') ...[
            SizedBox(
              width: phone ? 150 : 180,
              child: Fld(
                l: 'From',
                t: 'date',
                v: rng['from'],
                c: (v) => up(() => rng = {...rng, 'from': v}),
              ),
            ),
            SizedBox(
              width: phone ? 150 : 180,
              child: Fld(
                l: 'To',
                t: 'date',
                v: rng['to'],
                c: (v) => up(() => rng = {...rng, 'to': v}),
              ),
            ),
          ],
          if (!sheet)
            SearchIn(
              v: q,
              c: (v) => setState(() => q = v),
              ph: 'No, party, account, note',
              maxWidth: 260,
            ),
        ],
      ),
      if (mode == 'browse') ...[
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: 160,
            child: Fld(
              l: 'Year',
              ns: true,
              v: year,
              c: (y) => up(() {
                year = y;
                month = '';
                day = '';
              }),
              o: years.map((y) => [y, y]).toList(),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var i = 0; i < 12; i++)
              () {
                final k = _p2(i + 1), n = monthCount(k);
                return chip(
                  _MON[i],
                  n > 0 ? '$n entr${n == 1 ? 'y' : 'ies'}' : 'No Entry',
                  on: month == k,
                  has: n > 0,
                  w: phone ? 74 : 86,
                  tap: () => up(() {
                    month = month == k ? '' : k;
                    day = '';
                  }),
                );
              }(),
          ],
        ),
        if (month.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (var i = 1; i <= _lastDay(year, month); i++)
                () {
                  final d = '$year-$month-${_p2(i)}', n = n0(days[d]).toInt();
                  return chip(
                    '$i',
                    n > 0 ? '$n' : 'No Entry',
                    on: day == d,
                    has: n > 0,
                    today: d == t0,
                    w: 54,
                    tap: () => up(() => day = day == d ? '' : d),
                  );
                }(),
            ],
          ),
        ],
      ],
    ];

    // round 65 (desktop app): row 1 period type · Year · Search · Export PDF; then the 12 months on ONE row; then the
    // dates of the month on the next row (each row lined up, scrolling sideways only if the window is very narrow)
    Widget deskTop(VoidCallback exportX) {
      // round 66: only the Year dropdown (no separate "Year" label), the same height as the other filters on the row
      final yearBox = SizedBox(
        key: const ValueKey('db-year'),
        width: 110,
        child: Combo(
          ns: true,
          v: year,
          c: (y) => setState(() {
            year = y;
            month = '';
            day = '';
          }),
          o: years.map((y) => [y, y]).toList(),
          ph: 'Year',
        ),
      );
      final row1 = Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Seg(
            v: mode,
            c: (v) => setState(() {
              _modePicked = v != mode;
              mode = v;
            }),
            o: const [
              ['browse', 'Year · Month · Date', 'Calendar'],
              ['date', 'Single date'],
              ['range', 'Date range'],
            ],
          ),
          const SizedBox(width: 12),
          if (mode == 'browse') yearBox,
          // round 66: plain date boxes (no empty label space), so they sit on the same line as the other filters
          // round 146 (desktop app): picking Single date / Date range puts the keyboard in the (first) date box
          if (mode == 'date') DateBox(width: 150, v: one, autoFocus: _modePicked, c: (v) => setState(() => one = v.ifEmpty(t0))),
          if (mode == 'range') ...[
            DateBox(width: 140, v: str(rng['from']), autoFocus: _modePicked, c: (v) => setState(() => rng = {...rng, 'from': v})),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text('to', style: ts(size: Z.fsSm, color: C.mu))),
            DateBox(width: 140, v: str(rng['to']), c: (v) => setState(() => rng = {...rng, 'to': v})),
          ],
          const SizedBox(width: 12),
          Expanded(child: Align(alignment: Alignment.centerLeft, child: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'No, party, account, note', maxWidth: 320))),
          const SizedBox(width: 12),
          Btn('Export PDF', icon: 'Download', onTap: exportX),
        ],
      );
      // [slots]: the number of equal places on the row (more than the cells: the last places stay empty, so two rows
      // of dates line up column by column)
      Widget line(List<Widget> cells, double minCell, {int? slots}) => LayoutBuilder(
            builder: (_, cs) {
              final n = math.max(cells.length, slots ?? 0);
              final fit = cs.maxWidth / n - 6 >= minCell;
              Widget cell(int i) => i < cells.length ? cells[i] : const SizedBox();
              final r = Row(children: [
                for (var i = 0; i < n; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  fit ? Expanded(child: cell(i)) : SizedBox(width: minCell, child: cell(i)),
                ],
              ]);
              return fit ? r : HScroll(thin: true, child: r);
            },
          );
      final months = [
        for (var i = 0; i < 12; i++)
          () {
            final k = _p2(i + 1), n = monthCount(k);
            return chip(_MON[i], n > 0 ? '$n entr${n == 1 ? 'y' : 'ies'}' : 'No Entry', on: month == k, has: n > 0, w: double.infinity, tap: () => setState(() {
                  month = month == k ? '' : k;
                  day = '';
                }));
          }(),
      ];
      final dates = month.isEmpty
          ? const <Widget>[]
          : [
              for (var i = 1; i <= _lastDay(year, month); i++)
                () {
                  final d = '$year-$month-${_p2(i)}', n = n0(days[d]).toInt();
                  return chip('$i', n > 0 ? '$n' : '–', on: day == d, has: n > 0, today: d == t0, w: double.infinity, tap: () => setState(() => day = day == d ? '' : d));
                }(),
            ];
      return Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(12), boxShadow: C.sh),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          row1,
          if (mode == 'browse') ...[
            const SizedBox(height: 10),
            line(months, 74),
            // round 66: the dates of the month in TWO rows (first half, second half: 1–16 and 17–31 in a 31-day month), lined up in the same columns
            if (dates.isNotEmpty) ...[
              const SizedBox(height: 8),
              line(dates.take((dates.length + 1) ~/ 2).toList(), 40, slots: (dates.length + 1) ~/ 2),
              const SizedBox(height: 6),
              line(dates.skip((dates.length + 1) ~/ 2).toList(), 40, slots: (dates.length + 1) ~/ 2),
            ],
          ],
        ]),
      );
    }

    void exportX() => csv(
      'day-book-${from.ifEmpty('all')}-${to.ifEmpty('all')}',
      ['Date', 'Type', 'No', 'Party', 'Account', 'Details', 'Amount'],
      rows
          .map(
            (r) => [
              r['date'],
              r['type'],
              r['no'],
              r['party'],
              r['account'],
              r['detail'],
              r['amount'],
            ],
          )
          .toList(),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // round 32: search and filters on top, then the four small cards in one row, then the list (no "Day Book" heading)
        if (phone)
          phoneSearchRow(
            search: SearchIn(
              v: q,
              c: (v) => setState(() => q = v),
              ph: 'No, party, account, note',
            ),
            buttons: [
              sqBtn(
                'Filter',
                'Filters',
                () => openModal(
                  (ctx) => StatefulBuilder(
                    builder: (ctx, ss) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ...filterParts((f) {
                          setState(f);
                          ss(() {});
                        }, sheet: true),
                        const SizedBox(height: 16),
                        Btn.primary(
                          'Done',
                          icon: 'Check',
                          onTap: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                  ),
                  title: 'Day Book filters',
                ),
                // round 34: blue dot while the period is not the default (this month)
                badge: mode != 'browse' || year != t0.substring(0, 4) || month != t0.substring(5, 7) || day.isNotEmpty ? 1 : 0,
              ),
              sqBtn('Download', 'Export PDF', exportX),
            ],
          )
        else if (deskUi(context))
          deskTop(exportX)
        else
          ...filterParts(setState),
        if (!phone && !deskUi(context))
          Align(
            alignment: Alignment.centerRight,
            child: Padding(padding: const EdgeInsets.only(top: 6), child: Btn('Export PDF', icon: 'Download', onTap: exportX)),
          ),
        const SizedBox(height: 10),
        // round 66 (desktop app): no Entries / Receipts / Sales / General entries cards (the tabs below show the counts)
        if (!deskUi(context))
        StatStrip([
            Stat(
              loading: busy && maps(data['rows']).isEmpty,
              ic: 'BookOpen',
              k: 'Entries',
              on: () => setState(() => tab = 'all'),
              v: '${n0(counts['all']).toInt()}',
              sub: label,
            ),
            Stat(
              loading: busy && maps(data['rows']).isEmpty,
              ic: 'ArrowDownLeft',
              k: 'Receipts',
              on: () => setState(() => tab = 'receipt'),
              v: '${n0(counts['receipt']).toInt()}',
              sub: 'Payments ${n0(counts['payment']).toInt()}',
            ),
            Stat(
              loading: busy && maps(data['rows']).isEmpty,
              ic: 'Receipt',
              k: 'Sales',
              on: () => setState(() => tab = 'sales'),
              v: '${n0(counts['sales']).toInt()}',
              sub: 'Purchases ${n0(counts['purchase']).toInt()}',
            ),
            Stat(
              loading: busy && maps(data['rows']).isEmpty,
              ic: 'Repeat',
              k: 'General entries',
              on: () => setState(() => tab = 'general'),
              v: '${n0(counts['general']).toInt()}',
              sub: tab == 'all'
                  ? 'Pick a tab to see its total'
                  : 'Total in this tab ${money(asMap(data['summary'])['amount'] ?? 0)}',
            ),
        ]),
        SizedBox(height: deskUi(context) ? 0 : 14),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // round 170: the tab row scrolls itself – it was inside a second sideways scroll, so on the phone it had
              // no width to fit in, never scrolled its open tab into view, and a swipe on it changed the tab instead
              TabsBar(
                v: tab,
                c: (v) => setState(() => tab = v),
                o: _TABS
                    .map(
                      (t) => [
                        t[0],
                        '${t[1]} (${n0(counts[t[0]]).toInt()})',
                        t[2],
                      ],
                    )
                    .toList(),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(label, style: ts(w: FontWeight.w700, size: 14)),
                  Text(
                    '$total entr${total == 1 ? 'y' : 'ies'} · latest first',
                    style: ts(color: C.mu),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Tbl(
                loading: busy,
                empty: 'No Entry',
                // round 21: tap an entry to open its challan / receipt / voucher / purchase
                onRow: (i) {
                  final r = rows[i];
                  if (r['kind'] == 'sales') {
                    openChallanNo(r['no'], id: r['id']);
                  } else {
                    openTxn({'type': r['type'], 'id': r['id'], 'ref': r['no']});
                  }
                },
                h: const [
                  'S No',
                  'Date',
                  'Type',
                  'No',
                  'Party',
                  'Account / bill',
                  'Details',
                  'Amount',
                ],
                rows: [
                  for (var i = 0; i < rows.length; i++)
                    () {
                      final r = rows[i];
                      return [
                        sno(
                          i,
                          n0(data['page']).toInt().clamp(1, 1 << 30),
                          size,
                        ),
                        str(r['date']),
                        Tag(str(r['type'])),
                        Text(
                          str(r['no']).ifEmpty('–'),
                          style: ts(w: FontWeight.w600),
                        ),
                        str(r['party']).ifEmpty('–'),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (truthy(r['bill'])) ...[
                              billTag(str(r['bill'])),
                              const SizedBox(width: 6),
                            ],
                            Text(str(r['account'])),
                          ],
                        ),
                        cut(str(r['detail']).ifEmpty('–'), 260),
                        money(r['amount']),
                      ];
                    }(),
                ],
                foot: rows.isNotEmpty && tab != 'all'
                    ? [
                        '',
                        '',
                        '',
                        '',
                        '',
                        '',
                        'Total ($total)',
                        money(asMap(data['summary'])['amount'] ?? 0),
                      ]
                    : null,
              ),
              Pager(
                page: n0(data['page']).toInt().clamp(1, 1 << 30),
                pages: n0(data['pages']).toInt(),
                total: total,
                onPage: (p) => setState(() => page = p),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
