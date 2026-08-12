import 'dart:typed_data';

import 'signature_storage_stub.dart'
    if (dart.library.io) 'signature_storage_io.dart' as implementation;

class StoredSignature {
  const StoredSignature({required this.path, required this.bytes});

  final String path;
  final Uint8List bytes;
}

abstract interface class SignatureStorage {
  Future<StoredSignature?> load();
  Future<StoredSignature> save(Uint8List pngBytes);
  Future<void> delete();
  Future<StoredSignature> saveSnapshot(
    String operationId,
    Uint8List pngBytes,
  );
  Future<void> deleteSnapshot(String snapshotPath);
}

SignatureStorage createSignatureStorage() =>
    implementation.createSignatureStorage();

final SignatureStorage _defaultSignatureStorage = createSignatureStorage();

Future<StoredSignature?> loadStoredSignature() =>
    _defaultSignatureStorage.load();

Future<StoredSignature> saveSignature(Uint8List pngBytes) =>
    _defaultSignatureStorage.save(pngBytes);

Future<void> deleteStoredSignature() => _defaultSignatureStorage.delete();

Future<StoredSignature> saveSignatureSnapshot(
  String operationId,
  Uint8List pngBytes,
) =>
    _defaultSignatureStorage.saveSnapshot(operationId, pngBytes);

Future<void> deleteSignatureSnapshot(String snapshotPath) =>
    _defaultSignatureStorage.deleteSnapshot(snapshotPath);
