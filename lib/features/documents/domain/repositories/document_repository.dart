import 'package:scanner_app_mvp/features/documents/domain/models/document.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/document_search_hit.dart';
import 'package:scanner_app_mvp/features/export_pdf/domain/models/export_record.dart';
import 'package:scanner_app_mvp/features/edit/domain/models/page_edit_operation.dart';
import 'package:scanner_app_mvp/features/ocr/domain/models/ocr_result.dart';

abstract class DocumentRepository {
  Future<List<Document>> listDocuments({
    DocumentSortOrder sortOrder = DocumentSortOrder.updatedNewest,
  });

  Future<Document?> getDocument(String documentId);

  Future<List<DocumentSearchHit>> searchDocuments(String query);

  Future<void> saveDocument(Document document);

  Future<void> updateDocument(Document document);

  Future<void> renameDocument(String documentId, String title);

  Future<void> setDocumentFavorite(String documentId, bool isFavorite);

  Future<List<PageEditOperation>> listPageEditOperations(String pageId);

  Future<void> savePageEditOperation(PageEditOperation operation);

  Future<void> deletePageEditOperation(String operationId);

  Future<List<OcrResult>> listOcrResults(String documentId);

  Future<void> saveOcrResults(List<OcrResult> results);

  Future<List<ExportRecord>> listExportRecords(String documentId);

  Future<void> saveExportRecord(ExportRecord record);
}

enum DocumentSortOrder {
  updatedNewest,
  createdNewest,
  titleAscending,
}
