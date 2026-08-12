enum DocumentSearchMatchedSource {
  title,
  ocr,
}

class DocumentSearchHit {
  const DocumentSearchHit({
    required this.documentId,
    required this.documentTitle,
    required this.matchedSource,
    required this.matchedSnippet,
    this.pageIndex,
  });

  final String documentId;
  final String documentTitle;
  final DocumentSearchMatchedSource matchedSource;
  final String matchedSnippet;
  final int? pageIndex;
}
