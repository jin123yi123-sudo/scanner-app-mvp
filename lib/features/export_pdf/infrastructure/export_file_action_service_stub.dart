import 'package:flutter/foundation.dart' show debugPrint;
import 'package:scanner_app_mvp/features/export_pdf/domain/export_file_action_service.dart';

ExportFileActionService createPlatformExportFileActionService() {
  return StubExportFileActionService();
}

class StubExportFileActionService implements ExportFileActionService {
  @override
  Future<void> shareFile(String path) async {
    debugPrint('PDF share unsupported on this platform: $path');
    throw UnsupportedError('当前平台暂不支持分享 PDF');
  }
}
