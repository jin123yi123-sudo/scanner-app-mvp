import 'package:flutter/foundation.dart';
import 'package:scanner_app_mvp/core/database/app_database.dart';
import 'package:scanner_app_mvp/features/documents/domain/repositories/document_repository.dart';
import 'package:scanner_app_mvp/features/documents/infrastructure/repositories/in_memory_document_repository.dart';
import 'package:scanner_app_mvp/features/documents/infrastructure/repositories/sqlite_document_repository.dart';
import 'package:scanner_app_mvp/features/export_pdf/domain/pdf_export_service.dart';
import 'package:scanner_app_mvp/features/export_pdf/domain/export_file_action_service.dart';
import 'package:scanner_app_mvp/features/export_pdf/infrastructure/export_file_action_service_factory.dart';
import 'package:scanner_app_mvp/features/export_pdf/infrastructure/pdf_export_service_factory.dart'
    if (dart.library.io) 'package:scanner_app_mvp/features/export_pdf/infrastructure/pdf_export_service_factory_io.dart';
import 'package:scanner_app_mvp/features/ocr/domain/ocr_service.dart';
import 'package:scanner_app_mvp/features/ocr/infrastructure/ocr_service_factory.dart'
    if (dart.library.io) 'package:scanner_app_mvp/features/ocr/infrastructure/ocr_service_factory_io.dart';
import 'package:scanner_app_mvp/features/scan/domain/document_rectify_service.dart';
import 'package:scanner_app_mvp/features/scan/domain/document_edge_detector.dart';
import 'package:scanner_app_mvp/features/scan/domain/image_picker_service.dart';
import 'package:scanner_app_mvp/features/scan/domain/scan_filter_service.dart';
import 'package:scanner_app_mvp/features/scan/domain/scanner_service.dart';
import 'package:scanner_app_mvp/features/scan/infrastructure/image_document_rectify_service.dart';
import 'package:scanner_app_mvp/features/scan/infrastructure/image_scan_filter_service.dart';
import 'package:scanner_app_mvp/features/scan/infrastructure/image_picker_scan_service.dart';
import 'package:scanner_app_mvp/features/scan/infrastructure/mock_scanner_service.dart';
import 'package:scanner_app_mvp/features/scan/infrastructure/simple_document_edge_detector.dart';

class AppDependencies {
  AppDependencies({
    required this.documentRepository,
    required this.scannerService,
    required this.imagePickerService,
    required this.documentRectifyService,
    required this.scanFilterService,
    required this.ocrService,
    required this.pdfExportService,
    required this.exportFileActionService,
  });

  factory AppDependencies.mock() {
    final documentRepository = kIsWeb
        ? InMemoryDocumentRepository.seeded()
        : SqliteDocumentRepository(AppDatabase());
    const DocumentEdgeDetector documentEdgeDetector =
        SimpleDocumentEdgeDetector();
    final scanFilterService = ImageScanFilterService();

    return AppDependencies(
      documentRepository: documentRepository,
      scannerService: MockScannerService(documentRepository),
      imagePickerService: ImagePickerScanService(
        documentRepository,
        documentEdgeDetector,
        scanFilterService: scanFilterService,
      ),
      documentRectifyService: ImageDocumentRectifyService(),
      scanFilterService: scanFilterService,
      ocrService: createOcrService(documentRepository),
      pdfExportService: createPdfExportService(documentRepository),
      exportFileActionService: createExportFileActionService(),
    );
  }

  final DocumentRepository documentRepository;
  final ScannerService scannerService;
  final ImagePickerService imagePickerService;
  final DocumentRectifyService documentRectifyService;
  final ScanFilterService scanFilterService;
  final OcrService ocrService;
  final PdfExportService pdfExportService;
  final ExportFileActionService exportFileActionService;
}
