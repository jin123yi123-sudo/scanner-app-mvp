import 'package:flutter/material.dart';
import 'package:scanner_app_mvp/core/theme/app_colors.dart';

Widget buildPlatformFileImage(
  String imagePath, {
  required BoxFit fit,
}) {
  return const Center(
    child: Icon(
      Icons.image_not_supported_outlined,
      color: AppColors.muted,
      size: 42,
    ),
  );
}
