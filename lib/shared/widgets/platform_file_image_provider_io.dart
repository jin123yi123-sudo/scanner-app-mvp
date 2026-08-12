import 'dart:io';

import 'package:flutter/painting.dart';

ImageProvider<Object>? createPlatformFileImageProvider(String imagePath) {
  return FileImage(File(imagePath));
}
