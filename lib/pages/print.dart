// Port of Print (ui.jsx): the challan / quotation / sale return printout, built as an A4 PDF.
import "dart:io" show Platform;
// The preview has Print, Share and Save buttons (desktop print dialog; on Android the share sheet offers WhatsApp, mail…).
import "dart:isolate" show Isolate;
import "dart:typed_data";

import "package:flutter/foundation.dart" show kDebugMode, defaultTargetPlatform, TargetPlatform;
import "package:flutter/material.dart";
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
// round 170: Text, TextSpan and TableHelper come from pdf_hi.dart (the same classes, with Hindi printing)
import 'package:pdf/widgets.dart' as pw hide Text, TextSpan, TableHelper;
import 'pdf_hi.dart' as pw;
import 'package:printing/printing.dart';

import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/paper.dart';
import '../core/print_hi.dart';

import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../ui/desk_keys.dart' show backPages;
import 'common.dart' show gmailShareOn, gmailSharePdf;
import 'statement.dart' show savePdf;

/// company phone numbers as printed: "98270 12345 / 98270 67890" (round 3: second phone)
String _phones(M co) => [co['phone'], co['phone2']].map(str).map((x) => x.trim()).where((x) => x.isNotEmpty).join(' / ');

const _KIND = {'quote': 'QUOTATION', 'GST': 'TAX CHALLAN', 'CASH': 'CASH CHALLAN'};
pw.ThemeData? _theme;
Future<pw.ThemeData> _pdfTheme() async {
  await pw.HindiPdfFonts.load(); // round 170: used only by a Hindi print
  if (_theme != null) return _theme!;
  final r = pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-Regular.ttf'));
  final b = pw.Font.ttf(await rootBundle.load('assets/fonts/Inter-Bold.ttf'));
  return _theme = pw.ThemeData.withFont(base: r, bold: b);
}

/// open the print preview of a challan / quotation. Round 21: a Tax challan with an STP (cash) part can print the GST
/// bill or the cash part ([part] 'cash'), each with its own amounts – the two are never mixed on one paper.
/// round 133: [copies] puts the paper that many times in the PDF (a Copies box on the preview); [autoPrint] opens the
/// print dialog by itself (AI challan "Create + Print")
Future<void> openPrint(M doc, String kind, {String part = '', int copies = 0, bool autoPrint = false}) async {
  // round 119: a challan / sale / quotation paper needs its party's rows only (payments received); the others still the
  // whole book
  final byParty = kind == 'challan' || kind == 'sale' || kind == 'quote';
  if (byParty && !await Opening.run('print', () => store.need(parties: [if (truthy(doc['party'])) doc['party']]))) return; // round 120: no whole book; round 150: loader
  // round 48: Share goes straight to the share sheet, without the print preview
  if (PrintFrame.shareNext) {
    PrintFrame.shareNext = false;
    return sendPdf('${doc['no']}${part == 'cash' ? '-cash-part' : ''}', () async => buildDocPdf(store.db!, doc, kind, await coNow(), part: part, paper: Paper.saved, share: true)); // round 132: share format
  }
  return _openPrint(doc, kind, part: part, copies: copies, autoPrint: autoPrint);
}

/// round 133: the challan just made by the AI (Pending Challan / SPH Orders → Create + Print): its print, 2 copies,
/// with the print dialog opened by itself
Future<void> printNewChallan(String id, String no, {int copies = 2}) async {
  if (id.isEmpty) return notify('Challan $no was created – open it from Challans to print it');
  M? c;
  for (var i = 0; i < 4 && c == null; i++) {
    if (i > 0) {
      await store.up(); // the book again from the server (the new challan in it)
      await Future<void>.delayed(Duration(milliseconds: 400 * i));
    }
    if (!await store.need(ids: [id])) continue;
    c = challansOf(store.db!).where((x) => eqId(x['id'], id)).firstOrNull;
  }
  if (c == null) return notify('Challan $no was created – open it from Challans to print it');
  await openPrint(c, truthy(c['direct']) ? 'sale' : 'challan', copies: copies, autoPrint: true);
}

Future<void> _openPrint(M doc, String kind, {String part = '', int copies = 0, bool autoPrint = false}) => openModal(
  (ctx) => _PrintView(doc: doc, kind: kind, part: part, copies: copies, autoPrint: autoPrint),
  title: 'Print ${doc['no']}${part == 'cash' ? ' · STP part' : ''}',
  page: true,
  wide: true,
);

class _PrintView extends StatefulWidget {
  final M doc;
  final String kind;
  final String part;
  final int copies;
  final bool autoPrint;
  const _PrintView({required this.doc, required this.kind, this.part = '', this.copies = 0, this.autoPrint = false});
  @override
  State<_PrintView> createState() => _PrintViewState();
}

class _PrintViewState extends State<_PrintView> {
  M co = {...?firstSettings(store.db)};
  bool ready = false;
  late String part = widget.part;
  @override
  void initState() {
    super.initState();
    Api.settingsGet()
        .then((r) {
          if (r is Map) co = {...co, ...asMap(r['data'] ?? r)};
        })
        .catchError((_) {})
        .whenComplete(() {
          if (mounted) setState(() => ready = true);
        });
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) return const Loader();
    // round 31: one paper for the whole challan – the GST bill and the cash part are both on it (no second print)
    // round 36: the paper size can be changed right here; Print opens the print dialog (with its own preview)
    return PrintFrame(
      key: ValueKey(part),
      name: '${widget.doc['no']}${part == 'cash' ? '-cash-part' : ''}',
      build: (pp, [int n = 1]) => buildDocPdf(store.db!, widget.doc, widget.kind, co, part: part, paper: pp, copies: n),
      copies: widget.copies, // round 133
      autoPrint: widget.autoPrint,
      shareBuild: (pp) => buildDocPdf(store.db!, widget.doc, widget.kind, co, part: part, paper: pp, share: true), // round 132
    );
  }
}

/// round 21 (STP): the cash part of a Tax challan as its own Cash challan – every line at its share of the cash part
/// (amount with GST × cash part / challan total), so the lines add up to the cash part.
M stpCashDoc(M doc) {
  final full = calc({...doc, 'stp': 0}), cashPart = calc(doc).stp;
  // round 38: the cash part is printed at the discounted rates (no second discount on it)
  final f = (full.total > 0 ? cashPart / full.total : 0.0) * (1 - discF(doc)), g = billOf(doc) == 'GST';
  final dl = full.total > 0 ? cashPart / full.total : 0.0;
  return {
    ...doc,
    'disc': 0,
    'discPct': 0,
    'bill': 'CASH',
    'stp': 0,
    'inc': false,
    'ro': false,
    '_stpOf': doc['no'],
    '_stpTotal': cashPart,
    'items': [
      for (final i in maps(doc['items']))
        {
          ...i,
          'rate': n0(i['rate']) * (g ? 1 + n0(i['gst']) / 100 : 1) * f,
          if (truthy(i['sqr'])) 'sqr': n0(i['sqr']) * (g ? 1 + n0(i['gst']) / 100 : 1) * f,
        },
    ],
    if (dlvOf(doc) > 0) 'dlv': dlvOf(doc) * (1 + dlvGstOf(doc) / 100) * dl,
    'dlvGst': 0,
  };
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

Future<Uint8List> buildDocPdf(M db, M doc0, String kind, M co0, {String part = '', Paper? paper, bool share = false, int copies = 1}) async {
  final pp = paper ?? Paper.saved;
  // round 21: the cash (STP) part of a Tax challan prints as its own Cash challan
  final cashPart = part == 'cash' && kind != 'quote' && stpOf(doc0) > 0 && !Api.gstOnly;
  final doc = cashPart ? stpCashDoc(doc0) : doc0;
  // round 132: a Mixed challan (GST + STP) is SHARED (on approval and with Share later) in the Cash challan style:
  // each product at the rate typed before the approval, then GST bill total, STP amount and the grand total
  final mixedShare = share && kind == 'challan' && !cashPart && !truthy(doc0['ret']) && billOf(doc0) == 'GST' && !Api.gstOnly && calc(doc0).stp > 0.004;
  final co = coForBill(co0, mixedShare ? 'CASH' : billOf(doc));
  final theme = await _pdfTheme();
  final logo = await _logo(co);
  final company = str(co['name']).ifEmpty('Accounting');
  final party = partyById(db, doc['party']) ?? {};
  await pw.HindiNames.prepare(str(party['name']), 9.5, bold: true); // round 171: the Bill To name in Hindi letters (Hindi print only)
  final b = billOf(doc), gst = b == 'GST', k0 = calc(doc), ret = truthy(doc['ret']);
  // the cash part adds up to exactly the STP amount (the paise left over show as round off)
  final cpRo = cashPart ? r2(n0(doc['_stpTotal']) - k0.total) : 0.0;
  final k = cashPart ? Calc(k0.taxable, 0, 0, 0, 0, r2(n0(doc['_stpTotal'])), 0, 1, k0.dlv, cpRo) : k0;
  // round 11: Tax challan rates typed including GST print the rate with GST, next to the taxable value
  final inc = gst && truthy(doc['inc']);
  // STP (round 8): the tax challan shows the rates scaled to the GST part
  final kk = gst ? k.k : 1.0;
  final items = maps(doc['items']);
  final hsn = <String, List<double>>{};
  if (gst) {
    for (final i in items) {
      final h = str(prod(db, i['pid'])['hsn']).ifEmpty('—');
      final base = (ret ? -n0(i['qty']) : n0(i['qty'])) * n0(i['rate']) * kk * (1 - discF(doc));
      final e = hsn.putIfAbsent(h, () => [0, 0]);
      e[0] += base;
      e[1] += base * n0(i['gst']) / 100;
    }
  }
  final pb = kind != 'quote' && !ret && !cashPart && doc['status'] != 'Pending' ? challanPayments(db, doc) : {'rows': [], 'paid': 0};
  final showCo = kind == 'quote'
      ? ''
      : gst
      ? 'full'
      : truthy(co['cashShowCo']) || truthy(co['_ownCash'])
      ? 'basic'
      : '';
  final title = cashPart
      ? 'CASH CHALLAN (CASH PART)'
      : kind == 'quote'
      ? 'QUOTATION${gst ? ' (GST)' : ''}'
      : ret
      ? 'SALE RETURN / CREDIT NOTE'
      : truthy(doc['direct'])
      ? (b == 'GST' ? 'TAX INVOICE' : 'CASH SALE')
      : _KIND[b]!; // round 14: a direct sale is not a challan
  final showPay = kind != 'quote' && !ret && !cashPart;
  const grey = PdfColor.fromInt(0xFF64748B), line = PdfColor.fromInt(0xFFCBD5E1), head = PdfColor.fromInt(0xFFF1F5F9);
  pw.TextStyle s([double sz = 9, bool bold = false, PdfColor? c]) =>
      pw.TextStyle(fontSize: sz, fontWeight: bold ? pw.FontWeight.bold : null, color: c);
  pw.Widget lbl(String t) => pw.Text(t.toUpperCase(), style: s(7.5, true, grey));
  final addr = [
    co['address'],
    co['city'],
    truthy(co['state']) ? '${co['state']}${truthy(co['pincode']) ? ' – ${co['pincode']}' : ''}' : null,
    !truthy(co['state']) ? co['pincode'] : null,
  ].where(truthy).map(str).join(', ');

  final rateCol = !gst
      ? 'Rate'
      : inc
      ? 'Rate (incl. GST)'
      : 'Rate (excl. GST)';
  final cols = [
    '#',
    'Description',
    if (gst) 'HSN',
    'Unit',
    'Qty',
    rateCol,
    if (gst) ...['Taxable', 'GST %'],
    'Amount',
  ];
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
      truthy(i['sqr'])
          ? '${money(i['sqr'])}/sq.ft\n(= ${money(r2(n0(i['rate']) * perU))}/$uName)'
          : money(i['rate']) + (sq > 0 ? '\n(${money(r2(n0(i['rate']) / n0(p['sqft'])))}/sq.ft)' : ''),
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
  // round 45: Total Qty (bold) first in the totals of a challan / sale – the same place as on the form and the view
  final tq = kind == 'quote' ? '' : totalQtyText(db, items);
  final totRows = <List<String>>[
    if (tq.isNotEmpty) [TOTAL_QTY, tq],
    if (gst) ['GST on rates', inc ? 'Inclusive' : 'Exclusive'],
    // round 38: discount on the products (the lines above are before it)
    if (k0.disc > 0.004) ['Discount${n0(doc['discPct']) > 0 ? ' (${numStr(n0(doc['discPct']))}%)' : ''}', '- ${money(r2(k0.disc * kk))}'],
    // round 69: a Claim is added to the products
    if (k0.disc < -0.004) ['Claim${n0(doc['discPct']) > 0 ? ' (${numStr(n0(doc['discPct']))}%)' : ''}', '+ ${money(r2(-k0.disc * kk))}'],
    [gst ? 'Taxable value' : 'Sub total', money(k.taxable)],
    if (gst && k.cgst > 0) ...[
      ['CGST', money(k.cgst)],
      ['SGST', money(k.sgst)],
    ],
    if (gst && k.igst > 0) ['IGST', money(k.igst)],
    // round 21: automatic round off
    if (k.ro.abs() > 0.004) ['Round off', '${k.ro > 0 ? '+' : '-'} ${money(k.ro.abs())}'],
  ];
  // round 31: a Tax challan with a cash (STP) part prints both parts on one paper; the total is the whole challan
  final cp = !cashPart && kind != 'quote' && !ret && !Api.gstOnly ? k.stp : 0.0; // round 92: GST mode prints the GST bill only
  final gTotal = r2(k.total + (cp > 0.004 ? cp : 0));
  if (cp > 0.004) {
    totRows.add(['GST bill total', money(k.total)]);
    totRows.add(['STP part', money(cp)]);
  }
  final grand = [ret ? 'Credit to party' : 'Total', money(cp > 0.004 ? gTotal : k.total.abs())];
  final payRows = <List<String>>[];
  if (showPay) {
    final pr = maps(pb['rows']);
    if (pr.isNotEmpty) {
      for (final r in pr) {
        payRows.add([str(r['label']), money(r['amt'])]);
      }
      payRows.add(['Total received', money(pb['paid'])]);
      payRows.add(['Balance due', money(r2(gTotal - n0(pb['paid'])).clamp(0, double.infinity))]);
    } else {
      payRows.add(['Received', money(n0(doc['paid']))]);
      payRows.add(['Balance due', money(gTotal - n0(doc['paid']))]);
    }
  }

  // round 36: 80 mm / 58 mm thermal rolls print a compact receipt (one column, no wide table)
  if (pp.roll) {
    final iQty = cols.indexOf('Qty'), iRate = cols.indexOf(rateCol), iGst = cols.indexOf('GST %');
    String one(String x) => x.replaceAll('\n', ' ');
    return _rollPdf(
      theme,
      str(doc['no']),
      pp,
      (s) => [
        if (showCo.isNotEmpty) ...[
          pw.Center(
            child: pw.Text(company, style: s(1.35, true), textAlign: pw.TextAlign.center),
          ),
          if (addr.isNotEmpty)
            pw.Center(
              child: pw.Text(addr, style: s(.9), textAlign: pw.TextAlign.center),
            ),
          if (_phones(co).isNotEmpty) pw.Center(child: pw.Text('Phone: ${_phones(co)}', style: s(.9))),
          if (showCo == 'full' && truthy(co['gst'])) pw.Center(child: pw.Text('GSTIN: ${co['gst']}', style: s(.9))),
          _rollRule(),
        ],
        pw.Center(
          child: pw.Text(title, style: s(1.15, true), textAlign: pw.TextAlign.center),
        ),
        if (doc['status'] == 'Pending') pw.Center(child: pw.Text('PENDING APPROVAL', style: s(.85))),
        pw.SizedBox(height: 3),
        _rollKv(['No', str(doc['no'])], s(1, true)),
        _rollKv(['Date', dmy(doc['date'])], s()),
        if (truthy(doc['paperNo'])) _rollKv(['Paper challan', str(doc['paperNo'])], s()),
        if (truthy(doc['vehicle'])) _rollKv(['Vehicle', str(doc['vehicle'])], s()),
        _rollRule(),
        pw.Text(str(party['name']), style: s(1.05, true)),
        if (truthy(party['mobile'])) pw.Text(str(party['mobile']), style: s(.95)),
        if ((gst || kind == 'quote') && truthy(party['gst'])) pw.Text('GSTIN: ${party['gst']}', style: s(.95)),
        if (truthy(doc['nar'])) pw.Text('Note: ${str(doc['nar'])}', style: s(.9)),
        _rollRule(),
        for (final r in rows) ...[
          pw.Text('${r[0]}. ${r[1]}', style: s(1, true)),
          pw.Row(
            children: [
              pw.Expanded(
                child: pw.Text([one(r[iQty]), if (iRate >= 0) '× ${one(r[iRate])}', if (iGst >= 0) '+ GST ${r[iGst]}'].join(' '), style: s(.92)),
              ),
              pw.SizedBox(width: 4),
              pw.Text(r.last, style: s(1, true)),
            ],
          ),
          pw.SizedBox(height: 2.5),
        ],
        _rollRule(),
        for (final r in totRows) _rollKv(r, s(1, r[0] == TOTAL_QTY)),
        _rollKv(grand, s(1.25, true)),
        for (final r in payRows) _rollKv(r, s(1, r[0] == 'Balance due')),
        pw.SizedBox(height: 3),
        pw.Text(printWords(cp > 0.004 ? gTotal : k.total.abs(), inWords), style: s(.85)),
        if (truthy(co['terms'])) ...[pw.SizedBox(height: 4), pw.Text(str(co['terms']), style: s(.8))],
        pw.SizedBox(height: 6),
        pw.Center(child: pw.Text(showCo.isNotEmpty ? 'Thank you · $company' : 'Thank you', style: s(.85))),
      ],
    );
  }

  // ───────── round 132: the A4 / A5 paper – smaller text, no empty space, 7–8 products on one page ─────────
  // GST: no Place of supply / Intra-state / "GST on rates" text, "Incl. GST" under each rate, CGST and SGST each with
  // their % and amount, no second HSN table. Cash: "Estimated Challan", the last four digits of the number, No · Date ·
  // Made by in one line, no Sub total. Both: Before Balance and After Balance in place of Received / Balance due.
  final look = mixedShare ? 'mixed' : (gst ? 'gst' : 'cash');
  final igst = gst && (truthy(doc['inter']) || k.igst > 0.004);
  final title2 = mixedShare
      ? 'ESTIMATED CHALLAN'
      : cashPart
      ? 'ESTIMATED CHALLAN (STP PART)'
      : (!gst && kind != 'quote' && !ret && !truthy(doc['direct']))
      ? 'ESTIMATED CHALLAN'
      : title;
  final showCo2 = mixedShare ? (truthy(co['cashShowCo']) || truthy(co['_ownCash']) ? 'basic' : '') : showCo;
  // the table
  final List<String> cols2;
  final rows2 = <List<String>>[];
  if (look == 'gst') {
    cols2 = ['#', 'Product', 'HSN', 'Unit', 'Qty', 'Rate', 'Taxable', if (igst) 'IGST' else ...['CGST', 'SGST'], 'Amount'];
    String gstCell(double pct, double amt) => '${numStr(r2(pct))}%\n${money(amt)}';
    for (var n = 0; n < items.length; n++) {
      final i1 = items[n], i0 = kk < 1 ? {...i1, 'rate': n0(i1['rate']) * kk, if (truthy(i1['sqr'])) 'sqr': n0(i1['sqr']) * kk} : i1;
      final i2 = ret ? {...i0, 'qty': -n0(i0['qty'])} : i0, p = prod(db, i2['pid']);
      final g = n0(i2['gst']).toDouble();
      final base = n0(i2['qty']) * n0(i2['rate']), tx = base * g / 100; // before the discount (shown in the totals)
      final m = inc ? 1 + g / 100 : 1.0;
      final i = m == 1 ? i2 : {...i2, 'rate': n0(i2['rate']) * m, if (truthy(i2['sqr'])) 'sqr': n0(i2['sqr']) * m};
      final sq = isSqUnit(p['unit']) || !truthy(i['sqr']) ? 0.0 : sqftOf(p, i);
      final perU = n0(i['uq']) != 0 && truthy(i['uu']) ? n0(i['qty']) / n0(i['uq']) : 1.0, uName = truthy(i['uu']) ? str(i['uu']) : str(p['unit']);
      final rateTxt = truthy(i['sqr']) ? '${money(i['sqr'])}/sq.ft' : money(i['rate']);
      rows2.add([
        '${n + 1}',
        str(p['name']).ifEmpty(str(i['name'])),
        str(p['hsn']),
        isSqUnit(p['unit']) && truthy(i['uu']) && perU != 1 ? '$uName\n(${numStr(r2(perU))} sq.ft)' : str(p['unit']),
        qtyText(p, i) + (sq > 0 ? '\n${numStr(sq)} sq.ft' : ''),
        '$rateTxt\n${inc ? 'Incl. GST' : 'Excl. GST'}',
        money(base),
        if (igst) gstCell(g, tx) else ...[gstCell(g / 2, tx / 2), gstCell(g / 2, tx / 2)],
        money(base + tx),
      ]);
    }
    final dl = dlvOf(doc);
    if (dl > 0 && !ret) {
      final g = dlvGstOf(doc).toDouble(), base = dl * kk, tx = base * g / 100;
      rows2.add([
        '${items.length + 1}',
        'Freight amount',
        '',
        '',
        '1',
        '${money(inc ? base * (1 + g / 100) : base)}\n${inc ? 'Incl. GST' : 'Excl. GST'}',
        money(base),
        if (igst) gstCell(g, tx) else ...[gstCell(g / 2, tx / 2), gstCell(g / 2, tx / 2)],
        money(base + tx),
      ]);
    }
  } else if (look == 'mixed') {
    // the rates typed before the approval (with GST when the challan's rates include it) – never the GST bill's
    // lower rates
    cols2 = ['#', 'Product', 'Unit', 'Qty', 'Rate', 'Amount'];
    for (var n = 0; n < items.length; n++) {
      final i0 = items[n], p = prod(db, i0['pid']);
      final m = inc ? 1 + n0(i0['gst']) / 100 : 1.0;
      final i = {...i0, 'rate': n0(i0['rate']) * m, if (truthy(i0['sqr'])) 'sqr': n0(i0['sqr']) * m};
      final perU = n0(i['uq']) != 0 && truthy(i['uu']) ? n0(i['qty']) / n0(i['uq']) : 1.0, uName = truthy(i['uu']) ? str(i['uu']) : str(p['unit']);
      rows2.add([
        '${n + 1}',
        str(p['name']).ifEmpty(str(i['name'])),
        isSqUnit(p['unit']) && truthy(i['uu']) && perU != 1 ? '$uName\n(${numStr(r2(perU))} sq.ft)' : str(p['unit']),
        qtyText(p, i),
        truthy(i['sqr']) ? '${money(i['sqr'])}/sq.ft' : money(i['rate']),
        money(n0(i['qty']) * n0(i['rate'])),
      ]);
    }
    final dl = dlvOf(doc);
    if (dl > 0) rows2.add(['${items.length + 1}', 'Freight amount', '', '1', money(dl * (1 + dlvGstOf(doc) / 100)), money(dl * (1 + dlvGstOf(doc) / 100))]);
  } else {
    cols2 = [for (final c in cols) c == 'Description' ? 'Product' : c];
    rows2.addAll(rows);
  }
  final right2 = {
    for (var i = 0; i < cols2.length; i++)
      if (const ['Qty', 'Rate', 'Taxable', 'CGST', 'SGST', 'IGST', 'Amount'].contains(cols2[i]) || cols2[i].startsWith('Rate')) i,
  };
  final widths = <int, pw.TableColumnWidth>{
    for (var i = 0; i < cols2.length; i++)
      i: switch (cols2[i]) {
        '#' => const pw.FixedColumnWidth(16),
        'Product' => pw.FlexColumnWidth(look == 'gst' ? 3.1 : 4.2),
        'HSN' => const pw.FlexColumnWidth(1.05),
        'Unit' => const pw.FlexColumnWidth(.95),
        'Qty' => const pw.FlexColumnWidth(1.15),
        'Taxable' => const pw.FlexColumnWidth(1.3),
        'CGST' || 'SGST' => const pw.FlexColumnWidth(1.1),
        'IGST' => const pw.FlexColumnWidth(1.3),
        'Amount' => const pw.FlexColumnWidth(1.45),
        _ => const pw.FlexColumnWidth(1.35), // Rate
      },
  };
  // the totals
  final disc = k0.disc * (look == 'mixed' ? 1 : kk);
  final tot2 = <List<String>>[
    if (tq.isNotEmpty) [TOTAL_QTY, tq],
    if (disc > 0.004) ['Discount${n0(doc['discPct']) > 0 ? ' (${numStr(n0(doc['discPct']))}%)' : ''}', '- ${money(r2(disc))}'],
    if (disc < -0.004) ['Claim${n0(doc['discPct']) > 0 ? ' (${numStr(n0(doc['discPct']))}%)' : ''}', '+ ${money(r2(-disc))}'],
    if (look == 'gst') ...[
      ['Taxable value', money(k.taxable)],
      if (k.cgst > 0) ...[
        ['CGST', money(k.cgst)],
        ['SGST', money(k.sgst)],
      ],
      if (k.igst > 0) ['IGST', money(k.igst)],
      if (k.ro.abs() > 0.004) ['Round off', '${k.ro > 0 ? '+' : '-'} ${money(k.ro.abs())}'],
      if (cp > 0.004) ...[
        ['GST bill total', money(k.total)],
        ['STP part', money(cp)],
      ],
    ] else if (look == 'mixed') ...[
      ['GST Bill Total', money(k.total)],
      ['STP Amount', money(cp)],
    ] else if (k.ro.abs() > 0.004)
      ['Round off', '${k.ro > 0 ? '+' : '-'} ${money(k.ro.abs())}'],
  ];
  final grand2 = [ret ? 'Credit to party' : (look == 'mixed' ? 'Grand Total' : 'Total'), money(cp > 0.004 ? gTotal : k.total.abs())];
  // Before Balance / After Balance: the party's balance on the books this paper shows (GST, STP, or both), up to the
  // challan's date without this challan, and with it
  final balRows = <List<String>>[];
  if (kind != 'quote' && !ret && truthy(doc['party'])) {
    final books = cashPart || !gst ? const {'CASH'} : (cp > 0.004 ? const {'GST', 'CASH'} : const {'GST'});
    final before = partyBalanceBefore(db, str(doc['party']), str(doc['date']), str(doc0['no']), books);
    final amt = cp > 0.004 ? gTotal : k.total;
    String side(double v) => '${money(v.abs())}${v < -0.004 ? ' Cr' : v > 0.004 ? ' Dr' : ''}';
    balRows.add(['Before Balance', side(before)]);
    balRows.add(['After Balance', side(r2(before + amt))]);
  }

  // last four digits of a Cash challan number: CASH-2026-27-0485 → -0485
  String shortNo(String no) {
    final m = RegExp(r'(\d+)\s*$').firstMatch(no);
    if (m == null) return no;
    final d = m.group(1)!;
    return '-${d.length > 4 ? d.substring(d.length - 4) : d.padLeft(4, '0')}';
  }

  final noLabel = kind == 'quote'
      ? 'Quotation No'
      : mixedShare
      ? 'Challan No'
      : gst
      ? 'Tax Challan No'
      : cashPart
      ? 'STP part of'
      : truthy(doc['direct'])
      ? 'STP Sale No'
      : 'Challan No';
  final noText = !gst && !cashPart && kind != 'quote' && !truthy(doc['direct']) && !ret ? shortNo(str(doc['no'])) : str(doc['no']);
  final meta = [
    [noLabel, noText],
    ['Date', dmy(doc['date'])],
    if (truthy(doc['by'])) ['Made by', str(doc['by'])],
    if (truthy(doc['from'])) ['Against', str(doc['from'])],
    if (truthy(doc['paperNo'])) ['Paper challan', str(doc['paperNo'])],
  ];

  final pdf = pw.Document(theme: theme, title: str(doc['no']));
  // round 133: the same paper [copies] times (Create + Print: 2 copies)
  for (var cp = 0; cp < copies.clamp(1, 5); cp++) pdf.addPage(
    pw.MultiPage(
      pageFormat: pp.fmt,
      margin: pw.EdgeInsets.all(pp.margin),
      build: (ctx) => [
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 8),
          color: head,
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.SizedBox(width: 110),
              pw.Text(title2, style: s(11, true)),
              pw.SizedBox(
                width: 110,
                child: pw.Text(
                  doc['status'] == 'Pending'
                      ? 'PENDING APPROVAL'
                      : showPay
                      ? 'ORIGINAL FOR RECIPIENT'
                      : '',
                  textAlign: pw.TextAlign.right,
                  style: s(6.5, false, grey),
                ),
              ),
            ],
          ),
        ),
        pw.SizedBox(height: 6),
        if (showCo2.isNotEmpty)
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              if (logo.isNotEmpty)
                pw.Container(
                  height: 46,
                  width: 90,
                  margin: const pw.EdgeInsets.only(right: 8),
                  child: pw.Image(pw.MemoryImage(Uint8List.fromList(logo)), fit: pw.BoxFit.contain),
                ),
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(company, style: s(13, true)),
                    if (addr.isNotEmpty) pw.Text(addr, style: s(7.5, false, grey)),
                    if (showCo2 == 'full') ...[
                      pw.Text(
                        [
                          if (_phones(co).isNotEmpty) 'Phone: ${_phones(co)}',
                          if (truthy(co['email'])) 'Email: ${co['email']}',
                          if (truthy(co['website'])) str(co['website']),
                        ].join(' · '),
                        style: s(7.5, false, grey),
                      ),
                      pw.Text(
                        [
                          if (truthy(co['gst'])) 'GSTIN: ${co['gst']}',
                          if (truthy(co['gst'])) 'State code: ${str(co['gst']).substring(0, 2)}',
                          if (truthy(co['pan'])) 'PAN: ${co['pan']}',
                        ].join(' · '),
                        style: s(7.5, false, grey),
                      ),
                    ] else if (_phones(co).isNotEmpty)
                      pw.Text('Phone: ${_phones(co)}', style: s(7.5, false, grey)),
                  ],
                ),
              ),
            ],
          ),
        pw.SizedBox(height: 6),
        // No · Date · Made by on ONE line
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 4, horizontal: 8),
          decoration: pw.BoxDecoration(
            border: pw.Border.all(color: line, width: .6),
            borderRadius: pw.BorderRadius.circular(4),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              for (final r in meta)
                pw.Flexible(
                  child: pw.RichText(
                    maxLines: 1,
                    overflow: pw.TextOverflow.clip,
                    text: pw.TextSpan(
                      children: [
                        pw.TextSpan(text: '${r[0]}: ', style: s(7.5, false, grey)),
                        pw.TextSpan(text: r[1], style: s(8, r[0].contains('No') || r[0] == 'STP part of')),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (truthy(doc['nar']))
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 3),
            child: pw.RichText(
              text: pw.TextSpan(
                children: [
                  pw.TextSpan(text: 'Narration: ', style: s(7.5, true, grey)),
                  pw.TextSpan(text: str(doc['nar']), style: s(8)),
                ],
              ),
            ),
          ),
        pw.SizedBox(height: 6),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 5),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              top: pw.BorderSide(color: line),
              bottom: pw.BorderSide(color: line),
            ),
          ),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    lbl('Bill to'),
                    pw.HindiNames.widget(str(party['name']), 9.5, bold: true), // round 171: in Hindi letters in a Hindi print
                    if ((gst && !mixedShare) || kind == 'quote') ...[
                      if (truthy(party['company'])) pw.Text(str(party['company']), style: s(8)),
                      if (truthy(party['address'])) pw.Text(str(party['address']), style: s(8)),
                    ],
                    if (truthy(party['mobile'])) pw.Text(str(party['mobile']), style: s(8)),
                    if (((gst && !mixedShare) || kind == 'quote') && truthy(party['gst'])) pw.Text('GSTIN: ${party['gst']}', style: s(8)),
                  ],
                ),
              ),
              if (truthy(doc['driver']) || truthy(doc['vehicle']))
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      lbl('Dispatch'),
                      if (truthy(doc['driver'])) pw.Text('Driver: ${str(doc['driver'])}', style: s(8)),
                      if (truthy(doc['vehicle'])) pw.Text('Vehicle: ${str(doc['vehicle'])}', style: s(8)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        pw.SizedBox(height: 6),
        pw.TableHelper.fromTextArray(
          headers: cols2,
          data: rows2,
          border: pw.TableBorder.all(color: line, width: .5),
          headerStyle: s(7.5, true),
          headerDecoration: const pw.BoxDecoration(color: head),
          cellStyle: s(7.5),
          cellPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 2.5),
          headerPadding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3),
          cellAlignments: {for (final i in right2) i: pw.Alignment.topRight},
          headerAlignments: {for (var i = 0; i < cols2.length; i++) i: right2.contains(i) ? pw.Alignment.centerRight : pw.Alignment.centerLeft},
          columnWidths: widths,
        ),
        pw.SizedBox(height: 6),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  lbl('Amount in words'),
                  pw.Text(printWords(cp > 0.004 ? gTotal : k.total.abs(), inWords), style: s(8, true)),
                  if (gst && !mixedShare && showCo2.isNotEmpty && truthy(co['bank'])) ...[
                    pw.SizedBox(height: 5),
                    lbl('Bank details'),
                    pw.Text(str(co['bank']), style: s(8)),
                  ],
                  if (truthy(co['terms'])) ...[pw.SizedBox(height: 5), lbl('Terms & conditions'), pw.Text(str(co['terms']), style: s(7.5))],
                ],
              ),
            ),
            pw.SizedBox(width: 14),
            pw.SizedBox(
              width: 200,
              child: pw.Column(
                children: [
                  for (final r in tot2) _kv(r, s(8, r[0] == TOTAL_QTY), pad: 1.4),
                  pw.Container(
                    decoration: const pw.BoxDecoration(
                      border: pw.Border(top: pw.BorderSide(color: line)),
                    ),
                    child: _kv(grand2, s(10, true), pad: 2),
                  ),
                  for (final r in balRows) _kv(r, s(8, r[0] == 'After Balance'), pad: 1.4),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 14),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Text("Receiver's signature", style: s(7.5, false, grey)),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                if (showCo2.isNotEmpty) ...[pw.Text(forCo(company), style: s(8, true)), pw.SizedBox(height: 16)],
                pw.Text('Authorised signatory', style: s(7.5, false, grey)),
              ],
            ),
          ],
        ),
        if (gst && !mixedShare)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 6),
            child: pw.Center(child: pw.Text('This is a computer generated Tax challan.', style: s(6.5, false, grey))),
          ),
      ],
    ),
  );
  return pdf.save();
}

/// round 132: the party's balance on these books (GST / CASH) up to [date], without challan [no] itself – the
/// "Before Balance" of a challan paper (Dr = the party owes; a Cr balance is negative)
double partyBalanceBefore(M db, String party, String date, String no, Set<String> books) {
  final acct = 'p:${party.toLowerCase()}';
  final d = date.length >= 10 ? date.substring(0, 10) : date;
  double t = 0;
  for (final v in vouchersOf(db)) {
    final b = str(v['bill']).isEmpty ? 'CASH' : str(v['bill']);
    if (!books.contains(b)) continue;
    final vd = str(v['date']);
    if (d.isNotEmpty && vd.isNotEmpty && vd.substring(0, vd.length >= 10 ? 10 : vd.length).compareTo(d) > 0) continue;
    if (no.isNotEmpty && str(v['ref']) == no && (v['type'] == 'Sale' || v['type'] == 'Sale Return')) continue;
    final dr = str(v['dr']).toLowerCase(), cr = str(v['cr']).toLowerCase();
    if (dr == acct) t += n0(v['amt']);
    if (cr == acct) t -= n0(v['amt']);
  }
  return r2(t);
}

pw.Widget _kv(List<String> r, pw.TextStyle st, {double pad = 2}) => pw.Padding(
  padding: pw.EdgeInsets.symmetric(vertical: pad),
  child: pw.Row(
    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
    children: [
      pw.Text(r[0], style: st),
      pw.Text(r[1], style: st),
    ],
  ),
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
  Set<int> boldRows = const {}, // round 45: rows printed in bold (the Total Qty row of a purchase)
  required double amount,
  required String sign,
}) => _pdfModal(
  _PdfView(
    name: name,
    build: (co0, pp) => buildVoucherPdf(co0, pp, name: name, title: title, tag: tag, meta: meta, partyLbl: partyLbl, partyLines: partyLines, sideLbl: sideLbl, sideLines: sideLines, head: head, rows: rows, boldRows: boldRows, amount: amount, sign: sign),
  ),
);

/// round 170: the voucher paper on its own (for the preview above and the tests)
Future<Uint8List> buildVoucherPdf(
  M co0,
  Paper pp, {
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
  Set<int> boldRows = const {},
  required double amount,
  required String sign,
}) async {
      final co = coForBill(co0, 'GST');
      final theme = await _pdfTheme();
      final logo = await _logo(co);
      final company = str(co['name']).ifEmpty('Accounting');
      const grey = PdfColor.fromInt(0xFF64748B), line = PdfColor.fromInt(0xFFCBD5E1), hd = PdfColor.fromInt(0xFFF1F5F9);
      pw.TextStyle s([double sz = 9, bool bold = false, PdfColor? c]) =>
          pw.TextStyle(fontSize: sz, fontWeight: bold ? pw.FontWeight.bold : null, color: c);
      pw.Widget lbl(String t) => pw.Text(t.toUpperCase(), style: s(7.5, true, grey));
      // round 36: the compact receipt on a thermal roll
      if (pp.roll) {
        return _rollPdf(
          theme,
          name,
          pp,
          (s) => [
            pw.Center(
              child: pw.Text(company, style: s(1.35, true), textAlign: pw.TextAlign.center),
            ),
            if (truthy(co['address']))
              pw.Center(
                child: pw.Text(str(co['address']), style: s(.9), textAlign: pw.TextAlign.center),
              ),
            if (_phones(co).isNotEmpty) pw.Center(child: pw.Text('Phone: ${_phones(co)}', style: s(.9))),
            _rollRule(),
            pw.Center(child: pw.Text(title, style: s(1.15, true))),
            pw.SizedBox(height: 3),
            for (final r in meta) _rollKv(r, s()),
            _rollRule(),
            pw.Text(partyLbl.toUpperCase(), style: s(.8, true)),
            for (var i = 0; i < partyLines.length; i++)
              if (partyLines[i].isNotEmpty) pw.Text(partyLines[i], style: s(i == 0 ? 1.05 : .95, i == 0)),
            pw.SizedBox(height: 3),
            pw.Text(sideLbl.toUpperCase(), style: s(.8, true)),
            for (final l in sideLines)
              if (l.isNotEmpty) pw.Text(l, style: s(.95)),
            if (head != null && rows.isNotEmpty) ...[
              _rollRule(),
              for (final (ri, r) in rows.indexed) ...[
                pw.Text(r.take(2).where((x) => x.isNotEmpty).join(' · '), style: s(.95, true)),
                for (var i = 2; i < r.length && i < head.length; i++)
                  if (r[i].isNotEmpty) _rollKv([head[i], r[i]], s(.9, boldRows.contains(ri))),
                pw.SizedBox(height: 2),
              ],
            ],
            _rollRule(),
            _rollKv(['Amount', money(amount)], s(1.25, true)),
            pw.Text(printWords(amount, inWords), style: s(.85)),
            pw.SizedBox(height: 18),
            _rollKv([sign, forCo(company)], s(.85)),
          ],
        );
      }
      final pdf = pw.Document(theme: theme, title: name);
      // round 35: MultiPage – a long item list (e.g. a purchase of 151 products) runs on to the next pages instead of
      // not being drawn at all (one page could not hold it, so the whole table was dropped)
      pdf.addPage(
        pw.MultiPage(
          pageFormat: pp.fmt,
          margin: pw.EdgeInsets.all(pp.margin),
          footer: (c) => c.pagesCount < 2
              ? pw.SizedBox()
              : pw.Container(
                  alignment: pw.Alignment.centerRight,
                  margin: const pw.EdgeInsets.only(top: 6),
                  child: pw.Text('$name · Page ${c.pageNumber} of ${c.pagesCount}', style: s(7.5, false, grey)),
                ),
          build: (c) => [
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 8),
              color: hd,
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.SizedBox(width: 120),
                  pw.Text(title, style: s(12, true)),
                  pw.SizedBox(
                    width: 120,
                    child: pw.Text(tag, textAlign: pw.TextAlign.right, style: s(7, false, grey)),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 10),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (logo.isNotEmpty)
                  pw.Container(
                    height: 50,
                    width: 100,
                    margin: const pw.EdgeInsets.only(right: 10),
                    child: pw.Image(pw.MemoryImage(Uint8List.fromList(logo)), fit: pw.BoxFit.contain),
                  ),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(company, style: s(15, true)),
                      if (truthy(co['address'])) pw.Text(str(co['address']), style: s(8.5, false, grey)),
                      pw.Text(
                        [if (_phones(co).isNotEmpty) 'Phone: ${_phones(co)}', if (truthy(co['gst'])) 'GSTIN: ${co['gst']}'].join(' · '),
                        style: s(8.5, false, grey),
                      ),
                    ],
                  ),
                ),
                pw.Table(
                  columnWidths: const {0: pw.FixedColumnWidth(70), 1: pw.FixedColumnWidth(140)},
                  children: [
                    for (final r in meta)
                      pw.TableRow(
                        children: [
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(2),
                            child: pw.Text(r[0], style: s(8.5, false, grey)),
                          ),
                          pw.Padding(
                            padding: const pw.EdgeInsets.all(2),
                            child: pw.Text(r[1], style: s(9, true)),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 10),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(vertical: 8),
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  top: pw.BorderSide(color: line),
                  bottom: pw.BorderSide(color: line),
                ),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        lbl(partyLbl),
                        for (var i = 0; i < partyLines.length; i++)
                          if (partyLines[i].isNotEmpty) pw.Text(partyLines[i], style: s(i == 0 ? 10 : 9, i == 0)),
                      ],
                    ),
                  ),
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        lbl(sideLbl),
                        for (var i = 0; i < sideLines.length; i++)
                          if (sideLines[i].isNotEmpty) pw.Text(sideLines[i], style: s(9, i == 0 && sideLines.length > 1)),
                      ],
                    ),
                  ),
                ],
              ),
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
                textStyleBuilder: (i, d, rowNum) => boldRows.contains(rowNum - 1) ? s(8.5, true) : null,
                cellAlignments: {for (var i = 2; i < head.length; i++) i: pw.Alignment.centerRight},
                headerCount: 1, // the column headings repeat on every page
              ),
            ],
            pw.SizedBox(height: 10),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      lbl('Amount in words'),
                      pw.Text(printWords(amount, inWords), style: s(9, true)),
                    ],
                  ),
                ),
                pw.SizedBox(width: 200, child: _kv(['Amount', money(amount)], s(11, true))),
              ],
            ),
            pw.SizedBox(height: 46),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(sign, style: s(8.5, false, grey)),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(forCo(company), style: s(9, true)),
                    pw.SizedBox(height: 26),
                    pw.Text('Authorised signatory', style: s(8.5, false, grey)),
                  ],
                ),
              ],
            ),
          ],
        ),
      );
      return pdf.save();
}

/// round 21: the ledger PDF columns – Date (DD-MM-YYYY), Type / No, GST Debit, GST Credit, Cash Debit, Cash Credit, Balance
const LEDGER_PDF_HEAD = ['Date', 'Type / No', 'GST Debit', 'GST Credit', 'STP Debit', 'STP Credit', 'Balance'];
/// round 92: GST mode has no STP columns
List<String> get ledgerPdfHead => Api.gstOnly ? const ['Date', 'Type / No', 'GST Debit', 'GST Credit', 'Balance'] : LEDGER_PDF_HEAD;

/// the ledger rows for [LEDGER_PDF_HEAD]: each amount in the GST or the Cash column of its side, with the totals of the
/// four columns. [balance] false leaves the Balance column empty (all accounts / day book).
({List<List<String>> rows, List<String> totals}) ledgerPdfCols(List<M> all, {bool balance = true, List<String>? first}) {
  String crdr(double n) =>
      money(n.abs()) +
      (n > 0.005
          ? ' Dr'
          : n < -0.005
          ? ' Cr'
          : '');
  final t = [0.0, 0.0, 0.0, 0.0];
  final rows = <List<String>>[if (first != null) first];
  // round 30: one challan with a GST part and a Cash part (split tax challan) is one row – the GST amount in the GST
  // column and the Cash amount in the Cash column, the balance after both
  final merged = <(M, List<double>)>[];
  for (final x in all) {
    final g = str(x['bill']) == 'GST', d = n0(x['debit']).toDouble(), c = n0(x['credit']).toDouble();
    final v = [g ? d : 0.0, g ? c : 0.0, g ? 0.0 : d, g ? 0.0 : c];
    if (merged.isNotEmpty && !truthy(x['cont'])) {
      final (p, pv) = merged.last;
      final same =
          !truthy(p['cont']) &&
          (x['type'] == 'Sale' || x['type'] == 'Sale Return') &&
          p['type'] == x['type'] &&
          truthy(x['ref']) &&
          p['ref'] == x['ref'] &&
          p['date'] == x['date'] &&
          str(p['bill']) != str(x['bill']) &&
          p['_two'] != true;
      if (same) {
        for (var i = 0; i < 4; i++) {
          pv[i] += v[i];
        }
        merged[merged.length - 1] = ({...p, 'balance': x['balance'], '_two': true}, pv);
        continue;
      }
    }
    merged.add((x, v));
  }
  for (final (x, v) in merged) {
    for (var i = 0; i < 4; i++) {
      t[i] += v[i];
    }
    final cont = truthy(x['cont']);
    rows.add([
      cont ? '' : dmy(x['date']),
      cont
          ? '  ${str(x['details'])}'
          : [
              str(x['type']),
              if (truthy(x['ref'])) str(x['ref']),
              // round 27: how a receipt / payment was made (Cash in hand, a bank, a cheque…)
              if ((x['type'] == 'Receipt' || x['type'] == 'Payment') && str(x['details']).isNotEmpty) str(x['details']).split(' · ').first,
            ].join('\n'),
      for (final a in (Api.gstOnly ? v.sublist(0, 2) : v)) a.abs() > 0.005 ? money(a) : '', // round 92
      !balance || x['balance'] == null ? '' : crdr(n0(x['balance']).toDouble()),
    ]);
  }
  return (rows: rows, totals: [for (final a in (Api.gstOnly ? t.sublist(0, 2) : t)) money(r2(a))]);
}

/// a simple report / list as PDF (sharePdf in pdf.js): heading lines and one table
Future<Uint8List> tablePdfBytes(
  String name,
  List<String> lines,
  List<String> head,
  List<List<String>> rows, {
  List<String>? foot,
  Set<int> right = const {},
  Paper? paper,
  List<double>? flex, // round 47: each column's share of the width (default: by its content)
  String infoTitle = '',
  List<(String, String)> info = const [], // round 48: a details box above the table (the party of a shared ledger)
}) async {
  final pp = (paper ?? Paper.saved).forReport; // a report on a roll paper prints on A4
  // round 101: the PDF is made in the background (a long Receivables / ledger list used to freeze the desktop app with
  // no message): the fonts are read here, the pages are laid out on another isolate. A very long cell is cut so one row
  // never needs more than a page.
  final fr = (await rootBundle.load('assets/fonts/Inter-Regular.ttf')).buffer.asUint8List();
  final fb = (await rootBundle.load('assets/fonts/Inter-Bold.ttf')).buffer.asUint8List();
  String cut(String t) => t.length > 400 ? '${t.substring(0, 400)}…' : t;
  final rs = [for (final r in rows) [for (final c in r) cut(c)]];
  final fmt = pp.fmt, margin = pp.margin;
  // round 170: the print language and the Hindi PDF fonts go with it to the other isolate
  final lang = PrintLang.current;
  await pw.HindiPdfFonts.load();
  final hr = pw.HindiPdfFonts.regularBytes!, hb = pw.HindiPdfFonts.boldBytes!;
  return Isolate.run(() {
    pw.HindiPdfFonts.use(hr, hb);
    return PrintLang.run(lang, () => _tablePdfBuild(name, lines, head, rs, fr, fb, fmt, margin, foot: foot, right: right, flex: flex, infoTitle: infoTitle, info: info));
  }).timeout(const Duration(seconds: 90));
}

Future<Uint8List> _tablePdfBuild(
  String name,
  List<String> lines,
  List<String> head,
  List<List<String>> rows,
  Uint8List fontR,
  Uint8List fontB,
  PdfPageFormat fmt,
  double margin, {
  List<String>? foot,
  Set<int> right = const {},
  List<double>? flex,
  String infoTitle = '',
  List<(String, String)> info = const [],
}) async {
  final theme = pw.ThemeData.withFont(base: pw.Font.ttf(fontR.buffer.asByteData()), bold: pw.Font.ttf(fontB.buffer.asByteData()));
  const line = PdfColor.fromInt(0xFFCBD5E1);
  final pdf = pw.Document(theme: theme, title: name);
  pdf.addPage(
    pw.MultiPage(
      pageFormat: fmt,
      margin: pw.EdgeInsets.all(margin),
      maxPages: 5000, // round 101: a long list (the default stopped at 20 pages)
      build: (c) => [
        if (lines.isNotEmpty) pw.Text(lines[0], style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
        for (final l in lines.skip(1)) pw.Text(l, style: const pw.TextStyle(fontSize: 9.5)),
        pw.SizedBox(height: 8),
        if (info.isNotEmpty) ...[
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              color: const PdfColor.fromInt(0xFFF8FAFC),
              border: pw.Border.all(color: line, width: .6),
              borderRadius: pw.BorderRadius.circular(4),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (infoTitle.isNotEmpty) pw.Text(infoTitle, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                if (infoTitle.isNotEmpty) pw.SizedBox(height: 5),
                pw.Wrap(
                  spacing: 14,
                  runSpacing: 5,
                  children: [
                    for (final (k, v) in info)
                      pw.SizedBox(
                        width: k == 'Address' ? 330 : 160,
                        child: pw.Column(
                          crossAxisAlignment: pw.CrossAxisAlignment.start,
                          children: [
                            pw.Text(k.toUpperCase(), style: pw.TextStyle(fontSize: 6.5, fontWeight: pw.FontWeight.bold, color: const PdfColor.fromInt(0xFF64748B))),
                            pw.Text(v, style: const pw.TextStyle(fontSize: 9)),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 8),
        ],
        pw.TableHelper.fromTextArray(
          headers: head,
          data: [...rows, if (foot != null) foot],
          border: pw.TableBorder.all(color: line, width: .5),
          headerStyle: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
          headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF3870E3)),
          cellStyle: const pw.TextStyle(fontSize: 8.5),
          columnWidths: flex == null ? null : {for (var i = 0; i < flex.length; i++) i: pw.FlexColumnWidth(flex[i])},
          cellAlignments: {for (final i in right) i: pw.Alignment.centerRight},
          headerAlignments: {for (final i in right) i: pw.Alignment.centerRight},
        ),
      ],
    ),
  );
  return pdf.save();
}

Future<void> openTablePdf(
  String name,
  List<String> lines,
  List<String> head,
  List<List<String>> rows, {
  List<String>? foot,
  Set<int> right = const {},
}) => _pdfModal(
  _PdfView(
    name: name,
    build: (co, pp) => tablePdfBytes(name, lines, head, rows, foot: foot, right: right, paper: pp),
    report: true,
  ),
);

/// round 10: share a ledger / stock list straight away as a PDF (Android: the share sheet with WhatsApp, mail…;
/// desktop: the PDF preview with its Share / Save / Print buttons, as for an invoice)
Future<void> shareTablePdf(
  String name,
  List<String> lines,
  List<String> head,
  List<List<String>> rows, {
  List<String>? foot,
  Set<int> right = const {},
}) => sendPdf(name, () => tablePdfBytes(name, lines, head, rows, foot: foot, right: right));

class _PdfView extends StatefulWidget {
  final String name;
  final Future<Uint8List> Function(M co, Paper paper) build;
  final bool report;
  const _PdfView({required this.name, required this.build, this.report = false});
  @override
  State<_PdfView> createState() => _PdfViewState();
}

class _PdfViewState extends State<_PdfView> {
  M co = {...?firstSettings(store.db)};
  bool ready = false;
  @override
  void initState() {
    super.initState();
    Api.settingsGet()
        .then((r) {
          if (r is Map) co = {...co, ...asMap(r['data'] ?? r)};
        })
        .catchError((_) {})
        .whenComplete(() {
          if (mounted) setState(() => ready = true);
        });
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) return const Loader();
    return PrintFrame(name: widget.name, report: widget.report, build: (pp, [int _ = 1]) => widget.build(co, pp));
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

/// round 33: the zoomed pages sit inside a vertical AND a horizontal scroll view (no InteractiveViewer), so after
/// zooming with + / − or a pinch the paper scrolls up, down, left and right with a finger, the mouse wheel
/// (Shift + wheel = sideways), a mouse drag or the scroll bars. Pinch is read from the raw pointers, so it never
/// fights the page's own scrolling.
class _ZoomPagesState extends State<_ZoomPages> {
  final vc = ScrollController(), hc = ScrollController();
  double z = 1;
  Size vp = Size.zero;
  TapDownDetails? _tap;
  // pinch
  final Map<int, Offset> _pts = {};
  double _d0 = 0, _z0 = 1;
  Offset _m0 = Offset.zero, _off0 = Offset.zero;
  bool get pinching => _pts.length >= 2;

  static const double minZ = 1, maxZ = 5;

  @override
  void initState() {
    super.initState();
    // dev-only screenshots: PLY_ZOOM=2.5 opens the preview zoomed in and moved sideways
    // dev-only: PLY_PDFEND=1 scrolls to the last page
    if (kDebugMode && Platform.environment['PLY_PDFEND'] != null) {
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted && vc.hasClients) vc.jumpTo(vc.position.maxScrollExtent);
      });
    }
    final dz = kDebugMode ? double.tryParse(Platform.environment['PLY_ZOOM'] ?? '') : null;
    if (dz != null) {
      Future.delayed(const Duration(milliseconds: 600), () {
        if (!mounted) return;
        zoomAt(dz, Offset(vp.width / 2, vp.height / 3));
        Future.delayed(const Duration(milliseconds: 300), () {
          if (mounted && hc.hasClients) hc.jumpTo(hc.position.maxScrollExtent * .55);
        });
      });
    }
  }

  @override
  void dispose() {
    vc.dispose();
    hc.dispose();
    super.dispose();
  }

  Offset get _off => Offset(hc.hasClients ? hc.offset : 0, vc.hasClients ? vc.offset : 0);

  /// zoom to [next], keeping the content point at [content] (in zoom-1 units) under the screen point [at]
  void _set(double next, Offset content, Offset at) {
    next = next.clamp(minZ, maxZ);
    final target = content * next - at;
    if ((next - z).abs() > 1e-4) setState(() => z = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (hc.hasClients) hc.jumpTo(target.dx.clamp(0.0, hc.position.maxScrollExtent));
      if (vc.hasClients) vc.jumpTo(target.dy.clamp(0.0, vc.position.maxScrollExtent));
    });
  }

  /// zoom around a point of the screen (buttons: the middle, double tap: the tapped point)
  void zoomAt(double next, Offset at) => _set(next, (_off + at) / z, at);

  void _down(PointerDownEvent e) {
    _pts[e.pointer] = e.localPosition;
    if (_pts.length == 2) {
      final p = _pts.values.toList();
      _d0 = (p[0] - p[1]).distance;
      _m0 = (p[0] + p[1]) / 2;
      _z0 = z;
      _off0 = _off;
      setState(() {}); // stop the scroll views while two fingers are down
    }
  }

  void _move(PointerMoveEvent e) {
    if (!_pts.containsKey(e.pointer)) return;
    _pts[e.pointer] = e.localPosition;
    if (_pts.length != 2 || _d0 < 1) return;
    final p = _pts.values.toList();
    final d = (p[0] - p[1]).distance, m = (p[0] + p[1]) / 2;
    // the paper point that was under the fingers at the start stays under them (zoom + move together)
    _set(_z0 * d / _d0, (_off0 + _m0) / _z0, m);
  }

  void _up(PointerEvent e) {
    final was = pinching;
    _pts.remove(e.pointer);
    if (was && !pinching) setState(() {});
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (ctx, cs) {
      final w = cs.maxWidth;
      vp = Size(w, cs.maxHeight);
      final phys = pinching ? const NeverScrollableScrollPhysics() : const ClampingScrollPhysics();
      final pagesCol = SizedBox(
        width: w * z,
        child: Column(
          children: [
            for (final p in widget.pages)
              Padding(
                padding: EdgeInsets.fromLTRB(8 * z, 8 * z, 8 * z, 0),
                child: Container(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2))],
                  ),
                  child: AspectRatio(
                    aspectRatio: p.width / p.height,
                    child: Image(image: p.image, fit: BoxFit.contain, filterQuality: FilterQuality.medium),
                  ),
                ),
              ),
            SizedBox(height: 8 * z + 70), // room above the zoom buttons
          ],
        ),
      );
      return Container(
        color: Colors.grey.shade300,
        child: Stack(
          children: [
            ScrollConfiguration(
              // a mouse or a pen can drag the paper too (desktop)
              behavior: ScrollConfiguration.of(ctx)
                  .copyWith(dragDevices: {PointerDeviceKind.touch, PointerDeviceKind.mouse, PointerDeviceKind.stylus, PointerDeviceKind.trackpad}),
              child: Listener(
                onPointerDown: _down,
                onPointerMove: _move,
                onPointerUp: _up,
                onPointerCancel: _up,
                child: GestureDetector(
                  onDoubleTapDown: (d) => _tap = d,
                  onDoubleTap: () => zoomAt(z > 1.01 ? 1 : 2.5, _tap?.localPosition ?? Offset(w / 2, cs.maxHeight / 2)),
                  child: Scrollbar(
                    controller: vc,
                    thumbVisibility: z > 1.01,
                    child: Scrollbar(
                      controller: hc,
                      thumbVisibility: z > 1.01,
                      notificationPredicate: (n) => n.depth == 1,
                      child: SingleChildScrollView(
                        key: const ValueKey('pdf-v'),
                        controller: vc,
                        physics: phys,
                        child: SingleChildScrollView(
                          key: const ValueKey('pdf-h'),
                          controller: hc,
                          scrollDirection: Axis.horizontal,
                          physics: phys,
                          child: pagesCol,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              right: 10,
              bottom: 10,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (z > 1.01)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                      child: Text(
                        '${(z * 100).round()}%',
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ),
                  for (final zz in const [
                    ['ZoomIn', 1.4],
                    ['ZoomOut', 1 / 1.4],
                  ])
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Material(
                        color: Colors.white,
                        shape: const CircleBorder(),
                        elevation: 2,
                        child: IconButton(
                          key: ValueKey('pdf-${zz[0]}'),
                          icon: Ic(zz[0] as String, size: 22, color: Colors.black87),
                          // keep the middle of the screen in place while zooming
                          onPressed: () => zoomAt(z * (zz[1] as double), Offset(w / 2, cs.maxHeight / 2)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

// ───────────────────────── round 21: Debtors & Creditors PDF ─────────────────────────
/// share (Android: the share sheet) or open (desktop: the preview with Share / Save / Print) any PDF
Future<void> sharePdfBytes(String name, Future<Uint8List> Function(M co, Paper paper) build, {bool share = true, bool report = true}) async {
  final file = name.replaceAll(RegExp(r'[^A-Za-z0-9._ -]+'), '-').trim().ifEmpty('share');
  // round 48: Share sends the PDF straight away (phone: the share sheet), it never opens the print preview
  if (share) return sendPdf(file, () async => build(await coNow(), report ? Paper.saved.forReport : Paper.saved));
  await _pdfModal(_PdfView(name: file, build: build, report: report), title: name);
}

/// round 112: a phone / tablet app (Android, iPhone) – it has the system share sheet; a computer does not
bool get mobileShare => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

/// round 112: Print – the PDF goes straight to the printer dialog (no preview screen), on the report paper
Future<void> printPdfNow(String name, Future<Uint8List> Function(M co, Paper paper) build) async {
  final file = name.replaceAll(RegExp(r'[^A-Za-z0-9._ -]+'), '-').trim().ifEmpty('print');
  try {
    Toasts.push('Preparing the PDF…', 'info');
    final pp = Paper.saved.forReport;
    final bytes = await build(await coNow(), pp);
    final f = pp.fmt.height == double.infinity ? PdfPageFormat(pp.fmt.width, 297 * PdfPageFormat.mm) : pp.fmt;
    await Printing.layoutPdf(onLayout: (_) async => bytes, name: file, format: f, dynamicLayout: false);
  } catch (e) {
    notify('Could not open printing: $e');
  }
}

/// round 112: Download – the PDF is saved (phone: Downloads folder; computer: Downloads), no preview
Future<void> downloadPdfNow(String name, Future<Uint8List> Function(M co, Paper paper) build) =>
    savePdf(name, () async => build(await coNow(), Paper.saved.forReport));

/// round 48: the company details for a PDF made without the preview (the same as the preview loads)
Future<M> coNow() async {
  M co = {...?firstSettings(store.db)};
  try {
    final r = await Api.settingsGet();
    if (r is Map) co = {...co, ...asMap(r['data'] ?? r)};
  } catch (_) {}
  return co;
}

/// round 48: Share – the PDF goes straight to the share sheet (WhatsApp, mail…), never through the print preview.
/// A computer without a share sheet saves the PDF instead, ready to attach.
Future<void> sendPdf(String name, Future<Uint8List> Function() bytes) async {
  final file = name.replaceAll(RegExp(r'[^A-Za-z0-9._ -]+'), '-').trim().ifEmpty('share');
  try {
    final dev = kDebugMode ? Platform.environment['PLY_PDFOUT'] : null;
    if (dev != null) return await savePdf(file, bytes);
    // round 65 / 148 (Windows / Linux app): Share opens WhatsApp with the PDF ready to attach
    if (gmailShareOn) {
      Toasts.push('Preparing the PDF…', 'info');
      return await gmailSharePdf(file, await bytes());
    }
    if (Platform.isLinux) return await savePdf(file, bytes);
    Toasts.push('Preparing the PDF…', 'info');
    await Printing.sharePdf(bytes: await bytes(), filename: '$file.pdf');
  } catch (e) {
    try {
      await savePdf(file, bytes);
    } catch (_) {
      notify('Could not share: $e');
    }
  }
}

/// the PDF preview in a pop-up, or – when it was opened from a Share button – straight to the share sheet
Future<void> _pdfModal(_PdfView v, {String? title}) async {
  if (PrintFrame.shareNext) {
    PrintFrame.shareNext = false;
    return sendPdf(v.name, () async => v.build(await coNow(), v.report ? Paper.saved.forReport : Paper.saved));
  }
  await openModal((ctx) => v, title: title ?? v.name, page: true, wide: true);
}

/// The Debtors & Creditors statement (the same layout as the server's round 18 PDF): company head, receivable /
/// payable / net cards, A. Debtors and B. Creditors (grouped by category when [group] is empty, with subtotals),
/// C. category summary. [rows] are the report rows ({p, g, c, t, side}).
/// round 146: [side] 'recv' = only the receivables, 'pay' = only the payables, else both (Debtors & Creditors' filter)
/// round 155: [acct] 'gst' = GST Party, 'stp' = STP Party (one amount column, named so), else Both Party (GST, STP, Total)
Future<Uint8List> debtorsCreditorsPdfBytes(M co0, List<M> rows, {String group = '', String filters = '', Paper? paper, String side = 'all', String acct = 'both'}) async {
  final split = acct != 'gst' && acct != 'stp';
  final acctName = acct == 'gst' ? 'GST PARTY' : acct == 'stp' ? 'STP PARTY' : '';
  if (side == 'recv') rows = rows.where((r) => str(r['side']) != 'pay').toList();
  if (side == 'pay') rows = rows.where((r) => str(r['side']) == 'pay').toList();
  final rOnly = side == 'recv', pOnly = side == 'pay';
  final pp = (paper ?? Paper.saved).forReport;
  final co = coForBill(co0, 'GST');
  final theme = await _pdfTheme();
  final logo = await _logo(co);
  final company = str(co['name']).ifEmpty('Accounting');
  const grey = PdfColor.fromInt(0xFF64748B),
      line = PdfColor.fromInt(0xFFCBD5E1),
      hd = PdfColor.fromInt(0xFFF1F5F9),
      blue = PdfColor.fromInt(0xFF3870E3);
  const green = PdfColor.fromInt(0xFF15803D), amber = PdfColor.fromInt(0xFFB45309);
  pw.TextStyle s([double sz = 9, bool bold = false, PdfColor? c]) =>
      pw.TextStyle(fontSize: sz, fontWeight: bold ? pw.FontWeight.bold : null, color: c);
  M pOf(M r) => r['p'] is Map ? asMap(r['p']) : r;
  String grp(M r) => str(pOf(r)['group'] ?? pOf(r)['area']).trim().ifEmpty('No category');
  final recv = rows.where((r) => str(r['side']) != 'pay').toList(), pay = rows.where((r) => str(r['side']) == 'pay').toList();
  double t(List<M> l, String k) => r2(sum(l, (r) => n0(r[k])));
  final groups = {for (final r in rows) grp(r)}.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  final now = istNow();
  final stamp = '${dmy(today())} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  final addr = [co['address'], co['city'], co['state'], co['pincode']].where(truthy).map(str).join(', ');

  pw.Widget card(String k, double v, double g, double c, PdfColor col) => pw.Expanded(
    child: pw.Container(
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: line),
        borderRadius: pw.BorderRadius.circular(6),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(k.toUpperCase(), style: s(7.5, true, grey)),
          pw.SizedBox(height: 3),
          pw.Text(money(v.abs()), style: s(13, true, col)),
          if (split) pw.Text('GST ${money(g.abs())}  |  STP ${money(c.abs())}', style: s(7.5, false, grey)),
        ],
      ),
    ),
  );

  List<pw.Widget> section(String title, List<M> list, PdfColor col) {
    final data = <List<String>>[];
    final bold = <int>{};
    var n = 0;
    for (final g in group.isEmpty ? groups : [group]) {
      final part = list.where((r) => group.isNotEmpty || grp(r) == g).toList()..sort((a, b) => n0(b['t']).compareTo(n0(a['t'])));
      if (part.isEmpty) continue;
      if (group.isEmpty) {
        bold.add(data.length);
        data.add(['', '', g, '', '', '', '', '']);
      }
      for (final r in part) {
        final p = pOf(r);
        final other = str(r['side']) == 'pay' ? p['type'] != 'Supplier' : p['type'] == 'Supplier';
        data.add([
          '${++n}',
          str(p['code']),
          '${str(p['name'])}${other ? ' (${str(p['type'])})' : ''}',
          '${grp(r)} · ${str(p['loc']).ifEmpty('City')}',
          str(p['mobile']),
          money(r['g']),
          money(r['c']),
          money(r['t']),
        ]);
      }
      if (group.isEmpty) {
        bold.add(data.length);
        data.add(['', '', '$g total (${part.length})', '', '', money(t(part, 'g')), money(t(part, 'c')), money(t(part, 't'))]);
      }
    }
    // round 155: GST Party / STP Party – no GST / STP split columns, the one amount is the Total column
    List<String> cut(List<String> r) => split ? r : [...r.sublist(0, 5), r[7]];
    final hs = cut(const ['#', 'Code', 'Party', 'Category · City/Outer', 'Mobile', 'GST', 'STP', 'Total']);
    if (!split) hs[5] = acct == 'gst' ? 'GST amount' : 'STP amount';
    final nc = hs.length;
    return [
      pw.SizedBox(height: 12),
      pw.Text(title, style: s(11, true, col)),
      pw.SizedBox(height: 4),
      if (data.isEmpty)
        pw.Text('None', style: s(9, false, grey))
      else
        pw.Table(
          border: pw.TableBorder.all(color: line, width: .5),
          columnWidths: split
              ? const {
                  0: pw.FixedColumnWidth(22),
                  1: pw.FixedColumnWidth(44),
                  2: pw.FlexColumnWidth(3),
                  3: pw.FlexColumnWidth(2.2),
                  4: pw.FixedColumnWidth(62),
                  5: pw.FixedColumnWidth(62),
                  6: pw.FixedColumnWidth(62),
                  7: pw.FixedColumnWidth(66),
                }
              : const {
                  0: pw.FixedColumnWidth(22),
                  1: pw.FixedColumnWidth(44),
                  2: pw.FlexColumnWidth(3),
                  3: pw.FlexColumnWidth(2.2),
                  4: pw.FixedColumnWidth(62),
                  5: pw.FixedColumnWidth(72),
                },
          children: [
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: blue),
              children: [
                for (final (j, h) in hs.indexed)
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: pw.Text(
                      h,
                      textAlign: j >= 5 ? pw.TextAlign.right : pw.TextAlign.left,
                      style: s(8, true, PdfColors.white),
                    ),
                  ),
              ],
            ),
            for (var i = 0; i < data.length; i++)
              pw.TableRow(
                decoration: bold.contains(i) ? const pw.BoxDecoration(color: hd) : null,
                children: [
                  for (var j = 0; j < nc; j++)
                    pw.Padding(
                      padding: const pw.EdgeInsets.all(3),
                      child: pw.Text(cut(data[i])[j], textAlign: j >= 5 ? pw.TextAlign.right : pw.TextAlign.left, style: s(8, bold.contains(i))),
                    ),
                ],
              ),
            pw.TableRow(
              decoration: const pw.BoxDecoration(color: hd),
              children: [
                for (final (j, x) in cut([
                  '',
                  '',
                  'Total (${list.length})',
                  '',
                  '',
                  money(t(list, 'g')),
                  money(t(list, 'c')),
                  money(t(list, 't')),
                ]).indexed)
                  pw.Padding(
                    padding: const pw.EdgeInsets.all(3),
                    child: pw.Text(x, textAlign: j >= 5 ? pw.TextAlign.right : pw.TextAlign.left, style: s(8.5, true)),
                  ),
              ],
            ),
          ],
        ),
    ];
  }

  final rg = t(recv, 'g'), rc = t(recv, 'c'), rt = t(recv, 't'), pg = t(pay, 'g'), pc = t(pay, 'c'), pt = t(pay, 't');
  final pdf = pw.Document(theme: theme, title: 'Debtors & Creditors');
  pdf.addPage(
    pw.MultiPage(
      pageFormat: pp.fmt,
      margin: pw.EdgeInsets.fromLTRB(pp.margin - 2, pp.margin - 2, pp.margin - 2, pp.margin + 2),
      footer: (c) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text('$company · Debtors & Creditors${acctName.isNotEmpty ? ' · ${acct == 'gst' ? 'GST Party' : 'STP Party'}' : ''}${group.isNotEmpty ? ' · $group' : ''}', style: s(7, false, grey)),
          pw.Text('Page ${c.pageNumber} of ${c.pagesCount}', style: s(7, false, grey)),
        ],
      ),
      build: (c) => [
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            if (logo.isNotEmpty)
              pw.Container(
                height: 48,
                width: 96,
                margin: const pw.EdgeInsets.only(right: 10),
                child: pw.Image(pw.MemoryImage(Uint8List.fromList(logo)), fit: pw.BoxFit.contain),
              ),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(company, style: s(15, true)),
                  if (addr.isNotEmpty) pw.Text(addr, style: s(8.5, false, grey)),
                  pw.Text(
                    [
                      if (_phones(co).isNotEmpty) 'Phone: ${_phones(co)}',
                      if (truthy(co['gst'])) 'GSTIN: ${co['gst']}',
                      if (truthy(co['pan'])) 'PAN: ${co['pan']}',
                    ].join(' · '),
                    style: s(8.5, false, grey),
                  ),
                ],
              ),
            ),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [
                pw.Text(rOnly ? 'RECEIVABLE' : pOnly ? 'PAYABLE' : 'DEBTORS & CREDITORS', style: s(12, true)),
                if (acctName.isNotEmpty) pw.Text(acctName, style: s(9.5, true, acct == 'stp' ? amber : green)), // round 155
                pw.Text(group.isEmpty ? 'All categories' : 'Category: $group', style: s(9, true, blue)),
                pw.Text('As on ${dmy(today())} · generated $stamp', style: s(7.5, false, grey)),
                if (filters.isNotEmpty) pw.Text(filters, style: s(7.5, false, grey)),
              ],
            ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          children: [
            if (!pOnly) card('Total receivable (${recv.length})', rt, rg, rc, green),
            if (!rOnly && !pOnly) pw.SizedBox(width: 8),
            if (!rOnly) card('Total payable (${pay.length})', pt, pg, pc, amber),
            if (!rOnly && !pOnly) ...[
              pw.SizedBox(width: 8),
              card(rt - pt >= 0 ? 'Net receivable' : 'Net payable', r2(rt - pt), r2(rg - pg), r2(rc - pc), blue),
            ],
          ],
        ),
        if (!pOnly) ...section('${rOnly ? 'A. Receivable' : 'A. Debtors'} – amount to receive', recv, green),
        if (!rOnly) ...section('${pOnly ? 'A. Payable' : 'B. Creditors'} – amount to pay', pay, amber),
        pw.SizedBox(height: 12),
        pw.Text('${rOnly || pOnly ? 'B' : 'C'}. Summary${group.isEmpty ? ' by category' : ''}', style: s(11, true, blue)),
        pw.SizedBox(height: 4),
        () {
          final cols = rOnly ? 3 : pOnly ? 3 : 6;
          List<String> sumRow(String g, List<M> a, List<M> b) {
            final net = r2(t(a, 't') - t(b, 't'));
            if (rOnly) return [g, '${a.length}', money(t(a, 't'))];
            if (pOnly) return [g, '${b.length}', money(t(b, 't'))];
            return [g, '${a.length}', money(t(a, 't')), '${b.length}', money(t(b, 't')), '${money(net.abs())} ${net >= 0 ? 'Dr' : 'Cr'}'];
          }

          return pw.TableHelper.fromTextArray(
            headers: rOnly ? ['Category', 'Debtors', 'Receivable'] : pOnly ? ['Category', 'Creditors', 'Payable'] : ['Category', 'Debtors', 'Receivable', 'Creditors', 'Payable', 'Net'],
            data: [
              for (final g in group.isEmpty ? groups : [group]) sumRow(g, recv.where((r) => group.isNotEmpty || grp(r) == g).toList(), pay.where((r) => group.isNotEmpty || grp(r) == g).toList()),
              sumRow('Grand total', recv, pay),
            ],
            border: pw.TableBorder.all(color: line, width: .5),
            headerStyle: s(8.5, true, PdfColors.white),
            headerDecoration: const pw.BoxDecoration(color: blue),
            cellStyle: s(8.5),
            cellAlignments: {for (var i = 1; i < cols; i++) i: pw.Alignment.centerRight},
            headerAlignments: {for (var i = 1; i < cols; i++) i: pw.Alignment.centerRight},
          );
        }(),
        pw.SizedBox(height: 6),
        pw.Text(
          rOnly
              ? 'Receivable only: the parties with an amount to receive (net Dr balance).'
              : pOnly
              ? 'Payable only: the parties with an amount to pay (net Cr balance).'
              : 'Dr = net amount to receive, Cr = net amount to pay. A party on the other side is marked, e.g. "Name (Customer)" under Creditors is a customer who paid an advance.',
          style: s(7.5, false, grey),
        ),
      ],
    ),
  );
  return pdf.save();
}

// ───────────────────────── round 36: Printing setup, thermal rolls and the print toolbar ─────────────────────────

/// the compact one-column receipt used on 80 mm / 58 mm rolls (and custom paper narrower than 100 mm). [body] gets a
/// style maker s(scale, bold) – sizes are relative to the roll's base font size. A roll (endless paper) is one long
/// page that ends with the content; a custom paper with a fixed height runs on to more pages.
Future<Uint8List> _rollPdf(
  pw.ThemeData theme,
  String title,
  Paper pp,
  List<pw.Widget> Function(pw.TextStyle Function([double scale, bool bold]) s) body,
) async {
  final base = pp.fmt.width < 62 * PdfPageFormat.mm ? 7.0 : 8.0;
  pw.TextStyle s([double scale = 1, bool bold = false]) =>
      pw.TextStyle(fontSize: base * scale, fontWeight: bold ? pw.FontWeight.bold : null, lineSpacing: 0.6);
  final kids = body(s);
  final pdf = pw.Document(theme: theme, title: title);
  final fmt = pp.fmt.copyWith(marginLeft: pp.margin, marginRight: pp.margin, marginTop: pp.margin, marginBottom: pp.margin);
  if (fmt.height == double.infinity) {
    pdf.addPage(
      pw.Page(
        pageFormat: fmt,
        build: (c) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: kids),
      ),
    );
  } else {
    pdf.addPage(pw.MultiPage(pageFormat: fmt, crossAxisAlignment: pw.CrossAxisAlignment.stretch, build: (c) => kids));
  }
  return pdf.save();
}

pw.Widget _rollKv(List<String> r, pw.TextStyle st) => pw.Padding(
  padding: const pw.EdgeInsets.symmetric(vertical: 1),
  child: pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Expanded(child: pw.Text(r[0], style: st)),
      pw.SizedBox(width: 4),
      pw.Text(r[1], style: st, textAlign: pw.TextAlign.right),
    ],
  ),
);

pw.Widget _rollRule() => pw.Padding(
  padding: const pw.EdgeInsets.symmetric(vertical: 3),
  child: pw.Divider(height: 1, thickness: .6, borderStyle: pw.BorderStyle.dashed),
);

/// the print preview with its toolbar: the paper size (this print only – the default is in Printing setup), Print
/// (the system print dialog, which has its own preview and printer choice – no PDF is downloaded) and Share.
class PrintFrame extends StatefulWidget {
  final String name;
  final bool report;
  final Future<Uint8List> Function(Paper paper, [int copies]) build;
  /// round 133: > 0 – a Copies box (1 to 5) starting at this number; the PDF holds the paper that many times
  final int copies;
  /// round 133: open the print dialog by itself once the preview is up
  final bool autoPrint;
  /// round 132: what Share sends when it differs from the print (a Mixed challan is shared in the Cash challan style)
  final Future<Uint8List> Function(Paper paper)? shareBuild;
  const PrintFrame({super.key, required this.name, required this.build, this.report = false, this.shareBuild, this.copies = 0, this.autoPrint = false});
  @override
  State<PrintFrame> createState() => _PrintFrameState();

  /// round 47: the next preview opens for sharing (the ⋮ menu's Share): a phone opens the share sheet at once
  /// (WhatsApp, mail…); the preview shows a Share button next to Print
  static bool shareNext = false;
}

/// round 47: Share of one entry – its usual print (the same paper as Print), sent as a PDF
Future<void> shareDoc(Future<void> Function() open) async {
  PrintFrame.shareNext = true;
  try {
    await open();
  } finally {
    PrintFrame.shareNext = false;
  }
}

class _PrintFrameState extends State<PrintFrame> {
  late Paper pp = widget.report ? Paper.saved.forReport : Paper.saved;
  /// round 170: English / Hindi – starts at this device's last choice and is kept for the next print
  String lang = PrintLang.saved;
  bool busy = false;
  bool share = false;
  late int copies = widget.copies > 0 ? widget.copies.clamp(1, 5) : 1;

  @override
  void dispose() {
    backPages.remove(this);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    backPages.add(this); // round 150: Backspace goes back from the print view
    if (widget.autoPrint) WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(milliseconds: 600), () { if (mounted) _print(); }));
    share = PrintFrame.shareNext;
    PrintFrame.shareNext = false;
    if (share && (Platform.isAndroid || Platform.isIOS)) WidgetsBinding.instance.addPostFrameCallback((_) => _share());
  }

  Future<void> _share() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final bytes = await PrintLang.run(lang, () => (widget.shareBuild ?? widget.build)(pp));
      // round 65 / 148 (Windows / Linux app): Share opens WhatsApp with the PDF ready to attach
      if (gmailShareOn) {
        await gmailSharePdf(file, bytes);
      } else {
        await Printing.sharePdf(bytes: bytes, filename: '$file.pdf');
      }
    } catch (e) {
      notify('Could not share: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String get file => widget.name.replaceAll(RegExp(r'[^A-Za-z0-9._ -]+'), '-').trim().ifEmpty('print');

  Future<void> _pick(String id) async {
    if (id == 'custom') {
      final c = await pickCustomPaper(pp.id == 'custom' ? pp : Paper.saved);
      if (c != null && mounted) setState(() => pp = c);
      return;
    }
    setState(() => pp = Paper(id));
  }

  Future<void> _print() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final bytes = await PrintLang.run(lang, () => widget.build(pp, copies));
      // a roll has no fixed length: the printer gets the roll width and the PDF's own page length
      final f = pp.fmt.height == double.infinity ? PdfPageFormat(pp.fmt.width, 297 * PdfPageFormat.mm) : pp.fmt;
      await Printing.layoutPdf(onLayout: (_) async => bytes, name: file, format: f, dynamicLayout: false);
    } catch (e) {
      notify('Could not open printing: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ids = widget.report ? Paper.ids.where((i) => i != '80' && i != '58') : Paper.ids;
    final opts = [
      for (final i in ids) [i, i == 'custom' && pp.id == 'custom' ? pp.name : Paper.labels[i]!],
    ];
    final phone = isPhone(context);
    final printBtn = Btn.primary(
      busy ? 'Opening…' : 'Print',
      icon: 'Printer',
      onTap: busy ? null : _print,
      tip: 'Opens the print dialog with a preview of the paper',
    );
    // round 170: the print language (English / Hindi); the choice is kept for the next print
    final langBox = Select(
      key: const ValueKey('printLang'),
      v: lang,
      c: (v) {
        setState(() => lang = v);
        PrintLang.save(v);
      },
      o: [
        for (final i in PrintLang.ids) [i, PrintLang.labels[i]!],
      ],
      ns: true,
      width: phone ? 112 : 150,
    );
    // round 170: Size, Language and Print in one row (on a phone too); custom size, copies and Share under it
    final row = LayoutBuilder(
      builder: (context, bc) {
        final sizeW = phone ? (bc.maxWidth - 112 - 104 - 16).clamp(120.0, 230.0) : 230.0; // the paper box takes the rest
        final named = !phone && bc.maxWidth >= 720; // the words "Paper size" / "Language" when there is room
        return Row(
          children: [
            if (named) ...[Text('Paper size', style: ts(w: FontWeight.w600, color: C.mu)), const SizedBox(width: 8)],
            Select(v: pp.id, c: _pick, o: opts, ns: true, width: sizeW),
            const SizedBox(width: 8),
            if (named) ...[Text('Language', style: ts(w: FontWeight.w600, color: C.mu)), const SizedBox(width: 8)],
            langBox,
            const SizedBox(width: 8),
            Flexible(child: printBtn),
          ],
        );
      },
    );
    final extra = <Widget>[
      if (pp.id == 'custom') Btn('Change size', icon: 'Pencil', sm: true, onTap: () => _pick('custom')),
      // round 133: copies (Create + Print starts at 2)
      if (widget.copies > 0)
        Select(
          key: const ValueKey('printCopies'),
          v: '$copies',
          c: (v) => setState(() => copies = int.tryParse(v) ?? 1),
          o: [
            for (var i = 1; i <= 5; i++) ['$i', '$i ${i == 1 ? 'copy' : 'copies'}'],
          ],
          ns: true,
          width: 130,
        ),
      // round 44: no Share button on the print preview (Print only); round 47: only when opened from Share
      if (share) Btn(busy ? 'Opening…' : 'Share', icon: 'Share2', onTap: busy ? null : _share, tip: 'Share this as a PDF'),
      if (widget.report && Paper.saved.roll)
        Text(
          'Reports print on A4 – their columns do not fit a roll',
          style: ts(size: Z.fsXs, color: C.mu),
        ),
    ];
    final bar = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        if (extra.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: extra),
        ],
      ],
    );
    return SizedBox(
      height: MediaQuery.of(context).size.height - 140,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(padding: const EdgeInsets.only(bottom: 8), child: bar),
          Expanded(
            // a roll / small paper is shown at about its real width, not stretched to the whole screen
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: pp.roll ? (pp.fmt.width < 62 * PdfPageFormat.mm ? 300 : 400) : (pp.fmt.width < 450 ? 720 : double.infinity),
                ),
                child: PdfPreview.builder(
                  pagesBuilder: zoomPages,
                  dpi: 220, // sharp enough to read when zoomed in
                  key: ValueKey((pp, copies, lang)),
                  build: (_) => PrintLang.run(lang, () => widget.build(pp, copies)),
                  pdfFileName: '$file.pdf',
                  useActions: false, // Print and Share are the toolbar above
                  canChangePageFormat: false,
                  canChangeOrientation: false,
                  canDebug: false,
                  initialPageFormat: pp.fmt.height == double.infinity ? PdfPageFormat(pp.fmt.width, 297 * PdfPageFormat.mm) : pp.fmt,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// ask for a custom paper size (width × height in mm)
Future<Paper?> pickCustomPaper(Paper init) {
  final f = <String, String>{'w': init.id == 'custom' ? _mm(init.wMm) : '100', 'h': init.id == 'custom' ? _mm(init.hMm) : '150'};
  return openModal<Paper>(
    (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        final w = double.tryParse(f['w']!) ?? 0, h = double.tryParse(f['h']!) ?? 0;
        final err = Paper.valid(w, h);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Grid(
              cols: 2,
              children: [
                Fld(l: 'Width (mm)', t: 'number', req: true, v: f['w'], c: (v) => set(() => f['w'] = v)),
                Fld(l: 'Height (mm)', t: 'number', req: true, v: f['h'], c: (v) => set(() => f['h'] = v)),
              ],
            ),
            Text(
              err.isNotEmpty
                  ? err
                  : (w < 100 ? 'Narrower than 100 mm prints the compact receipt layout' : 'Prints the full layout on ${_mm(w)} × ${_mm(h)} mm'),
              style: ts(size: Z.fsXs, color: err.isNotEmpty ? C.bad : C.mu),
            ),
            const SizedBox(height: 12),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                Btn('Cancel', onTap: () => Navigator.of(ctx).pop()),
                Btn.primary('Use this size', onTap: err.isNotEmpty ? null : () => Navigator.of(ctx).pop(Paper('custom', w, h))),
              ],
            ),
          ],
        );
      },
    ),
    title: 'Custom paper size',
    maxWidth: 420,
  );
}

String _mm(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// Settings → Printing setup (Account menu): the paper this device prints on
Future<void> openPrintSetup() => openModal((ctx) => const PrintSetup(), title: 'Printing setup', maxWidth: 480);

class PrintSetup extends StatefulWidget {
  const PrintSetup({super.key});
  @override
  State<PrintSetup> createState() => _PrintSetupState();
}

class _PrintSetupState extends State<PrintSetup> {
  Paper p = Paper.saved;
  String lang = PrintLang.saved; // round 170

  Future<void> _set(Paper n) async {
    await Paper.save(n);
    if (!mounted) return;
    setState(() => p = n);
    notify('Saved: prints on ${n.name}');
  }

  @override
  Widget build(BuildContext context) {
    Widget opt(String id, String sub) {
      final on = p.id == id;
      return InkWell(mouseCursor: kClick, 
        borderRadius: BorderRadius.circular(10),
        onTap: () async {
          if (id == 'custom') {
            final c = await pickCustomPaper(p);
            if (c != null) await _set(c);
          } else {
            await _set(Paper(id));
          }
        },
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: on ? C.acSoft : null,
            border: Border.all(color: on ? C.ac : C.bd),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(on ? Icons.radio_button_checked : Icons.radio_button_off, size: 18, color: on ? C.ac : C.mu),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(id == 'custom' && on ? p.name : Paper.labels[id]!, style: ts(w: FontWeight.w700)),
                    Text(
                      sub,
                      style: ts(size: Z.fsXs, color: C.mu),
                    ),
                  ],
                ),
              ),
              if (id == 'custom' && on)
                Text(
                  'Change',
                  style: ts(size: Z.fsSm, color: C.acTx, w: FontWeight.w600),
                ),
            ],
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'The paper this device prints challans, quotations, receipts and reports on. Each print preview also has a paper dropdown to change it for one print.',
          style: ts(color: C.mu),
        ),
        const SizedBox(height: 12),
        opt('a4', 'Full page – the standard invoice layout'),
        opt('a5', 'Half page – the same layout, a little smaller'),
        opt('80', 'Thermal printer – a compact receipt; reports print on A4'),
        opt('58', 'Small thermal printer – a compact receipt; reports print on A4'),
        opt('custom', 'Your own width × height in mm'),
        // round 170: the print language (also in every print preview)
        const SizedBox(height: 14),
        Text('Print language', style: ts(w: FontWeight.w700)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          children: [
            for (final l in PrintLang.ids)
              ChoiceChip(
                label: Text(PrintLang.labels[l]!),
                selected: lang == l,
                onSelected: (_) async {
                  await PrintLang.save(l);
                  if (mounted) setState(() => lang = l);
                },
              ),
          ],
        ),
        Text(
          'Hindi prints the labels, totals and amount in words in Hindi; names, products, numbers and terms such as GSTIN, HSN and CGST stay as they are.',
          style: ts(size: Z.fsXs, color: C.mu),
        ),
      ],
    );
  }
}

/// round 102: the Purchase print in the Challan print's layout – title bar, company block, one details box (No, Date,
/// Supplier bill no …), Supplier / Supply block, the item table (Description, HSN, Qty, Rate, Taxable, GST %, Amount),
/// amount in words on the left and the totals box on the right (Total Qty, Taxable value, CGST / SGST or IGST, Round off,
/// Total), with the payment rows under the Total exactly as on a challan: each payment made, then Balance due (no fixed
/// "STP Paid / Bank Paid / Total Paid" rows any more). The HSN-wise tax table under it, as on a Tax challan.
class PurchasePrintSpec {
  final String name, title, tag, sign;
  final List<List<String>> meta, totRows, payRows;
  final List<String> partyLines, supplyLines, head, grand;
  final List<List<String>> rows;
  final Set<int> right;
  final List<String>? hsnHead;
  final List<List<String>> hsnRows;
  final double amount;
  final String note;
  const PurchasePrintSpec({
    required this.name,
    required this.title,
    required this.tag,
    required this.sign,
    required this.meta,
    required this.partyLines,
    this.supplyLines = const [],
    required this.head,
    required this.rows,
    required this.right,
    required this.totRows,
    required this.grand,
    required this.payRows,
    this.hsnHead,
    this.hsnRows = const [],
    required this.amount,
    this.note = '',
  });
}

Future<void> openPurchasePrint(PurchasePrintSpec sp) => _pdfModal(
  _PdfView(name: sp.name, build: (co0, pp) => buildPurchasePdf(sp, co0, pp)),
);

Future<Uint8List> buildPurchasePdf(PurchasePrintSpec sp, M co0, Paper pp) async {
  final co = coForBill(co0, 'GST');
  final theme = await _pdfTheme();
  final logo = await _logo(co);
  if (sp.partyLines.isNotEmpty) await pw.HindiNames.prepare(sp.partyLines.first, 10, bold: true); // round 171
  final company = str(co['name']).ifEmpty('Accounting');
  const grey = PdfColor.fromInt(0xFF64748B), line = PdfColor.fromInt(0xFFCBD5E1), head = PdfColor.fromInt(0xFFF1F5F9);
  pw.TextStyle s([double sz = 9, bool bold = false, PdfColor? c]) => pw.TextStyle(fontSize: sz, fontWeight: bold ? pw.FontWeight.bold : null, color: c);
  pw.Widget lbl(String t) => pw.Text(t.toUpperCase(), style: s(7.5, true, grey));
  bool boldPay(String k) => k == 'Total paid' || k == 'Balance due';
  final addr = [co['address'], co['city'], co['state']].where(truthy).map(str).join(', ');
  if (pp.roll) {
    String one(String x) => x.replaceAll('\n', ' ');
    final iQty = sp.head.indexOf('Qty'), iRate = sp.head.indexOf('Rate');
    return _rollPdf(theme, sp.name, pp, (s) => [
      pw.Center(child: pw.Text(company, style: s(1.35, true), textAlign: pw.TextAlign.center)),
      if (addr.isNotEmpty) pw.Center(child: pw.Text(addr, style: s(.9), textAlign: pw.TextAlign.center)),
      _rollRule(),
      pw.Center(child: pw.Text(sp.title, style: s(1.15, true))),
      if (sp.tag.isNotEmpty) pw.Center(child: pw.Text(sp.tag, style: s(.85))),
      for (final r in sp.meta) _rollKv(r, s()),
      _rollRule(),
      for (var i = 0; i < sp.partyLines.length; i++)
        if (sp.partyLines[i].isNotEmpty) pw.Text(sp.partyLines[i], style: s(i == 0 ? 1.05 : .95, i == 0)),
      _rollRule(),
      for (final r in sp.rows) ...[
        pw.Text('${r[0]}. ${r[1]}', style: s(1, true)),
        pw.Row(children: [
          pw.Expanded(child: pw.Text([if (iQty >= 0) one(r[iQty]), if (iRate >= 0 && r[iRate].isNotEmpty) '× ${one(r[iRate])}'].join(' '), style: s(.92))),
          pw.Text(r.last, style: s(1, true)),
        ]),
        pw.SizedBox(height: 2.5),
      ],
      _rollRule(),
      for (final r in sp.totRows) _rollKv(r, s(1, r[0] == TOTAL_QTY)),
      _rollKv(sp.grand, s(1.25, true)),
      for (final r in sp.payRows) _rollKv(r, s(1, boldPay(r[0]))),
      pw.SizedBox(height: 3),
      pw.Text(printWords(sp.amount, inWords), style: s(.85)),
      pw.SizedBox(height: 14),
      _rollKv([sp.sign, forCo(company)], s(.85)),
    ]);
  }
  final pdf = pw.Document(theme: theme, title: sp.name);
  pdf.addPage(
    pw.MultiPage(
      pageFormat: pp.fmt,
      margin: pw.EdgeInsets.all(pp.margin),
      footer: (c) => c.pagesCount < 2
          ? pw.SizedBox()
          : pw.Container(
              alignment: pw.Alignment.centerRight,
              margin: const pw.EdgeInsets.only(top: 6),
              child: pw.Text('${sp.name} · Page ${c.pageNumber} of ${c.pagesCount}', style: s(7.5, false, grey)),
            ),
      build: (ctx) => [
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 6, horizontal: 8),
          color: head,
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.SizedBox(width: 120),
              pw.Text(sp.title, style: s(12, true)),
              pw.SizedBox(width: 120, child: pw.Text(sp.tag, textAlign: pw.TextAlign.right, style: s(7, false, grey))),
            ],
          ),
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            if (logo.isNotEmpty)
              pw.Container(
                height: 56,
                width: 110,
                margin: const pw.EdgeInsets.only(right: 10),
                child: pw.Image(pw.MemoryImage(Uint8List.fromList(logo)), fit: pw.BoxFit.contain),
              ),
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(company, style: s(15, true)),
                  if (addr.isNotEmpty) pw.Text(addr, style: s(8.5, false, grey)),
                  pw.Text(
                    [if (_phones(co).isNotEmpty) 'Phone: ${_phones(co)}', if (truthy(co['email'])) 'Email: ${co['email']}'].join(' · '),
                    style: s(8.5, false, grey),
                  ),
                  if (truthy(co['gst'])) pw.Text('GSTIN: ${co['gst']}', style: s(8.5, false, grey)),
                ],
              ),
            ),
          ],
        ),
        pw.SizedBox(height: 8),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 8),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: line, width: .6), borderRadius: pw.BorderRadius.circular(4)),
          child: pw.Wrap(
            spacing: 18,
            runSpacing: 3,
            children: [
              for (final r in sp.meta)
                pw.RichText(
                  text: pw.TextSpan(children: [
                    pw.TextSpan(text: '${r[0]}: ', style: s(8.5, false, grey)),
                    pw.TextSpan(text: r[1], style: s(9, r[0].contains('No'))),
                  ]),
                ),
            ],
          ),
        ),
        if (sp.note.isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 5),
            child: pw.RichText(
              text: pw.TextSpan(children: [
                pw.TextSpan(text: 'Narration: ', style: s(8.5, true, grey)),
                pw.TextSpan(text: sp.note, style: s(9)),
              ]),
            ),
          ),
        pw.SizedBox(height: 10),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(vertical: 8),
          decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: line), bottom: pw.BorderSide(color: line))),
          child: pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    lbl('Supplier'),
                    for (var i = 0; i < sp.partyLines.length; i++)
                      if (sp.partyLines[i].isNotEmpty) i == 0 ? pw.HindiNames.widget(sp.partyLines[i], 10, bold: true) : pw.Text(sp.partyLines[i], style: s()), // round 171: the supplier's name in Hindi letters
                  ],
                ),
              ),
              if (sp.supplyLines.isNotEmpty)
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [lbl('Supply'), for (final l in sp.supplyLines) pw.Text(l, style: s())],
                  ),
                ),
            ],
          ),
        ),
        pw.SizedBox(height: 10),
        pw.TableHelper.fromTextArray(
          headers: sp.head,
          data: sp.rows,
          border: pw.TableBorder.all(color: line, width: .5),
          headerStyle: s(8.5, true),
          headerDecoration: const pw.BoxDecoration(color: head),
          cellStyle: s(8.5),
          cellAlignments: {for (final i in sp.right) i: pw.Alignment.topRight},
          headerAlignments: {for (final i in sp.right) i: pw.Alignment.centerRight},
          columnWidths: {0: const pw.FixedColumnWidth(22), 1: const pw.FlexColumnWidth(2.2)},
          headerCount: 1,
        ),
        pw.SizedBox(height: 10),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Expanded(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [lbl('Amount in words'), pw.Text(printWords(sp.amount, inWords), style: s(9, true))],
              ),
            ),
            pw.SizedBox(width: 16),
            pw.SizedBox(
              width: 220,
              child: pw.Column(
                children: [
                  for (final r in sp.totRows) _kv(r, s(9, r[0] == TOTAL_QTY)),
                  pw.Container(
                    decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: line))),
                    child: _kv(sp.grand, s(11, true)),
                  ),
                  for (final r in sp.payRows) _kv(r, s(9, boldPay(r[0]))),
                ],
              ),
            ),
          ],
        ),
        if (sp.hsnHead != null && sp.hsnRows.isNotEmpty) ...[
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            headers: sp.hsnHead!,
            data: sp.hsnRows,
            border: pw.TableBorder.all(color: line, width: .5),
            headerStyle: s(8, true),
            headerDecoration: const pw.BoxDecoration(color: head),
            cellStyle: s(8),
            cellAlignments: {for (var i = 1; i < sp.hsnHead!.length; i++) i: pw.Alignment.centerRight},
          ),
        ],
        pw.SizedBox(height: 40),
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Text(sp.sign, style: s(8.5, false, grey)),
            pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.end,
              children: [pw.Text(forCo(company), style: s(9, true)), pw.SizedBox(height: 26), pw.Text('Authorised signatory', style: s(8.5, false, grey))],
            ),
          ],
        ),
      ],
    ),
  );
  return pdf.save();
}
