import 'package:scanner_app_mvp/features/ocr/domain/models/ocr_result.dart';

abstract class OcrService {
  bool get isMock;

  Future<List<OcrResult>> recognizeDocument(
    String documentId, {
    String? pageId,
  });

  Future<List<OcrResult>> getDocumentResults(String documentId);
}
