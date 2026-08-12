import 'dart:typed_data';

import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/scan/domain/scan_filter_type.dart';

class StoredScanFilterImage {
  const StoredScanFilterImage({
    required this.imagePath,
    this.imageBytes,
  });

  final String imagePath;
  final Uint8List? imageBytes;
}

abstract class ScanFilterStorage {
  Future<Uint8List?> readOriginalImageBytes(ScanPage page);

  Future<StoredScanFilterImage> saveFilteredImage({
    required ScanPage page,
    required ScanFilterType filterType,
    required Uint8List imageBytes,
  });
}
