import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import 'signature_storage.dart';

SignatureStorage createSignatureStorage() => _IoSignatureStorage();

final class _IoSignatureStorage implements SignatureStorage {
  Future<Directory> _signatureDirectory() async {
    final documentsDirectory = await getApplicationDocumentsDirectory();
    return Directory(path.join(documentsDirectory.path, 'signatures'));
  }

  Future<File> _signatureFile() async {
    final directory = await _signatureDirectory();
    return File(path.join(directory.path, 'default_signature.png'));
  }

  @override
  Future<StoredSignature?> load() async {
    final file = await _signatureFile();
    if (!await file.exists()) {
      return null;
    }
    return StoredSignature(path: file.path, bytes: await file.readAsBytes());
  }

  @override
  Future<StoredSignature> save(Uint8List pngBytes) async {
    final file = await _signatureFile();
    await file.parent.create(recursive: true);
    await file.writeAsBytes(pngBytes, flush: true);
    return StoredSignature(
        path: file.path, bytes: Uint8List.fromList(pngBytes));
  }

  @override
  Future<void> delete() async {
    final file = await _signatureFile();
    if (await file.exists()) {
      await file.delete();
    }
  }

  @override
  Future<StoredSignature> saveSnapshot(
    String operationId,
    Uint8List pngBytes,
  ) async {
    final directory = await _signatureDirectory();
    final file = File(path.join(directory.path, 'signature_$operationId.png'));
    await directory.create(recursive: true);
    await file.writeAsBytes(pngBytes, flush: true);
    return StoredSignature(
      path: file.path,
      bytes: Uint8List.fromList(pngBytes),
    );
  }

  @override
  Future<void> deleteSnapshot(String snapshotPath) async {
    final directory = await _signatureDirectory();
    final file = File(snapshotPath);
    final expectedDirectory = path.canonicalize(directory.absolute.path);
    final candidate = path.canonicalize(file.absolute.path);
    if (path.dirname(candidate) != expectedDirectory ||
        path.basename(candidate) == 'default_signature.png' ||
        !path.basename(candidate).startsWith('signature_edit_')) {
      return;
    }
    if (await file.exists()) await file.delete();
  }
}
