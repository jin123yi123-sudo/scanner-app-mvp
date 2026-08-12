import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/scan/domain/scan_filter_type.dart';
import 'package:scanner_app_mvp/features/scan/infrastructure/scan_filter_storage_contract.dart';

ScanFilterStorage createScanFilterStorage() {
  return _FileScanFilterStorage();
}

class _FileScanFilterStorage implements ScanFilterStorage {
  @override
  Future<Uint8List?> readOriginalImageBytes(ScanPage page) async {
    final imageBytes = page.correctedImageBytes ?? page.imageBytes;
    if (imageBytes != null) {
      return imageBytes;
    }

    final imagePath = page.correctedImagePath ?? page.originalImagePath;
    if (imagePath.startsWith('mock://') || imagePath.startsWith('memory://')) {
      return null;
    }

    final file = File(imagePath);
    if (!await file.exists()) {
      return null;
    }

    return file.readAsBytes();
  }

  @override
  Future<StoredScanFilterImage> saveFilteredImage({
    required ScanPage page,
    required ScanFilterType filterType,
    required Uint8List imageBytes,
  }) async {
    final documentsDirectory = await getApplicationDocumentsDirectory();
    final outputDirectory = Directory(
      path.join(
        documentsDirectory.path,
        'documents',
        page.documentId,
        'pages',
        'enhanced',
      ),
    );
    await outputDirectory.create(recursive: true);

    final timestamp = DateTime.now().microsecondsSinceEpoch;
    final outputFile = File(
      path.join(
        outputDirectory.path,
        '${page.id}_${filterType.code}_$timestamp.jpg',
      ),
    );
    await outputFile.writeAsBytes(imageBytes, flush: true);

    return StoredScanFilterImage(imagePath: outputFile.path);
  }
}
