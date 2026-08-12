import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

class NormalizedDocumentPoint {
  const NormalizedDocumentPoint({required this.x, required this.y});

  final double x;
  final double y;

  Map<String, double> toJson() {
    return {
      'x': _roundNormalized(x),
      'y': _roundNormalized(y),
    };
  }

  static double _roundNormalized(double value) {
    final normalized = value.clamp(0.0, 1.0).toDouble();
    return (normalized * 10000).roundToDouble() / 10000;
  }

  @override
  String toString() => '(${x.toStringAsFixed(4)}, ${y.toStringAsFixed(4)})';
}

class DocumentEdgeDetection {
  const DocumentEdgeDetection({
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
    required this.imageWidth,
    required this.imageHeight,
    this.strategy = 'simple_threshold_component',
  });

  final NormalizedDocumentPoint topLeft;
  final NormalizedDocumentPoint topRight;
  final NormalizedDocumentPoint bottomRight;
  final NormalizedDocumentPoint bottomLeft;
  final int imageWidth;
  final int imageHeight;
  final String strategy;

  List<NormalizedDocumentPoint> get orderedPoints => [
        topLeft,
        topRight,
        bottomRight,
        bottomLeft,
      ];

  DocumentEdgeDetection expandSafetyMargin({
    double fraction = 0.04,
    double? horizontalFraction,
    double? verticalFraction,
    double? bottomFraction,
    double minPixelMargin = 0,
  }) {
    final horizontal = horizontalFraction ?? fraction;
    final vertical = verticalFraction ?? fraction;
    final bottom = bottomFraction ?? vertical;
    if (horizontal <= 0 &&
        vertical <= 0 &&
        bottom <= 0 &&
        minPixelMargin <= 0) {
      return this;
    }

    final points = orderedPoints;
    final minX = points.map((point) => point.x).reduce((a, b) => a < b ? a : b);
    final maxX = points.map((point) => point.x).reduce((a, b) => a > b ? a : b);
    final minY = points.map((point) => point.y).reduce((a, b) => a < b ? a : b);
    final maxY = points.map((point) => point.y).reduce((a, b) => a > b ? a : b);
    final minMarginX = imageWidth <= 0 ? 0.0 : minPixelMargin / imageWidth;
    final minMarginY = imageHeight <= 0 ? 0.0 : minPixelMargin / imageHeight;
    final marginX = math.max((maxX - minX) * horizontal, minMarginX);
    final marginTop = math.max((maxY - minY) * vertical, minMarginY);
    final marginBottom = math.max((maxY - minY) * bottom, minMarginY);

    return DocumentEdgeDetection(
      topLeft: _expandPoint(topLeft, dx: -marginX, dy: -marginTop),
      topRight: _expandPoint(topRight, dx: marginX, dy: -marginTop),
      bottomRight: _expandPoint(bottomRight, dx: marginX, dy: marginBottom),
      bottomLeft: _expandPoint(bottomLeft, dx: -marginX, dy: marginBottom),
      imageWidth: imageWidth,
      imageHeight: imageHeight,
      strategy: strategy,
    );
  }

  NormalizedDocumentPoint _expandPoint(
    NormalizedDocumentPoint point, {
    required double dx,
    required double dy,
  }) {
    return NormalizedDocumentPoint(
      x: (point.x + dx).clamp(0.0, 1.0).toDouble(),
      y: (point.y + dy).clamp(0.0, 1.0).toDouble(),
    );
  }

  String toCropPointsJson({DateTime? detectedAt}) {
    return jsonEncode({
      'version': 1,
      'source': 'auto_edge',
      'status': 'detected',
      'unit': 'normalized',
      'algorithm': strategy,
      'imageWidth': imageWidth,
      'imageHeight': imageHeight,
      'points': {
        'topLeft': topLeft.toJson(),
        'topRight': topRight.toJson(),
        'bottomRight': bottomRight.toJson(),
        'bottomLeft': bottomLeft.toJson(),
      },
      'detectedAt': (detectedAt ?? DateTime.now()).toIso8601String(),
    });
  }
}

abstract class DocumentEdgeDetector {
  Future<DocumentEdgeDetection?> detect({
    required Uint8List imageBytes,
    int? imageWidth,
    int? imageHeight,
  });
}
