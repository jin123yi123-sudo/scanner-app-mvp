import 'dart:io';

import 'package:flutter/material.dart';

Widget buildPlatformFileImage(
  String imagePath, {
  required BoxFit fit,
}) {
  return Image.file(
    File(imagePath),
    width: double.infinity,
    height: double.infinity,
    fit: fit,
  );
}
