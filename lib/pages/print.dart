// Port of Print (ui.jsx): the challan / quotation / sale return printout, built as an A4 PDF.
import "dart:io" show Platform;
// The preview has Print, Share and Save buttons (desktop print dialog; on Android the share sheet offers WhatsApp, mail…).
import "dart:typed_data";
import "package:flutter/material.dart";
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';

import '../ui/widgets.dart';

/// company phone numbers as printed: "98270 12345 / 98270 67890" (round 3: second phone)
String _phones(M co) => [co['phone'], co['phone2']].map(str).map((x) => x.trim()).where((x) => x.isNotEmpty).join(' / ');

const _KIND = {'quote': 'QUOTATION', 'GST': 'TAX CHALLAN', 'CASH': 'CASH CHALLAN'};
const _MONS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String _fmtDate(dynamic d0) {
  final d = str(d0);
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(d)) return d;
  return '${d.substring(8, 10)} ${_MONS[int.parse(d.substring(5, 7)) - 1]} ${d.substring(0, 4)}';
}

pw.ThemeData? _theme;
Future<pw.ThemeData> _pdfTheme() async {
  if (_theme != null) return _theme!;
  final r = pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-Regular.ttf'));
  final b = pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-Bold.ttf'));
  return _theme = pw.ThemeData.withFont(base: r, bold: b);
}

/// open the print preview of a challan / quotation
Future<void> openPrint(M doc, String kind) => openModal((ctx) => _PrintView(doc: doc, kind: kind), title: 'Print ${doc['no']}', page: true, wide: true);

class _PrintView extends StatefulWidget {
  final M doc;
  final String kind;
  const _PrintView({required this.doc, required this.kind});
  @override
  State<_PrintView> createState() => _PrintViewState();
}

class _PrintViewState extends State<_PrintView> {
  M co = {...?firstSettings(store.db)};
  bool ready = false;
  @override
  void initState() {
    super.initState();
    Api.settingsGet().then((r) {
      if (r is Map) co = {...co, ...asMap(r['data'] ?? r)};
    }).catchError((_) {}).whenComplete(() {
      if (mounted) setState(() => ready = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) return const Loader();
    return SizedBox(
      height: MediaQuery.of(context).size.height - 140,
      child: PdfPreview.builder(
        pagesBuilder: zoomPages,
        dpi: 220, // sharp enough to read when zoomed in
        build: (fmt) => buildDocPdf(store.db!, widget.doc, widget.kind, co),
        pdfFileName: '${widget.doc['no']}.pdf',
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        initialPageFormat: PdfPageFormat.a4,
      ),
    );
  }
}

Future<List<int>> _logo(M co) async {
  final l = str(co['logo']);
  if (!l.startsWith('data:image')) return [];
  try {
    return UriData.parse(l).contentAsBytes();
  } catch (_) {
    return [];
  }
}

/// round 8: the company block for one bill — the logo ticked for this bill type (GST or Cash), and on a Kachha
/// (Cash) challan the separate Kachha company details when they are filled in Settings
M coForBill(M co, String bill) {
  final out = {...co};
  final ls = co['logos'];
  if (ls is List) {
    final want = bill == 'GST' ? 'gst' : 'cash';
    final pick = maps(ls).where((l) => truthy(l[want])).firstOrNull;
    out['logo'] = pick == null ? '' : str(pick['img']);
  }
  final cc = co['cashCo'];
  if (bill != 'GST' && cc is Map && str(cc['name']).trim().isNotEmpty) {
    for (final k in const ['name', 'address', 'city', 'state', 'pincode', 'phone', 'phone2', 'email']) {
      out[k] = str(cc[k]);
    }
    out['website'] = '';
    out['_ownCash'] = true;
  }
  return out;
}

Future<Uint8List> buildDocPdf(M db, M doc, String kind, M co0) async {
  final co = coForBill(co0, billOf(doc));
  final theme = await _pdfTheme();
  final logo = await _logo(co);
  final company = str(co['name']).ifEmpty('Plywood Accounts');
  final party = partyById(db, doc['party']) ?? {};
  final b = billOf(doc), gst = b == 'GST', k = calc(doc), ret = truthy(doc['ret']);
  // round 11: Tax challan rates typed including GST print the rate with GST, next to the taxable value
  final inc = gst && truthy(doc['inc']);
  // STP (round 8): the tax challan shows the rates scaled to the GST part
  final kk = gst ? k.k : 1.0;
  final items = maps(doc['items']);
  final hsn = <String, List<double>>{};
  if (gst) {
    for (final i in items) {
      final h = str(prod(db, i['pid'])['hsn']).ifEmpty('—');
      final base = (ret ? -n0(i['qty']) : n0(i['qty'])) * n0(i['rate']) * kk;
      final e = hsn.putIfAbsent(h, () => [0, 0]);
      e[0] += base;
      e[1] += base * n0(i['gst']) / 100;
    }
  }
  final pb = kind != 'quote' && !ret && doc['status'] != 'Pending' ? challanPayments(db, doc) : {'rows': [], 'paid': 0};
  final showCo = kind == 'quote' ? '' : gst ? 'full' : truthy(co['cashShowCo']) || truthy(co['_ownCash']) ? 'basic' : '';
  final title = kind == 'quote' ? 'QUOTATION${gst ? ' (GST)' : ''}' : ret ? 'SALE RETURN / CREDIT NOTE' : truthy(doc['direct']) ? (b == 'GST' ? 'TAX INVOICE' : 'CASH SALE') : _KIND[b]!; // round 14: a direct sale is not a challan
  final showPay = kind != 'quote' && !ret;
  const grey = PdfColor.fromInt(0xFF64748B), line = PdfColor.fromInt(0xFFCBD5E1), head = PdfColor.fromInt(0xFFF1F5F9);
  pw.TextStyle s([double sz = 9, bool bold = false, PdfColor? c]) => pw.TextStyle(fontSize: sz, fontWeight: bold ? pw.FontWeight.bold : null, color: c);
  pw.Widget lbl(String t) => pw.Text(t.toUpperCase(), style: s(7.5, true, grey));
  final addr = [co['address'], co['city'], truthy(co['state']) ? '${co['state']}${truthy(co['pincode']) ? ' – ${co['pincode']}' : ''}' : null, !truthy(co['state']) ? co['pincode'] : null].where(truthy).map(str).join(', ');

  final rateCol = !gst ? 'Rate' : inc ? 'Rate (incl. GST)' : 'Rate (excl. GST)';
  final cols = ['#', 'Description', if (gst) 'HSN', 'Unit', 'Qty', rateCol, if (gst) ...['Taxable', 'GST %'], 'Amount'];
  final right = {for (var i = 0; i < cols.length; i++) if (['Qty', rateCol, 'Taxable', 'GST %', 'Amount'].contains(cols[i])) i};
  final rows = <List<String>>[];
  for (var n = 0; n < items.length; n++) {
    final i1 = items[n], i0 = kk < 1 ? {...i1, 'rate': n0(i1['rate']) * kk, if (truthy(i1['sqr'])) 'sqr': n0(i1['sqr']) * kk} : i1;
    final i2 = ret ? {...i0, 'qty': -n0(i0['qty'])} : i0, p = prod(db, i2['pid']);
    final base = n0(i2['qty']) * n0(i2['rate']), tx = gst ? base * n0(i2['gst']) / 100 : 0;
    // inclusive: the printed rate carries the GST (the taxable column still shows the value before GST)
    final m = inc ? 1 + n0(i2['gst']) / 100 : 1.0;
    final i = m == 1 ? i2 : {...i2, 'rate': n0(i2['rate']) * m, if (truthy(i2['sqr'])) 'sqr': n0(i2['sqr']) * m};
    // round 8: a sq.ft product already shows its sq.ft in the quantity ("2 Pcs (37.5 Sq.Ft)"), so no second sq.ft line
    // round 11: a product kept in pieces / sheets shows no sq.ft, unless that line was priced per sq.ft (older challans)
    final sq = isSqUnit(p['unit']) || !truthy(i['sqr']) ? 0.0 : sqftOf(p, i);
    final perU = n0(i['uq']) != 0 && truthy(i['uu']) ? n0(i['qty']) / n0(i['uq']) : 1.0, uName = truthy(i['uu']) ? str(i['uu']) : str(p['unit']);
    rows.add([
      '${n + 1}',
      str(p['name']),
      if (gst) str(p['hsn']),
      isSqUnit(p['unit']) && truthy(i['uu']) && perU != 1 ? '$uName\n(${numStr(r2(perU))} sq.ft)' : str(p['unit']),
      qtyText(p, i) + (sq > 0 ? '\n${numStr(sq)} sq.ft' : ''),
      truthy(i['sqr']) ? '${money(i['sqr'])}/sq.ft\n(= ${money(r2(n0(i['rate']) * perU))}/$uName)' : money(i['rate']) + (sq > 0 ? '\n(${money(r2(n0(i['rate']) / n0(p['sqft'])))}/sq.ft)' : ''),
      if (gst) ...[money(base), '${numStr(n0(i['gst']))}%'],
      money(base + tx),
    ]);
  }
  // round 16 (round 20: called Freight amount): the delivery charge prints as one more line, with GST on it on a Tax challan
  final dl = dlvOf(doc);
  if (dl > 0 && !ret) {
    final g = dlvGstOf(doc), base = dl * kk, tx = gst ? base * g / 100 : 0.0;
    rows.add([
      '${items.length + 1}',
      'Freight amount',
      if (gst) '',
      '',
      '1',
      money(inc ? base * (1 + g / 100) : base),
      if (gst) ...[money(base), '${numStr(g)}%'],
      money(base + tx),
    ]);
    if (gst) {
      final e = hsn.putIfAbsent('Freight', () => [0, 0]);
      e[0] += base;
      e[1] += tx;
    }
  }
  final totRows = <List<String>>[
    if (gst) ['GST on rates', inc ? 'Inclusive' : 'Exclusive'],
    [gst ? 'Taxable value' : 'Sub total', money(k.taxable)],
    if (gst && k.cgst > 0) ...[
      ['CGST', money(k.cgst)],
      ['SGST', money(k.sgst)]
    ],
    if (gst && k.igst > 0) ['IGST', money(k.igst)],
  ];
  final grand = [ret ? 'Credit to party' : 'Total', money(k.total.abs())];
  final payRows = <List<String>>[];
  if (showPay) {
    final pr = maps(pb['rows']);
    if (pr.isNotEmpty) {
      for (final r in pr) {
        payRows.add([str(r['label']), money(r['amt'])]);
      }
      payRows.add(['Total received', money(pb['paid'])]);
      payRows.add(['Balance due', money(r2(k.total - n0(pb['paid'])).clamp(0, double.infinity))]);
    } else {
      payRows.add(['Received', money(n0(doc['paid']))]);
      payRows.add(['Balance due', money(k.total - n0(doc['paid']))]);
    }
  }

  final pdf = pw.Document(theme: theme, title: str(doc['no']));
  pdf.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(28),
    build: (ctx) => [
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 8),
        color: head,
        child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.SizedBox(width: 120),
          pw.Text(title, style: s(12, true)),
          pw.SizedBox(width: 120, child: pw.Text(doc['status'] == 'Pending' ? 'PENDING APPROVAL' : showPay ? 'ORIGINAL FOR RECIPIENT' : '', textAlign: pw.TextAlign.right, style: s(7, false, grey))),
        ]),
      ),
      pw.SizedBox(height: 10),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
          child: showCo.isEmpty
              ? pw.SizedBox()
              : pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                  if (logo.isNotEmpty) pw.Container(height: 56, width: 110, margin: const pw.EdgeInsets.only(right: 10), child: pw.Image(pw.MemoryImage(Uint8List.fromList(logo)), fit: pw.BoxFit.contain)),
                  pw.Expanded(
                      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                    pw.Text(company, style: s(15, true)),
                    if (addr.isNotEmpty) pw.Text(addr, style: s(8.5, false, grey)),
                    if (showCo == 'full') ...[
                      pw.Text([if (_phones(co).isNotEmpty) 'Phone: ${_phones(co)}', if (truthy(co['email'])) 'Email: ${co['email']}', if (truthy(co['website'])) str(co['website'])].join(' · '), style: s(8.5, false, grey)),
                      pw.Text(
                          [if (truthy(co['gst'])) 'GSTIN: ${co['gst']}', if (truthy(co['gst'])) 'State code: ${str(co['gst']).substring(0, 2)}', if (truthy(co['pan'])) 'PAN: ${co['pan']}'].join(' · '),
                          style: s(8.5, false, grey)),
                    ] else if (_phones(co).isNotEmpty)
                      pw.Text('Phone: ${_phones(co)}', style: s(8.5, false, grey)),
                  ])),
                ]),
        ),
        pw.Table(columnWidths: const {0: pw.FixedColumnWidth(90), 1: pw.FixedColumnWidth(110)}, children: [
          for (final r in [
            [kind == 'quote' ? 'Quotation No' : gst ? 'Tax Challan No' : 'Cash Challan No', str(doc['no'])],
            ['Date', _fmtDate(doc['date'])],
            if (truthy(doc['from'])) ['Against', str(doc['from'])],
            if (truthy(doc['by'])) ['Made by', str(doc['by'])],
            if (truthy(doc['paperNo'])) ['Paper challan', str(doc['paperNo'])],
            if (truthy(doc['nar'])) ['Narration', str(doc['nar'])],
          ])
            pw.TableRow(children: [
              pw.Padding(padding: const pw.EdgeInsets.all(2), child: pw.Text(r[0], style: s(8.5, false, grey))),
              pw.Padding(padding: const pw.EdgeInsets.all(2), child: pw.Text(r[1], style: s(9, r[0].contains('No')))),
            ]),
        ]),
      ]),
      pw.SizedBox(height: 10),
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(vertical: 8),
        decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: line), bottom: pw.BorderSide(color: line))),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            lbl('Bill to'),
            pw.Text(str(party['name']), style: s(10, true)),
            if (gst || kind == 'quote') ...[
              if (truthy(party['company'])) pw.Text(str(party['company']), style: s()),
              if (truthy(party['address'])) pw.Text(str(party['address']), style: s()),
            ],
            if (truthy(party['mobile'])) pw.Text(str(party['mobile']), style: s()),
            if ((gst || kind == 'quote') && truthy(party['gst'])) pw.Text('GSTIN: ${party['gst']}', style: s()),
          ])),
          if (gst)
            pw.Expanded(
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              lbl('Supply'),
              pw.Text('Place of supply: ${stateOf(party['gst']).ifEmpty(stateOf(co['gst'])).ifEmpty('—')}', style: s()),
              pw.Text(truthy(doc['inter']) ? 'Inter-state (IGST)' : 'Intra-state (CGST + SGST)', style: s()),
            ])),
          if (truthy(doc['driver']) || truthy(doc['vehicle']))
            pw.Expanded(
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              lbl('Dispatch'),
              pw.Text('Driver: ${str(doc['driver'])}', style: s()),
              pw.Text('Vehicle: ${str(doc['vehicle'])}', style: s()),
            ])),
        ]),
      ),
      pw.SizedBox(height: 10),
      pw.TableHelper.fromTextArray(
        headers: cols,
        data: rows,
        border: pw.TableBorder.all(color: line, width: .5),
        headerStyle: s(8.5, true),
        headerDecoration: const pw.BoxDecoration(color: head),
        cellStyle: s(8.5),
        cellAlignments: {for (final i in right) i: pw.Alignment.topRight},
        headerAlignments: {for (final i in right) i: pw.Alignment.centerRight},
        columnWidths: {0: const pw.FixedColumnWidth(22), 1: const pw.FlexColumnWidth(3)},
      ),
      pw.SizedBox(height: 10),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          lbl('Amount in words'),
          pw.Text(inWords(k.total.abs()), style: s(9, true)),
          if (gst) ...[
            pw.SizedBox(height: 6),
            pw.Text(
                inc
                    ? 'Rates are inclusive of GST. Taxable value = amount / (1 + GST %), GST = amount - taxable value.'
                    : 'Rates are exclusive of GST. GST is added on the taxable value.',
                style: s(8, false, grey)),
          ],
          if (gst && showCo.isNotEmpty && truthy(co['bank'])) ...[pw.SizedBox(height: 8), lbl('Bank details'), pw.Text(str(co['bank']), style: s())],
          if (truthy(co['terms'])) ...[pw.SizedBox(height: 8), lbl('Terms & conditions'), pw.Text(str(co['terms']), style: s(8))],
        ])),
        pw.SizedBox(width: 16),
        pw.SizedBox(
          width: 220,
          child: pw.Column(children: [
            for (final r in totRows) _kv(r, s()),
            pw.Container(
                decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: line))),
                child: _kv(grand, s(11, true))),
            for (final r in payRows) _kv(r, s(9, r[0] == 'Total received' || r[0] == 'Balance due')),
          ]),
        ),
      ]),
      if (gst && hsn.isNotEmpty) ...[
        pw.SizedBox(height: 10),
        pw.TableHelper.fromTextArray(
          headers: ['HSN', 'Taxable', if (k.igst > 0) 'IGST' else ...['CGST', 'SGST'], 'Total tax'],
          data: [
            for (final e in hsn.entries) [e.key, money(e.value[0]), if (k.igst > 0) money(e.value[1]) else ...[money(e.value[1] / 2), money(e.value[1] / 2)], money(e.value[1])]
          ],
          border: pw.TableBorder.all(color: line, width: .5),
          headerStyle: s(8, true),
          headerDecoration: const pw.BoxDecoration(color: head),
          cellStyle: s(8),
          cellAlignments: {1: pw.Alignment.centerRight, 2: pw.Alignment.centerRight, 3: pw.Alignment.centerRight, 4: pw.Alignment.centerRight},
        ),
      ],
      pw.SizedBox(height: 40),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        pw.Text("Receiver's signature", style: s(8.5, false, grey)),
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
          if (showCo.isNotEmpty) ...[pw.Text('For $company', style: s(9, true)), pw.SizedBox(height: 26)],
          pw.Text('Authorised signatory', style: s(8.5, false, grey)),
        ]),
      ]),
      if (gst) pw.Padding(padding: const pw.EdgeInsets.only(top: 12), child: pw.Center(child: pw.Text('This is a computer generated Tax challan.', style: s(7.5, false, grey)))),
    ],
  ));
  return pdf.save();
}

pw.Widget _kv(List<String> r, pw.TextStyle st) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text(r[0], style: st), pw.Text(r[1], style: st)]),
    );

/// receipt / payment voucher: company head, meta, party, optional table, amount in words, signatures
Future<void> openVoucherPrint({
  required String name,
  required String title,
  required String tag,
  required List<List<String>> meta,
  required String partyLbl,
  required List<String> partyLines,
  required String sideLbl,
  required List<String> sideLines,
  List<String>? head,
  List<List<String>> rows = const [],
  required double amount,
  required String sign,
}) =>
    openModal(
        (ctx) => _PdfView(
            name: name,
            build: (co0) async {
              final co = coForBill(co0, 'GST');
              final theme = await _pdfTheme();
              final logo = await _logo(co);
              final company = str(co['name']).ifEmpty('Plywood Accounts');
              const grey = PdfColor.fromInt(0xFF64748B), line = PdfColor.fromInt(0xFFCBD5E1), hd = PdfColor.fromInt(0xFFF1F5F9);
              pw.TextStyle s([double sz = 9, bool bold = false, PdfColor? c]) => pw.TextStyle(fontSize: sz, fontWeight: bold ? pw.FontWeight.bold : null, color: c);
              pw.Widget lbl(String t) => pw.Text(t.toUpperCase(), style: s(7.5, true, grey));
              final pdf = pw.Document(theme: theme, title: name);
              pdf.addPage(pw.Page(
                pageFormat: PdfPageFormat.a4,
                margin: const pw.EdgeInsets.all(28),
                build: (c) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                    color: hd,
                    child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
                      pw.SizedBox(width: 120),
                      pw.Text(title, style: s(12, true)),
                      pw.SizedBox(width: 120, child: pw.Text(tag, textAlign: pw.TextAlign.right, style: s(7, false, grey))),
                    ]),
                  ),
                  pw.SizedBox(height: 10),
                  pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                    if (logo.isNotEmpty) pw.Container(height: 50, width: 100, margin: const pw.EdgeInsets.only(right: 10), child: pw.Image(pw.MemoryImage(Uint8List.fromList(logo)), fit: pw.BoxFit.contain)),
                    pw.Expanded(
                        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                      pw.Text(company, style: s(15, true)),
                      if (truthy(co['address'])) pw.Text(str(co['address']), style: s(8.5, false, grey)),
                      pw.Text([if (_phones(co).isNotEmpty) 'Phone: ${_phones(co)}', if (truthy(co['gst'])) 'GSTIN: ${co['gst']}'].join(' · '), style: s(8.5, false, grey)),
                    ])),
                    pw.Table(columnWidths: const {0: pw.FixedColumnWidth(70), 1: pw.FixedColumnWidth(140)}, children: [
                      for (final r in meta)
                        pw.TableRow(children: [
                          pw.Padding(padding: const pw.EdgeInsets.all(2), child: pw.Text(r[0], style: s(8.5, false, grey))),
                          pw.Padding(padding: const pw.EdgeInsets.all(2), child: pw.Text(r[1], style: s(9, true))),
                        ]),
                    ]),
                  ]),
                  pw.SizedBox(height: 10),
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(vertical: 8),
                    decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: line), bottom: pw.BorderSide(color: line))),
                    child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                      pw.Expanded(
                          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                        lbl(partyLbl),
                        for (var i = 0; i < partyLines.length; i++)
                          if (partyLines[i].isNotEmpty) pw.Text(partyLines[i], style: s(i == 0 ? 10 : 9, i == 0)),
                      ])),
                      pw.Expanded(
                          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                        lbl(sideLbl),
                        for (var i = 0; i < sideLines.length; i++)
                          if (sideLines[i].isNotEmpty) pw.Text(sideLines[i], style: s(9, i == 0 && sideLines.length > 1)),
                      ])),
                    ]),
                  ),
                  if (head != null) ...[
                    pw.SizedBox(height: 10),
                    pw.TableHelper.fromTextArray(
                      headers: head,
                      data: rows,
                      border: pw.TableBorder.all(color: line, width: .5),
                      headerStyle: s(8.5, true),
                      headerDecoration: const pw.BoxDecoration(color: hd),
                      cellStyle: s(8.5),
                      cellAlignments: {for (var i = 2; i < head.length; i++) i: pw.Alignment.centerRight},
                    ),
                  ],
                  pw.SizedBox(height: 10),
                  pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                    pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [lbl('Amount in words'), pw.Text(inWords(amount), style: s(9, true))])),
                    pw.SizedBox(width: 200, child: _kv(['Amount', money(amount)], s(11, true))),
                  ]),
                  pw.SizedBox(height: 46),
                  pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
                    pw.Text(sign, style: s(8.5, false, grey)),
                    pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [pw.Text('For $company', style: s(9, true)), pw.SizedBox(height: 26), pw.Text('Authorised signatory', style: s(8.5, false, grey))]),
                  ]),
                ]),
              ));
              return pdf.save();
            }),
        title: name,
        page: true,
        wide: true);

/// a simple report / list as PDF (sharePdf in pdf.js): heading lines and one table
Future<Uint8List> tablePdfBytes(String name, List<String> lines, List<String> head, List<List<String>> rows, {List<String>? foot, Set<int> right = const {}}) async {
  final theme = await _pdfTheme();
  const line = PdfColor.fromInt(0xFFCBD5E1);
  final pdf = pw.Document(theme: theme, title: name);
  pdf.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(28),
    build: (c) => [
      if (lines.isNotEmpty) pw.Text(lines[0], style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
      for (final l in lines.skip(1)) pw.Text(l, style: const pw.TextStyle(fontSize: 9.5)),
      pw.SizedBox(height: 8),
      pw.TableHelper.fromTextArray(
        headers: head,
        data: [...rows, if (foot != null) foot],
        border: pw.TableBorder.all(color: line, width: .5),
        headerStyle: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
        headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF3870E3)),
        cellStyle: const pw.TextStyle(fontSize: 8.5),
        cellAlignments: {for (final i in right) i: pw.Alignment.centerRight},
        headerAlignments: {for (final i in right) i: pw.Alignment.centerRight},
      ),
    ],
  ));
  return pdf.save();
}

Future<void> openTablePdf(String name, List<String> lines, List<String> head, List<List<String>> rows, {List<String>? foot, Set<int> right = const {}}) => openModal(
    (ctx) => _PdfView(name: name, build: (co) => tablePdfBytes(name, lines, head, rows, foot: foot, right: right)),
    title: name,
    page: true,
    wide: true);

/// round 10: share a ledger / stock list straight away as a PDF (Android: the share sheet with WhatsApp, mail…;
/// desktop: the PDF preview with its Share / Save / Print buttons, as for an invoice)
Future<void> shareTablePdf(String name, List<String> lines, List<String> head, List<List<String>> rows, {List<String>? foot, Set<int> right = const {}}) async {
  final file = name.replaceAll(RegExp(r'[^A-Za-z0-9._ -]+'), '-').trim();
  if (Platform.isAndroid || Platform.isIOS) {
    try {
      final bytes = await tablePdfBytes(name, lines, head, rows, foot: foot, right: right);
      await Printing.sharePdf(bytes: bytes, filename: '${file.isEmpty ? 'share' : file}.pdf');
      return;
    } catch (_) {}
  }
  await openTablePdf(file.isEmpty ? name : file, lines, head, rows, foot: foot, right: right);
}

class _PdfView extends StatefulWidget {
  final String name;
  final Future<Uint8List> Function(M co) build;
  const _PdfView({required this.name, required this.build});
  @override
  State<_PdfView> createState() => _PdfViewState();
}

class _PdfViewState extends State<_PdfView> {
  M co = {...?firstSettings(store.db)};
  bool ready = false;
  @override
  void initState() {
    super.initState();
    Api.settingsGet().then((r) {
      if (r is Map) co = {...co, ...asMap(r['data'] ?? r)};
    }).catchError((_) {}).whenComplete(() {
      if (mounted) setState(() => ready = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) return const Loader();
    return SizedBox(
      height: MediaQuery.of(context).size.height - 140,
      child: PdfPreview.builder(
        pagesBuilder: zoomPages,
        dpi: 220, // sharp enough to read when zoomed in
        build: (fmt) => widget.build(co),
        pdfFileName: '${widget.name}.pdf',
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        initialPageFormat: PdfPageFormat.a4,
      ),
    );
  }
}


/// the preview pages inside a pinch-to-zoom viewer (round 4): drag to move through the pages, pinch or
/// double-tap to zoom in (up to 5x), double-tap again to fit the width
Widget zoomPages(BuildContext context, List<PdfPreviewPageData> pages) => _ZoomPages(pages: pages);

class _ZoomPages extends StatefulWidget {
  final List<PdfPreviewPageData> pages;
  const _ZoomPages({required this.pages});
  @override
  State<_ZoomPages> createState() => _ZoomPagesState();
}

class _ZoomPagesState extends State<_ZoomPages> {
  final tc = TransformationController();
  TapDownDetails? _tap;

  @override
  void dispose() {
    tc.dispose();
    super.dispose();
  }

  void _toggle() {
    if (tc.value.getMaxScaleOnAxis() > 1.01) {
      tc.value = Matrix4.identity();
    } else {
      final p = _tap?.localPosition ?? Offset.zero;
      // zoom 2.5x around the tapped point
      tc.value = Matrix4.identity()
        ..translate(-p.dx * 1.5, -p.dy * 1.5)
        ..scale(2.5);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (ctx, cs) {
        final w = cs.maxWidth;
        return Container(
          color: Colors.grey.shade300,
          child: Stack(children: [
            GestureDetector(
              onDoubleTapDown: (d) => _tap = d,
              onDoubleTap: _toggle,
              child: InteractiveViewer(
                transformationController: tc,
                constrained: false,
                minScale: 1,
                maxScale: 5,
                boundaryMargin: EdgeInsets.zero,
                child: SizedBox(
                  width: w,
                  child: Column(children: [
                    for (final p in widget.pages)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                        child: Container(
                          decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2))]),
                          child: AspectRatio(aspectRatio: p.width / p.height, child: Image(image: p.image, fit: BoxFit.contain, filterQuality: FilterQuality.medium)),
                        ),
                      ),
                    const SizedBox(height: 8),
                  ]),
                ),
              ),
            ),
            Positioned(
              right: 10,
              bottom: 10,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final z in const [
                  [Icons.zoom_in, 1.4],
                  [Icons.zoom_out, 1 / 1.4]
                ])
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Material(
                      color: Colors.white,
                      shape: const CircleBorder(),
                      elevation: 2,
                      child: IconButton(
                        icon: Icon(z[0] as IconData, color: Colors.black87),
                        onPressed: () {
                          final cur = tc.value.getMaxScaleOnAxis();
                          final next = (cur * (z[1] as double)).clamp(1.0, 5.0);
                          final c = Offset(w / 2, cs.maxHeight / 2);
                          // keep the middle of the screen in place while zooming
                          final scene = tc.toScene(c);
                          if (next <= 1.001) {
                            tc.value = Matrix4.identity();
                            return;
                          }
                          tc.value = Matrix4.identity()
                            ..translate(c.dx - scene.dx * next, c.dy - scene.dy * next)
                            ..scale(next);
                        },
                      ),
                    ),
                  ),
              ]),
            ),
          ]),
        );
      });
}
