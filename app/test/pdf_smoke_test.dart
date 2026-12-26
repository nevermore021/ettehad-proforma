// Temporary smoke harness: dumps Syncfusion text extraction so the real test
// can assert against real extraction behaviour. Deleted before delivery.
import 'dart:io';
import 'dart:typed_data';

import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/invoice_pdf_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import 'pdf_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('smoke dump', () async {
    final service = InvoicePdfService();
    final out = Directory('../_work/pdf-lab/out')..createSync(recursive: true);

    final cases = <String, Invoice>{
      'normal': normalInvoice(),
      'long100': longInvoice(count: 100),
      'long500': longInvoice(count: 500),
      'longcontent': longContentInvoice(),
      'archive': archiveRevisionInvoice(),
      'empty': emptyInvoice(),
    };
    final buffer = StringBuffer();
    for (final entry in cases.entries) {
      final bytes = await service.build(entry.value);
      File('${out.path}/${entry.key}.pdf').writeAsBytesSync(bytes);
      buffer.writeln('===== ${entry.key}: ${bytes.length} bytes =====');
      final doc = PdfDocument(inputBytes: bytes);
      buffer.writeln('pages=${doc.pages.count}');
      for (var i = 0; i < doc.pages.count; i++) {
        final page = doc.pages[i];
        final text = PdfTextExtractor(doc)
            .extractText(startPageIndex: i, endPageIndex: i);
        buffer.writeln(
          '--- ${entry.key} page ${i + 1}/${doc.pages.count} '
          'size=${page.size.width}x${page.size.height} ---',
        );
        buffer.writeln(text);
      }
      doc.dispose();
    }
    final dump = File('../_work/pdf-lab/out/extraction_dump.txt');
    dump.writeAsStringSync(buffer.toString());
    // ignore: avoid_print
    print('DUMP: ${dump.absolute.path} (${dump.lengthSync()} bytes)');
    final raw = String.fromCharCodes(bytesSample(out));
    // ignore: avoid_print
    print(
      'fonts: ${raw.contains('Vazirmatn')} fontfile2: ${raw.contains('FontFile2')}',
    );
  });
}

List<int> bytesSample(Directory out) =>
    File('${out.path}/normal.pdf').readAsBytesSync();
