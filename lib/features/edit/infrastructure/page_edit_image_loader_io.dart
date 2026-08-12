import 'dart:io';
import 'dart:typed_data';

Future<Uint8List?> loadPageEditImageBytes(String imagePath) async {
  final file = File(imagePath);
  if (!await file.exists()) return null;
  return file.readAsBytes();
}

Future<String?> pageEditImageRevision(String imagePath) async {
  final file = File(imagePath);
  if (!await file.exists()) return null;
  final stat = await file.stat();
  return '${stat.modified.microsecondsSinceEpoch}:${stat.size}';
}
