import 'dart:typed_data';

import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/scan/domain/scan_filter_type.dart';
import 'package:scanner_app_mvp/features/scan/infrastructure/scan_filter_storage_contract.dart';

ScanFilterStorage createScanFilterStorage() {
  return _MemoryScanFilterStorage();
}

class _MemoryScanFilterStorage implements ScanFilterStorage {
  @override
  Future<Uint8List?> readOriginalImageBytes(ScanPage page) async {
    return page.correctedImageBytes ?? page.imageBytes;
  }

  @override
  Future<StoredScanFilterImage> saveFilteredImage({
    required ScanPage page,
    required ScanFilterType filterType,
    required Uint8List imageBytes,
  }) async {
    final timestamp = DateTime.now().microsecondsSinceEpoch;
    return StoredScanFilterImage(
      imagePath:
          'memory://scan_filters/${page.documentId}/${page.id}_${filterType.code}_$timestamp.jpg',
      imageBytes: imageBytes,
    );
  }
}
