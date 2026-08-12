import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show debugPrint, debugPrintStack, kIsWeb;
import 'package:image_picker/image_picker.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/document.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/documents/domain/repositories/document_repository.dart';
import 'package:scanner_app_mvp/features/scan/domain/document_edge_detector.dart';
import 'package:scanner_app_mvp/features/scan/domain/image_picker_service.dart';
import 'package:scanner_app_mvp/features/scan/domain/scan_filter_service.dart';
import 'package:scanner_app_mvp/features/scan/domain/scan_filter_type.dart';

class ImagePickerScanService implements ImagePickerService {
  ImagePickerScanService(
    this._documentRepository,
    this._documentEdgeDetector, {
    required ScanFilterService scanFilterService,
    ImagePicker? imagePicker,
  })  : _scanFilterService = scanFilterService,
        _imagePicker = imagePicker ?? ImagePicker();

  final DocumentRepository _documentRepository;
  final DocumentEdgeDetector _documentEdgeDetector;
  final ScanFilterService _scanFilterService;
  final ImagePicker _imagePicker;
  static const double _autoEdgeHorizontalSafetyMarginFraction = 0.045;
  static const double _autoEdgeVerticalSafetyMarginFraction = 0.045;
  static const double _autoEdgeBottomSafetyMarginFraction = 0.065;
  static const double _autoEdgeMinSafetyMarginPixels = 10;

  @override
  Future<Document?> pickImageAsDocument() {
    return _pickImageAsDocument(
      source: ImageSource.gallery,
      sourceTag: 'image_picker',
      memoryFolderName: 'picked_images',
      fallbackTitlePrefix: '选择图片',
    );
  }

  @override
  Future<Document?> captureImageAsDocument() {
    if (kIsWeb) {
      throw UnsupportedError(
          'Web camera capture is not supported in this MVP.');
    }

    return _pickImageAsDocument(
      source: ImageSource.camera,
      sourceTag: 'camera',
      memoryFolderName: 'camera_images',
      fallbackTitlePrefix: '拍照扫描',
    );
  }

  @override
  Future<Document?> pickImageAsPage(String documentId) {
    return _appendImageToDocument(
      documentId: documentId,
      source: ImageSource.gallery,
      sourceTag: 'image_picker',
      memoryFolderName: 'picked_images',
    );
  }

  @override
  Future<Document?> captureImageAsPage(String documentId) {
    if (kIsWeb) {
      throw UnsupportedError(
        'Web camera capture is not supported in this MVP.',
      );
    }

    return _appendImageToDocument(
      documentId: documentId,
      source: ImageSource.camera,
      sourceTag: 'camera',
      memoryFolderName: 'camera_images',
    );
  }

  Future<Document?> _pickImageAsDocument({
    required ImageSource source,
    required String sourceTag,
    required String memoryFolderName,
    required String fallbackTitlePrefix,
  }) async {
    final pickedImage = await _imagePicker.pickImage(source: source);

    if (pickedImage == null) {
      return null;
    }

    final now = DateTime.now();
    final documentId = 'doc_${sourceTag}_${now.microsecondsSinceEpoch}';
    final pageId = '${documentId}_page_1';
    final page = await _createScanPage(
      pickedImage: pickedImage,
      documentId: documentId,
      pageId: pageId,
      pageIndex: 0,
      sourceTag: sourceTag,
      memoryFolderName: memoryFolderName,
    );

    final document = Document(
      id: documentId,
      title: _documentTitleFromName(
        pickedImage.name,
        now,
        fallbackTitlePrefix,
      ),
      pages: [page],
      createdAt: now,
      updatedAt: now,
      status: 'ready',
    );

    await _documentRepository.saveDocument(document);
    return document;
  }

  Future<Document?> _appendImageToDocument({
    required String documentId,
    required ImageSource source,
    required String sourceTag,
    required String memoryFolderName,
  }) async {
    debugPrint('Add page start: documentId=$documentId, source=$sourceTag');

    try {
      final document = await _documentRepository.getDocument(documentId);
      if (document == null) {
        throw StateError('Document not found: $documentId');
      }

      final pickedImage = await _imagePicker.pickImage(source: source);
      if (pickedImage == null) {
        debugPrint('Add page cancelled: documentId=$documentId');
        return null;
      }

      final now = DateTime.now();
      var nextPageIndex = 0;
      for (final page in document.pages) {
        if (page.pageIndex >= nextPageIndex) {
          nextPageIndex = page.pageIndex + 1;
        }
      }
      final pageId = '${document.id}_page_${now.microsecondsSinceEpoch}';
      final newPage = await _createScanPage(
        pickedImage: pickedImage,
        documentId: document.id,
        pageId: pageId,
        pageIndex: nextPageIndex,
        sourceTag: sourceTag,
        memoryFolderName: memoryFolderName,
      );
      final updatedDocument = document.copyWith(
        pages: [...document.pages, newPage],
        updatedAt: now,
        status: 'ready',
      );

      await _documentRepository.updateDocument(updatedDocument);
      debugPrint('Add page success: documentId=${document.id}');
      debugPrint('Add page new pageId=${newPage.id}');
      debugPrint('Add page pages count=${updatedDocument.pages.length}');
      return updatedDocument;
    } catch (error, stackTrace) {
      debugPrint('Add page failed: documentId=$documentId, error=$error');
      debugPrintStack(stackTrace: stackTrace);
      rethrow;
    }
  }

  Future<ScanPage> _createScanPage({
    required XFile pickedImage,
    required String documentId,
    required String pageId,
    required int pageIndex,
    required String sourceTag,
    required String memoryFolderName,
  }) async {
    Uint8List? sourceImageBytes;
    try {
      sourceImageBytes = await pickedImage.readAsBytes();
    } catch (error) {
      debugPrint(
          'Document edge fallback reason=image bytes unavailable: $error');
      if (kIsWeb) {
        rethrow;
      }
    }
    final imageBytes = kIsWeb ? sourceImageBytes : null;
    final imagePath = kIsWeb
        ? 'memory://$memoryFolderName/$documentId/${pickedImage.name}'
        : pickedImage.path;
    final cropPointsJson = await _detectCropPoints(
      imageBytes: sourceImageBytes,
      sourceTag: sourceTag,
    );

    final rawPage = ScanPage(
      id: pageId,
      documentId: documentId,
      pageIndex: pageIndex,
      originalImagePath: imagePath,
      croppedImagePath: imagePath,
      thumbnailPath: imagePath,
      cropPointsJson: cropPointsJson,
      imageBytes: imageBytes,
      enhancementMode: ScanFilterType.original.code,
      scanStatus: 'captured',
    );

    try {
      final filteredPage = await _scanFilterService.applyFilter(
        rawPage,
        filterType: ScanFilterType.colorScan,
      );
      debugPrint(
        'Default filter applied: pageId=${filteredPage.id}, '
        'pageIndex=${filteredPage.pageIndex}, '
        'enhancementMode=${filteredPage.enhancementMode}',
      );
      return filteredPage;
    } catch (error, stackTrace) {
      debugPrint(
        'Default color scan apply failed: '
        'pageId=$pageId, pageIndex=$pageIndex, error=$error',
      );
      debugPrintStack(stackTrace: stackTrace);
      return rawPage;
    }
  }

  Future<String> _detectCropPoints({
    required Uint8List? imageBytes,
    required String sourceTag,
  }) async {
    if (imageBytes == null || imageBytes.isEmpty) {
      debugPrint('Document edge fallback reason=no readable image bytes');
      return '{"source":"$sourceTag","status":"not_cropped"}';
    }

    try {
      final detection = await _documentEdgeDetector.detect(
        imageBytes: imageBytes,
      );
      if (detection != null) {
        final expandedDetection = detection.expandSafetyMargin(
          horizontalFraction: _autoEdgeHorizontalSafetyMarginFraction,
          verticalFraction: _autoEdgeVerticalSafetyMarginFraction,
          bottomFraction: _autoEdgeBottomSafetyMarginFraction,
          minPixelMargin: _autoEdgeMinSafetyMarginPixels,
        );
        debugPrint(
          'Document edge safety margin applied: '
          'horizontal=$_autoEdgeHorizontalSafetyMarginFraction, '
          'vertical=$_autoEdgeVerticalSafetyMarginFraction, '
          'bottom=$_autoEdgeBottomSafetyMarginFraction, '
          'minPixels=$_autoEdgeMinSafetyMarginPixels, '
          'points=${expandedDetection.orderedPoints}',
        );
        return expandedDetection.toCropPointsJson();
      }
    } catch (error, stackTrace) {
      debugPrint('Document edge fallback reason=detector exception: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
    return '{"source":"$sourceTag","status":"not_cropped"}';
  }

  String _documentTitleFromName(
    String fileName,
    DateTime fallbackTime,
    String fallbackTitlePrefix,
  ) {
    final trimmed = fileName.trim();
    if (trimmed.isEmpty) {
      return '${fallbackTitlePrefix}_${_formatTime(fallbackTime)}';
    }

    final lastDotIndex = trimmed.lastIndexOf('.');
    if (lastDotIndex <= 0) {
      return trimmed;
    }

    return trimmed.substring(0, lastDotIndex);
  }

  String _formatTime(DateTime value) {
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    final second = value.second.toString().padLeft(2, '0');
    return '$hour$minute$second';
  }
}
