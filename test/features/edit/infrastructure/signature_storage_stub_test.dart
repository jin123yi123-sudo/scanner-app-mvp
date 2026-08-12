import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:scanner_app_mvp/features/edit/infrastructure/signature_storage_stub.dart';

void main() {
  test('unsupported save reports its error through the returned future', () {
    final storage = createSignatureStorage();

    late final Future<Object?> result;
    expect(
      () => result = storage.save(Uint8List(0)),
      returnsNormally,
    );
    expect(result, throwsUnsupportedError);
  });
}
