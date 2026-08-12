class OcrResult {
  const OcrResult({
    required this.id,
    required this.documentId,
    required this.pageId,
    required this.pageIndex,
    required this.plainText,
    required this.status,
    required this.recognizedAt,
    this.language = 'mixed',
    this.confidence,
    this.errorMessage,
  });

  final String id;
  final String documentId;
  final String pageId;
  final int pageIndex;
  final String plainText;
  final String language;
  final double? confidence;
  final String status;
  final String? errorMessage;
  final DateTime recognizedAt;

  OcrResult copyWith({
    int? pageIndex,
    String? plainText,
    String? language,
    double? confidence,
    String? status,
    String? errorMessage,
    DateTime? recognizedAt,
  }) {
    return OcrResult(
      id: id,
      documentId: documentId,
      pageId: pageId,
      pageIndex: pageIndex ?? this.pageIndex,
      plainText: plainText ?? this.plainText,
      language: language ?? this.language,
      confidence: confidence ?? this.confidence,
      status: status ?? this.status,
      errorMessage: errorMessage ?? this.errorMessage,
      recognizedAt: recognizedAt ?? this.recognizedAt,
    );
  }
}
