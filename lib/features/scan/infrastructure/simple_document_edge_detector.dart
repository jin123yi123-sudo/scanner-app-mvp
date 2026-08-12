import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, debugPrintStack;
import 'package:image/image.dart' as img;
import 'package:scanner_app_mvp/features/scan/domain/document_edge_detector.dart';

class SimpleDocumentEdgeDetector implements DocumentEdgeDetector {
  const SimpleDocumentEdgeDetector({this.maxDetectionDimension = 480});

  final int maxDetectionDimension;

  @override
  Future<DocumentEdgeDetection?> detect({
    required Uint8List imageBytes,
    int? imageWidth,
    int? imageHeight,
  }) async {
    final stopwatch = Stopwatch()..start();
    debugPrint('Document edge detect start');

    try {
      if (imageBytes.isEmpty) {
        return _failed('image bytes are empty', stopwatch);
      }

      final source = img.decodeImage(imageBytes);
      if (source == null || source.width < 16 || source.height < 16) {
        return _failed('image decode failed or image is too small', stopwatch);
      }

      debugPrint(
        'Document edge original width=${source.width}, height=${source.height}',
      );
      if (imageWidth != null &&
          imageHeight != null &&
          (imageWidth != source.width || imageHeight != source.height)) {
        debugPrint(
          'Document edge metadata differs from decoded image: '
          '$imageWidth x $imageHeight',
        );
      }

      final detectionImage = _resizeForDetection(source);
      final grayscale = img.grayscale(detectionImage);
      final frame = _GrayFrame.fromImage(grayscale);
      debugPrint(
        'Document edge resized width=${frame.width}, height=${frame.height}',
      );

      final backgroundLuminance = _estimateBorderLuminance(frame);
      final otsuThreshold = _otsuThreshold(frame.histogram, frame.pixelCount);
      final brightThreshold = math
          .max(otsuThreshold, (backgroundLuminance + 12).round())
          .clamp(8, 250)
          .toInt();
      debugPrint('Document edge Otsu threshold=$otsuThreshold');
      debugPrint(
        'Document edge background luminance='
        '${backgroundLuminance.toStringAsFixed(2)}, '
        'bright threshold=$brightThreshold',
      );

      final attempts = <_StrategyAttempt>[
        _detectByBrightComponent(
          frame,
          threshold: brightThreshold,
          backgroundLuminance: backgroundLuminance,
        ),
        _detectByBrightnessBounds(
          frame,
          backgroundLuminance: backgroundLuminance,
        ),
        _detectByGradient(frame),
      ];

      final candidates = <_DetectionCandidate>[];
      for (final attempt in attempts) {
        final validated = _validatedCandidate(attempt);
        if (validated != null) {
          candidates.add(validated);
        }
      }

      if (candidates.isEmpty) {
        return _failed('all detection strategies failed', stopwatch);
      }

      final candidate = _selectBestCandidate(candidates);
      final detection = DocumentEdgeDetection(
        topLeft: candidate.points[0],
        topRight: candidate.points[1],
        bottomRight: candidate.points[2],
        bottomLeft: candidate.points[3],
        imageWidth: source.width,
        imageHeight: source.height,
        strategy: candidate.strategy,
      );

      stopwatch.stop();
      debugPrint('Document edge detect success');
      debugPrint('Document edge strategy=${candidate.strategy}');
      debugPrint('Document edge detected points=${detection.orderedPoints}');
      debugPrint(
        'Document edge elapsed milliseconds=${stopwatch.elapsedMilliseconds}',
      );
      return detection;
    } catch (error, stackTrace) {
      debugPrint('Document edge detect failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      return _failed('unexpected detector error', stopwatch);
    }
  }

  img.Image _resizeForDetection(img.Image source) {
    final longestSide = math.max(source.width, source.height);
    if (longestSide <= maxDetectionDimension) {
      return img.Image.from(source);
    }

    if (source.width >= source.height) {
      return img.copyResize(
        source,
        width: maxDetectionDimension,
        interpolation: img.Interpolation.average,
      );
    }
    return img.copyResize(
      source,
      height: maxDetectionDimension,
      interpolation: img.Interpolation.average,
    );
  }

  double _estimateBorderLuminance(_GrayFrame frame) {
    final borderX = math.max(1, (frame.width * 0.05).round());
    final borderY = math.max(1, (frame.height * 0.05).round());
    var total = 0.0;
    var count = 0;

    for (var y = 0; y < frame.height; y++) {
      for (var x = 0; x < frame.width; x++) {
        if (x < borderX ||
            x >= frame.width - borderX ||
            y < borderY ||
            y >= frame.height - borderY) {
          total += frame.at(x, y);
          count += 1;
        }
      }
    }
    return count == 0 ? 0 : total / count;
  }

  int _otsuThreshold(List<int> histogram, int pixelCount) {
    var totalLuminance = 0.0;
    for (var value = 0; value < histogram.length; value++) {
      totalLuminance += value * histogram[value];
    }

    var backgroundWeight = 0;
    var backgroundLuminance = 0.0;
    var bestVariance = -1.0;
    var bestThreshold = 127;

    for (var value = 0; value < histogram.length; value++) {
      backgroundWeight += histogram[value];
      if (backgroundWeight == 0) {
        continue;
      }

      final foregroundWeight = pixelCount - backgroundWeight;
      if (foregroundWeight == 0) {
        break;
      }

      backgroundLuminance += value * histogram[value];
      final backgroundMean = backgroundLuminance / backgroundWeight;
      final foregroundMean =
          (totalLuminance - backgroundLuminance) / foregroundWeight;
      final meanDifference = backgroundMean - foregroundMean;
      final variance =
          backgroundWeight * foregroundWeight * meanDifference * meanDifference;
      if (variance > bestVariance) {
        bestVariance = variance;
        bestThreshold = value;
      }
    }
    return bestThreshold;
  }

  _StrategyAttempt _detectByBrightComponent(
    _GrayFrame frame, {
    required int threshold,
    required double backgroundLuminance,
  }) {
    const strategy = 'otsu_bright_component';
    final component = _findLargestBrightComponent(frame, threshold);
    if (component == null) {
      return const _StrategyAttempt.failed(strategy, 'no bright component');
    }

    final componentRatio = component.pixelCount / frame.pixelCount;
    debugPrint(
      'Document edge strategy=$strategy candidate area ratio='
      '${componentRatio.toStringAsFixed(4)}',
    );
    if (componentRatio < 0.035) {
      return const _StrategyAttempt.failed(
        strategy,
        'largest bright component is too small',
      );
    }

    final points = _normalizedCorners(component, frame.width, frame.height);
    final contrast =
        (component.averageLuminance - backgroundLuminance).abs() / 255;
    return _StrategyAttempt.success(
      _DetectionCandidate(
        strategy: strategy,
        points: points,
        areaRatio: _polygonArea(points),
        boundaryScore: contrast,
      ),
    );
  }

  _StrategyAttempt _detectByGradient(_GrayFrame frame) {
    const strategy = 'sobel_gradient_bounds';
    if (frame.width < 3 || frame.height < 3) {
      return const _StrategyAttempt.failed(strategy, 'image is too small');
    }

    final gradients = Uint8List(frame.pixelCount);
    final histogram = List<int>.filled(256, 0);
    var gradientPixelCount = 0;

    for (var y = 1; y < frame.height - 1; y++) {
      for (var x = 1; x < frame.width - 1; x++) {
        final topLeft = frame.at(x - 1, y - 1);
        final top = frame.at(x, y - 1);
        final topRight = frame.at(x + 1, y - 1);
        final left = frame.at(x - 1, y);
        final right = frame.at(x + 1, y);
        final bottomLeft = frame.at(x - 1, y + 1);
        final bottom = frame.at(x, y + 1);
        final bottomRight = frame.at(x + 1, y + 1);

        final gx = -topLeft -
            2 * left -
            bottomLeft +
            topRight +
            2 * right +
            bottomRight;
        final gy = -topLeft -
            2 * top -
            topRight +
            bottomLeft +
            2 * bottom +
            bottomRight;
        final magnitude =
            ((gx.abs() + gy.abs()) / 8).round().clamp(0, 255).toInt();
        final index = y * frame.width + x;
        gradients[index] = magnitude;
        histogram[magnitude] += 1;
        gradientPixelCount += 1;
      }
    }

    final gradientThreshold = math
        .max(22, _percentileThreshold(histogram, gradientPixelCount, 0.82))
        .clamp(22, 150)
        .toInt();
    debugPrint(
      'Document edge strategy=$strategy gradient threshold=$gradientThreshold',
    );

    final xCounts = List<int>.filled(frame.width, 0);
    final yCounts = List<int>.filled(frame.height, 0);
    var strongCount = 0;
    var strongTotal = 0;
    final marginX = math.max(1, (frame.width * 0.02).round());
    final marginY = math.max(1, (frame.height * 0.02).round());

    for (var y = marginY; y < frame.height - marginY; y++) {
      for (var x = marginX; x < frame.width - marginX; x++) {
        final magnitude = gradients[y * frame.width + x];
        if (magnitude >= gradientThreshold) {
          xCounts[x] += 1;
          yCounts[y] += 1;
          strongCount += 1;
          strongTotal += magnitude;
        }
      }
    }

    final strongRatio = strongCount / frame.pixelCount;
    debugPrint(
      'Document edge strategy=$strategy edge pixel ratio='
      '${strongRatio.toStringAsFixed(4)}',
    );
    if (strongRatio < 0.004 || strongRatio > 0.45) {
      return const _StrategyAttempt.failed(
        strategy,
        'edge pixel ratio is outside stable range',
      );
    }

    final xBounds = _quantileBounds(xCounts, strongCount, 0.04);
    final yBounds = _quantileBounds(yCounts, strongCount, 0.04);
    if (xBounds == null || yBounds == null) {
      return const _StrategyAttempt.failed(
        strategy,
        'gradient bounds are unavailable',
      );
    }

    final points = _rectanglePoints(
      xBounds.start,
      yBounds.start,
      xBounds.end,
      yBounds.end,
      frame.width,
      frame.height,
    );
    return _StrategyAttempt.success(
      _DetectionCandidate(
        strategy: strategy,
        points: points,
        areaRatio: _polygonArea(points),
        boundaryScore: strongTotal / strongCount / 255,
      ),
    );
  }

  _StrategyAttempt _detectByBrightnessBounds(
    _GrayFrame frame, {
    required double backgroundLuminance,
  }) {
    const strategy = 'brightness_difference_bounds';
    final centerLuminance = _estimateCenterLuminance(frame);
    final centerDifference = centerLuminance - backgroundLuminance;
    debugPrint(
      'Document edge strategy=$strategy center luminance='
      '${centerLuminance.toStringAsFixed(2)}, difference='
      '${centerDifference.toStringAsFixed(2)}',
    );
    if (centerDifference.abs() < 6) {
      return const _StrategyAttempt.failed(
        strategy,
        'center and border luminance are too similar',
      );
    }

    final differenceThreshold =
        math.max(6, math.min(28, centerDifference.abs() * 0.45));
    final documentIsBrighter = centerDifference > 0;
    final xCounts = List<int>.filled(frame.width, 0);
    final yCounts = List<int>.filled(frame.height, 0);
    var activeCount = 0;

    for (var y = 0; y < frame.height; y++) {
      for (var x = 0; x < frame.width; x++) {
        final luminance = frame.at(x, y);
        final isDocument = documentIsBrighter
            ? luminance >= backgroundLuminance + differenceThreshold
            : luminance <= backgroundLuminance - differenceThreshold;
        if (isDocument) {
          xCounts[x] += 1;
          yCounts[y] += 1;
          activeCount += 1;
        }
      }
    }

    final activeRatio = activeCount / frame.pixelCount;
    debugPrint(
      'Document edge strategy=$strategy candidate pixel ratio='
      '${activeRatio.toStringAsFixed(4)}',
    );
    if (activeRatio < 0.025) {
      return const _StrategyAttempt.failed(
        strategy,
        'brightness-difference region is too small',
      );
    }
    if (activeRatio > 0.97 && centerDifference.abs() < 20) {
      return const _StrategyAttempt.failed(
        strategy,
        'region fills image without a clear boundary',
      );
    }

    final xBounds = _quantileBounds(xCounts, activeCount, 0.03);
    final yBounds = _quantileBounds(yCounts, activeCount, 0.03);
    if (xBounds == null || yBounds == null) {
      return const _StrategyAttempt.failed(
        strategy,
        'brightness bounds are unavailable',
      );
    }

    final points = _rectanglePoints(
      xBounds.start,
      yBounds.start,
      xBounds.end,
      yBounds.end,
      frame.width,
      frame.height,
    );
    return _StrategyAttempt.success(
      _DetectionCandidate(
        strategy: strategy,
        points: points,
        areaRatio: _polygonArea(points),
        boundaryScore: centerDifference.abs() / 255,
      ),
    );
  }

  _DetectionCandidate? _validatedCandidate(_StrategyAttempt attempt) {
    final candidate = attempt.candidate;
    if (candidate == null) {
      debugPrint(
        'Document edge strategy=${attempt.strategy} failed: ${attempt.reason}',
      );
      return null;
    }

    debugPrint(
      'Document edge strategy=${candidate.strategy} candidate area ratio='
      '${candidate.areaRatio.toStringAsFixed(4)}',
    );
    debugPrint(
      'Document edge strategy=${candidate.strategy} points=${candidate.points}',
    );
    final failureReason = _quadrilateralFailureReason(candidate);
    if (failureReason != null) {
      debugPrint(
        'Document edge strategy=${candidate.strategy} failed: $failureReason',
      );
      return null;
    }
    return candidate;
  }

  _DetectionCandidate _selectBestCandidate(
    List<_DetectionCandidate> candidates,
  ) {
    candidates.sort((a, b) => _candidateScore(b).compareTo(_candidateScore(a)));
    final selected = candidates.first;
    debugPrint(
      'Document edge selected strategy=${selected.strategy}, '
      'score=${_candidateScore(selected).toStringAsFixed(3)}, '
      'candidateCount=${candidates.length}',
    );
    return selected;
  }

  double _candidateScore(_DetectionCandidate candidate) {
    final area = candidate.areaRatio;
    final areaScore = area < 0.18
        ? area / 0.18 * 0.48
        : area <= 0.92
            ? 0.48 + (area - 0.18) / 0.74 * 0.42
            : math.max(0.0, 0.90 - (area - 0.92) * 3.8);
    final boundaryScore =
        (candidate.boundaryScore / 0.36).clamp(0.0, 1.0).toDouble();
    final edgePreservationBonus = area >= 0.55 && area <= 0.94 ? 0.08 : 0.0;
    return areaScore * 0.68 + boundaryScore * 0.24 + edgePreservationBonus;
  }

  String? _quadrilateralFailureReason(_DetectionCandidate candidate) {
    final points = candidate.points;
    if (points.length != 4) {
      return 'corner count is not four';
    }
    if (candidate.areaRatio < 0.04) {
      return 'quadrilateral area is too small';
    }
    if (candidate.areaRatio > 0.965 && candidate.boundaryScore < 0.10) {
      return 'quadrilateral fills image without a strong boundary';
    }

    final topLeft = points[0];
    final topRight = points[1];
    final bottomRight = points[2];
    final bottomLeft = points[3];
    if (topLeft.x >= topRight.x || bottomLeft.x >= bottomRight.x) {
      return 'horizontal corner order is unstable';
    }
    if (topLeft.y >= bottomLeft.y || topRight.y >= bottomRight.y) {
      return 'vertical corner order is unstable';
    }

    for (var index = 0; index < points.length; index++) {
      final current = points[index];
      final next = points[(index + 1) % points.length];
      final distance = math.sqrt(
        math.pow(current.x - next.x, 2) + math.pow(current.y - next.y, 2),
      );
      if (distance < 0.065) {
        return 'one or more quadrilateral edges are too short';
      }
    }
    return null;
  }

  _BrightComponent? _findLargestBrightComponent(
    _GrayFrame frame,
    int threshold,
  ) {
    final mask = Uint8List(frame.pixelCount);
    final visited = Uint8List(frame.pixelCount);

    for (var index = 0; index < frame.pixelCount; index++) {
      if (frame.values[index] >= threshold) {
        mask[index] = 1;
      }
    }

    _BrightComponent? largest;
    for (var start = 0; start < frame.pixelCount; start++) {
      if (mask[start] == 0 || visited[start] != 0) {
        continue;
      }

      final component = _BrightComponent();
      final queue = <int>[start];
      visited[start] = 1;
      var cursor = 0;

      while (cursor < queue.length) {
        final index = queue[cursor++];
        final x = index % frame.width;
        final y = index ~/ frame.width;
        component.add(x, y, frame.values[index]);

        if (x > 0) {
          _enqueue(index - 1, mask, visited, queue);
        }
        if (x + 1 < frame.width) {
          _enqueue(index + 1, mask, visited, queue);
        }
        if (y > 0) {
          _enqueue(index - frame.width, mask, visited, queue);
        }
        if (y + 1 < frame.height) {
          _enqueue(index + frame.width, mask, visited, queue);
        }
      }

      if (largest == null || component.pixelCount > largest.pixelCount) {
        largest = component;
      }
    }
    return largest;
  }

  void _enqueue(
    int index,
    Uint8List mask,
    Uint8List visited,
    List<int> queue,
  ) {
    if (mask[index] == 0 || visited[index] != 0) {
      return;
    }
    visited[index] = 1;
    queue.add(index);
  }

  double _estimateCenterLuminance(_GrayFrame frame) {
    final startX = (frame.width * 0.25).round();
    final endX = (frame.width * 0.75).round();
    final startY = (frame.height * 0.25).round();
    final endY = (frame.height * 0.75).round();
    var total = 0.0;
    var count = 0;

    for (var y = startY; y < endY; y++) {
      for (var x = startX; x < endX; x++) {
        total += frame.at(x, y);
        count += 1;
      }
    }
    return count == 0 ? 0 : total / count;
  }

  int _percentileThreshold(
    List<int> histogram,
    int count,
    double percentile,
  ) {
    final target = (count * percentile).round();
    var cumulative = 0;
    for (var value = 0; value < histogram.length; value++) {
      cumulative += histogram[value];
      if (cumulative >= target) {
        return value;
      }
    }
    return histogram.length - 1;
  }

  _AxisBounds? _quantileBounds(
    List<int> counts,
    int totalCount,
    double trimFraction,
  ) {
    if (totalCount <= 0) {
      return null;
    }

    final trimCount = math.max(1, (totalCount * trimFraction).round());
    var cumulative = 0;
    int? start;
    for (var index = 0; index < counts.length; index++) {
      cumulative += counts[index];
      if (cumulative >= trimCount) {
        start = index;
        break;
      }
    }

    cumulative = 0;
    int? end;
    for (var index = counts.length - 1; index >= 0; index--) {
      cumulative += counts[index];
      if (cumulative >= trimCount) {
        end = index;
        break;
      }
    }

    if (start == null || end == null || start >= end) {
      return null;
    }
    return _AxisBounds(start, end);
  }

  List<NormalizedDocumentPoint> _normalizedCorners(
    _BrightComponent component,
    int width,
    int height,
  ) {
    return [
      _normalizePixel(component.topLeft, width, height),
      _normalizePixel(component.topRight, width, height),
      _normalizePixel(component.bottomRight, width, height),
      _normalizePixel(component.bottomLeft, width, height),
    ];
  }

  List<NormalizedDocumentPoint> _rectanglePoints(
    int left,
    int top,
    int right,
    int bottom,
    int width,
    int height,
  ) {
    return [
      _normalizePixel(_PixelPoint(left, top), width, height),
      _normalizePixel(_PixelPoint(right, top), width, height),
      _normalizePixel(_PixelPoint(right, bottom), width, height),
      _normalizePixel(_PixelPoint(left, bottom), width, height),
    ];
  }

  NormalizedDocumentPoint _normalizePixel(
    _PixelPoint point,
    int width,
    int height,
  ) {
    return NormalizedDocumentPoint(
      x: point.x / math.max(1, width - 1),
      y: point.y / math.max(1, height - 1),
    );
  }

  double _polygonArea(List<NormalizedDocumentPoint> points) {
    var twiceArea = 0.0;
    for (var index = 0; index < points.length; index++) {
      final current = points[index];
      final next = points[(index + 1) % points.length];
      twiceArea += current.x * next.y - next.x * current.y;
    }
    return twiceArea.abs() / 2;
  }

  DocumentEdgeDetection? _failed(String reason, Stopwatch stopwatch) {
    if (stopwatch.isRunning) {
      stopwatch.stop();
    }
    debugPrint('Document edge detect failed');
    debugPrint('Document edge fallback reason=$reason');
    debugPrint(
      'Document edge elapsed milliseconds=${stopwatch.elapsedMilliseconds}',
    );
    return null;
  }
}

class _GrayFrame {
  _GrayFrame({
    required this.width,
    required this.height,
    required this.values,
    required this.histogram,
  });

  factory _GrayFrame.fromImage(img.Image image) {
    final values = Uint8List(image.width * image.height);
    final histogram = List<int>.filled(256, 0);
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final luminance =
            image.getPixel(x, y).luminance.round().clamp(0, 255).toInt();
        values[y * image.width + x] = luminance;
        histogram[luminance] += 1;
      }
    }
    return _GrayFrame(
      width: image.width,
      height: image.height,
      values: values,
      histogram: histogram,
    );
  }

  final int width;
  final int height;
  final Uint8List values;
  final List<int> histogram;

  int get pixelCount => values.length;

  int at(int x, int y) => values[y * width + x];
}

class _DetectionCandidate {
  const _DetectionCandidate({
    required this.strategy,
    required this.points,
    required this.areaRatio,
    required this.boundaryScore,
  });

  final String strategy;
  final List<NormalizedDocumentPoint> points;
  final double areaRatio;
  final double boundaryScore;
}

class _StrategyAttempt {
  _StrategyAttempt.success(_DetectionCandidate candidate)
      : strategy = candidate.strategy,
        candidate = candidate,
        reason = null;

  const _StrategyAttempt.failed(this.strategy, this.reason) : candidate = null;

  final String strategy;
  final String? reason;
  final _DetectionCandidate? candidate;
}

class _BrightComponent {
  var pixelCount = 0;
  var luminanceTotal = 0.0;
  _PixelPoint topLeft = const _PixelPoint(0, 0);
  _PixelPoint topRight = const _PixelPoint(0, 0);
  _PixelPoint bottomRight = const _PixelPoint(0, 0);
  _PixelPoint bottomLeft = const _PixelPoint(0, 0);
  var _minimumSum = double.infinity;
  var _maximumSum = double.negativeInfinity;
  var _maximumDifference = double.negativeInfinity;
  var _minimumDifference = double.infinity;

  double get averageLuminance =>
      pixelCount == 0 ? 0 : luminanceTotal / pixelCount;

  void add(int x, int y, int luminance) {
    pixelCount += 1;
    luminanceTotal += luminance;
    final point = _PixelPoint(x, y);
    final sum = (x + y).toDouble();
    final difference = (x - y).toDouble();

    if (sum < _minimumSum) {
      _minimumSum = sum;
      topLeft = point;
    }
    if (difference > _maximumDifference) {
      _maximumDifference = difference;
      topRight = point;
    }
    if (sum > _maximumSum) {
      _maximumSum = sum;
      bottomRight = point;
    }
    if (difference < _minimumDifference) {
      _minimumDifference = difference;
      bottomLeft = point;
    }
  }
}

class _AxisBounds {
  const _AxisBounds(this.start, this.end);

  final int start;
  final int end;
}

class _PixelPoint {
  const _PixelPoint(this.x, this.y);

  final int x;
  final int y;
}
