import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint, debugPrintStack;
import 'package:scanner_app_mvp/features/export_pdf/domain/export_file_action_service.dart';
import 'package:share_plus/share_plus.dart';

ExportFileActionService createPlatformExportFileActionService() {
  return IoExportFileActionService();
}

class IoExportFileActionService implements ExportFileActionService {
  @override
  Future<void> shareFile(String path) async {
    final file = File(path);
    final exists = await file.exists();
    final fileSize = exists ? await file.length() : 0;

    debugPrint('PDF share path=$path');
    debugPrint('PDF share file exists=$exists');
    debugPrint('PDF share file size=$fileSize');

    if (!exists) {
      debugPrint('PDF share failure: file does not exist');
      throw FileSystemException('PDF file does not exist', path);
    }

    try {
      final result = await SharePlus.instance.share(
        ShareParams(
          title: '分享 PDF',
          files: [XFile(path, mimeType: 'application/pdf')],
        ),
      );
      switch (result.status) {
        case ShareResultStatus.success:
          debugPrint('PDF share success: raw=${result.raw}');
        case ShareResultStatus.dismissed:
          debugPrint('PDF share dismissed by user');
        case ShareResultStatus.unavailable:
          debugPrint('PDF share completed, result unavailable');
      }
    } catch (error, stackTrace) {
      debugPrint('PDF share failure: $error');
      debugPrintStack(stackTrace: stackTrace);
      rethrow;
    }
  }
}
