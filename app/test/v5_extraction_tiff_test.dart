import 'dart:io';

import 'package:azin_proforma/core/services/ocr_service.dart';
import 'package:azin_proforma/features/scan/scan_ui_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

void main() {
  test(
    'TIFF image is decoded and prepared as a JPEG for the vision gateway',
    () async {
      final temp = Directory.systemTemp.createTempSync('azin-tiff-test-');
      addTearDown(() => temp.deleteSync(recursive: true));
      final source = img.Image(width: 160, height: 96);
      img.fill(source, color: img.ColorRgb8(245, 245, 245));
      img.fillRect(
        source,
        x1: 10,
        y1: 10,
        x2: 150,
        y2: 30,
        color: img.ColorRgb8(20, 20, 20),
      );
      final tiffPath = p.join(temp.path, 'invoice.tiff');
      await File(tiffPath).writeAsBytes(img.encodeTiff(source), flush: true);

      final preprocessor = ImagePreprocessor(tempDirProvider: () async => temp);
      final prepared = await preprocessor.prepare(tiffPath, tag: 'tiff');
      final aiBytes = await File(prepared.aiPath).readAsBytes();
      final ocrBytes = await File(prepared.ocrPath).readAsBytes();

      expect(aiBytes.length, greaterThan(100));
      // Prepared vision image must be JPEG (magic bytes FF D8 FF), because the
      // gateway accepts JPEG/PNG/WebP/GIF and the primary models declare JPEG
      // support; TIFF is converted client-side.
      expect(aiBytes.sublist(0, 3), equals(<int>[0xFF, 0xD8, 0xFF]));
      expect(ocrBytes.sublist(0, 3), equals(<int>[0xFF, 0xD8, 0xFF]));
      final decoded = img.decodeImage(aiBytes);
      expect(decoded, isNotNull);
      expect(decoded!.width, 160);
      expect(decoded.height, 96);
      // The original TIFF file is unchanged.
      expect(await File(tiffPath).readAsBytes(), img.encodeTiff(source));
    },
  );

  test('file picker source has a clear Persian label', () {
    expect(scanSourceLabel('file'), 'فایل تصویر');
    expect(scanSourceLabel('camera'), 'دوربین');
    expect(scanSourceLabel('pdf'), 'PDF');
  });
}
