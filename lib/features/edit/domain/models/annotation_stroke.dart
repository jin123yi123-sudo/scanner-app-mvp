enum AnnotationTool { pen, highlighter }

enum AnnotationColor { red, blue, black, yellow }

class AnnotationPoint {
  factory AnnotationPoint(double x, double y) {
    if (!x.isFinite || !y.isFinite) {
      throw ArgumentError('Annotation point coordinates must be finite');
    }
    return AnnotationPoint._(_clampNormalized(x), _clampNormalized(y));
  }

  const AnnotationPoint._(this.x, this.y);

  final double x;
  final double y;

  Map<String, Object?> toJson() => {'x': x, 'y': y};

  static AnnotationPoint? tryFromJson(Object? value) {
    if (value is! Map) {
      return null;
    }
    final x = value['x'];
    final y = value['y'];
    if (x is! num || y is! num || !x.isFinite || !y.isFinite) {
      return null;
    }
    return AnnotationPoint(x.toDouble(), y.toDouble());
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AnnotationPoint && x == other.x && y == other.y;

  @override
  int get hashCode => Object.hash(x, y);
}

class AnnotationStroke {
  factory AnnotationStroke({
    required AnnotationTool tool,
    required AnnotationColor color,
    required double normalizedWidth,
    required double opacity,
    required List<AnnotationPoint> points,
  }) {
    if (!normalizedWidth.isFinite || !opacity.isFinite) {
      throw ArgumentError('Annotation width and opacity must be finite');
    }
    return AnnotationStroke._(
      tool: tool,
      color: color,
      normalizedWidth: _clampNormalized(normalizedWidth),
      opacity: _clampNormalized(opacity),
      points: List<AnnotationPoint>.unmodifiable(points),
    );
  }

  const AnnotationStroke._({
    required this.tool,
    required this.color,
    required this.normalizedWidth,
    required this.opacity,
    required this.points,
  });

  final AnnotationTool tool;
  final AnnotationColor color;
  final double normalizedWidth;
  final double opacity;
  final List<AnnotationPoint> points;

  Map<String, Object?> toJson() => {
        'tool': tool.name,
        'color': color.name,
        'width': normalizedWidth,
        'opacity': opacity,
        'points': points.map((point) => point.toJson()).toList(growable: false),
      };

  static AnnotationStroke? tryFromJson(Map<String, Object?> value) {
    final tool = _toolFromWireValue(value['tool']);
    final color = _colorFromWireValue(value['color']);
    final width = value['width'];
    final opacity = value['opacity'];
    final pointValues = value['points'];
    if (tool == null ||
        color == null ||
        width is! num ||
        opacity is! num ||
        !width.isFinite ||
        !opacity.isFinite ||
        pointValues is! List) {
      return null;
    }

    final points = pointValues
        .map(AnnotationPoint.tryFromJson)
        .whereType<AnnotationPoint>()
        .toList(growable: false);
    if (points.length < 2) {
      return null;
    }

    return AnnotationStroke(
      tool: tool,
      color: color,
      normalizedWidth: width.toDouble(),
      opacity: opacity.toDouble(),
      points: points,
    );
  }

  static AnnotationTool? _toolFromWireValue(Object? value) {
    for (final tool in AnnotationTool.values) {
      if (tool.name == value) {
        return tool;
      }
    }
    return null;
  }

  static AnnotationColor? _colorFromWireValue(Object? value) {
    for (final color in AnnotationColor.values) {
      if (color.name == value) {
        return color;
      }
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AnnotationStroke &&
          tool == other.tool &&
          color == other.color &&
          normalizedWidth == other.normalizedWidth &&
          opacity == other.opacity &&
          _pointsEqual(points, other.points);

  @override
  int get hashCode => Object.hash(
        tool,
        color,
        normalizedWidth,
        opacity,
        Object.hashAll(points),
      );

  static bool _pointsEqual(
    List<AnnotationPoint> left,
    List<AnnotationPoint> right,
  ) {
    if (left.length != right.length) {
      return false;
    }
    for (var index = 0; index < left.length; index++) {
      if (left[index] != right[index]) {
        return false;
      }
    }
    return true;
  }
}

double _clampNormalized(double value) {
  if (value < 0) {
    return 0;
  }
  if (value > 1) {
    return 1;
  }
  return value;
}
