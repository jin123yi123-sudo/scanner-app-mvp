import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/scan/infrastructure/document_rectify_storage_contract.dart';

DocumentRectifyStorage createDocumentRectifyStorage() {
  return _FileDocumentRectifyStorage();
}

class _FileDocumentRectifyStorage implements DocumentRectifyStorage {
  @override
  Future<Uint8List?> readSourceImageBytes(ScanPage page) async {
    final imageBytes = page.imageBytes;
    if (imageBytes != null) {
      return imageBytes;
    }

    final imagePath = page.originalImagePath;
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
  Future<StoredRectifiedImage> saveRectifiedImage({
    required ScanPage page,
    required Uint8List imageBytes,
  }) async {
    final documentsDirectory = await getApplicationDocumentsDirectory();
    final outputDirectory = Directory(
      path.join(
        documentsDirectory.path,
        'documents',
        page.documentId,
        'pages',
        'rectified',
      ),
    );
    await outputDirectory.create(recursive: true);

    final timestamp = DateTime.now().microsecondsSinceEpoch;
    final outputFile = File(
      path.join(outputDirectory.path, '${page.id}_rectified_$timestamp.jpg'),
    );
    await outputFile.writeAsBytes(imageBytes, flush: true);

    return StoredRectifiedImage(imagePath: outputFile.path);
  }
}
