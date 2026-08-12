import 'dart:typed_data';

class ScanPage {
  const ScanPage({
    required this.id,
    required this.documentId,
    required this.pageIndex,
    required this.originalImagePath,
    this.croppedImagePath,
    this.correctedImagePath,
    this.thumbnailPath,
    this.cropPointsJson,
    this.imageBytes,
    this.correctedImageBytes,
    this.enhancedImageBytes,
    this.rotationDegrees = 0,
    this.enhancementMode = 'none',
    this.scanStatus = 'cropped',
  });

  final String id;
  final String documentId;
  final int pageIndex;
  final String originalImagePath;
  final String? croppedImagePath;
  final String? correctedImagePath;
  final String? thumbnailPath;
  final String? cropPointsJson;
  final Uint8List? imageBytes;
  final Uint8List? correctedImageBytes;
  final Uint8List? enhancedImageBytes;
  final int rotationDegrees;
  final String enhancementMode;
  final String scanStatus;

  String get displayImagePath =>
      croppedImagePath ?? correctedImagePath ?? originalImagePath;

  Uint8List? get displayImageBytes =>
      enhancedImageBytes ?? correctedImageBytes ?? imageBytes;

  ScanPage copyWith({
    int? pageIndex,
    String? croppedImagePath,
    String? correctedImagePath,
    String? thumbnailPath,
    String? cropPointsJson,
    Uint8List? imageBytes,
    Uint8List? correctedImageBytes,
    Uint8List? enhancedImageBytes,
    int? rotationDegrees,
    String? enhancementMode,
    String? scanStatus,
    bool clearCorrectedImageBytes = false,
    bool clearEnhancedImageBytes = false,
  }) {
    return ScanPage(
      id: id,
      documentId: documentId,
      pageIndex: pageIndex ?? this.pageIndex,
      originalImagePath: originalImagePath,
      croppedImagePath: croppedImagePath ?? this.croppedImagePath,
      correctedImagePath: correctedImagePath ?? this.correctedImagePath,
      thumbnailPath: thumbnailPath ?? this.thumbnailPath,
      cropPointsJson: cropPointsJson ?? this.cropPointsJson,
      imageBytes: imageBytes ?? this.imageBytes,
      correctedImageBytes: clearCorrectedImageBytes
          ? null
          : correctedImageBytes ?? this.correctedImageBytes,
      enhancedImageBytes: clearEnhancedImageBytes
          ? null
          : enhancedImageBytes ?? this.enhancedImageBytes,
      rotationDegrees: rotationDegrees ?? this.rotationDegrees,
      enhancementMode: enhancementMode ?? this.enhancementMode,
      scanStatus: scanStatus ?? this.scanStatus,
    );
  }
}
