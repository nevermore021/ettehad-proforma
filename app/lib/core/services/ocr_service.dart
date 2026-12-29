import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_tesseract_ocr/flutter_tesseract_ocr.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../utils/formatters.dart';
import 'model_manager.dart';

class OcrException implements Exception {
  OcrException(this.message, {this.code = 'ocr_failed'});
  final String message;
  final String code;
  @override
  String toString() => message;
}

class OcrQuality {
  const OcrQuality({
    required this.score,
    required this.letters,
    required this.priceTokens,
    required this.keywordHits,
    required this.lines,
  });

  final double score;
  final int letters;
  final int priceTokens;
  final int keywordHits;
  final int lines;

  bool get low => score < 0.5;
  bool get hasRecognizablePrices => priceTokens > 0;

  static const _keywords = [
    'زانو',
    'زانویی',
    'سه راهی',
    'سه‌راهی',
    'تبدیل',
    'سردنده',
    'نیپل',
    'کپ',
    'درپوش',
    'مانیسمان',
    'درزدار',
    'اسپرینگر',
    'فاکتور',
    'پیش فاکتور',
    'خریدار',
    'مشتری',
    'جمع',
    'تخفیف',
    'مالیات',
    'تومان',
    'ریال',
    'nipple',
    'elbow',
    'tee',
    'reducer',
    'cap',
    'invoice',
  ];

  static OcrQuality evaluate(String raw) {
    final text = raw.trim();
    if (text.isEmpty) {
      return const OcrQuality(
        score: 0,
        letters: 0,
        priceTokens: 0,
        keywordHits: 0,
        lines: 0,
      );
    }
    final normalized = normalizeDigits(text);
    final letters = RegExp(r'[A-Za-z\u0600-\u06FF]')
        .allMatches(normalized)
        .length;
    final prices = RegExp(r'\d{1,3}(?:[,\u066C]\d{3})+|\b\d{7,10}\b')
        .allMatches(normalized)
        .length;
    final keywordHits = _keywords
        .where(
          (keyword) =>
              normalizeSearch(normalized).contains(normalizeSearch(keyword)),
        )
        .length;
    final lines = normalized
        .split(RegExp(r'[\r\n]+'))
        .where((line) => line.trim().length >= 3)
        .length;
    final garbage = RegExp(r'[\uFFFD\u0000-\u0008\u000B\u000C\u000E-\u001F]')
        .allMatches(normalized)
        .length;
    var score = 0.10;
    if (letters >= 15) score += 0.14;
    if (letters >= 50) score += 0.12;
    if (letters >= 150) score += 0.08;
    if (lines >= 3) score += 0.09;
    if (lines >= 6) score += 0.07;
    if (prices >= 1) score += 0.14;
    if (prices >= 3) score += 0.09;
    if (keywordHits >= 1) score += 0.14;
    if (keywordHits >= 3) score += 0.09;
    if (garbage > 0) score -= 0.25;
    // A wall of random Latin/OCR garbage without product or price tokens is
    // not allowed to look confident just because it has many characters.
    if (prices == 0 && keywordHits == 0) score *= 0.55;
    if (letters < 8 && prices == 0) score = 0;
    return OcrQuality(
      score: score.clamp(0.0, 1.0).toDouble(),
      letters: letters,
      priceTokens: prices,
      keywordHits: keywordHits,
      lines: lines,
    );
  }
}

class OcrEngineOutput {
  const OcrEngineOutput({
    required this.text,
    required this.engine,
    required this.durationMs,
  });
  final String text;
  final String engine;
  final int durationMs;
}

/// Seam for tests and future OCR engines (PaddleOCR etc.).
abstract class OcrEngine {
  Future<OcrEngineOutput> recognize(
    String imagePath, {
    required String language,
    String psm = '4',
  });
}

class TesseractOcrEngine implements OcrEngine {
  @override
  Future<OcrEngineOutput> recognize(
    String imagePath, {
    required String language,
    String psm = '4',
  }) async {
    final watch = Stopwatch()..start();
    final text = await FlutterTesseractOcr.extractText(
      imagePath,
      language: language,
      args: {
        'preserve_interword_spaces': '1',
        'psm': psm,
        'user_defined_dpi': '300',
      },
    );
    watch.stop();
    return OcrEngineOutput(
      text: text,
      engine: 'tesseract',
      durationMs: watch.elapsedMilliseconds,
    );
  }
}

class PreparedImage {
  const PreparedImage({required this.ocrPath, required this.aiPath});
  final String ocrPath;
  final String aiPath;
}

/// Applies EXIF orientation, bounded resizing, grayscale/contrast enhancement
/// for OCR and prepares a high-detail color JPEG for the vision model. No
/// network calls.
///
/// V4 tradeoff: the vision JPEG is capped at [visionMaxLongSide] (2048 px) on
/// the long side at quality [visionJpegQuality] (88), in color. The previous
/// 1400 px / quality 82 setting lost small handwritten digits and differed
/// from the benchmark inputs (1500-1800 px). 2048 px keeps 200-dpi A4 PDF
/// renders (about 1654x2339 px) essentially native while a phone photo still
/// lands well under the server's 8 MB decoded-image cap (typically 0.4-1.8 MB
/// JPEG). No cropping, perspective correction, deskew, shadow removal or
/// table-line detection is claimed or performed here; those are delegated to
/// the vision model, and the untouched original file is kept for review and
/// history.
class ImagePreprocessor {
  ImagePreprocessor({Future<Directory> Function()? tempDirProvider})
    : _tempDirProvider = tempDirProvider ?? getTemporaryDirectory;

  final Future<Directory> Function() _tempDirProvider;

  static const int visionMaxLongSide = 2048;
  static const int visionJpegQuality = 88;

  Future<PreparedImage> prepare(
    String sourcePath, {
    String tag = 'scan',
  }) async {
    final bytes = await File(sourcePath).readAsBytes();
    img.Image? decoded;
    try {
      decoded = img.decodeImage(bytes);
    } catch (_) {
      decoded = null;
    }
    if (decoded == null) {
      throw OcrException(
        'خواندن تصویر ممکن نشد. لطفاً تصویر JPG یا PNG واضح انتخاب کنید.',
        code: 'decode_failed',
      );
    }
    img.Image oriented = decoded;
    try {
      oriented = img.bakeOrientation(decoded);
    } catch (_) {
      // No EXIF orientation block; keep the decoded pixels as they are.
    }

    final base = await _tempDirProvider();
    final dir = Directory(p.join(base.path, 'azin_scan'));
    if (!await dir.exists()) await dir.create(recursive: true);
    final stamp = DateTime.now().microsecondsSinceEpoch;

    // OCR image: at most 2200 px on the long side (or upscale very small
    // screenshots to ~1500 px), grayscale with a gentle contrast lift.
    final ocrBase = _resizeMax(oriented, 2200, upscaleTo: 1500);
    final ocrGray = img.adjustColor(
      img.grayscale(ocrBase),
      contrast: 1.18,
      brightness: 0.025,
    );
    final ocrFile = File(p.join(dir.path, '${tag}_ocr_$stamp.jpg'));
    await ocrFile.writeAsBytes(
      img.encodeJpg(ocrGray, quality: 91),
      flush: true,
    );

    // Vision image: color, bounded at 2048 px, JPEG 88. Small digits and
    // handwriting need the extra detail; the encoder keeps the payload far
    // below the 8 MB gateway limit.
    final aiBase = _resizeMax(oriented, visionMaxLongSide);
    final aiFile = File(p.join(dir.path, '${tag}_ai_$stamp.jpg'));
    await aiFile.writeAsBytes(
      img.encodeJpg(aiBase, quality: visionJpegQuality),
      flush: true,
    );

    return PreparedImage(ocrPath: ocrFile.path, aiPath: aiFile.path);
  }

  img.Image _resizeMax(img.Image source, int maxDim, {int? upscaleTo}) {
    final longest = source.width > source.height ? source.width : source.height;
    if (longest > maxDim) {
      final scale = maxDim / longest;
      return img.copyResize(
        source,
        width: (source.width * scale).round().clamp(1, 100000),
        height: (source.height * scale).round().clamp(1, 100000),
        interpolation: img.Interpolation.linear,
      );
    }
    if (upscaleTo != null && longest < upscaleTo) {
      final scale = upscaleTo / longest;
      return img.copyResize(
        source,
        width: (source.width * scale).round(),
        height: (source.height * scale).round(),
        interpolation: img.Interpolation.linear,
      );
    }
    return source;
  }
}

class OcrReading {
  const OcrReading({
    required this.text,
    required this.quality,
    required this.durationMs,
    required this.engine,
    required this.aiImagePath,
    required this.ocrImagePath,
    this.warnings = const [],
  });

  final String text;
  final OcrQuality quality;
  final int durationMs;
  final String engine;
  final String aiImagePath;
  final String ocrImagePath;
  final List<String> warnings;
}

class OcrService {
  OcrService({
    required ModelManager models,
    OcrEngine? engine,
    ImagePreprocessor? preprocessor,
  }) : _models = models,
       _engine = engine ?? TesseractOcrEngine(),
       _preprocessor = preprocessor ?? ImagePreprocessor();

  final ModelManager _models;
  final OcrEngine _engine;
  final ImagePreprocessor _preprocessor;

  bool get isReady => _models.state.ocrReady;

  Future<OcrReading> recognizeImage(
    String sourcePath, {
    String tag = 'invoice',
  }) async {
    final modelState = _models.state;
    final installed = modelState.ocrEntries
        .where((entry) => entry.installed)
        .toList();
    final hasFas = installed.any((entry) => entry.id == 'fas');
    if (!hasFas) {
      throw OcrException(
        'مدل OCR فارسی هنوز روی گوشی نصب نشده است. در بخش «مدلها» مدل فارسی را دانلود کنید.',
        code: 'ocr_model_missing',
      );
    }
    final languages = installed.map((entry) => entry.id).toSet().toList();
    final language = languages.contains('fas') && languages.contains('eng')
        ? 'fas+eng'
        : languages.contains('fas')
        ? 'fas'
        : 'eng';

    final prepared = await _preprocessor.prepare(sourcePath, tag: tag);
    Stopwatch watch = Stopwatch()..start();
    OcrEngineOutput output;
    try {
      output = await _engine.recognize(prepared.ocrPath, language: language);
    } catch (error) {
      watch.stop();
      throw OcrException(
        'موتور OCR داخلی نتوانست تصویر را پردازش کند. لطفاً تصویر واضح‌تری انتخاب کنید یا از تحلیل هوش مصنوعی استفاده کنید.',
        code: 'ocr_engine_failed',
      );
    }
    watch.stop();
    var quality = OcrQuality.evaluate(output.text);
    var text = output.text;
    var durationMs = output.durationMs;

    // If grayscale enhancement hurt recognition (e.g. a coloured table with
    // light text), retry once on the raw capped image.
    if (quality.low) {
      try {
        final rawPrepared = await _preprocessor.prepare(
          sourcePath,
          tag: '${tag}_raw',
        );
        final retry = await _engine.recognize(
          rawPrepared.aiPath,
          language: language,
          psm: '6',
        );
        final retryQuality = OcrQuality.evaluate(retry.text);
        durationMs += retry.durationMs;
        if (retryQuality.score > quality.score) {
          quality = retryQuality;
          text = retry.text;
        }
      } catch (_) {
        // Keep the first pass; AI fallback remains available.
      }
    }

    final warnings = <String>[];
    if (!quality.hasRecognizablePrices) {
      warnings.add(
        'مبلغ‌های تصویر با اطمینان خوانده نشدند؛ برای جلوگیری از خطا، تحلیل هوش مصنوعی یا بازبینی دستی لازم است.',
      );
    }
    if (quality.low) {
      warnings.add(
        'کیفیت خواندن متن پایین بود؛ ممکن است برخی اقلام ناقص باشند.',
      );
    }
    return OcrReading(
      text: text,
      quality: quality,
      durationMs: durationMs,
      engine: output.engine,
      aiImagePath: prepared.aiPath,
      ocrImagePath: prepared.ocrPath,
      warnings: warnings,
    );
  }

  /// Exposes preprocessing to PDF rendering tests/integration. Only prepares
  /// the vision JPEG; it never touches Tesseract or requires an OCR model.
  Future<PreparedImage> prepareForAi(String sourcePath) =>
      _preprocessor.prepare(sourcePath, tag: 'ai');
}

Uint8List? tryReadBytes(String path) {
  try {
    return File(path).readAsBytesSync();
  } catch (_) {
    return null;
  }
}
