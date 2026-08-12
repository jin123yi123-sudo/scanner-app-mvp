import 'package:scanner_app_mvp/features/documents/domain/repositories/document_repository.dart';
import 'package:scanner_app_mvp/features/export_pdf/domain/pdf_export_service.dart';
import 'package:scanner_app_mvp/features/export_pdf/infrastructure/real_pdf_export_service.dart';

PdfExportService createPdfExportService(
  DocumentRepository documentRepository,
) {
  return RealPdfExportService(documentRepository);
}
