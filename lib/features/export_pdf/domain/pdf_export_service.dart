import 'package:scanner_app_mvp/features/export_pdf/domain/models/export_record.dart';

enum PdfExportQuality {
  high,
  standard,
  compressed;

  String get label {
    return switch (this) {
      PdfExportQuality.high => '高清',
      PdfExportQuality.standard => '标准',
      PdfExportQuality.compressed => '压缩',
    };
  }

  String get description {
    return switch (this) {
      PdfExportQuality.high => '保留更多图片细节',
      PdfExportQuality.standard => '清晰度和体积均衡',
      PdfExportQuality.compressed => '优先减小文件大小',
    };
  }
}

abstract class PdfExportService {
  Future<ExportRecord> exportDocument(
    String documentId, {
    required String fileName,
    bool includeOcrText = true,
    PdfExportQuality quality = PdfExportQuality.standard,
  });

  Future<List<ExportRecord>> getDocumentExports(String documentId);
}
