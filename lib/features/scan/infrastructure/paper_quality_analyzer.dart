import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:image/image.dart' as img;

class PaperQualityAnalyzer {
  const PaperQualityAnalyzer();

  PaperQualityReport analyze(img.Image image) {
    if (image.width <= 0 || image.height <= 0) {
      return const PaperQualityReport.empty();
    }

    final grid = _QualityGrid(columns: 8, rows: 8);
    final pixelCount = image.width * image.height;
    final sampleStep = math.max(1, math.sqrt(pixelCount / 24000).floor());
    var sampledCount = 0;
    var backgroundCount = 0;
    var blueGrayCount = 0;
    var redTotal = 0.0;
    var greenTotal = 0.0;
    var blueTotal = 0.0;
    var saturationTotal = 0.0;
    var luminanceTotal = 0.0;
    var whiteScoreTotal = 0.0;

    for (var y = 0; y < image.height; y += sampleStep) {
      for (var x = 0; x < image.width; x += sampleStep) {
        final stats = _QualityPixelStats.fromColor(image.getPixel(x, y));
        sampledCount += 1;
        redTotal += stats.r;
        greenTotal += stats.g;
        blueTotal += stats.b;
        saturationTotal += stats.saturation;
        luminanceTotal += stats.luminance;

        if (_isPaperBackgroundCandidate(stats)) {
          backgroundCount += 1;
          whiteScoreTotal +=
              (stats.luminance / 255 * 0.74 + (1 - stats.saturation) * 0.26) *
                  100;
        }

        if (_isBlueGrayBlockCandidate(stats)) {
          blueGrayCount += 1;
          grid.add(
            x: x,
            y: y,
            width: image.width,
            height: image.height,
          );
        }
      }
    }

    if (sampledCount == 0) {
      return const PaperQualityReport.empty();
    }

    final meanRed = redTotal / sampledCount;
    final meanGreen = greenTotal / sampledCount;
    final meanBlue = blueTotal / sampledCount;
    final colorCastScore = ((meanRed - meanGreen).abs() +
            (meanGreen - meanBlue).abs() +
            (meanBlue - meanRed).abs()) /
        3;
    final paperWhiteScore =
        backgroundCount == 0 ? 0.0 : whiteScoreTotal / backgroundCount;
    final blueGrayRatio = blueGrayCount / sampledCount;
    final maxBlueGrayBlockRatio = grid.maxRatio(sampledCount);

    return PaperQualityReport(
      sampleCount: sampledCount,
      meanRed: meanRed,
      meanGreen: meanGreen,
      meanBlue: meanBlue,
      meanSaturation: saturationTotal / sampledCount,
      meanLuminance: luminanceTotal / sampledCount,
      paperWhiteScore: paperWhiteScore,
      colorCastScore: colorCastScore,
      blueGrayRatio: blueGrayRatio,
      maxBlueGrayBlockRatio: maxBlueGrayBlockRatio,
      hasSuspiciousBlueGrayBlocks:
          blueGrayRatio >= 0.035 || maxBlueGrayBlockRatio >= 0.16,
    );
  }

  bool _isPaperBackgroundCandidate(_QualityPixelStats stats) {
    return stats.luminance >= 118 &&
        stats.saturation <= 0.34 &&
        stats.chroma <= 58;
  }

  bool _isBlueGrayBlockCandidate(_QualityPixelStats stats) {
    final blueDominance = stats.b - stats.r;
    return stats.luminance >= 82 &&
        stats.luminance <= 242 &&
        stats.saturation >= 0.06 &&
        stats.saturation <= 0.34 &&
        stats.chroma <= 62 &&
        blueDominance >= 8 &&
        stats.b >= stats.g - 4;
  }
}

class PaperQualityReport {
  const PaperQualityReport({
    required this.sampleCount,
    required this.meanRed,
    required this.meanGreen,
    required this.meanBlue,
    required this.meanSaturation,
    required this.meanLuminance,
    required this.paperWhiteScore,
    required this.colorCastScore,
    required this.blueGrayRatio,
    required this.maxBlueGrayBlockRatio,
    required this.hasSuspiciousBlueGrayBlocks,
  });

  const PaperQualityReport.empty()
      : sampleCount = 0,
        meanRed = 0,
        meanGreen = 0,
        meanBlue = 0,
        meanSaturation = 0,
        meanLuminance = 0,
        paperWhiteScore = 0,
        colorCastScore = 0,
        blueGrayRatio = 0,
        maxBlueGrayBlockRatio = 0,
        hasSuspiciousBlueGrayBlocks = false;

  final int sampleCount;
  final double meanRed;
  final double meanGreen;
  final double meanBlue;
  final double meanSaturation;
  final double meanLuminance;
  final double paperWhiteScore;
  final double colorCastScore;
  final double blueGrayRatio;
  final double maxBlueGrayBlockRatio;
  final bool hasSuspiciousBlueGrayBlocks;

  void debugLog(String prefix) {
    debugPrint(
      '$prefix paper quality: '
      'samples=$sampleCount, '
      'meanRgb=(${meanRed.toStringAsFixed(1)}, '
      '${meanGreen.toStringAsFixed(1)}, '
      '${meanBlue.toStringAsFixed(1)}), '
      'meanSat=${meanSaturation.toStringAsFixed(3)}, '
      'meanLum=${meanLuminance.toStringAsFixed(1)}, '
      'paperWhiteScore=${paperWhiteScore.toStringAsFixed(1)}, '
      'colorCast=${colorCastScore.toStringAsFixed(1)}, '
      'blueGrayRatio=${blueGrayRatio.toStringAsFixed(4)}, '
      'maxBlueGrayBlock=${maxBlueGrayBlockRatio.toStringAsFixed(4)}, '
      'suspiciousBlueGray=$hasSuspiciousBlueGrayBlocks',
    );
  }
}

class _QualityGrid {
  _QualityGrid({
    required this.columns,
    required this.rows,
  }) : counts = List<int>.filled(columns * rows, 0);

  final int columns;
  final int rows;
  final List<int> counts;

  void add({
    required int x,
    required int y,
    required int width,
    required int height,
  }) {
    final column =
        ((x / math.max(1, width)) * columns).floor().clamp(0, columns - 1);
    final row = ((y / math.max(1, height)) * rows).floor().clamp(0, rows - 1);
    counts[row * columns + column] += 1;
  }

  double maxRatio(int sampleCount) {
    if (sampleCount <= 0 || counts.isEmpty) {
      return 0;
    }

    final expectedCellSamples = sampleCount / counts.length;
    if (expectedCellSamples <= 0) {
      return 0;
    }
    return counts.reduce(math.max) / expectedCellSamples;
  }
}

class _QualityPixelStats {
  const _QualityPixelStats({
    required this.r,
    required this.g,
    required this.b,
    required this.luminance,
    required this.saturation,
    required this.chroma,
  });

  factory _QualityPixelStats.fromColor(img.Color color) {
    final r = color.r.toDouble();
    final g = color.g.toDouble();
    final b = color.b.toDouble();
    final maxChannel = math.max(r, math.max(g, b));
    final minChannel = math.min(r, math.min(g, b));
    return _QualityPixelStats(
      r: r,
      g: g,
      b: b,
      luminance: r * 0.299 + g * 0.587 + b * 0.114,
      saturation:
          maxChannel <= 0 ? 0.0 : (maxChannel - minChannel) / maxChannel,
      chroma: maxChannel - minChannel,
    );
  }

  final double r;
  final double g;
  final double b;
  final double luminance;
  final double saturation;
  final double chroma;
}
