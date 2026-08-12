import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/painting.dart' as painting;
import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/edit/domain/models/page_edit_operation.dart';
import 'package:scanner_app_mvp/features/edit/infrastructure/page_edit_render_service.dart';
import 'package:scanner_app_mvp/features/documents/domain/repositories/document_repository.dart';
import 'package:scanner_app_mvp/features/export_pdf/domain/models/export_record.dart';
import 'package:scanner_app_mvp/features/export_pdf/domain/pdf_export_service.dart';
import 'package:scanner_app_mvp/features/ocr/domain/models/ocr_result.dart';

class RealPdfExportService implements PdfExportService {
  RealPdfExportService(this._documentRepository);

  final DocumentRepository _documentRepository;
  static const _pageEditRenderService = PageEditRenderService();

  @override
  Future<ExportRecord> exportDocument(
    String documentId, {
    required String fileName,
    bool includeOcrText = true,
    PdfExportQuality quality = PdfExportQuality.standard,
  }) async {
    final document = await _documentRepository.getDocument(documentId);
    if (document == null) {
      throw StateError('Document not found: $documentId');
    }

    final now = DateTime.now();
    final exportId = 'export_${now.microsecondsSinceEpoch}';
    final normalizedFileName = _ensurePdfExtension(fileName);
    final pdfDocument = pw.Document();
    final pages = [...document.pages]
      ..sort((a, b) => a.pageIndex.compareTo(b.pageIndex));
    debugPrint('PDF export pages count=${pages.length}');
    debugPrint('PDF export quality=${quality.name}');
    final ocrResults = includeOcrText
        ? await _documentRepository.listOcrResults(document.id)
        : <OcrResult>[];
    final ocrResultsByPageId = {
      for (final result in ocrResults)
        if (_hasUsableOcrText(result)) result.pageId: result,
    };
    var exportedPageCount = 0;
    var includedOcrText = false;

    if (pages.isEmpty) {
      _addPlaceholderPage(
        pdfDocument,
        pageIndex: 0,
        message: 'No scan pages available.',
      );
      exportedPageCount = 1;
    } else {
      for (final page in pages) {
        await _addPageToPdf(pdfDocument, page, quality: quality);
        exportedPageCount += 1;

        final ocrResult = ocrResultsByPageId[page.id];
        if (ocrResult != null) {
          final addedTextPages = await _addOcrTextPages(
            pdfDocument,
            page: page,
            plainText: ocrResult.plainText,
          );
          exportedPageCount += addedTextPages;
          includedOcrText = includedOcrText || addedTextPages > 0;
        }
      }
    }

    final outputFile = await _createOutputFile(
      documentId: document.id,
      exportId: exportId,
      fileName: normalizedFileName,
    );
    final pdfBytes = await pdfDocument.save();
    await outputFile.writeAsBytes(pdfBytes, flush: true);
    final fileSizeBytes = await outputFile.length();
    final fileExists = await outputFile.exists();

    debugPrint('PDF export documentId=${document.id}');
    debugPrint('PDF export exportId=$exportId');
    debugPrint('PDF export pdfPath=${outputFile.path}');
    debugPrint('PDF export file exists=$fileExists');
    debugPrint('PDF export file size=$fileSizeBytes');
    debugPrint('PDF export generated PDF pages count=$exportedPageCount');
    if (!fileExists) {
      throw StateError('PDF file was not created: ${outputFile.path}');
    }

    final record = ExportRecord(
      id: exportId,
      documentId: document.id,
      fileName: normalizedFileName,
      filePath: outputFile.path,
      pageCount: pages.length,
      fileSizeBytes: fileSizeBytes,
      includeOcrText: includedOcrText,
      status: 'success',
      exportedAt: now,
    );

    await _documentRepository.saveExportRecord(record);
    debugPrint('PDF export ExportRecord insert/update 已完成: ${record.id}');
    await _documentRepository.updateDocument(
      document.copyWith(
        latestExportRecordId: record.id,
        status: 'exported',
        updatedAt: now,
      ),
    );
    final persistedRecords =
        await _documentRepository.listExportRecords(document.id);
    debugPrint(
      'PDF export 重新读取到的 export records 数量=${persistedRecords.length}',
    );
    if (!persistedRecords.any((item) => item.id == record.id)) {
      throw StateError('ExportRecord was not persisted: ${record.id}');
    }

    return record;
  }

  @override
  Future<List<ExportRecord>> getDocumentExports(String documentId) {
    return _documentRepository.listExportRecords(documentId);
  }

  Future<void> _addPageToPdf(
    pw.Document pdfDocument,
    ScanPage page, {
    required PdfExportQuality quality,
  }) async {
    final imageBytes = await _readImageBytes(page);
    final editOperations =
        await _documentRepository.listPageEditOperations(page.id);
    pw.Font? watermarkFont;
    if (editOperations.any(
      (operation) => operation.type == PageEditOperationType.watermark,
    )) {
      watermarkFont = pw.Font.ttf(
        await rootBundle.load('assets/fonts/NotoSansSC-VF.ttf'),
      );
    }
    if (imageBytes == null) {
      debugPrint(
        'PDF export skipped missing page file: '
        'pageId=${page.id}, pageIndex=${page.pageIndex}; placeholder added',
      );
      _addPlaceholderPage(
        pdfDocument,
        pageIndex: page.pageIndex,
        message: 'Image file is unavailable for this page.',
      );
      return;
    }

    try {
      final renderedImageBytes = await _pageEditRenderService.renderPage(
            page.copyWith(imageBytes: imageBytes),
            editOperations,
            signatureResolver: (snapshotPath) async {
              final snapshot = File(snapshotPath);
              if (!await snapshot.exists()) {
                throw StateError('Signature snapshot does not exist');
              }
              return snapshot.readAsBytes();
            },
            onSignatureFailure: (snapshotPath, error) => debugPrint(
              'PDF export signature skipped: path=$snapshotPath, error=$error',
            ),
          ) ??
          imageBytes;
      final optimizedImageBytes = _optimizeImageBytes(
        renderedImageBytes,
        quality: quality,
      );
      final image = pw.MemoryImage(optimizedImageBytes);
      pdfDocument.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(24),
          build: (context) {
            return pw.Stack(
              children: [
                pw.Positioned.fill(
                  child: pw.Image(image, fit: pw.BoxFit.contain),
                ),
                ..._pdfEditOverlays(editOperations, watermarkFont),
              ],
            );
          },
        ),
      );
    } catch (_) {
      _addPlaceholderPage(
        pdfDocument,
        pageIndex: page.pageIndex,
        message: 'Image could not be embedded in the PDF.',
      );
    }
  }

  List<pw.Widget> _pdfEditOverlays(
    List<PageEditOperation> operations,
    pw.Font? watermarkFont,
  ) {
    return operations
        .where(
      (operation) => operation.type == PageEditOperationType.watermark,
    )
        .map((operation) {
      final payload = operation.payload;
      final text = payload['text']?.toString() ?? '';
      final opacity =
          ((payload['opacity'] as num?)?.toDouble() ?? 0.35).clamp(0.0, 1.0);
      final y = ((payload['y'] as num?)?.toDouble() ?? 0.88).clamp(0.05, 0.95);
      return pw.Positioned(
        left: 24,
        right: 24,
        top: PdfPageFormat.a4.availableHeight * y - 14,
        child: pw.Opacity(
          opacity: opacity,
          child: pw.Text(
            text,
            textAlign: pw.TextAlign.center,
            style: pw.TextStyle(
              font: watermarkFont,
              color: PdfColors.red,
              fontSize: 22,
            ),
          ),
        ),
      );
    }).toList();
  }

  Future<int> _addOcrTextPages(
    pw.Document pdfDocument, {
    required ScanPage page,
    required String plainText,
  }) async {
    final trimmedText = plainText.trim();
    if (trimmedText.isEmpty) {
      return 0;
    }

    final chunks = _splitText(trimmedText, maxChunkLength: 700);
    var addedPageCount = 0;
    for (var index = 0; index < chunks.length; index += 1) {
      final renderedPageBytes = await _renderOcrTextPage(
        pageIndex: page.pageIndex,
        plainText: chunks[index],
        partIndex: index + 1,
        partCount: chunks.length,
      );
      if (renderedPageBytes == null) {
        continue;
      }

      final textPageImage = pw.MemoryImage(renderedPageBytes);
      pdfDocument.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.zero,
          build: (context) {
            return pw.Center(
              child: pw.Image(
                textPageImage,
                fit: pw.BoxFit.contain,
              ),
            );
          },
        ),
      );
      addedPageCount += 1;
    }

    return addedPageCount;
  }

  // Render OCR text as an image so CJK text stays readable without bundling a PDF font in MVP.
  Future<Uint8List?> _renderOcrTextPage({
    required int pageIndex,
    required String plainText,
    required int partIndex,
    required int partCount,
  }) async {
    try {
      final pageNumber = pageIndex + 1;
      const pagePixelWidth = 1240;
      const pagePixelHeight = 1754;
      const pageWidth = 1240.0;
      const pageHeight = 1754.0;
      const margin = 88.0;
      const titleHeight = 64.0;
      const subtitleHeight = 42.0;
      const bodyTop = margin + titleHeight + subtitleHeight + 32;
      const bodyWidth = pageWidth - margin * 2;

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final backgroundPaint = ui.Paint()..color = const ui.Color(0xFFFFFFFF);
      canvas.drawRect(
        const ui.Rect.fromLTWH(0, 0, pageWidth, pageHeight),
        backgroundPaint,
      );

      final titlePainter = painting.TextPainter(
        text: const painting.TextSpan(
          text: '识别文字',
          style: painting.TextStyle(
            color: ui.Color(0xFF0F172A),
            fontSize: 42,
            fontWeight: painting.FontWeight.w800,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout(maxWidth: bodyWidth);
      titlePainter.paint(canvas, const ui.Offset(margin, margin));

      final subtitle = partCount == 1
          ? '第$pageNumber页'
          : '第$pageNumber页 · 第$partIndex/$partCount部分';
      final subtitlePainter = painting.TextPainter(
        text: painting.TextSpan(
          text: subtitle,
          style: const painting.TextStyle(
            color: ui.Color(0xFF64748B),
            fontSize: 24,
            fontWeight: painting.FontWeight.w600,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout(maxWidth: bodyWidth);
      subtitlePainter.paint(
        canvas,
        const ui.Offset(margin, margin + titleHeight),
      );

      final bodyBackgroundPaint = ui.Paint()
        ..color = const ui.Color(0xFFF8FAFC)
        ..style = ui.PaintingStyle.fill;
      final borderPaint = ui.Paint()
        ..color = const ui.Color(0xFFCBD5E1)
        ..style = ui.PaintingStyle.stroke
        ..strokeWidth = 2;
      final bodyRect = ui.RRect.fromRectAndRadius(
        const ui.Rect.fromLTWH(
          margin,
          bodyTop,
          bodyWidth,
          pageHeight - bodyTop - margin,
        ),
        const ui.Radius.circular(18),
      );
      canvas
        ..drawRRect(bodyRect, bodyBackgroundPaint)
        ..drawRRect(bodyRect, borderPaint);

      final bodyPainter = painting.TextPainter(
        text: painting.TextSpan(
          text: plainText,
          style: const painting.TextStyle(
            color: ui.Color(0xFF0F172A),
            fontSize: 28,
            height: 1.45,
          ),
        ),
        maxLines: 34,
        ellipsis: '...',
        textDirection: ui.TextDirection.ltr,
      )..layout(maxWidth: bodyWidth - 48);
      bodyPainter.paint(canvas, const ui.Offset(margin + 24, bodyTop + 24));

      final picture = recorder.endRecording();
      final image = await picture.toImage(pagePixelWidth, pagePixelHeight);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);

      return byteData?.buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List?> _readImageBytes(ScanPage page) async {
    final imageBytes = page.displayImageBytes;
    if (imageBytes != null) {
      return imageBytes;
    }

    final imagePath = page.displayImagePath;
    if (imagePath.startsWith('mock://') || imagePath.startsWith('memory://')) {
      return null;
    }

    final file = File(imagePath);
    if (!await file.exists()) {
      return null;
    }

    return file.readAsBytes();
  }

  Uint8List _optimizeImageBytes(
    Uint8List imageBytes, {
    required PdfExportQuality quality,
  }) {
    try {
      final decodedImage = img.decodeImage(imageBytes);
      if (decodedImage == null) {
        return imageBytes;
      }

      final settings = _PdfImageQualitySettings.fromQuality(quality);
      final longestSide = math.max(decodedImage.width, decodedImage.height);
      final needsResize = longestSide > settings.maxImageDimension;
      final outputImage = needsResize
          ? img.copyResize(
              decodedImage,
              width: decodedImage.width >= decodedImage.height
                  ? settings.maxImageDimension
                  : null,
              height: decodedImage.height > decodedImage.width
                  ? settings.maxImageDimension
                  : null,
              interpolation: img.Interpolation.average,
            )
          : decodedImage;
      final encodedBytes = Uint8List.fromList(
        img.encodeJpg(outputImage, quality: settings.jpegQuality),
      );
      debugPrint(
        'PDF export image optimized: '
        'quality=${quality.name}, '
        'input=${decodedImage.width}x${decodedImage.height}, '
        'output=${outputImage.width}x${outputImage.height}, '
        'bytes=${imageBytes.length}->${encodedBytes.length}',
      );
      return encodedBytes;
    } catch (error) {
      debugPrint('PDF export image optimization skipped: $error');
      return imageBytes;
    }
  }

  void _addPlaceholderPage(
    pw.Document pdfDocument, {
    required int pageIndex,
    required String message,
  }) {
    pdfDocument.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(40),
        build: (context) {
          return pw.Center(
            child: pw.Column(
              mainAxisSize: pw.MainAxisSize.min,
              children: [
                pw.Text(
                  'Scan page ${pageIndex + 1}',
                  style: const pw.TextStyle(
                    fontSize: 22,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 12),
                pw.Text(message),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<File> _createOutputFile({
    required String documentId,
    required String exportId,
    required String fileName,
  }) async {
    final documentsDirectory = await getApplicationDocumentsDirectory();
    final exportDirectory = Directory(
      path.join(
        documentsDirectory.path,
        'documents',
        documentId,
        'exports',
      ),
    );
    await exportDirectory.create(recursive: true);

    return File(
      path.join(
        exportDirectory.path,
        '${exportId}_${_sanitizeFileName(fileName)}',
      ),
    );
  }

  String _ensurePdfExtension(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      return 'scan_document.pdf';
    }
    return trimmed.toLowerCase().endsWith('.pdf') ? trimmed : '$trimmed.pdf';
  }

  String _sanitizeFileName(String value) {
    final sanitized = value.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_').trim();
    return sanitized.isEmpty ? 'scan_document.pdf' : sanitized;
  }

  bool _hasUsableOcrText(OcrResult result) {
    return result.status == 'success' && result.plainText.trim().isNotEmpty;
  }

  List<String> _splitText(String value, {required int maxChunkLength}) {
    if (value.length <= maxChunkLength) {
      return [value];
    }

    final chunks = <String>[];
    var start = 0;
    while (start < value.length) {
      var end = start + maxChunkLength;
      if (end >= value.length) {
        chunks.add(value.substring(start));
        break;
      }

      final lineBreak = value.lastIndexOf('\n', end);
      if (lineBreak > start + maxChunkLength ~/ 2) {
        end = lineBreak + 1;
      }

      chunks.add(value.substring(start, end).trimRight());
      start = end;
    }

    return chunks.where((chunk) => chunk.trim().isNotEmpty).toList();
  }
}

class _PdfImageQualitySettings {
  const _PdfImageQualitySettings({
    required this.maxImageDimension,
    required this.jpegQuality,
  });

  final int maxImageDimension;
  final int jpegQuality;

  factory _PdfImageQualitySettings.fromQuality(PdfExportQuality quality) {
    return switch (quality) {
      PdfExportQuality.high => const _PdfImageQualitySettings(
          maxImageDimension: 2600,
          jpegQuality: 94,
        ),
      PdfExportQuality.standard => const _PdfImageQualitySettings(
          maxImageDimension: 1800,
          jpegQuality: 86,
        ),
      PdfExportQuality.compressed => const _PdfImageQualitySettings(
          maxImageDimension: 1200,
          jpegQuality: 72,
        ),
    };
  }
}
