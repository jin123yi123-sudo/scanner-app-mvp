import 'package:scanner_app_mvp/features/documents/domain/models/document.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/documents/domain/repositories/document_repository.dart';
import 'package:scanner_app_mvp/features/scan/domain/scanner_service.dart';

class MockScannerService implements ScannerService {
  MockScannerService(this._documentRepository);

  final DocumentRepository _documentRepository;

  @override
  Future<Document> scanMockDocument() async {
    final now = DateTime.now();
    final documentId = 'doc_${now.microsecondsSinceEpoch}';
    final title = 'Mock扫描_${_formatTime(now)}';
    final pages = List.generate(3, (index) {
      final pageIndex = index;
      final pageNumber = (index + 1).toString().padLeft(3, '0');

      return ScanPage(
        id: '${documentId}_page_${index + 1}',
        documentId: documentId,
        pageIndex: pageIndex,
        originalImagePath:
            'mock://documents/$documentId/pages/page_${pageNumber}_original.jpg',
        croppedImagePath:
            'mock://documents/$documentId/pages/page_${pageNumber}_cropped.jpg',
        thumbnailPath:
            'mock://documents/$documentId/pages/page_${pageNumber}_thumb.jpg',
        cropPointsJson: '{"version":1,"source":"mock","pageIndex":$pageIndex}',
        scanStatus: 'cropped',
      );
    });

    final document = Document(
      id: documentId,
      title: title,
      pages: pages,
      createdAt: now,
      updatedAt: now,
      status: 'ready',
    );

    await _documentRepository.saveDocument(document);
    return document;
  }

  static String _formatTime(DateTime value) {
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    final second = value.second.toString().padLeft(2, '0');
    return '$hour$minute$second';
  }
}
