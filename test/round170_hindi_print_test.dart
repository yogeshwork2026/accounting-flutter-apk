// Round 170: printouts in English or Hindi (Language box next to the paper size in every print preview).
// PDF_OUT=/some/folder writes every paper of this test as a PDF (English and Hindi) to look at.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/core/paper.dart';
import 'package:plywood_accounts/core/print_hi.dart';
import 'package:plywood_accounts/core/print_hi_glyphs.dart';
import 'package:plywood_accounts/pages/pdf_hi.dart' show HindiNames;
import 'package:plywood_accounts/pages/print.dart'
    show buildDocPdf, buildVoucherPdf, buildPurchasePdf, PurchasePrintSpec, debtorsCreditorsPdfBytes, tablePdfBytes;

int pages(List<int> pdf) => RegExp(r'/Type\s*/Page[^s]').allMatches(String.fromCharCodes(pdf)).length;
bool hasHindiFont(List<int> pdf) => String.fromCharCodes(pdf).contains('HindiPdf');

M book({int n = 4, String bill = 'GST', double stp = 0, String no = 'GST-2026-27-1601'}) {
  final c = {
    'id': 'H1', 'no': no, 'date': '2026-12-28', 'party': 'C1', 'bill': bill, 'status': 'Approved', 'ro': true, 'inc': false, 'by': 'Administrator',
    if (stp > 0) 'stp': stp,
    'items': [for (var i = 0; i < n; i++) {'pid': 'P${i % 3 + 1}', 'qty': i % 2 == 0 ? 1 : 3, 'rate': 645.0, 'gst': 18}],
    'dlv': 180.0, 'dlvGst': 18, 'disc': 0,
  };
  final old = {'id': 'H0', 'no': 'GST-2026-27-1000', 'date': '2026-12-01', 'party': 'C1', 'bill': 'GST', 'status': 'Approved', 'items': [{'pid': 'P1', 'qty': 1, 'rate': 1000, 'gst': 0}]};
  return {
    'parties': [{'id': 'C1', 'name': 'Ganesh Gadiya Sriganganagar', 'type': 'Customer', 'mobile': '9602227000', 'gst': '08AGNPM5655J1ZS', 'address': 'Ganesh Takies Raod, Industrial Area 9, Shree Ganganagar'}],
    'products': [
      {'id': 'P1', 'name': '1375 HG', 'unit': 'Sheet', 'gst': 18, 'hsn': '482390'},
      {'id': 'P2', 'name': '3175 SMR', 'unit': 'Sheet', 'gst': 18, 'hsn': '482390'},
      {'id': 'P3', 'name': '988 HG', 'unit': 'Sheet', 'gst': 18, 'hsn': '482390'},
    ],
    'challans': [old, c], 'purchases': [],
    'settings': [{'name': 'SHREE TIMBERS AND PLYWOOD', 'gst': '08BBQPK1402G1ZU', 'pan': 'BBQPK1402G', 'address': '3C 42, Gamnapeer Road, Near Siyag Petrol Pump', 'city': 'Bikaner', 'state': 'Rajasthan', 'pincode': '334001', 'phone': '9928365213', 'phone2': '9636078222', 'email': 'shreetimbersbkn@gmail.com', 'bank': 'Kotak Mahindra Bank Ltd A/C No 9928365213 IFSC Code KKBK0003706', 'terms': 'Goods once sold will not be taken back.'}],
    'vouchers': [for (final v in saleEntries(old)) {...v, 'date': old['date']}, for (final v in saleEntries(c)) {...v, 'date': c['date']}],
    'godowns': [{'id': 'G1', 'name': 'Main'}],
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Api.prefs = await SharedPreferences.getInstance();
    Api.bookView.value = 'all';
    // round 171: no server here – party names stay in English (round171_hindi_names_test.dart covers the Hindi names)
    HindiNames.clear();
    HindiNames.fetchHook = (_) async => {'names': {}};
  });
  final out = Platform.environment['PDF_OUT'];
  Future<Uint8List> save(String name, Future<Uint8List> Function() f) async {
    final b = await f();
    if (out != null) File('$out/$name.pdf').writeAsBytesSync(b);
    return b;
  }

  test('language: English until Hindi is chosen; kept on the device; a preview\'s own choice wins', () async {
    expect(PrintLang.saved, 'en');
    expect(PrintLang.hindi, isFalse);
    await PrintLang.save('hi');
    expect(PrintLang.saved, 'hi');
    expect(PrintLang.hindi, isTrue);
    expect(await PrintLang.run('en', () async => PrintLang.hindi), isFalse);
    await PrintLang.save('en');
    expect(await PrintLang.run('hi', () async {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      return PrintLang.hindi; // still Hindi after an await
    }), isTrue);
  });

  test('labels: whole labels translated, names and numbers kept, GSTIN / HSN / CGST stay English', () async {
    await PrintLang.run('hi', () async {
      expect(hiText('TAX CHALLAN'), 'कर चालान');
      expect(hiText('Bill to'), 'बिल प्राप्तकर्ता');
      expect(hiText('Tax Challan No: '), 'कर चालान नं.: ');
      expect(hiText('Phone: 9928365213 / 9636078222'), 'फ़ोन: 9928365213 / 9636078222');
      expect(hiText('GSTIN: 08BBQPK1402G1ZU · State code: 08 · PAN: BBQPK1402G'), 'GSTIN: 08BBQPK1402G1ZU · राज्य कोड: 08 · PAN: BBQPK1402G');
      expect(hiText('₹645.00\nExcl. GST'), '₹645.00\nGST रहित');
      expect(hiText('Discount (5%)'), 'छूट (5%)');
      expect(hiText('Total receivable (3)'), 'कुल प्राप्य (3)');
      expect(hiText('₹2,59,699.00 Dr'), '₹2,59,699.00 नामे');
      expect(hiText('Opening ₹5,000.00 Cr'), 'प्रारंभिक ₹5,000.00 जमा');
      expect(hiText('Page 2 of 3'), 'पृष्ठ 2 / 3');
      expect(hiText('From 1 Dec 2026 · To 28 Dec 2026'), '1 दिसंबर 2026 से · 28 दिसंबर 2026 तक');
      expect(hiText('Plywood Store Shop: 1'), 'Plywood Store Shop: 1'); // not a label: unchanged
      expect(hiText('Ganesh Gadiya Sriganganagar'), 'Ganesh Gadiya Sriganganagar');
      expect(hiText('CGST'), 'CGST');
      expect(hiText('HSN'), 'HSN');
      expect(forCo('SHREE TIMBERS'), 'कृते SHREE TIMBERS');
    });
    // English: nothing changes
    expect(pdfText('TAX CHALLAN'), 'TAX CHALLAN');
    expect(forCo('SHREE TIMBERS'), 'For SHREE TIMBERS');
  });

  test('amount in words in Hindi (Indian system)', () {
    expect(inWordsHi(6584), 'रुपये छह हज़ार पाँच सौ चौरासी मात्र');
    expect(inWordsHi(0), 'शून्य रुपये मात्र');
    expect(inWordsHi(266283), 'रुपये दो लाख छियासठ हज़ार दो सौ तिरासी मात्र');
    expect(inWordsHi(12500050.5), 'रुपये एक करोड़ पच्चीस लाख पचास और पचास पैसे मात्र');
    expect(inWordsHi(99), 'रुपये निन्यानबे मात्र');
    expect(inWordsHi(1000000000), 'रुपये एक सौ करोड़ मात्र');
  });

  test('every Hindi word has shaped glyphs in the Hindi PDF font (run tool/hindi_pdf_font.py after a change)', () {
    final missing = hiWords().where((w) => !HI_GLYPHS.containsKey(w)).toSet();
    expect(missing, isEmpty);
    // the shaped text holds no raw Devanagari letters (they would print broken)
    final s = PrintLang.run('hi', () async => pdfText('This is a computer generated Tax challan.'));
    return s.then((t) => expect(RegExp('[\u0900-\u097F]').hasMatch(t), isFalse));
  });

  for (final lang in ['en', 'hi']) {
    test('papers in $lang: GST, Estimated, Mixed, 80 mm roll, voucher, purchase, Debtors & Creditors, ledger', () async {
      await PrintLang.run(lang, () async {
        final db = book(), c = maps(db['challans']).last, co = firstSettings(db)!;
        final gst = await save('${lang}_gst_challan', () => buildDocPdf(db, c, 'challan', co, paper: Paper.a4));
        final dbc = book(bill: 'CASH', no: 'CASH-2026-27-0485');
        final cash = await save('${lang}_estimated_challan', () => buildDocPdf(dbc, maps(dbc['challans']).last, 'challan', co, paper: Paper.a4));
        final dbm = book(stp: 1500);
        final mixed = await save('${lang}_mixed_share', () => buildDocPdf(dbm, maps(dbm['challans']).last, 'challan', co, paper: Paper.a4, share: true));
        final roll = await save('${lang}_roll_80mm', () => buildDocPdf(db, c, 'challan', co, paper: const Paper('80')));
        final quote = await save('${lang}_quotation_a5', () => buildDocPdf(db, {...c, 'no': 'QT-0012'}, 'quote', co, paper: const Paper('a5')));
        final rcpt = await save(
          '${lang}_receipt',
          () => buildVoucherPdf(
            co,
            Paper.a4,
            name: 'RCP-0597',
            title: 'RECEIPT VOUCHER',
            tag: 'Tax Challan',
            meta: [['Receipt No', 'RCP-0597'], ['Date', '28 Dec 2026'], ['Mode', 'Cash in hand'], ['Account', 'Tax Challan']],
            partyLbl: 'Received from',
            partyLines: ['Ganesh Gadiya Sriganganagar', '', 'Shree Ganganagar', '9602227000', 'GSTIN: 08AGNPM5655J1ZS'],
            sideLbl: 'Note / Remarks',
            sideLines: ['Received on approval of GST-2026-27-1601'],
            head: ['Cleared', 'Date', 'Bill total', 'From this receipt', 'Balance due now'],
            rows: [['GST-2026-27-1601', '28 Dec 2026', '₹6,584.00', '₹6,584.00', '₹0.00'], ['Advance (kept on account)', '–', '–', '₹416.00', '–']],
            amount: 7000,
            sign: "Customer's signature",
          ),
        );
        final pur = await save(
          '${lang}_purchase',
          () => buildPurchasePdf(
            const PurchasePrintSpec(
              name: 'PUR-0042',
              title: 'PURCHASE INVOICE',
              tag: 'INTERNAL COPY',
              sign: 'Prepared by: Administrator',
              meta: [['Purchase No', 'PUR-0042'], ['Date', '27-12-2026'], ['Supplier bill No', 'SB-991'], ['Bill', 'GST'], ['Rates', 'Exclusive of GST'], ['Received in', 'Main']],
              partyLines: ['Jaipur Laminates', 'Sitapura, Jaipur', 'GSTIN: 08AAACJ1234K1Z5'],
              supplyLines: ['Intra-state (CGST + SGST)'],
              head: ['#', 'Description', 'HSN', 'Qty', 'Rate (excl. GST)', 'Taxable', 'GST %', 'Amount'],
              rows: [['1', '1375 HG', '482390', '50 Sheet', '₹500.00', '₹25,000.00', '18%', '₹29,500.00'], ['2', 'Freight', '', '1', '₹800.00', '₹800.00', '18%', '₹944.00']],
              right: {3, 4, 5, 6, 7},
              totRows: [['Total Qty', '50 Sheet'], ['Taxable value', '₹25,800.00'], ['CGST', '₹2,322.00'], ['SGST', '₹2,322.00']],
              grand: ['Total', '₹30,444.00'],
              payRows: [['Bank paid · HDFC · PAY-0012 (27-12-2026)', '₹10,000.00'], ['Balance due', '₹20,444.00']],
              hsnHead: ['HSN', 'Taxable', 'CGST', 'SGST', 'Total tax'],
              hsnRows: [['482390', '₹25,000.00', '₹2,250.00', '₹2,250.00', '₹4,500.00']],
              amount: 30444,
            ),
            co,
            Paper.a4,
          ),
        );
        final rows = [
          {'p': {'name': 'Ganesh Gadiya', 'code': 'DEB-001', 'group': 'Sriganganagar', 'loc': 'Outer', 'mobile': '9602227000', 'type': 'Customer'}, 'g': 266283.0, 'c': 1200.0, 't': 267483.0, 'side': 'recv'},
          {'p': {'name': 'Jaipur Laminates', 'code': 'CRE-004', 'group': 'Jaipur', 'loc': 'Outer', 'mobile': '9414000000', 'type': 'Supplier'}, 'g': 20444.0, 'c': 0.0, 't': 20444.0, 'side': 'pay'},
        ];
        final dc = await save('${lang}_debtors_creditors', () => debtorsCreditorsPdfBytes(co, rows));
        final led = await save(
          '${lang}_ledger',
          () => tablePdfBytes(
            'Ledger',
            ['SHREE TIMBERS AND PLYWOOD', 'Ledger', 'From 1 Dec 2026 · To 28 Dec 2026', 'Opening ₹2,59,699.00 Dr · Debit 6,584.00 · Credit 0.00 · Closing ₹2,66,283.00 Dr'],
            const ['Date', 'Type', 'Vch No', 'Name', 'Narration', 'Debit', 'Credit', 'Balance'],
            [
              ['01-12', 'Opening Balance', '', '', '', '2,59,699.00', '', '2,59,699.00 Dr'],
              ['28-12', 'Sale', 'GST-2026-27-1601', 'Ganesh Gadiya', '', '6,584.00', '', '2,66,283.00 Dr'],
            ],
            foot: ['', 'Total', '', '', '', '6,584.00', '0.00', '2,66,283.00 Dr'],
            right: const {5, 6, 7},
          ),
        );
        for (final b in [gst, cash, mixed, quote, rcpt, pur, dc, led]) {
          expect(pages(b), 1);
          expect(hasHindiFont(b), lang == 'hi'); // an English print never carries the Hindi font
        }
        expect(pages(roll), 1);
        expect(hasHindiFont(roll), lang == 'hi');
      });
    });
  }
}
