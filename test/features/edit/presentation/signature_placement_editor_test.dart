import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:scanner_app_mvp/features/edit/presentation/signature_placement_editor.dart';

void main() {
  test('vertical corner drag resizes along the signature aspect ratio', () {
    final resized = resizedSignatureWidth(
      width: 0.3,
      delta: const Offset(0, 20),
      pageSize: const Size(200, 400),
      signatureAspectRatio: 2,
    );

    expect(resized, greaterThan(0.3));
  });

  test('diagonal corner drag projects both axes onto resize direction', () {
    final horizontalOnly = resizedSignatureWidth(
      width: 0.3,
      delta: const Offset(20, 0),
      pageSize: const Size(200, 400),
      signatureAspectRatio: 2,
    );
    final diagonal = resizedSignatureWidth(
      width: 0.3,
      delta: const Offset(20, 20),
      pageSize: const Size(200, 400),
      signatureAspectRatio: 2,
    );

    expect(diagonal, greaterThan(horizontalOnly));
  });
}
