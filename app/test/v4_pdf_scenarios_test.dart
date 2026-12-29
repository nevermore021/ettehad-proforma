// V4 PDF generation scenario suite (test-only ownership: task-15).
//
// Every scenario below calls the real `InvoicePdfService.build()` (the
// service's generation entry point; this branch has no `generate()` method),
// parses the resulting bytes with Syncfusion and inspects the embedded
// Vazirmatn TrueType programs. Per-scenario assertions cover:
//   * `%PDF-` header, `%%EOF`, Syncfusion parse, A4 MediaBox, embedded fonts;
//   * exact page-count snapshot (see [v4PageSnapshots]);
//   * running document header + `صفحه X از Y` footer + number + revision on
//     every page; repeating table header; one summary block;
//   * scenario-specific content/totals/snapshot/QR/edge assertions.
//
// "Deterministic snapshot" is verified two ways: every scenario pins its
// expected page count and text/total tokens, and the determinism group builds
// two invoices twice and compares the PDF bytes after masking only the two
// volatile trailer fields the pdf package derives from wall clock / secure
// random (`/CreationDate`, `/ID`). Byte-identical output across runs is not
// claimed because those fields intentionally differ.
//
// Calibration mode: run with AZIN_V4_PDF_CALIBRATE=1 to print page counts for
// the `v4PageSnapshots` map without running the full assertions.
import 'dart:convert';
import 'dart:io';

import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/invoice_pdf_service.dart';
import 'package:azin_proforma/core/utils/formatters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart' as pdf_pkg;

import 'v4_pdf_scenario_helpers.dart';

// ---------------------------------------------------------------------------
// Scenario page-count snapshot (calibrated on the fixed fixtures below)
// ---------------------------------------------------------------------------
const Map<String, int> v4PageSnapshots = <String, int>{
  // A. pagination / row counts
  'rows-001': 1,
  'rows-002': 1,
  'rows-010': 2,
  'rows-025': 3,
  'rows-040': 4,
  'rows-080': 7,
  'rows-150': 11,
  'rows-500': 35,
  'rows-empty': 1,
  // B. long content, truncation, newline regressions
  'desc-800-exact': 1,
  'desc-801-clipped': 1,
  'spec-400-exact': 1,
  'spec-401-clipped': 1,
  'note-320-exact': 1,
  'note-321-clipped': 1,
  'max-all-fields': 2,
  'notes-5000-multiline': 2,
  'newline-table-cells': 1,
  'newline-address-collapsed': 1,
  // C. totals / numeric edges
  'tax-zero': 1,
  'tax-100': 1,
  'tax-8-25': 1,
  'discount-amount': 1,
  'discount-percent-10': 1,
  'discount-amount-clamped': 1,
  'shipping-only': 1,
  'all-adjustments': 1,
  'huge-total-max': 1,
  'zero-price-row': 1,
  'negative-item-values': 1,
  'snapshot-inconsistent-totals': 1,
  // D. snapshot metadata, seller/buyer, currency
  'meta-verify-url-full': 1,
  'meta-token-only': 1,
  'meta-self-contained': 1,
  'meta-jalali-numeric': 1,
  'meta-source-uploaded': 1,
  'meta-partial': 1,
  'meta-legacy-empty': 1,
  'seller-meta-overrides': 1,
  'buyer-full-bidi': 1,
  'buyer-missing': 1,
  'brand-empty': 1,
  'currency-IRT': 1,
  'currency-IRR': 1,
  // E. state / revision
  'status-draft': 1,
  'status-issued-locked': 1,
  'status-archived-r2': 1,
  'status-archived-multipage': 3,
  // F. text
  'arabic-indic-digits': 1,
  'quotes-special-chars': 1,
  'zwnj-half-space': 1,
  'bidi-mixed-items': 1,
  // G. item edges
  'item-no-description': 1,
  'item-all-details': 1,
  'item-duplicate-desc': 1,
  // H. QR paths
  'qr-token-without-id': 1,
  'qr-empty-verify-url-falls-back': 1,
};

// ---------------------------------------------------------------------------
// Small deterministic text builders
// ---------------------------------------------------------------------------

String _repeat(String unit, int times) =>
    List<String>.filled(times, unit).join();

String _chars(String ch, int count) => List<String>.filled(count, ch).join();

/// Builds a text of exactly [length] UTF-16 code units: [prefix], word fill,
/// then [tail]. The fill uses spaces so it wraps like real prose; the tail is
/// a sentinel token placed at the end (before the service's clipping point).
String _longText(
  String prefix,
  String tail,
  int length, {
  String unit = 'کالا ',
}) {
  final fill = length - prefix.length - tail.length;
  assert(fill >= 0, 'length $length too small for prefix+tail');
  final whole = fill ~/ unit.length;
  final rest = fill - whole * unit.length;
  final result = '$prefix${_repeat(unit, whole)}${_chars('س', rest)}$tail';
  assert(result.length == length, 'wanted $length got ${result.length}');
  return result;
}

V4Scenario _scenario({
  required String id,
  required String title,
  required String area,
  required Invoice invoice,
  List<String> required = const <String>[],
  List<String> forbidden = const <String>[],
  bool everyPageTableHeader = false,
  bool firstPageTableHeader = true,
  bool summaryOnLastPage = true,
  bool checkNumberEveryPage = true,
  bool checkUniqueCodes = true,
  bool emptyState = false,
  String? qrPayload,
  V4ScenarioCheck? check,
  String notes = '',
}) => V4Scenario(
  id: id,
  title: title,
  area: area,
  invoice: invoice,
  exactPages: v4PageSnapshots[id],
  minPages: 1,
  maxPages: 100,
  requiredPhrases: required,
  forbiddenPhrases: forbidden,
  tableHeaderOnEveryPage: everyPageTableHeader,
  tableHeaderOnFirstPage: firstPageTableHeader,
  summaryOnLastPage: summaryOnLastPage,
  checkNumberOnEveryPage: checkNumberEveryPage,
  checkUniqueRowCodes: checkUniqueCodes,
  expectEmptyState: emptyState,
  expectedQrPayload: qrPayload,
  check: check,
  notes: notes,
);

/// Row integrity for generated standard rows: each row's code and its unique
/// spec marker (`SPEC-<n>`) and size details must live on the same page.
V4ScenarioCheck _rowIntegrityCheck({int? expectedRows}) {
  return (V4Pdf pdf, Invoice invoice) {
    if (expectedRows != null) {
      expect(invoice.items.length, expectedRows);
    }
    final pageTexts = <String>[
      for (var p = 0; p < pdf.pageCount; p++) pdf.tok(p),
    ];
    for (var i = 0; i < invoice.items.length; i++) {
      final n = 1000 + i;
      final code = 'ir-et-$n';
      final pages = <int>[];
      for (var p = 0; p < pageTexts.length; p++) {
        if (pageTexts[p].contains(code)) pages.add(p);
      }
      expect(
        pages,
        hasLength(1),
        reason: 'row ${i + 1} ($code) must appear on exactly one page',
      );
      final pageText = pageTexts[pages.single];
      expect(
        pageText,
        contains('spec-$n'),
        reason: 'row ${i + 1} spec marker must be on the same page as its code',
      );
      expect(
        pageText,
        contains('سایز'),
        reason:
            'row ${i + 1} size details must be on the same page as its code',
      );
      expect(
        pageText,
        contains('تست فشار'),
        reason: 'row ${i + 1} spec text must be on the same page as its code',
      );
    }
  };
}

// ---------------------------------------------------------------------------
// Scenario catalogue
// ---------------------------------------------------------------------------

List<V4Scenario> buildV4Scenarios() {
  final scenarios = <V4Scenario>[];

  // =========================================================================
  // A. Pagination and row counts (line counts 1/2/10/25/40/80/150 + 500 max)
  // =========================================================================
  {
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'شیر توپی برنجی Brass Ball Valve 1/2" — Full Bore',
          size: '1/2 inch',
          spec: 'Brass CW617N • PN25 • 100% tested',
          unit: 'عدد',
          quantity: 2,
          unitPrice: 1250000,
          catalogId: 'ROW-001',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'rows-001',
        title: 'Single-row invoice (1 item)',
        area: 'pagination',
        invoice: inv,
        everyPageTableHeader: true,
        required: <String>[
          'شیر توپی برنجی',
          'Full Bore',
          'Brass CW617N',
          'Total: ${InvoicePdfService.latinAmount(inv.total)} IRT',
          '${formatNumber(inv.total)} تومان',
        ],
        forbidden: <String>['تخفیف', 'هزینه حمل', 'مالیات بر ارزش افزوده'],
      ),
    );
  }
  {
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'اتصال زاویه ۹۰ درجه PP-R — 20×1/2"',
          size: '۲۰×۱/۲ اینچ',
          spec: 'PN25 • متریال PP-R',
          unit: 'عدد',
          quantity: 3,
          unitPrice: 400000,
          catalogId: 'ROW-002-A',
        ),
        v4Item(
          description: 'لوله پنج لایه Newpipe 25×2.3 mm',
          size: '25×2.3 mm',
          spec: 'PEX-AL-PEX • EN 21003',
          unit: 'کلاف',
          quantity: 2,
          unitPrice: 900000,
          catalogId: 'ROW-002-B',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'rows-002',
        title: 'Two-row invoice (2 items)',
        area: 'pagination',
        invoice: inv,
        everyPageTableHeader: true,
        required: <String>[
          'ROW-002-A',
          'ROW-002-B',
          '1,200,000 تومان',
          'Total: ${InvoicePdfService.latinAmount(inv.total)} IRT',
        ],
      ),
    );
  }
  for (final count in <int>[10, 25, 40, 80, 150, 500]) {
    final items = v4StandardItems(count);
    final inv = v4Invoice(items: items, shipping: 350000);
    scenarios.add(
      _scenario(
        id: 'rows-${count.toString().padLeft(3, '0')}',
        title: '$count-row invoice (pagination snapshot)',
        area: 'pagination',
        invoice: inv,
        everyPageTableHeader: true,
        // With 80 rows the table and summary fit on page 6 while the
        // notes/footer flows to page 7; the summary is therefore not on the
        // final page (it still appears exactly once).
        summaryOnLastPage: count != 80,
        required: <String>[
          'Total: ${InvoicePdfService.latinAmount(inv.total)} IRT',
          'هزینه حمل 350,000 تومان',
        ],
        check: _rowIntegrityCheck(expectedRows: count),
      ),
    );
  }
  {
    final inv = v4Invoice(items: const <InvoiceItem>[]);
    scenarios.add(
      _scenario(
        id: 'rows-empty',
        title: 'Zero-item invoice (empty state)',
        area: 'pagination',
        invoice: inv,
        everyPageTableHeader: true,
        emptyState: true,
        required: <String>[
          'هیچ قلمی در این پیش فاکتور ثبت نشده است',
          'جمع اقلام 0 تومان',
          'Total: 0 IRT',
        ],
      ),
    );
  }

  // =========================================================================
  // B. Long content, truncation and newline regressions
  // =========================================================================
  {
    final desc = _longText('شرح کالای آزمایشی ', ' END8', 800);
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(description: desc, unitPrice: 1250000, catalogId: 'DESC-800'),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'desc-800-exact',
        title: 'Description at the 800-char ceiling is kept in full',
        area: 'long-content',
        invoice: inv,
        required: <String>['END8', 'DESC-800', 'شرح کالای آزمایشی'],
        forbidden: <String>['END9'],
        check: (pdf, invoice) {
          expect(invoice.items.single.description.length, 800);
          final page = _pageWith(pdf, 'desc-800');
          expect(pdf.tok(page), contains('end8'));
        },
      ),
    );
  }
  {
    final desc = _longText('شرح کالای آزمایشی ', ' END9', 801);
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(description: desc, unitPrice: 1250000, catalogId: 'DESC-801'),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'desc-801-clipped',
        title:
            'Description above 800 chars is clipped with the sentinel dropped',
        area: 'long-content',
        invoice: inv,
        required: <String>['DESC-801', 'شرح کالای آزمایشی'],
        forbidden: <String>['END9'],
        check: (pdf, invoice) {
          expect(invoice.items.single.description.length, 801);
          final page = _pageWith(pdf, 'desc-801');
          expect(pdf.tok(page), contains('end'));
        },
      ),
    );
  }
  {
    final spec = _longText('مشخصات فنی: ', ' SPE4', 400, unit: 'استاندارد ');
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'شیر توپی برنجی Brass Ball Valve 1/2"',
          spec: spec,
          unitPrice: 1200000,
          catalogId: 'SPEC-400',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'spec-400-exact',
        title: 'Spec at the 400-char ceiling is kept in full',
        area: 'long-content',
        invoice: inv,
        required: <String>['SPE4', 'SPEC-400', 'شیر توپی برنجی'],
        forbidden: <String>['SPE5'],
        check: (pdf, invoice) {
          expect(invoice.items.single.spec.length, 400);
          expect(pdf.tok(_pageWith(pdf, 'spec-400')), contains('spe4'));
        },
      ),
    );
  }
  {
    final spec = _longText('مشخصات فنی: ', ' SPEC5', 401, unit: 'استاندارد ');
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'شیر توپی برنجی Brass Ball Valve 1/2"',
          spec: spec,
          unitPrice: 1200000,
          catalogId: 'SPEC-401',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'spec-401-clipped',
        title: 'Spec above 400 chars is clipped with the sentinel dropped',
        area: 'long-content',
        invoice: inv,
        required: <String>['SPEC-401', 'مشخصات فنی'],
        forbidden: <String>['SPEC5'],
        check: (pdf, invoice) {
          expect(invoice.items.single.spec.length, 401);
          expect(pdf.tok(_pageWith(pdf, 'spec-401')), contains('spec'));
        },
      ),
    );
  }
  {
    final note = _longText(
      'یادداشت کنترل کیفیت: ',
      ' NOTE3',
      320,
      unit: 'بررسی ',
    );
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله پلی‌پروپیلن PPR PN20 — 25mm',
          note: note,
          unitPrice: 980000,
          catalogId: 'NOTE-320',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'note-320-exact',
        title: 'Item note at the 320-char ceiling is kept in full',
        area: 'long-content',
        invoice: inv,
        required: <String>['NOTE3', 'NOTE-320', 'یادداشت کنترل کیفیت'],
        forbidden: <String>['NOTE4'],
        check: (pdf, invoice) {
          expect(invoice.items.single.note.length, 320);
          expect(pdf.tok(_pageWith(pdf, 'note-320')), contains('note3'));
        },
      ),
    );
  }
  {
    final note = _longText(
      'یادداشت کنترل کیفیت: ',
      'NOTE4',
      321,
      unit: 'بررسی ',
    );
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله پلی‌پروپیلن PPR PN20 — 25mm',
          note: note,
          unitPrice: 980000,
          catalogId: 'NOTE-321',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'note-321-clipped',
        title: 'Item note above 320 chars is clipped with the sentinel dropped',
        area: 'long-content',
        invoice: inv,
        summaryOnLastPage: false,
        required: <String>['NOTE-321', 'یادداشت کنترل کیفیت'],
        forbidden: <String>['NOTE4'],
        check: (pdf, invoice) {
          expect(invoice.items.single.note.length, 321);
          expect(pdf.tok(_pageWith(pdf, 'note-321')), contains('note'));
        },
      ),
    );
  }
  {
    final desc = _longText('شرح کالای آزمایشی ', ' MAXDESC', 800);
    final spec = _longText('مشخصات فنی: ', ' MAXSPEC', 400, unit: 'استاندارد ');
    final note = _longText(
      'یادداشت کنترل کیفیت: ',
      ' MAXNOTE',
      320,
      unit: 'بررسی ',
    );
    final productCode = _longText('PC-', ' MAXPC', 120, unit: '1234 ');
    final catalogId = _longText('CAT-', ' MAXCAT', 120, unit: '5678 ');
    final size = _longText('سایز ', ' MAXSIZE', 234, unit: '۲۵ میلی‌متر ');
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: desc,
          productCode: productCode,
          size: size,
          spec: spec,
          unit: 'شاخه',
          quantity: 2,
          unitPrice: 1850000,
          catalogId: catalogId,
          note: note,
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'max-all-fields',
        title: 'All item cells at their ceilings in a single intact row',
        area: 'long-content',
        invoice: inv,
        summaryOnLastPage: false,
        checkUniqueCodes: false,
        required: <String>[
          'MAXDESC',
          'MAXSPEC',
          'MAXNOTE',
          'MAXPC',
          'MAXCAT',
          'MAXSIZE',
          'Total: 3,700,000 IRT',
        ],
        forbidden: <String>['END8', 'SPE4', 'NOTE3'],
        check: (pdf, invoice) {
          final item = invoice.items.single;
          expect(item.description.length, 800);
          expect(item.spec.length, 400);
          expect(item.note.length, 320);
          // The whole row lives on one page: every sentinel is on the page
          // where the (long) catalog id starts.
          final tokens = pdf.allTokens;
          final pageIndex = <int>[];
          for (var p = 0; p < pdf.pageCount; p++) {
            if (pdf.tok(p).contains('maxcat')) pageIndex.add(p);
          }
          expect(pageIndex, hasLength(1), reason: 'row must not split');
          final rowText = pdf.tok(pageIndex.single);
          for (final tail in <String>[
            'maxdesc',
            'maxspec',
            'maxnote',
            'maxpc',
            'maxcat',
            'maxsize',
          ]) {
            expect(rowText, contains(tail), reason: '$tail must be in the row');
            expect(tokens.where((t) => t.contains(tail)), isNotEmpty);
          }
        },
      ),
    );
  }
  {
    const paragraph =
        'شرط قرارداد: تحویل کالا مطابق برنامه زمانی توافقی و پس از تأیید سفارش انجام می‌شود.';
    final body = List<String>.generate(
      55,
      (i) => '${i + 1}) $paragraph',
    ).join('\n');
    final notes = '$body\nپایان توضیحات قرارداد';
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله پلی‌پروپیلن PPR PN20 — 25mm',
          quantity: 4,
          unitPrice: 1850000,
          catalogId: 'NOTES-1',
        ),
      ],
      notes: notes,
    );
    scenarios.add(
      _scenario(
        id: 'notes-5000-multiline',
        title: 'Near-maximum multi-paragraph invoice notes span pages',
        area: 'long-content',
        invoice: inv,
        everyPageTableHeader: false,
        summaryOnLastPage: false,
        required: <String>['شرط قرارداد', 'پایان توضیحات قرارداد'],
        forbidden: <String>[
          'اطلاعات لیست قیمت در snapshot این سند ثبت نشده است',
        ],
        check: (pdf, invoice) {
          expect(invoice.notes.length, lessThanOrEqualTo(5000));
          expect(invoice.notes.length, greaterThan(4000));
          expect(pdf.pageCount, greaterThanOrEqualTo(2));
          expect('شرط قرارداد'.allMatches(pdf.tokAll).length, 55);
          final last = pdf.tok(pdf.pageCount - 1);
          expect(last, contains('پایان توضیحات قرارداد'));
          expect(last, contains('مبنای قیمت'));
          // The summary precedes the notes, so it is not on the final page.
          expect(last, isNot(contains('مبلغ قابل پرداخت')));
        },
      ),
    );
  }
  {
    final desc =
        '${List<String>.generate(30, (i) => 'خط شرح ${i + 1}').join('\n')}\nپایان شرح جدول';
    final spec =
        '${List<String>.generate(12, (i) => 'خط مشخصات ${i + 1}').join('\n')}\nپایان مشخصات';
    final note = '${List<String>.filled(150, 'a').join('\n')}\nپایان یادداشت';
    final unit = List<String>.filled(8, 'واحد').join('\n');
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: desc,
          size: '۲۵ میلی‌متر',
          spec: spec,
          unit: unit,
          quantity: 3,
          unitPrice: 1000000,
          catalogId: 'NL-ROW-1',
          note: note,
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'newline-table-cells',
        title: 'Newlines in description/spec/unit/note are flattened (150-line note regression)',
        area: 'long-content',
        invoice: inv,
        required: <String>[
          'پایان شرح جدول',
          'پایان مشخصات',
          'پایان یادداشت',
          'NL-ROW-1',
        ],
        forbidden: <String>['بایگانی شده'],
        check: (pdf, invoice) {
          expect(invoice.items.single.note.split('\n').length, 151);
          expect(pdf.pageCount, lessThan(InvoicePdfService.maxPages));
          // 150 standalone 'a' note tokens prove the whole multi-line note was
          // rendered after flattening (pre-fix this input threw PdfTooBigPageException).
          expect(pdf.allTokens.where((t) => t == 'a').length, 150);
          final page = _pageWith(pdf, 'nl-row-1');
          expect(pdf.tok(page), contains('پایان یادداشت'));
          expect(pdf.tok(page), contains('پایان شرح جدول'));
          expect(pdf.tok(page), contains('پایان مشخصات'));
        },
      ),
    );
  }
  {
    final address =
        '${List<String>.generate(290, (i) => 'نشانی').join('\n')}\nADDRTAIL';
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله پلی‌پروپیلن PPR PN20 — 25mm',
          quantity: 2,
          unitPrice: 1850000,
          catalogId: 'ADDR-1',
        ),
      ],
      customer: CustomerInfo(
        name: 'شرکت بازرگانی آزمایشی',
        phone: '09121234567',
        address: address,
      ),
    );
    scenarios.add(
      _scenario(
        id: 'newline-address-collapsed',
        title: 'Long multi-line buyer address is flattened and display-bounded (300-line regression)',
        area: 'long-content',
        invoice: inv,
        required: <String>['خریدار', 'نشانی', 'شرکت بازرگانی آزمایشی'],
        forbidden: <String>['ADDRTAIL'],
        check: (pdf, invoice) {
          expect(invoice.customer.address.length, lessThanOrEqualTo(2000));
          expect(invoice.customer.address.split('\n').length, 291);
          expect(
            InvoicePdfService.maxCustomerAddressChars,
            400,
            reason: 'documented PDF display limit; data is unchanged',
          );
          // The address value starts with the repeated word and is flattened.
          expect(pdf.tokAll, contains('نشانی نشانی'));
          // The tail beyond the display limit must not be rendered.
          expect(pdf.rawAll.contains('ADDRTAIL'), isFalse);
        },
      ),
    );
  }

  // =========================================================================
  // C. Tax, discounts, shipping and numeric edge cases
  // =========================================================================
  {
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          quantity: 2,
          unitPrice: 500000,
          catalogId: 'TAX-0',
        ),
      ],
      taxPercent: 0,
    );
    scenarios.add(
      _scenario(
        id: 'tax-zero',
        title: '0% tax: no tax row and no tax amount',
        area: 'totals',
        invoice: inv,
        required: <String>['جمع اقلام 1,000,000 تومان', 'Total: 1,000,000 IRT'],
        forbidden: <String>['مالیات بر ارزش افزوده', 'تخفیف', 'هزینه حمل'],
      ),
    );
  }
  {
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'شیر توپی برنجی',
          unitPrice: 1000000,
          catalogId: 'TAX-100',
        ),
      ],
      taxPercent: 100,
    );
    scenarios.add(
      _scenario(
        id: 'tax-100',
        title: '100% tax: full taxable amount added',
        area: 'totals',
        invoice: inv,
        required: <String>[
          'مالیات بر ارزش افزوده (100%)',
          'Total: 2,000,000 IRT',
          '2,000,000 تومان',
        ],
      ),
    );
  }
  {
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 1000000,
          catalogId: 'TAX-825',
        ),
      ],
      taxPercent: 8.25,
    );
    scenarios.add(
      _scenario(
        id: 'tax-8-25',
        title: 'Two-decimal tax (8.25%) label matches the computed amount',
        area: 'totals',
        invoice: inv,
        required: <String>[
          'مالیات بر ارزش افزوده (8.25%)',
          '82,500 تومان',
          'Total: 1,082,500 IRT',
        ],
        forbidden: <String>['8.3%'],
        check: (pdf, invoice) {
          expect(invoice.taxPercent, 8.25);
          expect(invoice.taxAmount, 82500);
          expect(InvoicePdfService.taxPercentLabel(8.25), '۸.۲۵٪');
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          quantity: 3,
          unitPrice: 1000000,
          catalogId: 'DISC-A',
        ),
      ],
      discountValue: 500000,
    );
    scenarios.add(
      _scenario(
        id: 'discount-amount',
        title: 'Amount discount is shown and subtracted',
        area: 'totals',
        invoice: inv,
        required: <String>[
          'تخفیف',
          '500,000 تومان',
          '2,500,000 تومان',
          'Total: 2,500,000 IRT',
        ],
      ),
    );
  }
  {
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          quantity: 4,
          unitPrice: 1000000,
          catalogId: 'DISC-P',
        ),
      ],
      discountValue: 10,
      discountType: 'percent',
    );
    scenarios.add(
      _scenario(
        id: 'discount-percent-10',
        title: '10% discount shows the percent label and rounded amount',
        area: 'totals',
        invoice: inv,
        required: <String>[
          'تخفیف (10%)',
          '400,000 تومان',
          '3,600,000 تومان',
          'Total: 3,600,000 IRT',
        ],
      ),
    );
  }
  {
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 1000000,
          catalogId: 'DISC-CLAMP',
        ),
      ],
      discountValue: 5000000,
    );
    scenarios.add(
      _scenario(
        id: 'discount-amount-clamped',
        title: 'Amount discount larger than subtotal is clamped to subtotal',
        area: 'totals',
        invoice: inv,
        required: <String>['تخفیف', '1,000,000 تومان', 'Total: 0 IRT'],
        forbidden: <String>['5,000,000', 'تخفیف ('],
        check: (pdf, invoice) {
          expect(invoice.discountAmount, 1000000);
          expect(invoice.total, 0);
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          quantity: 2,
          unitPrice: 500000,
          catalogId: 'SHIP-1',
        ),
      ],
      shipping: 350000,
    );
    scenarios.add(
      _scenario(
        id: 'shipping-only',
        title: 'Shipping-only adjustment is displayed and added',
        area: 'totals',
        invoice: inv,
        required: <String>['هزینه حمل 350,000 تومان', 'Total: 1,350,000 IRT'],
        forbidden: <String>['تخفیف', 'مالیات بر ارزش افزوده'],
      ),
    );
  }
  {
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          quantity: 10,
          unitPrice: 1000000,
          catalogId: 'ADJ-1',
        ),
        v4Item(
          description: 'شیر توپی برنجی',
          quantity: 2,
          unitPrice: 500000,
          catalogId: 'ADJ-2',
        ),
        v4Item(
          description: 'اتصال زاویه PP-R',
          quantity: 5,
          unitPrice: 200000,
          catalogId: 'ADJ-3',
        ),
      ],
      discountValue: 5,
      discountType: 'percent',
      shipping: 300000,
      taxPercent: 9,
    );
    scenarios.add(
      _scenario(
        id: 'all-adjustments',
        title: 'Percent discount + shipping + 9% tax in one summary',
        area: 'totals',
        invoice: inv,
        required: <String>[
          'جمع اقلام 12,000,000 تومان',
          'تخفیف (5%)',
          'هزینه حمل 300,000 تومان',
          'مالیات بر ارزش افزوده (9%)',
          '1,053,000 تومان',
          '12,753,000 تومان',
          'Total: 12,753,000 IRT',
        ],
        check: (pdf, invoice) {
          expect(invoice.subtotal, 12000000);
          expect(invoice.discountAmount, 600000);
          expect(invoice.taxAmount, 1053000);
          expect(invoice.total, 12753000);
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'کالای با بیشترین مبلغ مجاز',
          unitPrice: 9000000000000000,
          catalogId: 'HUGE-MAX',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'huge-total-max',
        title: 'Huge Toman value at the backend MAX_TOTAL (9e15)',
        area: 'totals',
        invoice: inv,
        required: <String>[
          '9,000,000,000,000,000 تومان',
          'Total: 9,000,000,000,000,000 IRT',
        ],
        check: (pdf, invoice) {
          expect(invoice.total, 9000000000000000);
          expect(pdf.rawAll, contains('۹٬۰۰۰٬۰۰۰٬۰۰۰٬۰۰۰٬۰۰۰'));
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'کالای بدون قیمت (استعلامی)',
          quantity: 3,
          unitPrice: 0,
          catalogId: 'ZERO-PRICE',
          note: 'نیازمند استعلام',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'zero-price-row',
        title: 'Zero-price enquiry row with zero totals',
        area: 'totals',
        invoice: inv,
        required: <String>[
          'ZERO-PRICE',
          'کالای بدون قیمت',
          'جمع اقلام 0 تومان',
          'Total: 0 IRT',
        ],
      ),
    );
  }
  {
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'کالای برگشتی با مقادیر منفی',
          quantity: -2,
          unitPrice: 500000,
          catalogId: 'NEG-1',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'negative-item-values',
        title: 'Negative quantity/price: row renders the signed value; totals clamp to zero',
        area: 'totals',
        invoice: inv,
        required: <String>[
          'NEG-1',
          '-1,000,000',
          'جمع اقلام 0 تومان',
          'Total: 0 IRT',
        ],
        check: (pdf, invoice) {
          expect(invoice.items.single.total, -1000000);
          expect(invoice.subtotal, 0);
          expect(pdf.tokAll, contains('-1,000,000'));
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          quantity: 2,
          unitPrice: 1000000,
          catalogId: 'SNAP-TOT',
        ),
      ],
      discountValue: 111111,
      discountType: 'amount',
      taxPercent: 2.5,
      subtotalOverride: 9999999,
      discountAmountOverride: 111111,
      taxAmountOverride: 222222,
      totalOverride: 7777777,
    );
    scenarios.add(
      _scenario(
        id: 'snapshot-inconsistent-totals',
        title: 'Inconsistent stored totals are printed verbatim (snapshot-only, never recalculated)',
        area: 'totals',
        invoice: inv,
        required: <String>[
          '9,999,999 تومان',
          '111,111 تومان',
          '222,222 تومان',
          '7,777,777 تومان',
          'Total: 7,777,777 IRT',
        ],
        check: (pdf, invoice) {
          // Totals are deliberately inconsistent with 2 x 1,000,000 items; the
          // PDF must use the snapshot, not InvoiceTotals.calculate.
          final recalculated = InvoiceTotals.calculate(
            items: invoice.items,
            discountValue: invoice.discountValue,
            discountType: invoice.discountType,
            taxPercent: invoice.taxPercent,
            shipping: invoice.shipping,
          );
          expect(recalculated.total, isNot(invoice.total));
          expect(pdf.tokAll, contains('7,777,777 تومان'));
        },
      ),
    );
  }

  // =========================================================================
  // D. Snapshot metadata, seller/buyer fields and currency
  // =========================================================================
  {
    const hash =
        'a1b2c3d4e5f6a7b8c9d0e1f2a3b4c5d6e7f8a9b0c1d2e3f4a5b6c7d8e9f0a1b2';
    final inv = v4Invoice(
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 1500000,
          catalogId: 'META-FULL',
        ),
      ],
      meta: v4Meta(
        verifyUrl: v4VerifyUrl(12),
        extra: <String, dynamic>{'source_sha256': hash},
      ),
    );
    scenarios.add(
      _scenario(
        id: 'meta-verify-url-full',
        title: 'Full price-list snapshot + source hash + verify URL',
        area: 'metadata',
        invoice: inv,
        qrPayload: v4VerifyUrl(12),
        required: <String>[
          'شماره لیست قیمت PL1405-08',
          'تاریخ لیست 1405/09/18',
          'نسخه لیست قیمت 1405.09.18',
          'منبع قیمت پایگاه داده (db)',
          'فروشنده آذین نیو پایپ ایران',
          'مبنای قیمت',
        ],
        forbidden: <String>['لیست همراه اپ', 'بارگذاری شده'],
        check: (pdf, invoice) {
          expectV4Tokens(pdf, <String>[
            'شناسه منبع قیمت',
            'SHA-256',
            hash,
            'شماره لیست',
            'PL1405-08',
            '1405/09/18',
            '1405.09.18',
          ]);
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 18,
      number: 'AZ-20261224-0018',
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 1500000,
          catalogId: 'META-TOKEN',
        ),
      ],
      meta: v4Meta(invoiceId: 18, verifyUrl: null),
    );
    scenarios.add(
      _scenario(
        id: 'meta-token-only',
        title:
            'verify_token only rebuilds the public verification endpoint URL',
        area: 'metadata',
        invoice: inv,
        qrPayload: '${InvoicePdfService.verifyEndpoint}/18?token=$v4Token',
        required: <String>['لوله PPR PN20', 'Total: 1,500,000 IRT'],
        forbidden: <String>[v4Token],
        check: (pdf, invoice) {
          expect(pdf.rawAll.contains(v4Token), isFalse);
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 19,
      number: 'AZ-20261224-0019',
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 1500000,
          catalogId: 'META-SELF',
        ),
      ],
      meta: v4Meta(invoiceId: 19, includeVerify: false),
    );
    scenarios.add(
      _scenario(
        id: 'meta-self-contained',
        title: 'No verify fields: deterministic self-contained QR payload',
        area: 'metadata',
        invoice: inv,
        qrPayload: 'AZIN|AZ-20261224-0019|R1|1500000|2026-12-24',
        required: <String>['شماره لیست قیمت PL1405-08', 'Total: 1,500,000 IRT'],
        forbidden: <String>['AZIN|AZ-20261224-0019'],
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 22,
      number: 'AZ-20261224-0022',
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 1500000,
          catalogId: 'META-NUM',
        ),
      ],
      meta: <String, dynamic>{
        'price_list_no': 140508,
        'price_list_date': '۱۴۰۵/۰۹/۱۸',
        'price_list_version': 42,
        'active_source': 'db',
        'seller_name': v4Seller,
        'verify_url': v4VerifyUrl(22),
      },
    );
    scenarios.add(
      _scenario(
        id: 'meta-jalali-numeric',
        title: 'Numeric and pre-Jalali snapshot meta is digit-normalized',
        area: 'metadata',
        invoice: inv,
        qrPayload: v4VerifyUrl(22),
        required: <String>[
          'شماره لیست قیمت 140508',
          'تاریخ لیست 1405/09/18',
          'نسخه لیست قیمت 42',
          'منبع قیمت پایگاه داده (db)',
        ],
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 23,
      number: 'AZ-20261224-0023',
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 1500000,
          catalogId: 'META-UP',
        ),
      ],
      meta: v4Meta(
        invoiceId: 23,
        activeSource: 'uploaded',
        verifyUrl: v4VerifyUrl(23),
      ),
    );
    scenarios.add(
      _scenario(
        id: 'meta-source-uploaded',
        title: 'active_source=uploaded maps to the uploaded label',
        area: 'metadata',
        invoice: inv,
        qrPayload: v4VerifyUrl(23),
        required: <String>[
          'منبع قیمت بارگذاری شده (uploaded)',
          'منبع: بارگذاری شده (uploaded)',
        ],
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 24,
      number: 'AZ-20261224-0024',
      priceListVersion: '',
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 1500000,
          catalogId: 'META-PARTIAL',
        ),
      ],
      meta: const <String, dynamic>{
        'active_source': 'bundled',
        'seller_name': v4Seller,
      },
    );
    scenarios.add(
      _scenario(
        id: 'meta-partial',
        title: 'Partial snapshot (active_source + seller only) shows em-dashes, not live data',
        area: 'metadata',
        invoice: inv,
        qrPayload: 'AZIN|AZ-20261224-0024|R1|1500000|2026-12-24',
        required: <String>[
          'شماره لیست قیمت —',
          'تاریخ لیست —',
          'نسخه لیست قیمت —',
          'منبع قیمت لیست همراه اپ (bundled)',
          'منبع: لیست همراه اپ (bundled)',
        ],
        forbidden: <String>[
          'اطلاعات snapshot لیست قیمت در این سند ثبت نشده است',
          'اطلاعات لیست قیمت در snapshot این سند ثبت نشده است',
        ],
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 17,
      number: 'AZ-20250101-0017',
      brandName: '',
      priceListVersion: '',
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 1500000,
          catalogId: 'META-LEGACY',
        ),
      ],
      meta: const <String, dynamic>{},
    );
    scenarios.add(
      _scenario(
        id: 'meta-legacy-empty',
        title: 'Legacy invoice with no snapshot shows honest notices and never live data',
        area: 'metadata',
        invoice: inv,
        qrPayload: 'AZIN|AZ-20250101-0017|R1|1500000|2026-12-24',
        required: <String>[
          'اطلاعات snapshot لیست قیمت در این سند ثبت نشده است',
          'از کاتالوگ زنده استفاده نمی شود',
          'اطلاعات لیست قیمت در snapshot این سند ثبت نشده است',
          'Total: 1,500,000 IRT',
        ],
        forbidden: <String>['pl1405', '1405/09/18', 'برند کالا'],
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 30,
      number: 'AZ-20261224-0030',
      priceListVersion: '',
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 1500000,
          catalogId: 'SELLER-META',
        ),
      ],
      meta: const <String, dynamic>{
        'seller_name': 'فروشنده آزمایشی',
        'active_source': 'bundled',
      },
    );
    scenarios.add(
      _scenario(
        id: 'seller-meta-overrides',
        title: 'Snapshot seller overrides the service fallback everywhere',
        area: 'metadata',
        invoice: inv,
        required: <String>[
          'فروشنده آزمایشی',
          'فروشنده: فروشنده آزمایشی',
          'منبع قیمت لیست همراه اپ (bundled)',
        ],
        forbidden: <String>['آذین نیو پایپ ایران'],
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 16,
      number: 'AZ-20261224-0016',
      customer: const CustomerInfo(
        name: 'شرکت صنایع فولاد آریا — Aria Steel Industries (PJSC)',
        phone: '+98 912 345 6789',
        address:
            'اصفهان، شهرک صنعتی اشترجان — Isfahan Industrial Zone, Plot 14',
      ),
      items: <InvoiceItem>[
        v4Item(
          description:
              'شیر توپی برنجی Brass Ball Valve 1/2" – Full Bore (AISI 304)',
          size: '1/2"',
          spec: 'Max 16 bar • 100% tested — تست فشار',
          unit: 'قطعه',
          quantity: 5,
          unitPrice: 1250000,
          catalogId: 'BV-050-AISI304',
        ),
        v4Item(
          description: 'لوله ۵ لایه Newpipe 25×2.3 mm — 100m coil',
          size: '25×2.3 mm',
          spec: 'PEX-AL-PEX • EN 21003 • ۱۰۰ متر',
          unit: 'کلاف',
          quantity: 2,
          unitPrice: 8950000,
          catalogId: 'NP-PEX-2523',
          brandName: 'نیوپایپ',
        ),
      ],
      meta: v4Meta(invoiceId: 16, verifyUrl: v4VerifyUrl(16)),
    );
    scenarios.add(
      _scenario(
        id: 'buyer-full-bidi',
        title: 'Full buyer card with mixed RTL/LTR name, phone and address',
        area: 'metadata',
        invoice: inv,
        qrPayload: v4VerifyUrl(16),
        check: (pdf, invoice) {
          expectV4Tokens(pdf, <String>[
            'شرکت',
            'صنایع',
            'فولاد',
            'آریا',
            'Aria',
            'Steel',
            'Industries',
            '+98',
            '912',
            '345',
            '6789',
            'اصفهان',
            'شهرک',
            'صنعتی',
            'اشترجان',
            'Isfahan',
            'Industrial',
            'Zone',
            'Plot',
            '14',
          ]);
          expectV4Tokens(pdf, <String>[
            'Brass',
            'Ball',
            'Valve',
            'Full',
            'Bore',
            'AISI',
            '304',
            'BV-050-AISI304',
            'PEX-AL-PEX',
            'NP-PEX-2523',
            'Newpipe',
            'کلاف',
          ]);
          expect(RegExp(r'[A-Za-z]').hasMatch(pdf.rawAll), isTrue);
          expect(RegExp(r'[۰-۹]').hasMatch(pdf.rawAll), isTrue);
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 25,
      number: 'AZ-20261224-0025',
      customer: const CustomerInfo(),
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 850000,
          catalogId: 'BUYER-MISSING',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'buyer-missing',
        title: 'Empty buyer name/phone/address render labelled em-dashes',
        area: 'metadata',
        invoice: inv,
        required: <String>['خریدار', 'تلفن', 'نشانی', 'Total: 850,000 IRT'],
        check: (pdf, invoice) {
          expect('—'.allMatches(pdf.tokAll).length, greaterThanOrEqualTo(3));
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 26,
      number: 'AZ-20261224-0026',
      brandName: '',
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 850000,
          catalogId: 'BRAND-EMPTY',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'brand-empty',
        title: 'Empty brand: header falls back to the generic title and hides the brand row',
        area: 'metadata',
        invoice: inv,
        required: <String>['پیش فاکتور فروش', 'Total: 850,000 IRT'],
        forbidden: <String>['برند کالا', 'پیش فاکتور فروش •'],
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 27,
      number: 'AZ-20261224-0027',
      currency: 'IRT',
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 1500000,
          catalogId: 'CUR-IRT',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'currency-IRT',
        title: 'Explicit IRT snapshot prints Toman / IRT labels only',
        area: 'metadata',
        invoice: inv,
        required: <String>[
          'قیمت ها به تومان است',
          'مبلغ (تومان)',
          '1,500,000 تومان',
          'Total: 1,500,000 IRT',
        ],
        forbidden: <String>['ریال', 'IRR'],
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 28,
      number: 'AZ-20261224-0028',
      currency: 'IRR',
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 1500000,
          catalogId: 'CUR-IRR',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'currency-IRR',
        title: 'IRR snapshot prints Rial / IRR labels without converting the amount',
        area: 'metadata',
        invoice: inv,
        required: <String>[
          'قیمت ها به ریال است',
          'مبلغ (ریال)',
          '1,500,000 ریال',
          'Total: 1,500,000 IRR',
        ],
        forbidden: <String>['تومان', 'IRT'],
        check: (pdf, invoice) {
          // No conversion: the integer snapshot amount is printed unchanged,
          // only the unit word/code changes.
          expect(invoice.currency, 'IRR');
          expect(invoice.total, 1500000);
        },
      ),
    );
  }

  // =========================================================================
  // E. Invoice state: draft, issued/locked, archived, revisions
  // =========================================================================
  {
    final inv = v4Invoice(
      id: 99,
      number: '',
      status: 'draft',
      omitDates: true,
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 1500000,
          catalogId: 'DRAFT-1',
        ),
      ],
      meta: const <String, dynamic>{},
    );
    scenarios.add(
      _scenario(
        id: 'status-draft',
        title: 'Unnumbered draft with no dates renders safe placeholders',
        area: 'state',
        invoice: inv,
        qrPayload: 'AZIN|DRAFT-99|R1|1500000|',
        required: <String>[
          'پیش نویس',
          'وضعیت پیش نویس',
          'تاریخ صدور —',
          'اعتبار تا —',
          'Total: 1,500,000 IRT',
        ],
        forbidden: <String>['صادرشده', 'بایگانی شده'],
        check: (pdf, invoice) {
          expect(InvoicePdfService.snapshotNumber(invoice), 'پیش‌نویس');
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 31,
      number: 'AZ-20261224-0031',
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 1500000,
          catalogId: 'LOCKED-1',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'status-issued-locked',
        title: 'Issued + locked snapshot renders the issued status and no archive marker',
        area: 'state',
        invoice: inv,
        qrPayload: v4VerifyUrl(31),
        required: <String>['وضعیت صادرشده', 'Total: 1,500,000 IRT'],
        forbidden: <String>['بایگانی شده', 'پیش نویس'],
        check: (pdf, invoice) {
          expect(invoice.isLocked, isTrue);
          expect(invoice.isCurrent, isTrue);
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 14,
      number: 'AZ-20261224-0012-R2',
      revision: 2,
      isCurrent: false,
      rootInvoiceId: 12,
      supersedesId: 12,
      items: v4NormalItems().sublist(0, 2),
      notes: 'این نسخه جایگزین نسخه قبلی شده است.',
      meta: v4Meta(invoiceId: 14, includeVerify: false),
    );
    scenarios.add(
      _scenario(
        id: 'status-archived-r2',
        title: 'Archived revision 2 is badged, watermarked and labelled in header/status/footer',
        area: 'state',
        invoice: inv,
        qrPayload: 'AZIN|AZ-20261224-0012-R2|R2|29600000|2026-12-24',
        required: <String>[
          'نسخه بایگانی شده',
          'وضعیت بایگانی شده',
          'نسخه 2',
          'AZ-20261224-0012-R2',
          'این نسخه جایگزین نسخه قبلی شده است',
        ],
        forbidden: <String>['وضعیت صادرشده'],
        check: (pdf, invoice) {
          expect(invoice.isCurrent, isFalse);
          expect(invoice.revision, 2);
          expect(
            'بایگانی شده'.allMatches(pdf.tokAll).length,
            greaterThanOrEqualTo(3),
            reason: 'archive state must be unmistakable, not colour-only',
          );
          expect(pdf.rawAll.contains(v4Token), isFalse);
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 32,
      number: 'AZ-20261224-0032-R3',
      revision: 3,
      isCurrent: false,
      rootInvoiceId: 32,
      supersedesId: 31,
      items: v4StandardItems(30),
      meta: v4Meta(invoiceId: 32, includeVerify: false),
    );
    scenarios.add(
      _scenario(
        id: 'status-archived-multipage',
        title: 'Archived revision 3 across multiple pages keeps the archive marker on every page',
        area: 'state',
        invoice: inv,
        qrPayload: 'AZIN|AZ-20261224-0032-R3|R3|${inv.total}|2026-12-24',
        required: <String>['نسخه بایگانی شده', 'نسخه 3'],
        forbidden: <String>['وضعیت صادرشده'],
        check: (pdf, invoice) {
          expect(pdf.pageCount, greaterThanOrEqualTo(2));
          for (var p = 0; p < pdf.pageCount; p++) {
            expect(
              'بایگانی شده'.allMatches(pdf.tok(p)).length,
              greaterThanOrEqualTo(2),
              reason: 'page ${p + 1}: archive badge + footer marker',
            );
          }
          expect(
            'بایگانی شده'.allMatches(pdf.tok(0)).length,
            greaterThanOrEqualTo(3),
            reason: 'page 1 also shows the archived status row',
          );
          // No verify fields on archived revisions: self-contained payload.
          expect(
            InvoicePdfService.verificationPayload(invoice),
            startsWith('AZIN|'),
          );
        },
      ),
    );
  }

  // =========================================================================
  // F. Text: Arabic digits, quotes/specials, ZWNJ, RTL mixed content
  // =========================================================================
  {
    final inv = v4Invoice(
      id: 33,
      number: 'AZ-20261224-0033',
      customer: const CustomerInfo(
        name: 'شركة صناعات النور',
        phone: '٠٩١٢٣٤٥٦٧٨٩',
        address: 'بغداد — Baghdad',
      ),
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله ٢٥ مم — 25 mm',
          size: '٢٥ مم',
          unit: 'شاخه',
          quantity: 3,
          unitPrice: 750000,
          catalogId: 'AR-25-01',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'arabic-indic-digits',
        title: 'Arabic-Indic digits in phone, sizes and descriptions normalize to ASCII',
        area: 'text',
        invoice: inv,
        required: <String>[
          'صناعات',
          'النور',
          '09123456789',
          'بغداد',
          'Baghdad',
          '25',
          'Total: 2,250,000 IRT',
        ],
        check: (pdf, invoice) {
          expect(RegExp(r'[٠-٩]').hasMatch(pdf.rawAll), isTrue);
          expect(RegExp(r'[0-9]').hasMatch(pdf.rawAll), isTrue);
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 34,
      number: 'AZ-20261224-0034',
      items: <InvoiceItem>[
        v4Item(
          description:
              'شیر توپی 1/2" — 100% تست‌شده (AISI 304) & فشار × ۲۵ بار < 40°C',
          spec: 'PN25 • CW617N & <بدون نشتی> — 100% tested',
          unit: 'عدد',
          quantity: 4,
          unitPrice: 250000,
          catalogId: 'QUOTE-1',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'quotes-special-chars',
        title: 'Quotes, ampersand, angle brackets, percent, ×, ° and parentheses survive',
        area: 'text',
        invoice: inv,
        required: <String>['QUOTE-1', 'Total: 1,000,000 IRT'],
        check: (pdf, invoice) {
          expectV4Tokens(pdf, <String>[
            'شیر',
            'توپی',
            '100%',
            'تست شده',
            'AISI',
            '304',
            'فشار',
            'PN25',
            'CW617N',
            'بدون',
          ]);
          // Unicode bidi + Syncfusion extraction can present the temperature
          // unit and the angle-bracketed word with reordered glyphs/tokens.
          // Assert the content pieces are present without claiming one
          // particular extraction order.
          expect(pdf.tokAll, contains('40'));
          expect(pdf.tokAll, contains('°'));
          expect(pdf.tokAll, contains('نشتی'));
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 35,
      number: 'AZ-20261224-0035',
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله‌کشی پیش‌فاکتور می‌شود؛ کنترل کیفیت انجام می‌شود.',
          spec: 'تأیید‌شده — آماده‌سازی',
          unit: 'شاخه',
          quantity: 2,
          unitPrice: 500000,
          catalogId: 'ZWNJ-1',
          note: 'یادداشت‌ها بررسی شد',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'zwnj-half-space',
        title: 'ZWNJ words remain readable after extraction normalization',
        area: 'text',
        invoice: inv,
        required: <String>['ZWNJ-1', 'Total: 1,000,000 IRT'],
        check: (pdf, invoice) {
          expectV4Tokens(pdf, <String>[
            'لوله کشی',
            'پیش فاکتور',
            'می شود',
            'کنترل کیفیت',
            'تایید شده',
            'آماده سازی',
            'یادداشت ها',
          ]);
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 36,
      number: 'AZ-20261224-0036',
      customer: const CustomerInfo(
        name: 'شرکت بازرگانی پارس',
        phone: '02188776655',
        address: 'تهران، بازار آهن',
      ),
      items: <InvoiceItem>[
        v4Item(
          description: 'اتصال زاویه 90° — Elbow 20×1/2" (PP-R)',
          size: '20×1/2"',
          spec: 'PN25 • PP-R',
          unit: 'عدد',
          quantity: 20,
          unitPrice: 185000,
          catalogId: 'BIDI-1',
        ),
        v4Item(
          description:
              'شیر توپی Brass Ball Valve 3/4 inch — PN25 — 100% tested',
          size: '3/4 inch',
          spec: 'Brass CW617N • PN25',
          unit: 'عدد',
          quantity: 4,
          unitPrice: 2450000,
          catalogId: 'BIDI-2',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'bidi-mixed-items',
        title: 'Mixed Persian/Latin item lines and units keep both scripts',
        area: 'text',
        invoice: inv,
        required: <String>['BIDI-1', 'BIDI-2', 'Total: 13,500,000 IRT'],
        check: (pdf, invoice) {
          expectV4Tokens(pdf, <String>[
            'اتصال',
            'زاویه',
            'Elbow',
            'PP-R',
            'Brass',
            'Ball',
            'Valve',
            'PN25',
            '100%',
            'tested',
            'شیر',
            'توپی',
          ]);
          expect(RegExp(r'[A-Za-z]').hasMatch(pdf.rawAll), isTrue);
          expect(RegExp(r'[۰-۹]').hasMatch(pdf.rawAll), isTrue);
        },
      ),
    );
  }

  // =========================================================================
  // G. Item edge cases: missing description/unit, all details, duplicates
  // =========================================================================
  {
    final inv = v4Invoice(
      id: 37,
      number: 'AZ-20261224-0037',
      items: <InvoiceItem>[
        v4Item(
          description: '',
          unit: '',
          unitPrice: 0,
          catalogId: 'NODESC-1',
          note: 'نیازمند استعلام',
        ),
        v4Item(
          description: 'لوله PPR PN20',
          quantity: 2,
          unitPrice: 1000000,
          catalogId: 'STD-37',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'item-no-description',
        title: 'Empty description and unit fall back to labelled placeholders',
        area: 'items',
        invoice: inv,
        required: <String>[
          'کالای بدون شرح',
          'نیازمند استعلام',
          'عدد',
          'Total: 2,000,000 IRT',
        ],
        check: (pdf, invoice) {
          // The empty unit falls back to «عدد» for the first row too; at least
          // one fallback is visible even though the second row also uses عدد.
          expect(pdf.tokAll, contains('کالای بدون شرح'));
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 38,
      number: 'AZ-20261224-0038',
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          productCode: 'PC-100',
          size: '۲۵ میلی‌متر',
          spec: 'PN20 • DIN 8077',
          unit: 'شاخه',
          quantity: 2,
          unitPrice: 1850000,
          catalogId: 'CAT-100',
          note: 'کنترل کیفیت تأیید شد',
          needsReview: true,
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'item-all-details',
        title:
            'Every item detail cell (code/size/spec/catalog/note) is rendered',
        area: 'items',
        invoice: inv,
        required: <String>['Total: 3,700,000 IRT', 'CAT-100'],
        check: (pdf, invoice) {
          expectV4Tokens(pdf, <String>[
            'کد',
            'کالا',
            'PC-100',
            'کد',
            'کاتالوگ',
            'CAT-100',
            'سایز',
            'PN20',
            'DIN',
            '8077',
            'کنترل',
            'کیفیت',
            'تایید',
            'شاخه',
          ]);
          expect(v4TokensOf('کد کالا: PC-100'), contains('pc-100'));
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 39,
      number: 'AZ-20261224-0039',
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله پلی‌پروپیلن PPR PN20',
          unitPrice: 1000000,
          catalogId: 'DUP-A',
        ),
        v4Item(
          description: 'لوله پلی‌پروپیلن PPR PN20',
          unitPrice: 1100000,
          catalogId: 'DUP-B',
        ),
      ],
    );
    scenarios.add(
      _scenario(
        id: 'item-duplicate-desc',
        title: 'Two rows with identical descriptions are both kept (no dedupe)',
        area: 'items',
        invoice: inv,
        required: <String>['DUP-A', 'DUP-B', 'Total: 2,100,000 IRT'],
        check: (pdf, invoice) {
          // Mixed RTL/LTR extraction may reorder the Latin words, so count
          // the distinctive tokens instead of one contiguous phrase. Both
          // identical rows must be present, each with its own catalog code.
          expect('ppr'.allMatches(pdf.tokAll).length, 2);
          expect('pn20'.allMatches(pdf.tokAll).length, 2);
          expect(pdf.tokAll, contains('dup-a'));
          expect(pdf.tokAll, contains('dup-b'));
          expect(pdf.pageCount, lessThan(InvoicePdfService.maxPages));
        },
      ),
    );
  }

  // =========================================================================
  // H. QR payload paths
  // =========================================================================
  {
    final inv = v4Invoice(
      id: 0,
      number: 'AZ-20261224-0000',
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 1500000,
          catalogId: 'QR-NOID',
        ),
      ],
      meta: v4Meta(invoiceId: 0),
    );
    scenarios.add(
      _scenario(
        id: 'qr-token-without-id',
        title: 'verify_token without a persisted id falls back to the self-contained payload',
        area: 'qr',
        invoice: inv,
        qrPayload: 'AZIN|AZ-20261224-0000|R1|1500000|2026-12-24',
        required: <String>['QR-NOID', 'Total: 1,500,000 IRT'],
        forbidden: <String>['AZIN|AZ-20261224-0000', v4Token],
        check: (pdf, invoice) {
          expect(invoice.id, 0);
          expect(pdf.rawAll.contains(v4Token), isFalse);
        },
      ),
    );
  }
  {
    final inv = v4Invoice(
      id: 18,
      number: 'AZ-20261224-0018',
      items: <InvoiceItem>[
        v4Item(
          description: 'لوله PPR PN20',
          unitPrice: 1500000,
          catalogId: 'QR-BLANKURL',
        ),
      ],
      meta: v4Meta(invoiceId: 18, verifyUrl: '   '),
    );
    scenarios.add(
      _scenario(
        id: 'qr-empty-verify-url-falls-back',
        title:
            'Whitespace-only verify_url falls back to the token-built endpoint',
        area: 'qr',
        invoice: inv,
        qrPayload: '${InvoicePdfService.verifyEndpoint}/18?token=$v4Token',
        required: <String>['QR-BLANKURL', 'Total: 1,500,000 IRT'],
        forbidden: <String>[v4Token],
        check: (pdf, invoice) {
          expect(pdf.rawAll.contains('verify_url'), isFalse);
        },
      ),
    );
  }

  return scenarios;
}

int _pageWith(V4Pdf pdf, String token) {
  final pages = <int>[];
  for (var p = 0; p < pdf.pageCount; p++) {
    if (pdf.tok(p).contains(token)) pages.add(p);
  }
  expect(
    pages,
    hasLength(1),
    reason: 'token $token must be on exactly one page',
  );
  return pages.single;
}

// ---------------------------------------------------------------------------
// Calibration / full test entry point
// ---------------------------------------------------------------------------

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calibrate = Platform.environment['AZIN_V4_PDF_CALIBRATE'] == '1';
  final scenarios = buildV4Scenarios();
  final service = InvoicePdfService();

  if (calibrate) {
    test('calibration: page counts for scenario catalogue', () async {
      // Incremental file log so a slow build can be identified even when
      // stdout is block-buffered by the test runner.
      final progress = File('.v4_calib_progress.txt')
        ..writeAsStringSync('', flush: true);
      void log(String line) {
        print(line);
        progress.writeAsStringSync(
          '$line\n',
          mode: FileMode.append,
          flush: true,
        );
      }

      for (final scenario in scenarios) {
        log('START ${scenario.id}');
        final sw = Stopwatch()..start();
        try {
          final bytes = await service.build(scenario.invoice);
          // Fast calibration count only: the pdf package writes one
          // `/Type /Page` object per page (the full suite still parses every
          // PDF with Syncfusion).
          final count = RegExp(r'/Type\s*/Page(?!s)')
              .allMatches(latin1.decode(bytes))
              .length;
          sw.stop();
          log(
            'CAL ${scenario.id} pages=$count bytes=${bytes.length} ms=${sw.elapsedMilliseconds}',
          );
        } catch (error) {
          sw.stop();
          log(
            'CAL ${scenario.id} ERROR ${error.runtimeType}: ${error.toString().split('\n').first}',
          );
        }
      }
    }, timeout: const Timeout(Duration(minutes: 8)));
    return;
  }

  // Count/coverage guard: the suite must stay at >=50 genuinely distinct
  // scenarios and keep the required areas represented.
  test('catalogue has >=50 distinct scenarios covering the required areas', () {
    expect(scenarios.length, greaterThanOrEqualTo(50));
    final ids = scenarios.map((s) => s.id).toList();
    expect(
      ids.toSet().length,
      ids.length,
      reason: 'scenario ids must be unique',
    );
    final titles = scenarios.map((s) => s.title).toList();
    expect(
      titles.toSet().length,
      titles.length,
      reason: 'titles must be distinct',
    );
    final areas = scenarios.map((s) => s.area).toSet();
    expect(
      areas,
      containsAll(<String>{
        'pagination',
        'long-content',
        'totals',
        'metadata',
        'state',
        'text',
        'items',
        'qr',
      }),
    );
    // Every scenario must have a calibrated exact page snapshot.
    for (final scenario in scenarios) {
      expect(
        v4PageSnapshots.containsKey(scenario.id),
        isTrue,
        reason: 'missing page snapshot for ${scenario.id}',
      );
      expect(scenario.exactPages, isNotNull);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  for (final scenario in scenarios) {
    test('[${scenario.area}] ${scenario.id} — ${scenario.title}', () async {
      final sw = Stopwatch()..start();
      final pdf = await runV4Scenario(service, scenario);
      sw.stop();
      if (Platform.environment['AZIN_V4_PDF_TRACE'] == '1') {
        print(
          'TRACE ${scenario.id} pages=${pdf.pageCount} bytes=${pdf.bytes.length} ms=${sw.elapsedMilliseconds}',
        );
      }
    }, timeout: const Timeout(Duration(minutes: 5)));
  }

  // -------------------------------------------------------------------------
  // Determinism / snapshot stability
  // -------------------------------------------------------------------------
  group('deterministic snapshot', () {
    test('same snapshot built twice is identical after masking volatile trailer fields', () async {
      final invoice = v4Invoice(
        items: <InvoiceItem>[
          v4Item(
            description: 'لوله پلی‌پروپیلن PPR PN20 — 25mm',
            quantity: 12,
            unitPrice: 1850000,
            catalogId: 'DET-1',
          ),
          v4Item(
            description: 'شیر توپی برنجی Brass Ball Valve 1/2"',
            quantity: 2,
            unitPrice: 2450000,
            catalogId: 'DET-2',
          ),
        ],
        discountValue: 500000,
        discountType: 'amount',
        shipping: 250000,
        taxPercent: 9,
      );
      final first = await service.build(invoice);
      final second = await service.build(invoice);
      expect(first.length, second.length);
      expect(v4MaskedPdfBytes(first), equals(v4MaskedPdfBytes(second)));
      final a = inspectV4Pdf(first);
      final b = inspectV4Pdf(second);
      expect(a.pageCount, b.pageCount);
      expect(a.tokAll, equals(b.tokAll));
      // Raw bytes differ only in the two volatile fields (CreationDate + ID).
      expect(first, isNot(equals(second)));
      expect(
        InvoicePdfService.verificationPayload(invoice),
        InvoicePdfService.verificationPayload(invoice),
      );
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('build output does not depend on wall-clock time (same snapshot, different runs)', () async {
      final invoice = v4Invoice(
        items: <InvoiceItem>[
          v4Item(
            description: 'کالای ثابت برای آزمون تکرارپذیری',
            quantity: 3,
            unitPrice: 725000,
            catalogId: 'DET-3',
          ),
        ],
      );
      final first = await service.build(invoice);
      // A real delay guarantees a different /CreationDate second if wall clock
      // leaked into anything except the masked fields.
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      final second = await service.build(invoice);
      expect(v4MaskedPdfBytes(first), equals(v4MaskedPdfBytes(second)));
      final a = inspectV4Pdf(first);
      final b = inspectV4Pdf(second);
      expect(a.pages, equals(b.pages));
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('QR payload and matrix are stable for the same snapshot and revision-sensitive', () {
      final base = v4Invoice(
        items: <InvoiceItem>[
          v4Item(description: 'کالا', unitPrice: 1000000, catalogId: 'QR-DET'),
        ],
        meta: v4Meta(invoiceId: 50, includeVerify: false),
      );
      final revised = v4Invoice(
        id: 51,
        number: 'AZ-20261224-0050-R2',
        revision: 2,
        isCurrent: false,
        items: base.items,
        meta: v4Meta(invoiceId: 51, includeVerify: false),
      );
      final payload = InvoicePdfService.verificationPayload(base);
      expect(payload, 'AZIN|AZ-20261224-0012|R1|1000000|2026-12-24');
      expect(InvoicePdfService.verificationPayload(revised), contains('|R2|'));
      final m1 = InvoicePdfService.verificationQrMatrix(base);
      final m2 = InvoicePdfService.verificationQrMatrix(base);
      expect(m1, equals(m2));
      expect(
        m1,
        isNot(equals(InvoicePdfService.verificationQrMatrix(revised))),
      );
      expectV4QrMatrix(base, label: 'determinism');
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('currency and tax label helpers are pure and deterministic', () {
      expect(InvoicePdfService.currencyLabels('IRT').word, 'تومان');
      expect(InvoicePdfService.currencyLabels('irt').code, 'IRT');
      expect(InvoicePdfService.currencyLabels('IRR').word, 'ریال');
      expect(InvoicePdfService.currencyLabels('rial').code, 'IRR');
      expect(InvoicePdfService.currencyLabels('ریال').word, 'ریال');
      expect(InvoicePdfService.currencyLabels('').word, 'تومان');
      // Unknown currencies are a documented limitation (Toman fallback).
      expect(InvoicePdfService.currencyLabels('USD').word, 'تومان');
      expect(InvoicePdfService.taxPercentLabel(0), '۰٪');
      expect(InvoicePdfService.taxPercentLabel(9), '۹٪');
      expect(InvoicePdfService.taxPercentLabel(9.5), '۹.۵٪');
      expect(InvoicePdfService.taxPercentLabel(8.25), '۸.۲۵٪');
      expect(InvoicePdfService.taxPercentLabel(100), '۱۰۰٪');
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  // -------------------------------------------------------------------------
  // save(): file naming + directory creation (share/print wiring is outside
  // InvoicePdfService and covered by the existing t1_6a_* widget tests).
  // -------------------------------------------------------------------------
  group('save() path', () {
    late Directory tempRoot;
    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('azin_v4_pdf_save_');
    });
    tearDown(() async {
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    });

    test('writes a valid PDF into <temp>/azin_pdf with an ASCII-safe filename', () async {
      final svc = InvoicePdfService(tempDirProvider: () async => tempRoot);
      final invoice = v4Invoice(
        number: 'AZ/2026 12:34',
        items: <InvoiceItem>[
          v4Item(description: 'کالا', unitPrice: 1000000, catalogId: 'SAVE-1'),
        ],
      );
      final file = await svc.save(invoice);
      final expected = File(
        '${tempRoot.path}${Platform.pathSeparator}azin_pdf${Platform.pathSeparator}pishfactor-AZ_2026_12_34.pdf',
      );
      expect(file.path, expected.path);
      expect(file.existsSync(), isTrue);
      final bytes = file.readAsBytesSync();
      expect(bytes.sublist(0, 5), equals(ascii.encode('%PDF-')));
      expect(bytes.length, greaterThan(100000));
      expect(latin1.decode(bytes), contains('%%EOF'));
      expectV4EmbeddedFonts(bytes, label: 'saved file');
      final built = await svc.build(invoice);
      final a = inspectV4Pdf(bytes);
      final b = inspectV4Pdf(built);
      expect(a.pages, equals(b.pages));
    }, timeout: const Timeout(Duration(minutes: 4)));

    test('uses the invoice id when there is no safe number and creates nested dirs', () async {
      final svc = InvoicePdfService(tempDirProvider: () async => tempRoot);
      final invoice = v4Invoice(
        id: 99,
        number: '',
        status: 'draft',
        omitDates: true,
        items: <InvoiceItem>[
          v4Item(description: 'کالا', unitPrice: 1000000, catalogId: 'SAVE-2'),
        ],
        meta: const <String, dynamic>{},
      );
      final file = await svc.save(invoice);
      expect(
        file.path,
        endsWith(
          '${Platform.pathSeparator}azin_pdf${Platform.pathSeparator}pishfactor-99.pdf',
        ),
      );
      expect(
        Directory('${tempRoot.path}${Platform.pathSeparator}azin_pdf')
            .existsSync(),
        isTrue,
      );
      expect(file.lengthSync(), greaterThan(100000));
    }, timeout: const Timeout(Duration(minutes: 4)));
  });

  // -------------------------------------------------------------------------
  // maxPages guard (opt-in, AZIN_V4_GUARD=1).
  //
  // A single spanning widget beyond 300 pages throws PdfTooBigPageException in
  // debug/test builds. Reaching 300 pages with the cheapest route (a spanning
  // notes Text, ~62 lines/page) costs ~19k lines and several minutes of debug
  // layout on the shared host, so it is kept out of the default targeted run.
  // NOTE: the guard is an `assert` inside pdf 3.14.0 and is compiled out in
  // release builds; this is recorded as a known limitation. A backend-valid
  // notes value is capped at 5000 chars and cannot reach it; this synthetic
  // invoice deliberately exceeds that API limit.
  // -------------------------------------------------------------------------
  if (Platform.environment['AZIN_V4_GUARD'] == '1') {
    group('maxPages guard (opt-in)', () {
      test('synthetic 20k-line notes exceed the 300-page guard with PdfTooBigPageException', () async {
        final notes = List<String>.filled(20000, 'a').join('\n');
        expect(notes.length, 39999);
        final invoice = v4Invoice(
          items: <InvoiceItem>[
            v4Item(
              description: 'کالا',
              unitPrice: 1000000,
              catalogId: 'GUARD-1',
            ),
          ],
          notes: notes,
        );
        await expectLater(
          service.build(invoice),
          throwsA(isA<pdf_pkg.PdfTooBigPageException>()),
        );
      }, timeout: const Timeout(Duration(minutes: 12)));

      test(
        'backend-valid notes limit (5000 chars) stays well under the guard',
        () {
          expect(5000, lessThan(InvoicePdfService.maxPages * 50));
          expect(InvoicePdfService.maxPages, 300);
        },
        timeout: const Timeout(Duration(minutes: 2)),
      );
    });
  }
}
