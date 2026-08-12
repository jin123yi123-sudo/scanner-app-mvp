import 'dart:typed_data';

import 'signature_storage.dart';

SignatureStorage createSignatureStorage() => _UnsupportedSignatureStorage();

final class _UnsupportedSignatureStorage implements SignatureStorage {
  @override
  Future<void> delete() async {}

  @override
  Future<StoredSignature?> load() async => null;

  @override
  Future<StoredSignature> save(Uint8List pngBytes) async {
    throw UnsupportedError(
        'Signature storage is unavailable on this platform.');
  }

  @override
  Future<StoredSignature> saveSnapshot(
    String operationId,
    Uint8List pngBytes,
  ) async {
    throw UnsupportedError(
        'Signature storage is unavailable on this platform.');
  }

  @override
  Future<void> deleteSnapshot(String snapshotPath) async {}
}
