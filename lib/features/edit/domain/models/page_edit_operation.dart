import 'dart:convert';

enum PageEditOperationType { mosaic, watermark, annotation, signature }

class PageEditOperation {
  const PageEditOperation({
    required this.id,
    required this.documentId,
    required this.pageId,
    required this.type,
    required this.payload,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String documentId;
  final String pageId;
  final PageEditOperationType type;
  final Map<String, Object?> payload;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get payloadJson => jsonEncode(payload);

  static Map<String, Object?> decodePayload(String value) {
    final decoded = jsonDecode(value);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Edit operation payload must be an object');
    }
    return decoded;
  }
}
