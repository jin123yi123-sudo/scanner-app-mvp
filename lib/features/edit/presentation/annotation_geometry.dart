import 'dart:math' as math;

import 'package:flutter/widgets.dart';

Rect fittedContainRect(Size viewport, Size image) {
  if (viewport.isEmpty || image.isEmpty) return Rect.zero;
  final scale = math.min(
    viewport.width / image.width,
    viewport.height / image.height,
  );
  final fitted = Size(image.width * scale, image.height * scale);
  return Alignment.center.inscribe(fitted, Offset.zero & viewport);
}

Offset? normalizeImagePoint(
  Offset viewportPoint,
  Rect imageRect, {
  bool clampOutside = false,
}) {
  if (imageRect.isEmpty) return null;
  if (!clampOutside && !imageRect.contains(viewportPoint)) return null;
  final point = clampOutside
      ? Offset(
          viewportPoint.dx.clamp(imageRect.left, imageRect.right),
          viewportPoint.dy.clamp(imageRect.top, imageRect.bottom),
        )
      : viewportPoint;
  return Offset(
    ((point.dx - imageRect.left) / imageRect.width).clamp(0, 1),
    ((point.dy - imageRect.top) / imageRect.height).clamp(0, 1),
  );
}
