import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, debugPrintStack;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/documents/domain/repositories/document_repository.dart';
import 'package:scanner_app_mvp/features/ocr/domain/models/ocr_result.dart';
import 'package:scanner_app_mvp/features/ocr/domain/ocr_service.dart';

class MlKitOcrService implements OcrService {
  MlKitOcrService(this._documentRepository);

  final DocumentRepository _documentRepository;

  @override
  bool get isMock => false;

  @override
  Future<List<OcrResult>> recognizeDocument(
    String documentId, {
    String? pageId,
  }) async {
    final stopwatch = Stopwatch()..start();
    debugPrint('OCR start: documentId=$documentId, using real OCR');

    final document = await _documentRepository.getDocument(documentId);
    if (document == null) {
      throw StateError('Document not found: $documentId');
    }

    final targetPages = pageId == null
        ? [...document.pages]
        : document.pages.where((page) => page.id == pageId).toList();
    targetPages.sort((a, b) => a.pageIndex.compareTo(b.pageIndex));
    if (targetPages.isEmpty) {
      throw StateError('No OCR target page found.');
    }

    final chineseRecognizer = TextRecognizer(
      script: TextRecognitionScript.chinese,
    );
    TextRecognizer? latinRecognizer;

    try {
      final existingResults = await _documentRepository.listOcrResults(
        documentId,
      );
      final resultsByPageId = {
        for (final result in existingResults) result.pageId: result,
      };
      final recognizedAt = DateTime.now();

      for (final page in targetPages) {
        final resolvedImage = await _resolveBestImagePath(page);
        debugPrint(
          'OCR page: documentId=$documentId, pageIndex=${page.pageIndex}, '
          'imagePath=${resolvedImage?.path}, imageSource=${resolvedImage?.source}, '
          'using real OCR',
        );
        if (resolvedImage == null) {
          throw StateError(
              'OCR image file is unavailable for page ${page.id}.');
        }

        final inputImage = InputImage.fromFilePath(resolvedImage.path);
        var recognizedText = await chineseRecognizer.processImage(inputImage);
        if (recognizedText.text.trim().isEmpty) {
          latinRecognizer ??= TextRecognizer(
            script: TextRecognitionScript.latin,
          );
          recognizedText = await latinRecognizer.processImage(inputImage);
        }

        final plainText = recognizedText.text.trim();
        if (plainText.isEmpty) {
          throw StateError('No text was recognized on page ${page.id}.');
        }

        debugPrint('OCR recognized text length=${plainText.length}');
        resultsByPageId[page.id] = OcrResult(
          id: 'ocr_${page.id}',
          documentId: document.id,
          pageId: page.id,
          pageIndex: page.pageIndex,
          plainText: plainText,
          language: 'zh-Latn',
          status: 'success',
          recognizedAt: recognizedAt,
        );
      }

      final results = resultsByPageId.values.toList()
        ..sort((a, b) => a.pageIndex.compareTo(b.pageIndex));
      await _documentRepository.saveOcrResults(results);
      await _documentRepository.updateDocument(
        document.copyWith(updatedAt: recognizedAt),
      );

      stopwatch.stop();
      debugPrint(
        'OCR success: documentId=$documentId, '
        'elapsed milliseconds=${stopwatch.elapsedMilliseconds}',
      );
      return results;
    } catch (error, stackTrace) {
      stopwatch.stop();
      debugPrint(
        'OCR failed: documentId=$documentId, error=$error, '
        'elapsed milliseconds=${stopwatch.elapsedMilliseconds}',
      );
      debugPrintStack(stackTrace: stackTrace);
      rethrow;
    } finally {
      await chineseRecognizer.close();
      await latinRecognizer?.close();
    }
  }

  @override
  Future<List<OcrResult>> getDocumentResults(String documentId) {
    return _documentRepository.listOcrResults(documentId);
  }

  Future<_ResolvedOcrImage?> _resolveBestImagePath(ScanPage page) async {
    final filteredImagePath =
        _hasAppliedFilter(page) ? _normalizePath(page.croppedImagePath) : null;
    final correctedImagePath = _normalizePath(page.correctedImagePath);
    final croppedImagePath = _hasAppliedFilter(page)
        ? null
        : _normalizePath(page.croppedImagePath);
    final originalImagePath = _normalizePath(page.originalImagePath);
    final candidates = <_ResolvedOcrImage>[
      if (filteredImagePath != null)
        _ResolvedOcrImage(path: filteredImagePath, source: 'filtered'),
      if (correctedImagePath != null)
        _ResolvedOcrImage(path: correctedImagePath, source: 'corrected'),
      if (croppedImagePath != null)
        _ResolvedOcrImage(path: croppedImagePath, source: 'cropped'),
      if (originalImagePath != null)
        _ResolvedOcrImage(path: originalImagePath, source: 'original'),
    ];
    final visited = <String>{};
    for (final candidate in candidates) {
      if (!visited.add(candidate.path)) {
        continue;
      }
      if (await File(candidate.path).exists()) {
        return candidate;
      }
    }
    return null;
  }

  bool _hasAppliedFilter(ScanPage page) {
    return page.enhancementMode != 'none' && page.enhancementMode != 'original';
  }

  String? _normalizePath(String? value) {
    final path = value?.trim();
    if (path == null ||
        path.isEmpty ||
        path.startsWith('mock://') ||
        path.startsWith('memory://')) {
      return null;
    }
    return path;
  }
}

class _ResolvedOcrImage {
  const _ResolvedOcrImage({
    required this.path,
    required this.source,
  });

  final String path;
  final String source;
}
