# Project Status

## Current scope

Scanner App is a local-first Flutter document scanner. The Android flow covers
image capture/import, edge detection, perspective correction, scan filters,
on-device OCR, multi-page document management, privacy edits, and PDF export.

## Supported platforms

- **Android:** primary implementation and validation target.
- **Web:** compatibility implementation with mock OCR.
- **iOS:** core implementation is designed but requires macOS/Xcode and a
  physical iPhone for build and acceptance testing.

## Validation record

- `flutter analyze --no-pub` has passed in the project environment.
- Android arm64 debug APK builds have passed.
- The scan-to-PDF flow has received repeated Android device verification.
- The latest mosaic/black-redaction changes still need a final APK regression
  pass on a physical device.

## Known local limitation

On the current Windows environment, `flutter_tester.exe` can exit before the
test suite loads. The test source remains in the repository; rerun it in a
working Flutter test environment before relying on the automated suite.
