import 'dart:io';

import 'package:scanner_app_mvp/features/documents/domain/repositories/document_repository.dart';
import 'package:scanner_app_mvp/features/ocr/domain/ocr_service.dart';
import 'package:scanner_app_mvp/features/ocr/infrastructure/mlkit_ocr_service.dart';
import 'package:scanner_app_mvp/features/ocr/infrastructure/mock_ocr_service.dart';

OcrService createOcrService(DocumentRepository documentRepository) {
  if (Platform.isAndroid || Platform.isIOS) {
    return MlKitOcrService(documentRepository);
  }
  return MockOcrService(documentRepository);
}
