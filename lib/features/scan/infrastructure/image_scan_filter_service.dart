import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:image/image.dart' as img;
import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/scan/domain/scan_filter_service.dart';
import 'package:scanner_app_mvp/features/scan/domain/scan_filter_type.dart';
import 'package:scanner_app_mvp/features/scan/infrastructure/paper_quality_analyzer.dart';
import 'package:scanner_app_mvp/features/scan/infrastructure/scan_filter_storage_contract.dart';
import 'package:scanner_app_mvp/features/scan/infrastructure/scan_filter_storage_stub.dart'
    if (dart.library.io) 'package:scanner_app_mvp/features/scan/infrastructure/scan_filter_storage_io.dart';

class ImageScanFilterService implements ScanFilterService {
  ImageScanFilterService({
    ScanFilterStorage? storage,
  }) : _storage = storage ?? createScanFilterStorage();

  final ScanFilterStorage _storage;

  @override
  Future<ScanPage> applyFilter(
    ScanPage page, {
    required ScanFilterType filterType,
  }) async {
    if (filterType == ScanFilterType.original) {
      return page.copyWith(
        croppedImagePath: page.correctedImagePath ?? page.originalImagePath,
        enhancementMode: filterType.code,
        clearEnhancedImageBytes: true,
      );
    }

    final sourceBytes = await _storage.readOriginalImageBytes(page);
    if (sourceBytes == null) {
      throw StateError('Source image is unavailable.');
    }

    final decodedImage = img.decodeImage(sourceBytes);
    if (decodedImage == null) {
      throw StateError('Source image could not be decoded.');
    }

    var appliedFilterType = filterType;
    img.Image filteredImage;
    try {
      filteredImage = _applyFilter(decodedImage, filterType);
    } catch (error) {
      if (filterType != ScanFilterType.colorScan) {
        rethrow;
      }

      debugPrint(
        'Color scan filter failed, falling back to enhance: $error',
      );
      appliedFilterType = ScanFilterType.enhance;
      filteredImage = _applyFilter(decodedImage, appliedFilterType);
    }

    final outputBytes = Uint8List.fromList(
      img.encodeJpg(filteredImage, quality: 92),
    );
    final storedImage = await _storage.saveFilteredImage(
      page: page,
      filterType: appliedFilterType,
      imageBytes: outputBytes,
    );

    return page.copyWith(
      croppedImagePath: storedImage.imagePath,
      enhancedImageBytes: storedImage.imageBytes,
      enhancementMode: appliedFilterType.code,
      scanStatus: 'enhanced',
      clearEnhancedImageBytes: storedImage.imageBytes == null,
    );
  }

  img.Image _applyFilter(img.Image source, ScanFilterType filterType) {
    final workingImage = img.Image.from(source);

    return switch (filterType) {
      ScanFilterType.original => workingImage,
      ScanFilterType.colorScan => _applyColorScanFilter(workingImage),
      ScanFilterType.grayscale => img.grayscale(workingImage),
      ScanFilterType.blackWhite => img.luminanceThreshold(
          img.grayscale(workingImage),
          threshold: 0.58,
        ),
      ScanFilterType.enhance => _applyEnhanceFilter(workingImage),
    };
  }

  img.Image _applyEnhanceFilter(img.Image source) {
    return img.adjustColor(
      source,
      brightness: 1.04,
      contrast: 1.18,
      saturation: 1.06,
    );
  }

  img.Image _applyColorScanFilter(img.Image source) {
    const paperQualityAnalyzer = PaperQualityAnalyzer();
    paperQualityAnalyzer.analyze(source).debugLog('Color scan input');

    final whiteBalance = _estimateWhiteBalance(source);
    final balancedSource = _applyWhiteBalance(source, whiteBalance);
    final enhancedBase = _applyEnhanceFilter(balancedSource);
    final illuminationField = _IlluminationField.fromImage(enhancedBase);
    final targetPaperLuminance = whiteBalance.targetPaperLuminance;
    final processed = img.Image.from(enhancedBase);
    debugPrint(
      'Color scan white balance: '
      'rGain=${whiteBalance.rGain.toStringAsFixed(3)}, '
      'gGain=${whiteBalance.gGain.toStringAsFixed(3)}, '
      'bGain=${whiteBalance.bGain.toStringAsFixed(3)}, '
      'targetPaper=${targetPaperLuminance.toStringAsFixed(1)}',
    );

    for (final pixel in processed) {
      final x = pixel.x;
      final y = pixel.y;
      final balancedStats = _PixelStats.fromColor(
        balancedSource.getPixel(x, y),
      );
      final baseStats = _PixelStats.fromColor(enhancedBase.getPixel(x, y));
      final localBackgroundLuminance = illuminationField.sample(x, y);
      final shadowLift = _shadowLift(
        localBackgroundLuminance: localBackgroundLuminance,
        targetPaperLuminance: targetPaperLuminance,
      );
      final isNearEdge = _isNearImageEdge(
        x,
        y,
        processed.width,
        processed.height,
        fraction: 0.035,
      );

      if (_hasCoolPaperCast(balancedStats) || _hasCoolPaperCast(baseStats)) {
        final edgeStrength = _edgeStrength(enhancedBase, x, y);
        if (_isBlueGrayBackgroundArtifact(
          balancedStats: balancedStats,
          baseStats: baseStats,
          isNearEdge: isNearEdge,
          edgeStrength: edgeStrength,
        )) {
          final cleaned = _cleanPaperBackground(
            baseStats,
            balancedStats,
            shadowLift,
            targetPaperLuminance,
          );
          pixel
            ..r = cleaned.r
            ..g = cleaned.g
            ..b = cleaned.b;
          continue;
        }
      }

      if (_isColorDetail(balancedStats)) {
        final preserved = _preserveColor(
          baseStats,
          balancedStats,
          shadowLift,
          targetPaperLuminance,
        );
        pixel
          ..r = preserved.r
          ..g = preserved.g
          ..b = preserved.b;
        continue;
      }

      if (_isPaperLike(balancedStats, baseStats)) {
        final cleaned = _cleanPaperBackground(
          baseStats,
          balancedStats,
          shadowLift,
          targetPaperLuminance,
        );
        pixel
          ..r = cleaned.r
          ..g = cleaned.g
          ..b = cleaned.b;
        continue;
      }

      final boosted = _boostNeutralText(
        baseStats,
        balancedStats,
        localBackgroundLuminance,
        shadowLift,
      );
      pixel
        ..r = boosted.r
        ..g = boosted.g
        ..b = boosted.b;
    }

    final smoothed = _smoothBackgroundNoise(processed);
    final sharpened = _applySelectiveSharpen(smoothed);
    final neutralized = _neutralizePaperColorCast(
      sharpened,
      targetPaperLuminance: targetPaperLuminance,
    );
    paperQualityAnalyzer.analyze(neutralized).debugLog('Color scan output');
    return neutralized;
  }

  img.Image _applyWhiteBalance(img.Image source, _WhiteBalance whiteBalance) {
    final balanced = img.Image.from(source);

    for (final pixel in balanced) {
      pixel
        ..r = _clampToByte(pixel.r * whiteBalance.rGain)
        ..g = _clampToByte(pixel.g * whiteBalance.gGain)
        ..b = _clampToByte(pixel.b * whiteBalance.bGain);
    }

    return balanced;
  }

  _WhiteBalance _estimateWhiteBalance(img.Image source) {
    var weightedRed = 0.0;
    var weightedGreen = 0.0;
    var weightedBlue = 0.0;
    var totalWeight = 0.0;

    for (final pixel in source) {
      final stats = _PixelStats.fromColor(pixel);
      if (!_isInSamplingSafeArea(
            pixel.x,
            pixel.y,
            source.width,
            source.height,
          ) ||
          stats.saturation > 0.22 ||
          stats.luminance < 156 ||
          _hasCoolPaperCast(stats)) {
        continue;
      }

      final brightnessWeight = _normalize(
        stats.luminance,
        min: 150,
        max: 255,
      );
      final neutralityWeight = 1.0 -
          _normalize(
            stats.saturation,
            min: 0,
            max: 0.24,
          );
      final weight = 0.2 + brightnessWeight * 0.55 + neutralityWeight * 0.25;
      weightedRed += stats.r * weight;
      weightedGreen += stats.g * weight;
      weightedBlue += stats.b * weight;
      totalWeight += weight;
    }

    if (totalWeight <= 0.0) {
      return const _WhiteBalance(
        rGain: 1.0,
        gGain: 1.0,
        bGain: 1.0,
        targetPaperLuminance: 236,
      );
    }

    final averageRed = weightedRed / totalWeight;
    final averageGreen = weightedGreen / totalWeight;
    final averageBlue = weightedBlue / totalWeight;
    final neutralTarget =
        ((averageRed + averageGreen + averageBlue) / 3).clamp(214.0, 242.0);
    final targetPaperLuminance = (neutralTarget + 4).clamp(228.0, 242.0);

    return _WhiteBalance(
      rGain: (neutralTarget / math.max(averageRed, 1.0)).clamp(0.88, 1.14),
      gGain: (neutralTarget / math.max(averageGreen, 1.0)).clamp(0.88, 1.14),
      bGain: (neutralTarget / math.max(averageBlue, 1.0)).clamp(0.88, 1.12),
      targetPaperLuminance: targetPaperLuminance,
    );
  }

  bool _isColorDetail(_PixelStats stats) {
    if (stats.luminance <= 24 || stats.luminance >= 246) {
      return false;
    }
    if (_isStampOrSignatureColor(stats)) {
      return true;
    }
    return stats.saturation >= 0.30 && stats.chroma >= 28;
  }

  bool _isPaperLike(_PixelStats balancedStats, _PixelStats baseStats) {
    if (_isStampOrSignatureColor(balancedStats)) {
      return false;
    }

    return balancedStats.saturation <= 0.30 &&
        balancedStats.chroma <= 52 &&
        baseStats.luminance >= 88;
  }

  double _shadowLift({
    required double localBackgroundLuminance,
    required double targetPaperLuminance,
  }) {
    final lift = (targetPaperLuminance - localBackgroundLuminance) * 0.48;
    return lift.clamp(0.0, 32.0);
  }

  _Rgb _preserveColor(
    _PixelStats baseStats,
    _PixelStats balancedStats,
    double shadowLift,
    double targetPaperLuminance,
  ) {
    final isStampOrSignature = _isStampOrSignatureColor(balancedStats);
    final preserveAmount = isStampOrSignature
        ? 0.82
        : balancedStats.saturation >= 0.42
            ? 0.66
            : 0.52;
    final brightnessLift = math.min(
      shadowLift * (isStampOrSignature ? 0.18 : 0.32),
      isStampOrSignature
          ? 6.0
          : targetPaperLuminance > 236
              ? 10.0
              : 8.0,
    );
    final multiplier =
        1.0 + shadowLift / 255 * (isStampOrSignature ? 0.04 : 0.09);
    final red =
        _lerp(baseStats.r, balancedStats.r * multiplier, preserveAmount) +
            brightnessLift;
    final green =
        _lerp(baseStats.g, balancedStats.g * multiplier, preserveAmount) +
            brightnessLift;
    final blue =
        _lerp(baseStats.b, balancedStats.b * multiplier, preserveAmount) +
            brightnessLift;

    return _saturateColor(
      r: red,
      g: green,
      b: blue,
      amount: isStampOrSignature ? 1.10 : 1.04,
    );
  }

  _Rgb _cleanPaperBackground(
    _PixelStats baseStats,
    _PixelStats balancedStats,
    double shadowLift,
    double targetPaperLuminance,
  ) {
    final lowSaturationStrength = 1.0 -
        _normalize(
          balancedStats.saturation,
          min: 0,
          max: 0.24,
        );
    final brightnessStrength = _normalize(
      baseStats.luminance,
      min: 100,
      max: 255,
    );
    final neutralizeAmount =
        (0.26 + lowSaturationStrength * 0.42).clamp(0.0, 0.86);
    final whitenStrength = (0.22 +
            brightnessStrength * 0.22 +
            lowSaturationStrength * 0.24 +
            _normalize(shadowLift, min: 0, max: 32) * 0.16)
        .clamp(0.0, 0.72);
    final liftedAverage = math.min(
      baseStats.average + shadowLift * 1.15 + brightnessStrength * 8,
      targetPaperLuminance + 10,
    );

    final neutralRed = _lerp(baseStats.r, liftedAverage, neutralizeAmount);
    final neutralGreen = _lerp(baseStats.g, liftedAverage, neutralizeAmount);
    final neutralBlue = _lerp(baseStats.b, liftedAverage, neutralizeAmount);
    final targetWhite = math.min(targetPaperLuminance + 8, 250.0);

    return _neutralizeCoolPaperRgb(_Rgb(
      r: _clampToByte(_lerp(neutralRed, targetWhite, whitenStrength)),
      g: _clampToByte(_lerp(neutralGreen, targetWhite, whitenStrength)),
      b: _clampToByte(_lerp(neutralBlue, targetWhite, whitenStrength)),
    ));
  }

  _Rgb _boostNeutralText(
    _PixelStats baseStats,
    _PixelStats balancedStats,
    double localBackgroundLuminance,
    double shadowLift,
  ) {
    final compensatedLuminance =
        baseStats.luminance + shadowLift * 0.30 - balancedStats.saturation * 8;
    final localContrast = localBackgroundLuminance - baseStats.luminance;
    final darknessStrength = math.max(
      1.0 - _normalize(compensatedLuminance, min: 0, max: 172),
      _normalize(localContrast, min: 18, max: 92) * 0.78,
    );
    final desiredTextLuminance = math.min(
      compensatedLuminance,
      localBackgroundLuminance - 30 - darknessStrength * 20,
    );
    final targetDark = math.max(
      8.0,
      _applyContrast(
            desiredTextLuminance,
            amount: 1.18 + darknessStrength * 0.40,
            pivot: 158,
          ) -
          16,
    );
    final blendAmount = (0.72 +
            (1.0 - _normalize(balancedStats.saturation, min: 0, max: 0.24)) *
                0.16)
        .clamp(0.0, 0.94);

    return _Rgb(
      r: _clampToByte(_lerp(baseStats.r, targetDark, blendAmount)),
      g: _clampToByte(_lerp(baseStats.g, targetDark, blendAmount)),
      b: _clampToByte(_lerp(baseStats.b, targetDark, blendAmount)),
    );
  }

  bool _isBlueGrayBackgroundArtifact({
    required _PixelStats balancedStats,
    required _PixelStats baseStats,
    required bool isNearEdge,
    required double edgeStrength,
  }) {
    if (_isStampOrSignatureColor(balancedStats) ||
        _isStampOrSignatureColor(baseStats)) {
      return false;
    }

    final coolCast = _hasCoolPaperCast(balancedStats) ||
        (baseStats.saturation <= 0.34 &&
            baseStats.chroma <= 62 &&
            baseStats.b - baseStats.r >= 8 &&
            baseStats.b >= baseStats.g - 4);
    if (!coolCast) {
      return false;
    }
    if (balancedStats.luminance < 82 || balancedStats.luminance > 242) {
      return false;
    }
    if (balancedStats.saturation > 0.34 || balancedStats.chroma > 62) {
      return false;
    }

    final maxSmoothEdgeStrength = isNearEdge ? 24.0 : 11.0;
    return edgeStrength <= maxSmoothEdgeStrength &&
        (isNearEdge || balancedStats.saturation <= 0.24);
  }

  img.Image _neutralizePaperColorCast(
    img.Image source, {
    required double targetPaperLuminance,
  }) {
    final neutralized = img.Image.from(source);
    var neutralizedCount = 0;

    for (final pixel in neutralized) {
      final x = pixel.x;
      final y = pixel.y;
      final stats = _PixelStats.fromColor(source.getPixel(x, y));
      final isNearEdge = _isNearImageEdge(
        x,
        y,
        source.width,
        source.height,
        fraction: 0.045,
      );
      if (!_isCoolPaperBackgroundCandidate(stats)) {
        continue;
      }
      if (!_shouldNeutralizeCoolPaperBackground(
        stats,
        isNearEdge: isNearEdge,
        edgeStrength: _edgeStrength(source, x, y),
      )) {
        continue;
      }

      final liftedLuminance = stats.luminance +
          math.max(0.0, targetPaperLuminance - stats.luminance) * 0.32;
      final neutralTarget = math
          .max(stats.average, liftedLuminance)
          .clamp(0.0, targetPaperLuminance + 8);
      final amount = isNearEdge ? 0.84 : 0.58;
      pixel
        ..r = _clampToByte(_lerp(stats.r, neutralTarget, amount))
        ..g = _clampToByte(_lerp(stats.g, neutralTarget, amount))
        ..b = _clampToByte(_lerp(stats.b, neutralTarget, amount));
      neutralizedCount += 1;
    }

    debugPrint(
      'Color scan cool paper neutralized pixels=$neutralizedCount, '
      'ratio=${(neutralizedCount / math.max(1, source.width * source.height)).toStringAsFixed(4)}',
    );
    return neutralized;
  }

  bool _shouldNeutralizeCoolPaperBackground(
    _PixelStats stats, {
    required bool isNearEdge,
    required double edgeStrength,
  }) {
    if (!_isCoolPaperBackgroundCandidate(stats)) {
      return false;
    }

    final maxEdgeStrength = isNearEdge ? 18.0 : 9.0;
    return edgeStrength <= maxEdgeStrength &&
        (isNearEdge || stats.saturation <= 0.24);
  }

  bool _isCoolPaperBackgroundCandidate(_PixelStats stats) {
    if (_isStampOrSignatureColor(stats)) {
      return false;
    }
    if (!_hasCoolPaperCast(stats)) {
      return false;
    }
    if (stats.luminance < 92 || stats.luminance > 248) {
      return false;
    }
    if (stats.saturation > 0.32 || stats.chroma > 58) {
      return false;
    }
    return true;
  }

  img.Image _smoothBackgroundNoise(img.Image source) {
    final smoothed = img.Image.from(source);

    for (final pixel in smoothed) {
      final x = pixel.x;
      final y = pixel.y;
      final center = _PixelStats.fromColor(source.getPixel(x, y));
      if (center.saturation > 0.22 || center.luminance < 142) {
        continue;
      }

      final edgeStrength = _edgeStrength(source, x, y);
      if (edgeStrength >= 13.5) {
        continue;
      }

      final averageColor = _averageNeighborColor(source, x, y, radius: 1);
      final smoothAmount =
          (0.18 + _normalize(13.5 - edgeStrength, min: 0, max: 13.5) * 0.22)
              .clamp(0.0, 0.38);

      pixel
        ..r = _clampToByte(_lerp(center.r, averageColor.r, smoothAmount))
        ..g = _clampToByte(_lerp(center.g, averageColor.g, smoothAmount))
        ..b = _clampToByte(_lerp(center.b, averageColor.b, smoothAmount));
    }

    return smoothed;
  }

  img.Image _applySelectiveSharpen(img.Image source) {
    final sharpened = img.Image.from(source);

    for (final pixel in sharpened) {
      final x = pixel.x;
      final y = pixel.y;
      final upY = y == 0 ? 0 : y - 1;
      final downY = y == source.height - 1 ? source.height - 1 : y + 1;
      final leftX = x == 0 ? 0 : x - 1;
      final rightX = x == source.width - 1 ? source.width - 1 : x + 1;

      final center = _PixelStats.fromColor(source.getPixel(x, y));
      final up = _PixelStats.fromColor(source.getPixel(x, upY));
      final down = _PixelStats.fromColor(source.getPixel(x, downY));
      final left = _PixelStats.fromColor(source.getPixel(leftX, y));
      final right = _PixelStats.fromColor(source.getPixel(rightX, y));
      final sharpenAmount =
          center.saturation < 0.24 && center.luminance < 225 ? 0.12 : 0.05;

      pixel
        ..r = _clampToByte(
          center.r * (1 + sharpenAmount * 4) -
              (left.r + right.r + up.r + down.r) * sharpenAmount,
        )
        ..g = _clampToByte(
          center.g * (1 + sharpenAmount * 4) -
              (left.g + right.g + up.g + down.g) * sharpenAmount,
        )
        ..b = _clampToByte(
          center.b * (1 + sharpenAmount * 4) -
              (left.b + right.b + up.b + down.b) * sharpenAmount,
        );
    }

    return sharpened;
  }

  bool _isStampOrSignatureColor(_PixelStats stats) {
    if (stats.luminance <= 22 || stats.luminance >= 246 || stats.chroma < 14) {
      return false;
    }

    final redDominance = stats.r - math.max(stats.g, stats.b);
    final blueDominance = stats.b - math.max(stats.r, stats.g);
    final cyanBlueDominance = math.min(stats.b - stats.r, stats.g - stats.r);
    final redStamp = redDominance >= 14 && stats.r >= stats.g * 1.10;
    final blueSignature = (blueDominance >= 10 && stats.b >= stats.g * 0.96) ||
        (cyanBlueDominance >= 14 && stats.b >= 62 && stats.g >= 44);

    return (redStamp || blueSignature) && stats.saturation >= 0.14;
  }
}

class _IlluminationField {
  _IlluminationField._({
    required this.columns,
    required this.rows,
    required this.cellSize,
    required this.values,
  });

  factory _IlluminationField.fromImage(img.Image image) {
    final minSide = math.min(image.width, image.height);
    final cellSize = math.max(18, (minSide / 32).round());
    final columns = ((image.width + cellSize - 1) / cellSize).floor();
    final rows = ((image.height + cellSize - 1) / cellSize).floor();
    final sums = List<double>.filled(columns * rows, 0);
    final weights = List<double>.filled(columns * rows, 0);
    var globalSum = 0.0;
    var globalWeight = 0.0;

    for (final pixel in image) {
      final stats = _PixelStats.fromColor(pixel);
      if (!_isInIlluminationSamplingArea(
        pixel.x,
        pixel.y,
        image.width,
        image.height,
      )) {
        continue;
      }

      final column = pixel.x ~/ cellSize;
      final row = pixel.y ~/ cellSize;
      final index = row * columns + column;
      final neutralPaperCandidate = stats.saturation <= 0.24 &&
          stats.chroma <= 38 &&
          stats.luminance >= 96 &&
          !_hasCoolPaperCast(stats) &&
          _edgeStrength(image, pixel.x, pixel.y) <= 16;
      if (!neutralPaperCandidate) {
        continue;
      }
      final brightnessWeight = _normalize(stats.luminance, min: 88, max: 255);
      final weight = 0.30 + brightnessWeight * 1.20;
      final weightedLuminance = math.min(
        255.0,
        stats.luminance + brightnessWeight * 8,
      );

      sums[index] += weightedLuminance * weight;
      weights[index] += weight;
      globalSum += weightedLuminance * weight;
      globalWeight += weight;
    }

    final fallbackValue = globalWeight > 0 ? globalSum / globalWeight : 200.0;
    final values = List<double>.generate(columns * rows, (index) {
      final weight = weights[index];
      if (weight <= 0.0) {
        return fallbackValue;
      }
      return sums[index] / weight;
    });

    return _IlluminationField._(
      columns: columns,
      rows: rows,
      cellSize: cellSize,
      values: values,
    );
  }

  final int columns;
  final int rows;
  final int cellSize;
  final List<double> values;

  double sample(int x, int y) {
    final fx = x / cellSize;
    final fy = y / cellSize;
    final x0 = fx.floor().clamp(0, columns - 1);
    final y0 = fy.floor().clamp(0, rows - 1);
    final x1 = math.min(x0 + 1, columns - 1);
    final y1 = math.min(y0 + 1, rows - 1);
    final tx = fx - x0;
    final ty = fy - y0;

    final top = _lerp(_valueAt(x0, y0), _valueAt(x1, y0), tx);
    final bottom = _lerp(_valueAt(x0, y1), _valueAt(x1, y1), tx);
    return _lerp(top, bottom, ty);
  }

  double _valueAt(int column, int row) => values[row * columns + column];
}

class _WhiteBalance {
  const _WhiteBalance({
    required this.rGain,
    required this.gGain,
    required this.bGain,
    required this.targetPaperLuminance,
  });

  final double rGain;
  final double gGain;
  final double bGain;
  final double targetPaperLuminance;
}

class _PixelStats {
  const _PixelStats({
    required this.r,
    required this.g,
    required this.b,
    required this.average,
    required this.luminance,
    required this.saturation,
    required this.chroma,
  });

  factory _PixelStats.fromColor(img.Color color) {
    final r = color.r.toDouble();
    final g = color.g.toDouble();
    final b = color.b.toDouble();
    final maxChannel = math.max(r, math.max(g, b));
    final minChannel = math.min(r, math.min(g, b));
    final average = (r + g + b) / 3;
    final luminance = r * 0.299 + g * 0.587 + b * 0.114;
    final saturation =
        maxChannel <= 0 ? 0.0 : (maxChannel - minChannel) / maxChannel;

    return _PixelStats(
      r: r,
      g: g,
      b: b,
      average: average,
      luminance: luminance,
      saturation: saturation,
      chroma: maxChannel - minChannel,
    );
  }

  final double r;
  final double g;
  final double b;
  final double average;
  final double luminance;
  final double saturation;
  final double chroma;
}

class _Rgb {
  const _Rgb({
    required this.r,
    required this.g,
    required this.b,
  });

  final int r;
  final int g;
  final int b;
}

bool _isInSamplingSafeArea(int x, int y, int width, int height) {
  final minSide = math.min(width, height);
  final margin = math.max(2, (minSide * 0.025).round());
  return x >= margin &&
      x < width - margin &&
      y >= margin &&
      y < height - margin;
}

bool _isInIlluminationSamplingArea(int x, int y, int width, int height) {
  final minSide = math.min(width, height);
  final margin = math.max(4, (minSide * 0.04).round());
  return x >= margin &&
      x < width - margin &&
      y >= margin &&
      y < height - margin;
}

bool _isNearImageEdge(
  int x,
  int y,
  int width,
  int height, {
  required double fraction,
}) {
  final minSide = math.min(width, height);
  final edgeBand = math.max(2, (minSide * fraction).round());
  return x < edgeBand ||
      x >= width - edgeBand ||
      y < edgeBand ||
      y >= height - edgeBand;
}

bool _hasCoolPaperCast(_PixelStats stats) {
  final blueDominance = stats.b - stats.r;
  return stats.luminance >= 82 &&
      stats.luminance <= 246 &&
      stats.saturation >= 0.055 &&
      stats.saturation <= 0.34 &&
      stats.chroma <= 62 &&
      blueDominance >= 7 &&
      stats.b >= stats.g - 5;
}

_Rgb _neutralizeCoolPaperRgb(_Rgb color) {
  final r = color.r.toDouble();
  final g = color.g.toDouble();
  final b = color.b.toDouble();
  final maxChannel = math.max(r, math.max(g, b));
  final minChannel = math.min(r, math.min(g, b));
  final stats = _PixelStats(
    r: r,
    g: g,
    b: b,
    average: (r + g + b) / 3,
    luminance: r * 0.299 + g * 0.587 + b * 0.114,
    saturation: maxChannel <= 0 ? 0 : (maxChannel - minChannel) / maxChannel,
    chroma: maxChannel - minChannel,
  );
  if (!_hasCoolPaperCast(stats)) {
    return color;
  }

  final neutral = math.max(
    stats.average,
    math.min(color.b.toDouble(), (color.r + color.g) / 2 + 4),
  );
  return _Rgb(
    r: _clampToByte(_lerp(color.r, neutral, 0.70)),
    g: _clampToByte(_lerp(color.g, neutral, 0.70)),
    b: _clampToByte(_lerp(color.b, neutral, 0.70)),
  );
}

_Rgb _averageNeighborColor(
  img.Image source,
  int x,
  int y, {
  required int radius,
}) {
  var red = 0.0;
  var green = 0.0;
  var blue = 0.0;
  var count = 0;

  for (var dy = -radius; dy <= radius; dy += 1) {
    final sampleY = (y + dy).clamp(0, source.height - 1);
    for (var dx = -radius; dx <= radius; dx += 1) {
      final sampleX = (x + dx).clamp(0, source.width - 1);
      final stats = _PixelStats.fromColor(source.getPixel(sampleX, sampleY));
      red += stats.r;
      green += stats.g;
      blue += stats.b;
      count += 1;
    }
  }

  return _Rgb(
    r: _clampToByte(red / count),
    g: _clampToByte(green / count),
    b: _clampToByte(blue / count),
  );
}

double _edgeStrength(img.Image source, int x, int y) {
  final center = _PixelStats.fromColor(source.getPixel(x, y));
  final upY = y == 0 ? 0 : y - 1;
  final downY = y == source.height - 1 ? source.height - 1 : y + 1;
  final leftX = x == 0 ? 0 : x - 1;
  final rightX = x == source.width - 1 ? source.width - 1 : x + 1;

  final up = _PixelStats.fromColor(source.getPixel(x, upY));
  final down = _PixelStats.fromColor(source.getPixel(x, downY));
  final left = _PixelStats.fromColor(source.getPixel(leftX, y));
  final right = _PixelStats.fromColor(source.getPixel(rightX, y));

  return ((center.luminance - up.luminance).abs() +
          (center.luminance - down.luminance).abs() +
          (center.luminance - left.luminance).abs() +
          (center.luminance - right.luminance).abs()) /
      4;
}

double _normalize(
  num value, {
  required num min,
  required num max,
}) {
  final minValue = min.toDouble();
  final maxValue = max.toDouble();
  if (maxValue <= minValue) {
    return 0;
  }

  return ((value.toDouble() - minValue) / (maxValue - minValue))
      .clamp(0.0, 1.0);
}

double _lerp(num start, num end, double amount) {
  return start.toDouble() + (end.toDouble() - start.toDouble()) * amount;
}

double _applyContrast(
  num value, {
  required double amount,
  required double pivot,
}) {
  return (value.toDouble() - pivot) * amount + pivot;
}

int _clampToByte(num value) {
  return value.round().clamp(0, 255).toInt();
}

_Rgb _saturateColor({
  required double r,
  required double g,
  required double b,
  required double amount,
}) {
  final average = (r + g + b) / 3;
  return _Rgb(
    r: _clampToByte(average + (r - average) * amount),
    g: _clampToByte(average + (g - average) * amount),
    b: _clampToByte(average + (b - average) * amount),
  );
}
