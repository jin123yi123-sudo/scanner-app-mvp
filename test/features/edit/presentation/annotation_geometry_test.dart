import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:scanner_app_mvp/features/edit/presentation/annotation_geometry.dart';

void main() {
  test('contain rect centers portrait image with horizontal letterboxing', () {
    final rect = fittedContainRect(
      const Size(1000, 500),
      const Size(500, 1000),
    );
    expect(rect, const Rect.fromLTWH(375, 0, 250, 500));
  });

  test('normalization ignores letterbox touches', () {
    const rect = Rect.fromLTWH(375, 0, 250, 500);
    expect(normalizeImagePoint(const Offset(100, 250), rect), isNull);
    expect(
      normalizeImagePoint(const Offset(500, 250), rect),
      const Offset(0.5, 0.5),
    );
  });

  test('continued stroke clamps outside touches to image edge', () {
    const rect = Rect.fromLTWH(375, 0, 250, 500);
    expect(
      normalizeImagePoint(
        const Offset(1000, 600),
        rect,
        clampOutside: true,
      ),
      const Offset(1, 1),
    );
  });
}
