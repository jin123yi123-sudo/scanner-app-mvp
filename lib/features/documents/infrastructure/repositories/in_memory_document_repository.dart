import 'package:scanner_app_mvp/features/documents/domain/models/document.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/document_search_hit.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/documents/domain/repositories/document_repository.dart';
import 'package:scanner_app_mvp/features/export_pdf/domain/models/export_record.dart';
import 'package:scanner_app_mvp/features/edit/domain/models/page_edit_operation.dart';
import 'package:scanner_app_mvp/features/ocr/domain/models/ocr_result.dart';

class InMemoryDocumentRepository implements DocumentRepository {
  InMemoryDocumentRepository({
    List<Document>? documents,
    Map<String, List<OcrResult>>? ocrResults,
    Map<String, List<ExportRecord>>? exportRecords,
  })  : _documents = documents ?? <Document>[],
        _ocrResults = ocrResults ?? <String, List<OcrResult>>{},
        _exportRecords = exportRecords ?? <String, List<ExportRecord>>{};

  factory InMemoryDocumentRepository.seeded() {
    final now = DateTime.now();
    final documents = <Document>[
      _mockDocument(
        id: 'doc_seed_lecture',
        title: '课堂讲义',
        pageCount: 4,
        createdAt: now.subtract(const Duration(hours: 3)),
        updatedAt: now.subtract(const Duration(minutes: 24)),
      ),
      _mockDocument(
        id: 'doc_seed_contract',
        title: '合同扫描',
        pageCount: 2,
        createdAt: now.subtract(const Duration(days: 1, hours: 2)),
        updatedAt: now.subtract(const Duration(days: 1, hours: 1)),
      ),
      _mockDocument(
        id: 'doc_seed_homework',
        title: '作业页',
        pageCount: 3,
        createdAt: now.subtract(const Duration(days: 3)),
        updatedAt: now.subtract(const Duration(days: 2, hours: 6)),
      ),
    ];

    return InMemoryDocumentRepository(documents: documents);
  }

  final List<Document> _documents;
  final Map<String, List<OcrResult>> _ocrResults;
  final Map<String, List<ExportRecord>> _exportRecords;
  final List<PageEditOperation> _pageEditOperations = <PageEditOperation>[];

  static Document _mockDocument({
    required String id,
    required String title,
    required int pageCount,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) {
    return Document(
      id: id,
      title: title,
      createdAt: createdAt,
      updatedAt: updatedAt,
      pages: List.generate(pageCount, (index) {
        final pageIndex = index;
        final pageNumber = index + 1;
        return ScanPage(
          id: '${id}_page_$pageNumber',
          documentId: id,
          pageIndex: pageIndex,
          originalImagePath:
              'mock://documents/$id/pages/page_${_pad(pageNumber)}_original.jpg',
          croppedImagePath:
              'mock://documents/$id/pages/page_${_pad(pageNumber)}_cropped.jpg',
          thumbnailPath:
              'mock://documents/$id/pages/page_${_pad(pageNumber)}_thumb.jpg',
          cropPointsJson: '{"source":"mock","page":$pageIndex}',
        );
      }),
    );
  }

  static String _pad(int value) => value.toString().padLeft(3, '0');

  @override
  Future<List<Document>> listDocuments({
    DocumentSortOrder sortOrder = DocumentSortOrder.updatedNewest,
  }) async {
    final sorted = [..._documents]..sort(_sortComparator(sortOrder));
    return sorted;
  }

  @override
  Future<Document?> getDocument(String documentId) async {
    for (final document in _documents) {
      if (document.id == documentId) {
        return document;
      }
    }
    return null;
  }

  @override
  Future<List<DocumentSearchHit>> searchDocuments(String query) async {
    final normalizedQuery = _normalizeQuery(query);
    if (normalizedQuery.isEmpty) {
      return <DocumentSearchHit>[];
    }

    final documents = [..._documents]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final hits = <DocumentSearchHit>[];

    for (final document in documents) {
      if (_containsIgnoreCase(document.title, normalizedQuery)) {
        hits.add(
          DocumentSearchHit(
            documentId: document.id,
            documentTitle: document.title,
            matchedSource: DocumentSearchMatchedSource.title,
            matchedSnippet: document.title,
          ),
        );
        continue;
      }

      final ocrResults = [...?_ocrResults[document.id]]
        ..sort((a, b) => a.pageIndex.compareTo(b.pageIndex));
      OcrResult? matchedResult;
      for (final result in ocrResults) {
        if (_containsIgnoreCase(result.plainText, normalizedQuery)) {
          matchedResult = result;
          break;
        }
      }
      if (matchedResult == null) {
        continue;
      }

      hits.add(
        DocumentSearchHit(
          documentId: document.id,
          documentTitle: document.title,
          matchedSource: DocumentSearchMatchedSource.ocr,
          matchedSnippet: _buildSnippet(
            matchedResult.plainText,
            normalizedQuery,
          ),
          pageIndex: matchedResult.pageIndex,
        ),
      );
    }

    return hits;
  }

  @override
  Future<void> saveDocument(Document document) async {
    _documents.removeWhere((item) => item.id == document.id);
    _documents.add(document);

    final pageIndexes = {
      for (final page in document.pages) page.id: page.pageIndex,
    };
    final existingResults = _ocrResults[document.id];
    if (existingResults != null) {
      _ocrResults[document.id] = existingResults
          .where((result) => pageIndexes.containsKey(result.pageId))
          .map(
            (result) => result.copyWith(
              pageIndex: pageIndexes[result.pageId],
            ),
          )
          .toList()
        ..sort((a, b) => a.pageIndex.compareTo(b.pageIndex));
    }
  }

  @override
  Future<void> updateDocument(Document document) => saveDocument(document);

  @override
  Future<void> renameDocument(String documentId, String title) async {
    final normalizedTitle = _validatedTitle(title);
    final document = await getDocument(documentId);
    if (document == null) {
      throw StateError('Document not found: $documentId');
    }
    await updateDocument(
      document.copyWith(title: normalizedTitle, updatedAt: DateTime.now()),
    );
  }

  @override
  Future<void> setDocumentFavorite(
    String documentId,
    bool isFavorite,
  ) async {
    final document = await getDocument(documentId);
    if (document == null) {
      throw StateError('Document not found: $documentId');
    }
    await updateDocument(document.copyWith(isFavorite: isFavorite));
  }

  @override
  Future<List<PageEditOperation>> listPageEditOperations(String pageId) async {
    return _pageEditOperations
        .where((operation) => operation.pageId == pageId)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
  }

  @override
  Future<void> savePageEditOperation(PageEditOperation operation) async {
    _pageEditOperations.removeWhere((item) => item.id == operation.id);
    _pageEditOperations.add(operation);
  }

  @override
  Future<void> deletePageEditOperation(String operationId) async {
    _pageEditOperations.removeWhere((item) => item.id == operationId);
  }

  @override
  Future<List<OcrResult>> listOcrResults(String documentId) async {
    final results = [...?_ocrResults[documentId]];
    results.sort((a, b) => a.pageIndex.compareTo(b.pageIndex));
    return results;
  }

  @override
  Future<void> saveOcrResults(List<OcrResult> results) async {
    if (results.isEmpty) {
      return;
    }

    final documentId = results.first.documentId;
    _ocrResults[documentId] = [...results]
      ..sort((a, b) => a.pageIndex.compareTo(b.pageIndex));
  }

  @override
  Future<List<ExportRecord>> listExportRecords(String documentId) async {
    final results = [...?_exportRecords[documentId]];
    results.sort((a, b) => b.exportedAt.compareTo(a.exportedAt));
    return results;
  }

  @override
  Future<void> saveExportRecord(ExportRecord record) async {
    final records = _exportRecords.putIfAbsent(
      record.documentId,
      () => <ExportRecord>[],
    );
    records.removeWhere((item) => item.id == record.id);
    records.add(record);
  }
}

Comparator<Document> _sortComparator(DocumentSortOrder sortOrder) {
  switch (sortOrder) {
    case DocumentSortOrder.updatedNewest:
      return (a, b) => b.updatedAt.compareTo(a.updatedAt);
    case DocumentSortOrder.createdNewest:
      return (a, b) => b.createdAt.compareTo(a.createdAt);
    case DocumentSortOrder.titleAscending:
      return (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase());
  }
}

String _validatedTitle(String title) {
  final normalized = title.trim();
  if (normalized.isEmpty) {
    throw ArgumentError.value(title, 'title', 'Title cannot be empty');
  }
  return normalized;
}

String _normalizeQuery(String query) => query.trim().toLowerCase();

bool _containsIgnoreCase(String text, String query) {
  final normalizedQuery = _normalizeQuery(query);
  if (normalizedQuery.isEmpty) {
    return false;
  }
  return text.toLowerCase().contains(normalizedQuery);
}

String _buildSnippet(String text, String query) {
  final trimmedText = text.trim();
  final normalizedQuery = _normalizeQuery(query);
  if (trimmedText.isEmpty) {
    return '';
  }
  if (normalizedQuery.isEmpty) {
    return trimmedText.length <= 100
        ? trimmedText
        : '${trimmedText.substring(0, 100).trimRight()}...';
  }

  final normalizedText = trimmedText.toLowerCase();
  final matchIndex = normalizedText.indexOf(normalizedQuery);
  if (matchIndex < 0) {
    return trimmedText.length <= 100
        ? trimmedText
        : '${trimmedText.substring(0, 100).trimRight()}...';
  }

  const maxLength = 100;
  final queryLength = normalizedQuery.length;
  var start = matchIndex - ((maxLength - queryLength) ~/ 2);
  if (start < 0) {
    start = 0;
  }

  var end = start + maxLength;
  if (end > trimmedText.length) {
    end = trimmedText.length;
    start = end - maxLength;
    if (start < 0) {
      start = 0;
    }
  }

  final snippet = trimmedText.substring(start, end).trim();
  final prefix = start > 0 ? '...' : '';
  final suffix = end < trimmedText.length ? '...' : '';
  return '$prefix$snippet$suffix';
}
