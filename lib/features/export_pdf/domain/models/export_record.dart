class ExportRecord {
  const ExportRecord({
    required this.id,
    required this.documentId,
    required this.fileName,
    required this.filePath,
    required this.pageCount,
    required this.fileSizeBytes,
    required this.includeOcrText,
    required this.status,
    required this.exportedAt,
    this.errorMessage,
  });

  final String id;
  final String documentId;
  final String fileName;
  final String filePath;
  final int pageCount;
  final int fileSizeBytes;
  final bool includeOcrText;
  final String status;
  final String? errorMessage;
  final DateTime exportedAt;
}

