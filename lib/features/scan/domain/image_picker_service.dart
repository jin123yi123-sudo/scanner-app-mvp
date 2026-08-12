import 'package:scanner_app_mvp/features/documents/domain/models/document.dart';

abstract class ImagePickerService {
  Future<Document?> pickImageAsDocument();

  Future<Document?> captureImageAsDocument();

  Future<Document?> pickImageAsPage(String documentId);

  Future<Document?> captureImageAsPage(String documentId);
}
