import 'package:flutter/foundation.dart';
import 'package:scanner_app_mvp/features/documents/domain/repositories/document_repository.dart';
import 'package:scanner_app_mvp/features/export_pdf/domain/models/export_record.dart';
import 'package:scanner_app_mvp/features/export_pdf/domain/pdf_export_service.dart';

class MockPdfExportService implements PdfExportService {
  MockPdfExportService(this._documentRepository);

  final DocumentRepository _documentRepository;

  @override
  Future<ExportRecord> exportDocument(
    String documentId, {
    required String fileName,
    bool includeOcrText = true,
    PdfExportQuality quality = PdfExportQuality.standard,
  }) async {
    final document = await _documentRepository.getDocument(documentId);
    if (document == null) {
      throw StateError('Document not found: $documentId');
    }

    final now = DateTime.now();
    final exportId = 'export_${now.microsecondsSinceEpoch}';
    final normalizedFileName = _ensurePdfExtension(fileName);
    debugPrint('Mock PDF export pages count=${document.pages.length}');
    debugPrint('Mock PDF export quality=${quality.name}');
    final record = ExportRecord(
      id: exportId,
      documentId: document.id,
      fileName: normalizedFileName,
      filePath: 'documents/${document.id}/exports/$exportId.pdf',
      pageCount: document.pageCount,
      fileSizeBytes: _estimatedFileSize(
        pageCount: document.pageCount,
        quality: quality,
        includeOcrText: includeOcrText,
      ),
      includeOcrText: includeOcrText,
      status: 'success',
      exportedAt: now,
    );

    await _documentRepository.saveExportRecord(record);
    debugPrint('Mock PDF export documentId=${document.id}');
    debugPrint('Mock PDF export exportId=${record.id}');
    debugPrint('Mock PDF export pdfPath=${record.filePath}');
    debugPrint('Mock PDF export file exists=false (Web demo)');
    debugPrint('Mock PDF export file size=${record.fileSizeBytes}');
    debugPrint('Mock PDF export pageCount=${record.pageCount}');
    debugPrint('Mock PDF export ExportRecord insert/update 已完成');
    await _documentRepository.updateDocument(
      document.copyWith(
        latestExportRecordId: record.id,
        status: 'exported',
        updatedAt: now,
      ),
    );
    final persistedRecords =
        await _documentRepository.listExportRecords(document.id);
    debugPrint(
      'Mock PDF export 重新读取到的 export records 数量=${persistedRecords.length}',
    );

    return record;
  }

  @override
  Future<List<ExportRecord>> getDocumentExports(String documentId) {
    return _documentRepository.listExportRecords(documentId);
  }

  static String _ensurePdfExtension(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      return '扫描文档.pdf';
    }
    return trimmed.toLowerCase().endsWith('.pdf') ? trimmed : '$trimmed.pdf';
  }

  static int _estimatedFileSize({
    required int pageCount,
    required PdfExportQuality quality,
    required bool includeOcrText,
  }) {
    final baseSize = switch (quality) {
      PdfExportQuality.high => 960 * 1024,
      PdfExportQuality.standard => 640 * 1024,
      PdfExportQuality.compressed => 360 * 1024,
    };
    final pageSize = switch (quality) {
      PdfExportQuality.high => 220 * 1024,
      PdfExportQuality.standard => 128 * 1024,
      PdfExportQuality.compressed => 72 * 1024,
    };
    final ocrSize = includeOcrText ? pageCount * 32 * 1024 : 0;
    return baseSize + pageCount * pageSize + ocrSize;
  }
}
