import 'package:flutter/foundation.dart';
import 'package:scanner_app_mvp/core/database/app_database.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/document.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/document_search_hit.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/documents/domain/repositories/document_repository.dart';
import 'package:scanner_app_mvp/features/export_pdf/domain/models/export_record.dart';
import 'package:scanner_app_mvp/features/edit/domain/models/page_edit_operation.dart';
import 'package:scanner_app_mvp/features/ocr/domain/models/ocr_result.dart';
import 'package:sqflite/sqflite.dart';

class SqliteDocumentRepository implements DocumentRepository {
  SqliteDocumentRepository(this._databaseProvider);

  final DatabaseProvider _databaseProvider;

  Future<Database> get _database => _databaseProvider.database;

  @override
  Future<List<Document>> listDocuments({
    DocumentSortOrder sortOrder = DocumentSortOrder.updatedNewest,
  }) async {
    final database = await _database;
    final rows = await database.query(
      'documents',
      where: 'deleted_at IS NULL',
      orderBy: _orderBy(sortOrder),
    );

    final documents = <Document>[];
    for (final row in rows) {
      final pages = await _listPages(database, row['id']! as String);
      documents.add(_documentFromRow(row, pages));
    }

    return documents;
  }

  @override
  Future<Document?> getDocument(String documentId) async {
    final database = await _database;
    final rows = await database.query(
      'documents',
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [documentId],
      limit: 1,
    );

    if (rows.isEmpty) {
      return null;
    }

    final pages = await _listPages(database, documentId);
    return _documentFromRow(rows.first, pages);
  }

  @override
  Future<List<DocumentSearchHit>> searchDocuments(String query) async {
    final normalizedQuery = _normalizeQuery(query);
    if (normalizedQuery.isEmpty) {
      return <DocumentSearchHit>[];
    }

    final database = await _database;
    final likeQuery = '%$normalizedQuery%';
    final rows = await database.rawQuery(
      '''
      SELECT id, title, updated_at
      FROM documents
      WHERE deleted_at IS NULL
        AND (
          LOWER(title) LIKE ?
          OR EXISTS (
            SELECT 1
            FROM ocr_results
            WHERE ocr_results.document_id = documents.id
              AND LOWER(ocr_results.plain_text) LIKE ?
          )
        )
      ORDER BY updated_at DESC
      ''',
      [likeQuery, likeQuery],
    );

    final hits = <DocumentSearchHit>[];
    for (final row in rows) {
      final documentId = _readString(row, 'id');
      final documentTitle = _readString(row, 'title');

      if (_containsIgnoreCase(documentTitle, normalizedQuery)) {
        hits.add(
          DocumentSearchHit(
            documentId: documentId,
            documentTitle: documentTitle,
            matchedSource: DocumentSearchMatchedSource.title,
            matchedSnippet: documentTitle,
          ),
        );
        continue;
      }

      final ocrRows = await database.query(
        'ocr_results',
        columns: ['page_index', 'plain_text'],
        where: 'document_id = ? AND LOWER(plain_text) LIKE ?',
        whereArgs: [documentId, likeQuery],
        orderBy: 'page_index ASC',
        limit: 1,
      );
      if (ocrRows.isEmpty) {
        continue;
      }

      final ocrRow = ocrRows.first;
      final plainText = _readString(ocrRow, 'plain_text');
      hits.add(
        DocumentSearchHit(
          documentId: documentId,
          documentTitle: documentTitle,
          matchedSource: DocumentSearchMatchedSource.ocr,
          matchedSnippet: _buildSnippet(plainText, normalizedQuery),
          pageIndex: _readInt(ocrRow, 'page_index'),
        ),
      );
    }

    return hits;
  }

  @override
  Future<void> saveDocument(Document document) async {
    final database = await _database;

    await database.transaction((transaction) async {
      await _upsertById(
        transaction,
        table: 'documents',
        values: _documentToRow(document),
        id: document.id,
      );

      await _moveExistingPageIndexesOutOfTheWay(
        transaction,
        document.id,
      );

      for (final page in document.pages) {
        await _upsertById(
          transaction,
          table: 'scan_pages',
          values: _scanPageToRow(
            page,
            createdAt: document.createdAt,
            updatedAt: document.updatedAt,
          ),
          id: page.id,
        );
      }

      await _deletePagesMissingFromDocument(transaction, document);
      await _syncOcrPageIndexes(transaction, document);
    });
  }

  @override
  Future<void> updateDocument(Document document) => saveDocument(document);

  @override
  Future<void> renameDocument(String documentId, String title) async {
    final normalizedTitle = _validatedTitle(title);
    final database = await _database;
    final count = await database.update(
      'documents',
      {
        'title': normalizedTitle,
        'updated_at': _dateToMillis(DateTime.now()),
      },
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [documentId],
    );
    if (count == 0) {
      throw StateError('Document not found: $documentId');
    }
  }

  @override
  Future<void> setDocumentFavorite(
    String documentId,
    bool isFavorite,
  ) async {
    final database = await _database;
    final count = await database.update(
      'documents',
      {'is_favorite': isFavorite ? 1 : 0},
      where: 'id = ? AND deleted_at IS NULL',
      whereArgs: [documentId],
    );
    if (count == 0) {
      throw StateError('Document not found: $documentId');
    }
  }

  @override
  Future<List<PageEditOperation>> listPageEditOperations(String pageId) async {
    final database = await _database;
    final rows = await database.query(
      'page_edit_operations',
      where: 'page_id = ?',
      whereArgs: [pageId],
      orderBy: 'created_at ASC',
    );
    final operations = <PageEditOperation>[];
    for (final row in rows) {
      try {
        operations.add(_pageEditOperationFromRow(row));
      } catch (error) {
        debugPrint('Skipping invalid page edit operation: $error');
      }
    }
    return operations;
  }

  @override
  Future<void> savePageEditOperation(PageEditOperation operation) async {
    final database = await _database;
    await database.insert(
      'page_edit_operations',
      _pageEditOperationToRow(operation),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> deletePageEditOperation(String operationId) async {
    final database = await _database;
    await database.delete(
      'page_edit_operations',
      where: 'id = ?',
      whereArgs: [operationId],
    );
  }

  @override
  Future<List<OcrResult>> listOcrResults(String documentId) async {
    final database = await _database;
    final rows = await database.query(
      'ocr_results',
      where: 'document_id = ?',
      whereArgs: [documentId],
      orderBy: 'page_index ASC',
    );

    return rows.map(_ocrResultFromRow).toList();
  }

  @override
  Future<void> saveOcrResults(List<OcrResult> results) async {
    if (results.isEmpty) {
      return;
    }

    final database = await _database;
    await database.transaction((transaction) async {
      for (final result in results) {
        await _upsertById(
          transaction,
          table: 'ocr_results',
          values: _ocrResultToRow(result),
          id: result.id,
        );
      }
    });
  }

  @override
  Future<List<ExportRecord>> listExportRecords(String documentId) async {
    final database = await _database;
    final rows = await database.query(
      'export_records',
      where: 'document_id = ?',
      whereArgs: [documentId],
      orderBy: 'exported_at DESC',
    );

    return rows.map(_exportRecordFromRow).toList();
  }

  @override
  Future<void> saveExportRecord(ExportRecord record) async {
    final database = await _database;
    await database.transaction((transaction) async {
      await _upsertById(
        transaction,
        table: 'export_records',
        values: _exportRecordToRow(record),
        id: record.id,
      );
    });
    debugPrint(
      'SQLite ExportRecord insert/update 成功: '
      'documentId=${record.documentId}, exportId=${record.id}',
    );
  }

  Future<List<ScanPage>> _listPages(
    DatabaseExecutor database,
    String documentId,
  ) async {
    final rows = await database.query(
      'scan_pages',
      where: 'document_id = ? AND deleted_at IS NULL',
      whereArgs: [documentId],
      orderBy: 'page_index ASC',
    );

    return rows.map(_scanPageFromRow).toList();
  }

  Future<void> _upsertById(
    Transaction transaction, {
    required String table,
    required Map<String, Object?> values,
    required String id,
  }) async {
    final insertedId = await transaction.insert(
      table,
      values,
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );

    if (insertedId <= 0) {
      await transaction.update(
        table,
        values,
        where: 'id = ?',
        whereArgs: [id],
      );
    }
  }

  Future<void> _deletePagesMissingFromDocument(
    Transaction transaction,
    Document document,
  ) async {
    if (document.pages.isEmpty) {
      await transaction.delete(
        'scan_pages',
        where: 'document_id = ?',
        whereArgs: [document.id],
      );
      return;
    }

    final placeholders = List.filled(document.pages.length, '?').join(', ');
    await transaction.delete(
      'scan_pages',
      where: 'document_id = ? AND id NOT IN ($placeholders)',
      whereArgs: [
        document.id,
        ...document.pages.map((page) => page.id),
      ],
    );
  }

  Future<void> _moveExistingPageIndexesOutOfTheWay(
    Transaction transaction,
    String documentId,
  ) async {
    await transaction.rawUpdate(
      'UPDATE scan_pages '
      'SET page_index = -page_index - 1 '
      'WHERE document_id = ?',
      [documentId],
    );
  }

  Future<void> _syncOcrPageIndexes(
    Transaction transaction,
    Document document,
  ) async {
    for (final page in document.pages) {
      await transaction.update(
        'ocr_results',
        {
          'page_index': page.pageIndex,
          'updated_at': _dateToMillis(document.updatedAt),
        },
        where: 'document_id = ? AND page_id = ?',
        whereArgs: [document.id, page.id],
      );
    }
  }

  Map<String, Object?> _documentToRow(Document document) {
    return <String, Object?>{
      'id': document.id,
      'title': document.title,
      'page_count': document.pageCount,
      'latest_export_record_id': document.latestExportRecordId,
      'status': document.status,
      'is_favorite': document.isFavorite ? 1 : 0,
      'created_at': _dateToMillis(document.createdAt),
      'updated_at': _dateToMillis(document.updatedAt),
      'deleted_at': null,
    };
  }

  Map<String, Object?> _pageEditOperationToRow(
    PageEditOperation operation,
  ) {
    return <String, Object?>{
      'id': operation.id,
      'document_id': operation.documentId,
      'page_id': operation.pageId,
      'operation_type': operation.type.name,
      'payload_json': operation.payloadJson,
      'created_at': _dateToMillis(operation.createdAt),
      'updated_at': _dateToMillis(operation.updatedAt),
    };
  }

  PageEditOperation _pageEditOperationFromRow(Map<String, Object?> row) {
    final typeName = _readString(row, 'operation_type');
    final type = PageEditOperationType.values.firstWhere(
      (value) => value.name == typeName,
    );
    return PageEditOperation(
      id: _readString(row, 'id'),
      documentId: _readString(row, 'document_id'),
      pageId: _readString(row, 'page_id'),
      type: type,
      payload: PageEditOperation.decodePayload(
        _readString(row, 'payload_json'),
      ),
      createdAt: _readDate(row, 'created_at'),
      updatedAt: _readDate(row, 'updated_at'),
    );
  }

  Document _documentFromRow(
    Map<String, Object?> row,
    List<ScanPage> pages,
  ) {
    return Document(
      id: _readString(row, 'id'),
      title: _readString(row, 'title'),
      pages: pages,
      createdAt: _readDate(row, 'created_at'),
      updatedAt: _readDate(row, 'updated_at'),
      latestExportRecordId: _readNullableString(
        row,
        'latest_export_record_id',
      ),
      status: _readString(row, 'status'),
      isFavorite: _readBool(row, 'is_favorite'),
    );
  }

  Map<String, Object?> _scanPageToRow(
    ScanPage page, {
    required DateTime createdAt,
    required DateTime updatedAt,
  }) {
    return <String, Object?>{
      'id': page.id,
      'document_id': page.documentId,
      'page_index': page.pageIndex,
      'original_image_path': page.originalImagePath,
      'cropped_image_path': page.croppedImagePath,
      'corrected_image_path': page.correctedImagePath,
      'thumbnail_path': page.thumbnailPath,
      'crop_points_json': page.cropPointsJson,
      'rotation_degrees': page.rotationDegrees,
      'enhancement_mode': page.enhancementMode,
      'scan_status': page.scanStatus,
      'created_at': _dateToMillis(createdAt),
      'updated_at': _dateToMillis(updatedAt),
      'deleted_at': null,
    };
  }

  ScanPage _scanPageFromRow(Map<String, Object?> row) {
    return ScanPage(
      id: _readString(row, 'id'),
      documentId: _readString(row, 'document_id'),
      pageIndex: _readInt(row, 'page_index'),
      originalImagePath: _readString(row, 'original_image_path'),
      croppedImagePath: _readNullableString(row, 'cropped_image_path'),
      correctedImagePath: _readNullableString(row, 'corrected_image_path'),
      thumbnailPath: _readNullableString(row, 'thumbnail_path'),
      cropPointsJson: _readNullableString(row, 'crop_points_json'),
      rotationDegrees: _readInt(row, 'rotation_degrees'),
      enhancementMode: _readString(row, 'enhancement_mode'),
      scanStatus: _readString(row, 'scan_status'),
    );
  }

  Map<String, Object?> _ocrResultToRow(OcrResult result) {
    return <String, Object?>{
      'id': result.id,
      'document_id': result.documentId,
      'page_id': result.pageId,
      'page_index': result.pageIndex,
      'language': result.language,
      'plain_text': result.plainText,
      'confidence': result.confidence,
      'status': result.status,
      'error_message': result.errorMessage,
      'recognized_at': _dateToMillis(result.recognizedAt),
      'updated_at': _dateToMillis(result.recognizedAt),
    };
  }

  OcrResult _ocrResultFromRow(Map<String, Object?> row) {
    return OcrResult(
      id: _readString(row, 'id'),
      documentId: _readString(row, 'document_id'),
      pageId: _readString(row, 'page_id'),
      pageIndex: _readInt(row, 'page_index'),
      plainText: _readString(row, 'plain_text'),
      language: _readString(row, 'language'),
      confidence: _readNullableDouble(row, 'confidence'),
      status: _readString(row, 'status'),
      errorMessage: _readNullableString(row, 'error_message'),
      recognizedAt: _readDate(row, 'recognized_at'),
    );
  }

  Map<String, Object?> _exportRecordToRow(ExportRecord record) {
    return <String, Object?>{
      'id': record.id,
      'document_id': record.documentId,
      'file_name': record.fileName,
      'file_path': record.filePath,
      'page_count': record.pageCount,
      'file_size_bytes': record.fileSizeBytes,
      'include_ocr_text': record.includeOcrText ? 1 : 0,
      'status': record.status,
      'error_message': record.errorMessage,
      'exported_at': _dateToMillis(record.exportedAt),
      'updated_at': _dateToMillis(record.exportedAt),
    };
  }

  ExportRecord _exportRecordFromRow(Map<String, Object?> row) {
    return ExportRecord(
      id: _readString(row, 'id'),
      documentId: _readString(row, 'document_id'),
      fileName: _readString(row, 'file_name'),
      filePath: _readString(row, 'file_path'),
      pageCount: _readInt(row, 'page_count'),
      fileSizeBytes: _readInt(row, 'file_size_bytes'),
      includeOcrText: _readBool(row, 'include_ocr_text'),
      status: _readString(row, 'status'),
      errorMessage: _readNullableString(row, 'error_message'),
      exportedAt: _readDate(row, 'exported_at'),
    );
  }

  int _dateToMillis(DateTime value) => value.millisecondsSinceEpoch;

  DateTime _readDate(Map<String, Object?> row, String key) {
    return DateTime.fromMillisecondsSinceEpoch(_readInt(row, key));
  }

  int _readInt(Map<String, Object?> row, String key) {
    return (row[key]! as num).toInt();
  }

  double? _readNullableDouble(Map<String, Object?> row, String key) {
    final value = row[key];
    if (value == null) {
      return null;
    }
    return (value as num).toDouble();
  }

  bool _readBool(Map<String, Object?> row, String key) {
    return _readInt(row, key) == 1;
  }

  String _readString(Map<String, Object?> row, String key) {
    return row[key]! as String;
  }

  String? _readNullableString(Map<String, Object?> row, String key) {
    return row[key] as String?;
  }
}

String _orderBy(DocumentSortOrder sortOrder) {
  switch (sortOrder) {
    case DocumentSortOrder.updatedNewest:
      return 'updated_at DESC';
    case DocumentSortOrder.createdNewest:
      return 'created_at DESC';
    case DocumentSortOrder.titleAscending:
      return 'title COLLATE NOCASE ASC';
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
