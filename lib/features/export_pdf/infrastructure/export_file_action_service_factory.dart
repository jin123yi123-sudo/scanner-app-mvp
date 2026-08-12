import 'package:scanner_app_mvp/features/export_pdf/domain/export_file_action_service.dart';
import 'package:scanner_app_mvp/features/export_pdf/infrastructure/export_file_action_service_stub.dart'
    if (dart.library.io) 'package:scanner_app_mvp/features/export_pdf/infrastructure/export_file_action_service_io.dart';

ExportFileActionService createExportFileActionService() {
  return createPlatformExportFileActionService();
}
