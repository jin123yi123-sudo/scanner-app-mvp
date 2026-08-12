import 'dart:io';

Future<bool?> exportFileExists(String filePath) async {
  if (filePath.trim().isEmpty) {
    return false;
  }
  return File(filePath).exists();
}
