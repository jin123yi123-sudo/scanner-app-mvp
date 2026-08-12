import 'dart:typed_data';

import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/scan/infrastructure/document_rectify_storage_contract.dart';

DocumentRectifyStorage createDocumentRectifyStorage() {
  return _MemoryDocumentRectifyStorage();
}

class _MemoryDocumentRectifyStorage implements DocumentRectifyStorage {
  @override
  Future<Uint8List?> readSourceImageBytes(ScanPage page) async {
    return page.imageBytes;
  }

  @override
  Future<StoredRectifiedImage> saveRectifiedImage({
    required ScanPage page,
    required Uint8List imageBytes,
  }) async {
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    return StoredRectifiedImage(
      imagePath:
          'memory://rectified/${page.documentId}/${page.id}_rectified_$timestamp.jpg',
      imageBytes: imageBytes,
    );
  }
}
