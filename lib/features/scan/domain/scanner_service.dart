import 'package:scanner_app_mvp/features/documents/domain/models/document.dart';

abstract class ScannerService {
  Future<Document> scanMockDocument();
}

