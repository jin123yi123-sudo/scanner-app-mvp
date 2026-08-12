import 'package:flutter/foundation.dart' show debugPrint;
import 'package:scanner_app_mvp/features/documents/domain/repositories/document_repository.dart';
import 'package:scanner_app_mvp/features/ocr/domain/models/ocr_result.dart';
import 'package:scanner_app_mvp/features/ocr/domain/ocr_service.dart';

class MockOcrService implements OcrService {
  MockOcrService(this._documentRepository);

  final DocumentRepository _documentRepository;

  @override
  bool get isMock => true;

  @override
  Future<List<OcrResult>> recognizeDocument(
    String documentId, {
    String? pageId,
  }) async {
    final stopwatch = Stopwatch()..start();
    debugPrint('OCR start: documentId=$documentId, using mock OCR');
    final document = await _documentRepository.getDocument(documentId);
    if (document == null) {
      debugPrint('OCR failed: document not found, documentId=$documentId');
      return <OcrResult>[];
    }

    final now = DateTime.now();
    final existingResults = await _documentRepository.listOcrResults(
      documentId,
    );
    final resultsByPageId = {
      for (final result in existingResults) result.pageId: result,
    };
    final pages = pageId == null
        ? document.pages
        : document.pages.where((page) => page.id == pageId);
    for (final page in pages) {
      final text = _mockText(document.title, page.pageIndex);
      debugPrint(
        'OCR page: documentId=$documentId, pageIndex=${page.pageIndex}, '
        'imagePath=${page.displayImagePath}, using mock OCR',
      );
      debugPrint('OCR recognized text length=${text.length}');
      resultsByPageId[page.id] = OcrResult(
        id: 'ocr_${page.id}',
        documentId: document.id,
        pageId: page.id,
        pageIndex: page.pageIndex,
        plainText: text,
        language: 'mixed',
        confidence: 0.92,
        status: 'success',
        recognizedAt: now,
      );
    }
    final results = resultsByPageId.values.toList()
      ..sort((a, b) => a.pageIndex.compareTo(b.pageIndex));

    await _documentRepository.saveOcrResults(results);
    await _documentRepository.updateDocument(
      document.copyWith(updatedAt: now),
    );

    stopwatch.stop();
    debugPrint(
      'OCR success: documentId=$documentId, '
      'elapsed milliseconds=${stopwatch.elapsedMilliseconds}',
    );

    return results;
  }

  @override
  Future<List<OcrResult>> getDocumentResults(String documentId) {
    return _documentRepository.listOcrResults(documentId);
  }

  static String _mockText(String title, int pageIndex) {
    return '《$title》第${pageIndex + 1}页 Mock OCR 结果\n'
        '这里展示模拟识别文本，用于验证 OCR 状态、复制入口和导出流程。\n'
        '当前阶段未接入真实 OCR 引擎。';
  }
}
