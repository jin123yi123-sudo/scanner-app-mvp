import 'dart:typed_data';

import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';

class StoredRectifiedImage {
  const StoredRectifiedImage({
    required this.imagePath,
    this.imageBytes,
  });

  final String imagePath;
  final Uint8List? imageBytes;
}

abstract class DocumentRectifyStorage {
  Future<Uint8List?> readSourceImageBytes(ScanPage page);

  Future<StoredRectifiedImage> saveRectifiedImage({
    required ScanPage page,
    required Uint8List imageBytes,
  });
}
