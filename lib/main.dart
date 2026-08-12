import 'package:flutter/material.dart';
import 'package:scanner_app_mvp/app/app_dependencies.dart';
import 'package:scanner_app_mvp/app/scanner_app.dart';

void main() {
  runApp(
    ScannerApp(
      dependencies: AppDependencies.mock(),
    ),
  );
}

