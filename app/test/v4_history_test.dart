import 'dart:convert';
import 'dart:io';

import 'package:azin_proforma/core/models/models.dart';
import 'package:azin_proforma/core/services/invoice_parser.dart';
import 'package:azin_proforma/core/services/scan_history_store.dart';
import 'package:azin_proforma/core/services/scan_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import 'helpers.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

Map<String, dynamic> _item({
  String description = 'زانویی ۹۰ درجه',
  String size = '6',
  String spec = 'درزدار سنگین',
  Object? quantity = 2,
  Object? unitPrice = 1460000,
  Object? page,
  Object? row,
  Object? bbox,
}) => {
  'description': description,
  'product_code': '',
  'size': size,
  'spec': spec,
  'quantity': quantity,
  'unit': 'عدد',
  'unit_price': unitPrice,
  'needs_review': false,
  'confidence': 0.9,
  if (page != null) 'page': page,
  if (row != null) 'row': row,
  if (bbox != null) 'bbox': bbox,
};

ExtractionResult _result({
  List<Map<String, dynamic>>? items,
  int? page = 1,
  int? totalPages = 1,
  Object? verification,
}) => InvoiceTextParser(brands: testBrands(), catalogs: testCatalogs())
    .fromAiJson({
      'seller_name': 'بازرگانی آذین',
      'customer_name': 'شرکت تست',
      'invoice_number': 'AI-1405-1',
      'date': '1405/02/22',
      'currency': 'IRT',
      'items': items ?? [_item(page: page, row: 1)],
      'warnings': <String>[],
      'confidence': 0.9,
      if (page != null) 'page': page,
      if (totalPages != null) 'total_pages': totalPages,
      if (verification != null) 'verification': verification,
    }, preferredBrandId: 'iran-ettehad');

Map<String, dynamic> _verification() => {
  'status': 'agreed',
  'model': 'glm-5.4',
  'latency_ms': 300,
  'mismatches': <dynamic>[],
};

ScanOutcome _outcome({
  ExtractionResult? result,
  String source = 'camera',
  String? rawOutput = '{"items":[{"description":"زانویی ۹۰ درجه"}]}',
  bool rawOutputTruncated = false,
  List<String> originalImagePaths = const [],
  List<String> processedImagePaths = const [],
  List<String> inputPaths = const [],
  String? sourcePdfPath,
  int pageCount = 1,
  int completedPages = 1,
  List<int> failedPages = const [],
  String? requestedModel = 'deepseek-v4.1-flash',
  String? usedModel = 'deepseek-v4.1-flash',
  String? provider = 'opencode_go',
  bool fallbackUsed = false,
  Map<String, dynamic>? gateway,
  Map<String, dynamic>? verification,
  List<String> warnings = const [],
  String rawText = 'متن سند',
  int durationMs = 1234,
  bool usedAi = true,
  String? historyId,
}) {
  final effectiveResult =
      result ?? _result(verification: verification ?? _verification());
  final effectiveVerification = verification ?? _verification();
  return ScanOutcome(
    result: effectiveResult,
    rawText: rawText,
    ocrEngine: 'remote-vision',
    usedAi: usedAi,
    aiEngine: usedAi ? 'remote-ai' : null,
    aiAttempted: true,
    aiUnavailableReason: null,
    durationMs: durationMs,
    source: source,
    warnings: warnings,
    requestedModel: requestedModel,
    usedModel: usedModel,
    provider: provider,
    fallbackUsed: fallbackUsed,
    gateway:
        gateway ??
        {
          'requested_model': requestedModel ?? '',
          'used_model': usedModel ?? '',
          'fallback_used': fallbackUsed,
          'attempts': [
            {
              'model': requestedModel ?? '',
              'status': 'ok',
              'http_status': 200,
              'latency_ms': 120,
              'error': null,
              'length_retry': false,
              'page': 1,
            },
          ],
          'verification': effectiveVerification,
        },
    verification: effectiveVerification,
    rawOutput: rawOutput,
    rawOutputTruncated: rawOutputTruncated,
    originalImagePaths: originalImagePaths,
    processedImagePaths: processedImagePaths,
    inputPaths: inputPaths,
    sourcePdfPath: sourcePdfPath,
    pageCount: pageCount,
    completedPages: completedPages,
    failedPages: failedPages,
    historyId: historyId,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory supportDir;
  late Directory srcDir;
  late String originalA;
  late String originalB;
  late String processedA;
  late String processedB;
  late String pdfSource;

  Future<String> writeImage(
    Directory dir,
    String name, {
    int width = 96,
    int height = 128,
  }) async {
    final image = img.Image(width: width, height: height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        image.setPixelRgb(x, y, 180, 120, 60);
      }
    }
    final file = File(p.join(dir.path, name));
    await file.writeAsBytes(img.encodeJpg(image, quality: 80), flush: true);
    return file.path;
  }

  Future<ScanHistoryStore> newStore({
    int maxRawOutputChars = ScanHistoryStore.defaultMaxRawOutputChars,
    int Function()? userIdProvider,
  }) async => ScanHistoryStore(
    supportDirProvider: () async => supportDir,
    userIdProvider: userIdProvider,
    maxRawOutputChars: maxRawOutputChars,
  );

  Future<String> entryDirPath(int userId, String id) async =>
      p.join(supportDir.path, 'scan_history', 'u$userId', id);

  Future<String> entryJsonPath(int userId, String id) async =>
      p.join(supportDir.path, 'scan_history', 'u$userId', '$id.json');

  setUp(() async {
    supportDir = await Directory.systemTemp.createTemp('azin_history_support_');
    srcDir = await Directory.systemTemp.createTemp('azin_history_src_');
    originalA = await writeImage(srcDir, 'a.jpg');
    originalB = await writeImage(srcDir, 'b.jpg');
    processedA = await writeImage(srcDir, 'a_ai.jpg', width: 48, height: 64);
    processedB = await writeImage(srcDir, 'b_ai.jpg', width: 48, height: 64);
    final pdfFile = File(p.join(srcDir.path, 'source.pdf'));
    await pdfFile.writeAsBytes(
      utf8.encode('%PDF-1.4 fake test pdf'),
      flush: true,
    );
    pdfSource = pdfFile.path;
  });

  tearDown(() async {
    if (await supportDir.exists()) await supportDir.delete(recursive: true);
    if (await srcDir.exists()) await srcDir.delete(recursive: true);
  });

  group('createFromOutcome', () {
    test('persists metadata, normalized result, gateway/verification and copies images', () async {
      final store = await newStore();
      final verification = _verification();
      final result = _result(
        items: [
          _item(
            page: 1,
            row: 1,
            bbox: {'x': 0.1, 'y': 0.2, 'w': 0.5, 'h': 0.1},
          ),
        ],
        verification: verification,
      );
      final outcome = _outcome(
        result: result,
        originalImagePaths: [originalA, originalB],
        processedImagePaths: [processedA, processedB],
        inputPaths: [originalA, originalB],
        pageCount: 2,
        completedPages: 2,
        verification: verification,
        warnings: ['هشدار صفحه یک'],
      );
      final entry = await store.createFromOutcome(
        outcome,
        userId: 7,
        inputPaths: [originalA, originalB],
      );
      expect(entry.id, isNotEmpty);
      expect(entry.userId, 7);
      expect(entry.source, 'camera');
      expect(entry.status, 'completed');
      expect(entry.requestedModel, 'deepseek-v4.1-flash');
      expect(entry.usedModel, 'deepseek-v4.1-flash');
      expect(entry.provider, 'opencode_go');
      expect(entry.usedAi, isTrue);
      expect(entry.aiEngine, 'remote-ai');
      expect(entry.ocrEngine, 'remote-vision');
      expect(entry.fallbackUsed, isFalse);
      expect(entry.durationMs, 1234);
      expect(entry.pageCount, 2);
      expect(entry.completedPages, 2);
      expect(entry.failedPages, isEmpty);
      expect(entry.itemCount, 1);
      expect(entry.confidence, closeTo(0.9, 0.0001));
      expect(entry.needsReview, isFalse);
      expect(entry.rawText, 'متن سند');
      expect(entry.rawOutput, '{"items":[{"description":"زانویی ۹۰ درجه"}]}');
      expect(entry.rawOutputTruncated, isFalse);
      expect(entry.warnings, contains('هشدار صفحه یک'));
      expect(entry.error, isNull);
      expect(entry.invoiceId, isNull);
      expect(entry.userEdits, isEmpty);

      // Gateway/verification metadata preserved.
      expect((entry.gateway['attempts'] as List), hasLength(1));
      expect(entry.gateway['requested_model'], 'deepseek-v4.1-flash');
      expect(entry.verification['status'], 'agreed');
      expect(entry.verification['model'], 'glm-5.4');

      // Copied images exist, differ from the source paths and preserve bytes.
      expect(entry.originalImagePaths, hasLength(2));
      expect(entry.processedImagePaths, hasLength(2));
      expect(entry.inputPaths, entry.originalImagePaths);
      for (final copied in entry.originalImagePaths) {
        expect(copied, isNot(originalA));
        expect(copied, isNot(originalB));
        expect(File(copied).existsSync(), isTrue);
        expect(p.isWithin(supportDir.path, copied), isTrue);
      }
      expect(
        File(entry.originalImagePaths[0]).lengthSync(),
        File(originalA).lengthSync(),
      );
      expect(
        File(entry.originalImagePaths[1]).lengthSync(),
        File(originalB).lengthSync(),
      );
      for (final copied in entry.processedImagePaths) {
        expect(File(copied).existsSync(), isTrue);
        expect(p.isWithin(supportDir.path, copied), isTrue);
      }

      // Normalized result round-trips including V4 item fields.
      final restored = entry.result;
      expect(restored, isNotNull);
      expect(restored!.invoiceNumber, 'AI-1405-1');
      expect(restored.sellerName, 'بازرگانی آذین');
      expect(restored.totalPages, 1);
      expect(restored.verificationStatus, 'agreed');
      expect(restored.items.single.bbox, isNotNull);
      expect(restored.items.single.bbox!.x, 0.1);
      expect(restored.items.single.page, 1);
      expect(restored.items.single.row, 1);
      expect(restored.items.single.confidence, 0.9);
      expect(restored.items.single.rawName, 'زانویی ۹۰ درجه');

      // Entry JSON persisted under the user's directory.
      final jsonFile = File(await entryJsonPath(7, entry.id));
      expect(jsonFile.existsSync(), isTrue);
      final raw =
          jsonDecode(await jsonFile.readAsString()) as Map<String, dynamic>;
      expect(raw['user_id'], 7);
      expect(raw['schema'], 1);
    });

    test('PDF outcome copies the source PDF for rescan and rendered pages for display', () async {
      final store = await newStore();
      final outcome = _outcome(
        source: 'pdf',
        originalImagePaths: [originalA, originalB], // rendered pages
        processedImagePaths: [processedA, processedB],
        inputPaths: [pdfSource],
        sourcePdfPath: pdfSource,
        pageCount: 2,
        completedPages: 2,
      );
      final entry = await store.createFromOutcome(outcome, userId: 3);
      expect(entry.source, 'pdf');
      expect(entry.originalImagePaths, hasLength(2));
      expect(entry.processedImagePaths, hasLength(2));
      expect(entry.inputPaths, hasLength(1));
      expect(entry.inputPaths.single.endsWith('.pdf'), isTrue);
      expect(p.isWithin(supportDir.path, entry.inputPaths.single), isTrue);
      expect(File(entry.inputPaths.single).existsSync(), isTrue);
      expect(
        await File(entry.inputPaths.single).readAsString(),
        '%PDF-1.4 fake test pdf',
      );
      // Display originals are copies of the rendered pages, not the PDF.
      for (final path in entry.originalImagePaths) {
        expect(path.endsWith('.pdf'), isFalse);
        expect(File(path).existsSync(), isTrue);
      }
      // The original PDF at its source location is untouched.
      expect(File(pdfSource).existsSync(), isTrue);
    });

    test('caps raw model output (32 KiB default, configurable) and flags truncation', () async {
      expect(ScanHistoryStore.defaultMaxRawOutputChars, 32768);
      final defaultStore = await newStore();
      final big = 'x' * (ScanHistoryStore.defaultMaxRawOutputChars + 500);
      final capped = await defaultStore.createFromOutcome(
        _outcome(rawOutput: big, originalImagePaths: [originalA]),
        userId: 1,
      );
      expect(
        capped.rawOutput.length,
        ScanHistoryStore.defaultMaxRawOutputChars,
      );
      expect(capped.rawOutputTruncated, isTrue);

      final smallStore = await newStore(maxRawOutputChars: 80);
      final small = await smallStore.createFromOutcome(
        _outcome(rawOutput: 'y' * 200, originalImagePaths: [originalA]),
        userId: 1,
      );
      expect(small.rawOutput.length, 80);
      expect(small.rawOutputTruncated, isTrue);

      // Server already flagged truncation even though the text fits.
      final flagged = await newStore().then(
        (store) => store.createFromOutcome(
          _outcome(
            rawOutput: 'short',
            rawOutputTruncated: true,
            originalImagePaths: [originalA],
          ),
          userId: 1,
        ),
      );
      expect(flagged.rawOutput, 'short');
      expect(flagged.rawOutputTruncated, isTrue);
    });

    test('partial outcomes get status partial automatically', () async {
      final store = await newStore();
      final partial = await store.createFromOutcome(
        _outcome(
          originalImagePaths: [originalA, originalB],
          pageCount: 2,
          completedPages: 1,
          failedPages: [2],
          warnings: ['تصویر ۲: خطا'],
        ),
        userId: 1,
      );
      expect(partial.status, 'partial');
      expect(partial.failedPages, [2]);
      expect(partial.isPartial, isTrue);
      expect(partial.needsReview, isTrue);

      final explicitFailure = await store.createFromOutcome(
        _outcome(originalImagePaths: [originalA], rawOutput: null),
        userId: 1,
        status: 'failed',
        error: 'ذخیره نتیجه ممکن نشد.',
        errorCode: 'persist_failed',
      );
      expect(explicitFailure.status, 'failed');
      expect(explicitFailure.error, 'ذخیره نتیجه ممکن نشد.');
      expect(explicitFailure.errorCode, 'persist_failed');
    });

    test(
      'missing source files never fail the save; a warning is recorded',
      () async {
        final store = await newStore();
        final entry = await store.createFromOutcome(
          _outcome(
            originalImagePaths: [p.join(srcDir.path, 'gone.jpg')],
            processedImagePaths: [p.join(srcDir.path, 'gone_ai.jpg')],
            inputPaths: [p.join(srcDir.path, 'gone.jpg')],
          ),
          userId: 1,
        );
        expect(entry.originalImagePaths, isEmpty);
        expect(entry.processedImagePaths, isEmpty);
        expect(entry.inputPaths, isEmpty);
        expect(
          entry.warnings.any((w) => w.contains('در تاریخچه ذخیره نشدند')),
          isTrue,
        );
        expect(entry.result, isNotNull);
        expect((await store.list(userId: 1)), hasLength(1));
      },
    );

    test('withHistoryId returns a copy carrying the history id', () {
      final outcome = _outcome();
      expect(outcome.historyId, isNull);
      final updated = outcome.withHistoryId('abc123');
      expect(updated.historyId, 'abc123');
      expect(outcome.historyId, isNull);
      expect(updated.result.items, hasLength(1));
      expect(updated.usedModel, outcome.usedModel);
    });
  });

  group('listing, reload and deletion', () {
    test(
      'entries reload in a fresh store instance and parse back from disk',
      () async {
        final writer = await newStore();
        final entry = await writer.createFromOutcome(
          _outcome(
            originalImagePaths: [originalA],
            processedImagePaths: [processedA],
          ),
          userId: 5,
        );
        final reader = await newStore();
        final entries = await reader.list(userId: 5);
        expect(entries, hasLength(1));
        final loaded = entries.single;
        expect(loaded.id, entry.id);
        expect(loaded.userId, 5);
        expect(loaded.usedModel, 'deepseek-v4.1-flash');
        expect(loaded.requestedModel, 'deepseek-v4.1-flash');
        expect(loaded.gateway['requested_model'], 'deepseek-v4.1-flash');
        expect(loaded.verification['status'], 'agreed');
        expect(loaded.result?.items.single.description, 'زانویی ۹۰ درجه');
        expect(loaded.originalImagePaths.first, entry.originalImagePaths.first);
        expect(loaded.rawOutput, entry.rawOutput);
        expect(loaded.createdAt.toUtc(), entry.createdAt.toUtc());
        expect(await reader.count(userId: 5), 1);

        final byId = await reader.get(entry.id, userId: 5);
        expect(byId, isNotNull);
        expect(byId!.id, entry.id);
        expect(byId.createdAt.toUtc(), entry.createdAt.toUtc());
      },
    );

    test('list returns newest first', () async {
      final store = await newStore();
      final ids = <String>[];
      for (var i = 0; i < 3; i++) {
        final entry = await store.createFromOutcome(
          _outcome(originalImagePaths: [originalA], warnings: ['ردیف $i']),
          userId: 1,
        );
        ids.add(entry.id);
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final entries = await store.list(userId: 1);
      expect(entries.map((e) => e.id).toList(), [ids[2], ids[1], ids[0]]);
      // createdAt is monotonic with id order here.
      expect(entries[0].createdAt.isBefore(entries[1].createdAt), isFalse);
    });

    test(
      'delete removes only the target entry (JSON + copied files)',
      () async {
        final store = await newStore();
        final keep = await store.createFromOutcome(
          _outcome(
            originalImagePaths: [originalA],
            processedImagePaths: [processedA],
          ),
          userId: 2,
        );
        final remove = await store.createFromOutcome(
          _outcome(
            originalImagePaths: [originalB],
            processedImagePaths: [processedB],
          ),
          userId: 2,
        );
        expect(File(await entryJsonPath(2, remove.id)).existsSync(), isTrue);
        expect(
          Directory(await entryDirPath(2, remove.id)).existsSync(),
          isTrue,
        );
        expect(await store.delete(remove.id, userId: 2), isTrue);
        expect(File(await entryJsonPath(2, remove.id)).existsSync(), isFalse);
        expect(
          Directory(await entryDirPath(2, remove.id)).existsSync(),
          isFalse,
        );
        expect(await store.delete(remove.id, userId: 2), isFalse);
        final remaining = await store.list(userId: 2);
        expect(remaining.map((e) => e.id), [keep.id]);
        for (final path in keep.originalImagePaths) {
          expect(File(path).existsSync(), isTrue);
        }
        // Source files are never deleted.
        expect(File(originalA).existsSync(), isTrue);
        expect(File(originalB).existsSync(), isTrue);
      },
    );

    test(
      'entries are scoped per user; cross-user get/delete are denied',
      () async {
        final store = await newStore();
        final a = await store.createFromOutcome(
          _outcome(originalImagePaths: [originalA]),
          userId: 1,
        );
        final b = await store.createFromOutcome(
          _outcome(originalImagePaths: [originalB]),
          userId: 2,
        );
        expect((await store.list(userId: 1)).map((e) => e.id), [a.id]);
        expect((await store.list(userId: 2)).map((e) => e.id), [b.id]);
        expect((await store.list(userId: 3)), isEmpty);
        expect(await store.get(a.id, userId: 2), isNull);
        expect(await store.get(b.id, userId: 1), isNull);
        expect(await store.delete(a.id, userId: 2), isFalse);
        expect(
          await store.appendUserEdit(a.id, draft: {'note': 'x'}, userId: 2),
          isNull,
        );
        expect((await store.list(userId: 1)), hasLength(1));
      },
    );

    test('userIdProvider (current signed-in user) scopes list/get/create by default', () async {
      final store = await newStore(userIdProvider: () => 9);
      final entry = await store.createFromOutcome(
        _outcome(originalImagePaths: [originalA]),
      );
      expect(entry.userId, 9);
      expect((await store.list()).map((e) => e.id), [entry.id]);
      expect(await store.get(entry.id), isNotNull);
      expect(await store.get(entry.id, userId: 1), isNull);

      // Save for another user explicitly; the default current user still only
      // sees its own entries.
      await store.createFromOutcome(
        _outcome(originalImagePaths: [originalB]),
        userId: 4,
      );
      expect((await store.list()).map((e) => e.userId), [9]);
    });

    test(
      'corrupt, invalid and foreign-user files are skipped with warnings',
      () async {
        final store = await newStore();
        final valid = await store.createFromOutcome(
          _outcome(originalImagePaths: [originalA]),
          userId: 1,
        );
        final userDir = Directory(
          p.join(supportDir.path, 'scan_history', 'u1'),
        );
        await File(p.join(userDir.path, 'broken.json'))
            .writeAsString('{not json', flush: true);
        await File(p.join(userDir.path, 'notmap.json'))
            .writeAsString('[1,2,3]', flush: true);
        // A file for another user copied into u1 must not be visible to user 1.
        final foreign = (await store.createFromOutcome(
          _outcome(originalImagePaths: [originalB]),
          userId: 2,
        ));
        await File(await entryJsonPath(2, foreign.id))
            .copy(p.join(userDir.path, '${foreign.id}.json'));
        // Non-JSON files in the folder are ignored silently.
        await File(p.join(userDir.path, 'notes.txt'))
            .writeAsString('ignore', flush: true);

        final entries = await store.list(userId: 1);
        expect(entries.map((e) => e.id), [valid.id]);
        expect(store.lastLoadWarnings.length, 3);
        expect(store.lastLoadWarnings.any((w) => w.contains('خراب')), isTrue);
        expect(
          store.lastLoadWarnings.any((w) => w.contains('نامعتبر')),
          isTrue,
        );
        expect(
          store.lastLoadWarnings.any((w) => w.contains('کاربر دیگری')),
          isTrue,
        );
        expect(await store.get('broken', userId: 1), isNull);
        expect(store.lastLoadWarnings, isNotEmpty);
        // Traversal-style ids are rejected outright.
        expect(await store.get('../u2/${foreign.id}', userId: 1), isNull);
        expect(await store.delete('..\\u2\\x', userId: 1), isFalse);
        expect(await store.delete('bad/id', userId: 1), isFalse);
      },
    );

    test('update persists changes and bumps updatedAt', () async {
      final store = await newStore();
      final entry = await store.createFromOutcome(
        _outcome(originalImagePaths: [originalA]),
        userId: 1,
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final updated = await store.update(
        entry.copyWith(
          warnings: ['هشدار جدید'],
          needsReview: true,
          status: 'partial',
        ),
      );
      expect(updated, isNotNull);
      expect(updated!.updatedAt.isAfter(entry.updatedAt), isTrue);
      final reloaded = await store.get(entry.id, userId: 1);
      expect(reloaded!.warnings, ['هشدار جدید']);
      expect(reloaded.needsReview, isTrue);
      expect(reloaded.status, 'partial');
      // Unknown entries are not created by update.
      expect(await store.update(entry.copyWith(id: 'missing_id')), isNull);
    });
  });

  group('user edit snapshots', () {
    test('appendUserEdit appends snapshots, records invoice id, preserves prior edits and deep-copies', () async {
      final store = await newStore();
      final entry = await store.createFromOutcome(
        _outcome(originalImagePaths: [originalA]),
        userId: 1,
      );
      expect(entry.userEdits, isEmpty);
      final draft = <String, dynamic>{
        'number': 'AI-1405-1',
        'items': [
          {'description': 'زانویی ۹۰ درجه', 'quantity': 2},
        ],
      };
      final first = await store.appendUserEdit(
        entry.id,
        draft: draft,
        invoiceId: 42,
        userId: 1,
      );
      expect(first, isNotNull);
      expect(first!.userEdits, hasLength(1));
      expect(first.invoiceId, 42);
      final snapshot = first.userEdits.single;
      expect(snapshot['invoice_id'], 42);
      expect(snapshot['saved_at'], isA<String>());
      expect((snapshot['draft'] as Map)['number'], 'AI-1405-1');
      // Mutating the caller's draft after saving must not mutate the snapshot.
      draft['number'] = 'MUTATED';
      ((draft['items'] as List).first as Map)['quantity'] = 999;
      final reloaded = await store.get(entry.id, userId: 1);
      expect(
        ((reloaded!.userEdits.single['draft'] as Map)['items'] as List)
            .first['quantity'],
        2,
      );
      expect(
        (reloaded.userEdits.single['draft'] as Map)['number'],
        'AI-1405-1',
      );
      // The normalized extraction result is not overwritten by the edit snapshot.
      expect(reloaded.result!.items.single.quantity, 2);

      final second = await store.appendUserEdit(
        entry.id,
        draft: {'number': 'AI-1405-1-EDIT', 'items': <dynamic>[]},
        note: 'ویرایش دوم',
        userId: 1,
      );
      expect(second!.userEdits, hasLength(2));
      expect(second.userEdits[0]['invoice_id'], 42);
      expect(second.userEdits[1]['note'], 'ویرایش دوم');
      expect(second.invoiceId, 42); // preserved when the later edit has no id
      expect(second.updatedAt.isBefore(entry.updatedAt), isFalse);
    });

    test('appendUserEdit returns null for unknown id or wrong user', () async {
      final store = await newStore();
      final entry = await store.createFromOutcome(
        _outcome(originalImagePaths: [originalA]),
        userId: 1,
      );
      expect(
        await store.appendUserEdit('nope', draft: {'a': 1}, userId: 1),
        isNull,
      );
      expect(
        await store.appendUserEdit(entry.id, draft: {'a': 1}, userId: 2),
        isNull,
      );
      expect((await store.get(entry.id, userId: 1))!.userEdits, isEmpty);
    });

    test(
      'failed/cancelled entries can also receive user edit snapshots',
      () async {
        final store = await newStore();
        final failed = await store.recordFailure(
          userId: 1,
          source: 'camera',
          error: 'خطا',
          inputPaths: [originalA],
        );
        final updated = await store.appendUserEdit(
          failed.id,
          draft: {'number': 'MANUAL-1', 'items': <dynamic>[]},
          invoiceId: 7,
          userId: 1,
        );
        expect(updated, isNotNull);
        expect(updated!.userEdits, hasLength(1));
        expect(updated.result, isNull);
        expect(updated.status, 'failed');
      },
    );
  });

  group('failed and cancelled scans', () {
    test('recordFailure stores inputs, error, model, duration and warnings without overwriting prior entries', () async {
      final store = await newStore();
      final success = await store.createFromOutcome(
        _outcome(originalImagePaths: [originalA]),
        userId: 1,
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final failed = await store.recordFailure(
        userId: 1,
        source: 'gallery',
        error: 'تحلیل آنلاین سند ناموفق بود.',
        errorCode: 'remote_ai_error',
        selectedModel: 'gemini-4-argon',
        durationMs: 3200,
        warnings: const ['تصویر ۱: خطا'],
        inputPaths: [originalB],
        processedImagePaths: [processedB],
        gateway: const {
          'attempts': [
            {'model': 'gemini-4-argon', 'status': 'timeout', 'page': 1},
          ],
        },
      );
      expect(failed.status, 'failed');
      expect(failed.source, 'gallery');
      expect(failed.error, 'تحلیل آنلاین سند ناموفق بود.');
      expect(failed.errorCode, 'remote_ai_error');
      expect(failed.requestedModel, 'gemini-4-argon');
      expect(failed.usedModel, isNull);
      expect(failed.durationMs, 3200);
      expect(failed.warnings, contains('تصویر ۱: خطا'));
      expect(failed.result, isNull);
      expect(failed.hasResult, isFalse);
      expect(failed.isFailed, isTrue);
      expect(failed.originalImagePaths, hasLength(1));
      expect(File(failed.originalImagePaths.single).existsSync(), isTrue);
      expect(failed.processedImagePaths, hasLength(1));
      expect(failed.gateway['attempts'], isA<List>());
      expect(failed.gateway['attempts'][0]['status'], 'timeout');

      final entries = await store.list(userId: 1);
      expect(entries, hasLength(2));
      expect(entries.first.id, failed.id);
      expect(entries.last.id, success.id);
      expect((await store.get(success.id, userId: 1))!.status, 'completed');
    });

    test('recordFailure handles cancellation and PDF inputs', () async {
      final store = await newStore();
      final cancelled = await store.recordFailure(
        userId: 2,
        source: 'camera',
        error: 'پردازش سند لغو شد.',
        errorCode: 'scan_cancelled',
        selectedModel: 'deepseek-v4.1-flash',
        status: 'cancelled',
        durationMs: 800,
        inputPaths: [originalA],
      );
      expect(cancelled.status, 'cancelled');
      expect(cancelled.error, 'پردازش سند لغو شد.');
      expect(cancelled.errorCode, 'scan_cancelled');
      expect(cancelled.requestedModel, 'deepseek-v4.1-flash');
      expect(cancelled.needsReview, isTrue);
      expect(cancelled.originalImagePaths, hasLength(1));

      final pdfFailed = await store.recordFailure(
        userId: 2,
        source: 'pdf',
        error: 'رندر صفحات PDF ممکن نشد.',
        errorCode: 'pdf_render_failed',
        pdfPath: pdfSource,
        originalImagePaths: [originalB],
        inputPaths: [originalB],
        status: 'failed',
      );
      expect(pdfFailed.status, 'failed');
      expect(pdfFailed.inputPaths, hasLength(1));
      expect(pdfFailed.inputPaths.single.endsWith('.pdf'), isTrue);
      expect(File(pdfFailed.inputPaths.single).existsSync(), isTrue);
      // Rendered image copies are still kept for display when available.
      expect(pdfFailed.originalImagePaths, hasLength(1));
      expect(File(pdfFailed.originalImagePaths.single).existsSync(), isTrue);
      expect((await store.list(userId: 2)), hasLength(2));
    });

    test('missing error text still yields a readable failure entry', () async {
      final store = await newStore();
      final entry = await store.recordFailure(
        userId: 1,
        source: 'camera',
        error: '   ',
      );
      expect(entry.error, 'پردازش سند ناموفق بود.');
      expect(entry.status, 'failed');
      expect(entry.originalImagePaths, isEmpty);
    });
  });

  group('entry serialization', () {
    test(
      'toJson/fromJson round-trips every field and tolerates unknown keys',
      () async {
        final store = await newStore();
        final entry = await store.createFromOutcome(
          _outcome(
            originalImagePaths: [originalA],
            processedImagePaths: [processedA],
            pageCount: 2,
            completedPages: 1,
            failedPages: [2],
            warnings: ['هشدار'],
          ),
          userId: 4,
        );
        final json = entry.toJson();
        expect(json['schema'], 1);
        final restored = ScanHistoryEntry.fromJson({
          ...json,
          'unknown_future_key': {'x': 1},
        });
        expect(restored.id, entry.id);
        expect(restored.userId, 4);
        expect(restored.status, entry.status);
        expect(restored.source, entry.source);
        expect(restored.requestedModel, entry.requestedModel);
        expect(restored.usedModel, entry.usedModel);
        expect(restored.provider, entry.provider);
        expect(restored.failedPages, [2]);
        expect(restored.pageCount, 2);
        expect(restored.completedPages, 1);
        expect(restored.itemCount, entry.itemCount);
        expect(restored.rawOutput, entry.rawOutput);
        expect(restored.resultJson, entry.resultJson);
        expect(restored.gateway, entry.gateway);
        expect(restored.verification, entry.verification);
        expect(restored.originalImagePaths, entry.originalImagePaths);
        expect(restored.createdAt.toUtc(), entry.createdAt.toUtc());
        expect(restored.result?.sellerName, 'بازرگانی آذین');
      },
    );

    test('corrupt result_json yields result == null without throwing', () {
      final entry = ScanHistoryEntry.fromJson({
        'id': 'x',
        'user_id': 1,
        'created_at': DateTime.now().toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
        'result_json': {'items': 'not-a-list', 'customer': 'bad'},
      });
      expect(entry.result, isNull);
      expect(entry.isFailed, isFalse);
      expect(entry.modelLabel, '—');
    });
  });
}
