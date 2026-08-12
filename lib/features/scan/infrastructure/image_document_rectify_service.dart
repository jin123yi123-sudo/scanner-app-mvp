import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, debugPrintStack;
import 'package:image/image.dart' as img;
import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/scan/domain/document_rectify_service.dart';
import 'package:scanner_app_mvp/features/scan/infrastructure/document_rectify_storage_contract.dart';
import 'package:scanner_app_mvp/features/scan/infrastructure/document_rectify_storage_stub.dart'
    if (dart.library.io) 'package:scanner_app_mvp/features/scan/infrastructure/document_rectify_storage_io.dart';

class ImageDocumentRectifyService implements DocumentRectifyService {
  ImageDocumentRectifyService({
    DocumentRectifyStorage? storage,
  }) : _storage = storage ?? createDocumentRectifyStorage();

  final DocumentRectifyStorage _storage;

  @override
  Future<ScanPage> rectifyPage(ScanPage page) async {
    final stopwatch = Stopwatch()..start();
    debugPrint(
      'Rectify start: pageId=${page.id}, pageIndex=${page.pageIndex}',
    );

    try {
      final sourceBytes = await _storage.readSourceImageBytes(page);
      if (sourceBytes == null) {
        throw StateError('Source image is unavailable.');
      }

      final sourceImage = img.decodeImage(sourceBytes);
      if (sourceImage == null) {
        throw StateError('Source image could not be decoded.');
      }

      debugPrint(
        'Rectify original image width=${sourceImage.width}, '
        'height=${sourceImage.height}',
      );
      final normalizedQuad = _NormalizedQuad.fromJson(page.cropPointsJson);
      debugPrint(
        'Rectify crop points normalized=${normalizedQuad.toDebugString()}',
      );
      final pixelQuad = normalizedQuad.toPixelQuad(
        width: sourceImage.width,
        height: sourceImage.height,
      );
      debugPrint(
        'Rectify crop points source pixels=${pixelQuad.toDebugString()}',
      );
      final guardPadding = pixelQuad.guardPadding(
        fraction: 0.006,
        minPixels: 2,
        maxPixels: 16,
      );
      final guardedPixelQuad = pixelQuad.expandWithinBounds(
        maxX: math.max(0, sourceImage.width - 1).toDouble(),
        maxY: math.max(0, sourceImage.height - 1).toDouble(),
        padding: guardPadding,
      );
      debugPrint(
        'Rectify guard padding pixels=${guardPadding.toStringAsFixed(2)}, '
        'guarded points=${guardedPixelQuad.toDebugString()}',
      );
      final outputSize = guardedPixelQuad.outputSize();
      debugPrint(
        'Rectify outputWidth=${outputSize.width}, '
        'outputHeight=${outputSize.height}',
      );
      final borderFill =
          _estimateNeutralPaperFill(sourceImage, guardedPixelQuad);
      debugPrint(
        'Rectify border fill rgb=(${borderFill.r}, '
        '${borderFill.g}, ${borderFill.b})',
      );
      final warpedImage = _warpPerspective(
        sourceImage: sourceImage,
        quad: guardedPixelQuad,
        outputWidth: outputSize.width,
        outputHeight: outputSize.height,
        borderFill: borderFill,
      );
      final rectifiedImage = _cropUnstableBorder(warpedImage);
      final outputBytes = Uint8List.fromList(
        img.encodeJpg(rectifiedImage, quality: 94),
      );
      final storedImage = await _storage.saveRectifiedImage(
        page: page,
        imageBytes: outputBytes,
      );
      debugPrint('Rectify corrected output path=${storedImage.imagePath}');
      stopwatch.stop();
      debugPrint(
        'Rectify success: pageId=${page.id}, pageIndex=${page.pageIndex}, '
        'elapsed milliseconds=${stopwatch.elapsedMilliseconds}',
      );

      return page.copyWith(
        croppedImagePath: storedImage.imagePath,
        correctedImagePath: storedImage.imagePath,
        correctedImageBytes: storedImage.imageBytes,
        enhancementMode: 'original',
        scanStatus: 'rectified',
        clearEnhancedImageBytes: true,
        clearCorrectedImageBytes: storedImage.imageBytes == null,
      );
    } catch (error, stackTrace) {
      stopwatch.stop();
      debugPrint(
        'Rectify failed: pageId=${page.id}, pageIndex=${page.pageIndex}, '
        'error=$error, elapsed milliseconds=${stopwatch.elapsedMilliseconds}',
      );
      debugPrintStack(stackTrace: stackTrace);
      rethrow;
    }
  }

  img.Image _warpPerspective({
    required img.Image sourceImage,
    required _PixelQuad quad,
    required int outputWidth,
    required int outputHeight,
    required _Rgb borderFill,
  }) {
    final transform = _Homography.fromUnitSquareToQuad(quad);
    final outputImage = img.Image(
      width: outputWidth,
      height: outputHeight,
      numChannels: sourceImage.numChannels,
    );
    final maxX = (sourceImage.width - 1).toDouble();
    final maxY = (sourceImage.height - 1).toDouble();

    for (var y = 0; y < outputHeight; y += 1) {
      final v = outputHeight == 1 ? 0.0 : y / (outputHeight - 1);
      for (var x = 0; x < outputWidth; x += 1) {
        final u = outputWidth == 1 ? 0.0 : x / (outputWidth - 1);
        final sourcePoint = transform.map(u, v);
        if (sourcePoint.x < 0 ||
            sourcePoint.x > maxX ||
            sourcePoint.y < 0 ||
            sourcePoint.y > maxY) {
          outputImage.setPixelRgba(
            x,
            y,
            borderFill.r,
            borderFill.g,
            borderFill.b,
            255,
          );
          continue;
        }
        final sourceX = sourcePoint.x.clamp(0.0, maxX);
        final sourceY = sourcePoint.y.clamp(0.0, maxY);
        outputImage.setPixel(
          x,
          y,
          sourceImage.getPixelInterpolate(
            sourceX,
            sourceY,
            interpolation: img.Interpolation.linear,
          ),
        );
      }
    }

    return outputImage;
  }

  img.Image _cropUnstableBorder(img.Image image) {
    final shortestSide = math.min(image.width, image.height);
    final inset = (shortestSide * 0.0025).round().clamp(2, 4);
    if (image.width <= inset * 2 + 16 || image.height <= inset * 2 + 16) {
      return image;
    }

    debugPrint('Rectify unstable border inset pixels=$inset');
    return img.copyCrop(
      image,
      x: inset,
      y: inset,
      width: image.width - inset * 2,
      height: image.height - inset * 2,
    );
  }
}

_Rgb _estimateNeutralPaperFill(img.Image sourceImage, _PixelQuad quad) {
  final minX = [
    quad.topLeft.x,
    quad.topRight.x,
    quad.bottomRight.x,
    quad.bottomLeft.x,
  ].reduce(math.min);
  final maxX = [
    quad.topLeft.x,
    quad.topRight.x,
    quad.bottomRight.x,
    quad.bottomLeft.x,
  ].reduce(math.max);
  final minY = [
    quad.topLeft.y,
    quad.topRight.y,
    quad.bottomRight.y,
    quad.bottomLeft.y,
  ].reduce(math.min);
  final maxY = [
    quad.topLeft.y,
    quad.topRight.y,
    quad.bottomRight.y,
    quad.bottomLeft.y,
  ].reduce(math.max);
  final insetX = (maxX - minX) * 0.18;
  final insetY = (maxY - minY) * 0.18;
  final startX = (minX + insetX).round().clamp(0, sourceImage.width - 1);
  final endX = (maxX - insetX).round().clamp(0, sourceImage.width - 1);
  final startY = (minY + insetY).round().clamp(0, sourceImage.height - 1);
  final endY = (maxY - insetY).round().clamp(0, sourceImage.height - 1);
  final sampleWidth = math.max(1, endX - startX + 1);
  final sampleHeight = math.max(1, endY - startY + 1);
  final sampleStep =
      math.max(1, math.sqrt((sampleWidth * sampleHeight) / 12000).floor());
  var redTotal = 0.0;
  var greenTotal = 0.0;
  var blueTotal = 0.0;
  var totalWeight = 0.0;

  for (var y = startY; y <= endY; y += sampleStep) {
    for (var x = startX; x <= endX; x += sampleStep) {
      final stats = _ColorStats.fromColor(sourceImage.getPixel(x, y));
      if (stats.luminance < 130 ||
          stats.saturation > 0.28 ||
          stats.chroma > 52) {
        continue;
      }

      final weight = 0.4 +
          _normalize(
                stats.luminance,
                min: 130,
                max: 255,
              ) *
              0.8 +
          (1 - _normalize(stats.saturation, min: 0, max: 0.28)) * 0.4;
      redTotal += stats.r * weight;
      greenTotal += stats.g * weight;
      blueTotal += stats.b * weight;
      totalWeight += weight;
    }
  }

  if (totalWeight <= 0) {
    return const _Rgb(r: 246, g: 246, b: 246);
  }

  final averageRed = redTotal / totalWeight;
  final averageGreen = greenTotal / totalWeight;
  final averageBlue = blueTotal / totalWeight;
  final neutral =
      ((averageRed + averageGreen + averageBlue) / 3 + 8).clamp(232.0, 248.0);
  return _Rgb(
    r: neutral.round(),
    g: neutral.round(),
    b: neutral.round(),
  );
}

double _normalize(
  num value, {
  required num min,
  required num max,
}) {
  final minValue = min.toDouble();
  final maxValue = max.toDouble();
  if (maxValue <= minValue) {
    return 0;
  }

  return ((value.toDouble() - minValue) / (maxValue - minValue))
      .clamp(0.0, 1.0);
}

class _Rgb {
  const _Rgb({
    required this.r,
    required this.g,
    required this.b,
  });

  final int r;
  final int g;
  final int b;
}

class _ColorStats {
  const _ColorStats({
    required this.r,
    required this.g,
    required this.b,
    required this.luminance,
    required this.saturation,
    required this.chroma,
  });

  factory _ColorStats.fromColor(img.Color color) {
    final r = color.r.toDouble();
    final g = color.g.toDouble();
    final b = color.b.toDouble();
    final maxChannel = math.max(r, math.max(g, b));
    final minChannel = math.min(r, math.min(g, b));
    return _ColorStats(
      r: r,
      g: g,
      b: b,
      luminance: r * 0.299 + g * 0.587 + b * 0.114,
      saturation:
          maxChannel <= 0 ? 0.0 : (maxChannel - minChannel) / maxChannel,
      chroma: maxChannel - minChannel,
    );
  }

  final double r;
  final double g;
  final double b;
  final double luminance;
  final double saturation;
  final double chroma;
}

class _NormalizedQuad {
  const _NormalizedQuad({
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
  });

  final _Point topLeft;
  final _Point topRight;
  final _Point bottomRight;
  final _Point bottomLeft;

  factory _NormalizedQuad.fromJson(String? cropPointsJson) {
    if (cropPointsJson == null || cropPointsJson.trim().isEmpty) {
      throw StateError('Crop points are missing.');
    }

    final decoded = jsonDecode(cropPointsJson);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('Crop points are invalid.');
    }

    final points = decoded['points'];
    if (points is! Map<String, dynamic>) {
      throw StateError('Crop point map is missing.');
    }

    return _NormalizedQuad(
      topLeft: _Point.fromJson(points['topLeft']),
      topRight: _Point.fromJson(points['topRight']),
      bottomRight: _Point.fromJson(points['bottomRight']),
      bottomLeft: _Point.fromJson(points['bottomLeft']),
    );
  }

  _PixelQuad toPixelQuad({
    required int width,
    required int height,
  }) {
    final maxX = math.max(0, width - 1).toDouble();
    final maxY = math.max(0, height - 1).toDouble();

    return _PixelQuad(
      topLeft: topLeft.scale(maxX, maxY),
      topRight: topRight.scale(maxX, maxY),
      bottomRight: bottomRight.scale(maxX, maxY),
      bottomLeft: bottomLeft.scale(maxX, maxY),
    );
  }

  String toDebugString() {
    return '[topLeft=${topLeft.toDebugString()}, '
        'topRight=${topRight.toDebugString()}, '
        'bottomRight=${bottomRight.toDebugString()}, '
        'bottomLeft=${bottomLeft.toDebugString()}]';
  }
}

class _PixelQuad {
  const _PixelQuad({
    required this.topLeft,
    required this.topRight,
    required this.bottomRight,
    required this.bottomLeft,
  });

  final _Point topLeft;
  final _Point topRight;
  final _Point bottomRight;
  final _Point bottomLeft;

  double guardPadding({
    required double fraction,
    required double minPixels,
    required double maxPixels,
  }) {
    final minX = [
      topLeft.x,
      topRight.x,
      bottomRight.x,
      bottomLeft.x,
    ].reduce(math.min);
    final maxX = [
      topLeft.x,
      topRight.x,
      bottomRight.x,
      bottomLeft.x,
    ].reduce(math.max);
    final minY = [
      topLeft.y,
      topRight.y,
      bottomRight.y,
      bottomLeft.y,
    ].reduce(math.min);
    final maxY = [
      topLeft.y,
      topRight.y,
      bottomRight.y,
      bottomLeft.y,
    ].reduce(math.max);
    final shortestSide = math.min(maxX - minX, maxY - minY);
    return math.min(maxPixels, math.max(minPixels, shortestSide * fraction));
  }

  _PixelQuad expandWithinBounds({
    required double maxX,
    required double maxY,
    required double padding,
  }) {
    return _PixelQuad(
      topLeft: topLeft.translate(-padding, -padding).clampTo(maxX, maxY),
      topRight: topRight.translate(padding, -padding).clampTo(maxX, maxY),
      bottomRight: bottomRight.translate(padding, padding).clampTo(maxX, maxY),
      bottomLeft: bottomLeft.translate(-padding, padding).clampTo(maxX, maxY),
    );
  }

  _RectifiedSize outputSize() {
    final topWidth = topLeft.distanceTo(topRight);
    final bottomWidth = bottomLeft.distanceTo(bottomRight);
    final leftHeight = topLeft.distanceTo(bottomLeft);
    final rightHeight = topRight.distanceTo(bottomRight);
    final maxWidth = math.max(topWidth, bottomWidth);
    final maxHeight = math.max(leftHeight, rightHeight);
    final averageWidth = (topWidth + bottomWidth) / 2;
    final averageHeight = (leftHeight + rightHeight) / 2;
    var outputWidth = _balancedSideLength(
      average: averageWidth,
      maximum: maxWidth,
    );
    var outputHeight = _balancedSideLength(
      average: averageHeight,
      maximum: maxHeight,
    );
    final aspect = outputWidth / math.max(1.0, outputHeight);
    final boundingAspect = _boundingAspectRatio();
    final minAspect = math.max(0.35, boundingAspect * 0.68);
    final maxAspect = math.min(3.20, boundingAspect * 1.42);

    if (aspect < minAspect) {
      outputHeight = outputWidth / minAspect;
    } else if (aspect > maxAspect) {
      outputWidth = outputHeight * maxAspect;
    }

    final width = outputWidth.round().clamp(16, 6000).toInt();
    final height = outputHeight.round().clamp(16, 6000).toInt();
    return _RectifiedSize(width: width, height: height);
  }

  double _balancedSideLength({
    required double average,
    required double maximum,
  }) {
    if (maximum <= 0) {
      return 16;
    }
    return math.max(average, maximum * 0.78);
  }

  double _boundingAspectRatio() {
    final minX = [
      topLeft.x,
      topRight.x,
      bottomRight.x,
      bottomLeft.x,
    ].reduce(math.min);
    final maxX = [
      topLeft.x,
      topRight.x,
      bottomRight.x,
      bottomLeft.x,
    ].reduce(math.max);
    final minY = [
      topLeft.y,
      topRight.y,
      bottomRight.y,
      bottomLeft.y,
    ].reduce(math.min);
    final maxY = [
      topLeft.y,
      topRight.y,
      bottomRight.y,
      bottomLeft.y,
    ].reduce(math.max);
    return (maxX - minX) / math.max(1.0, maxY - minY);
  }

  String toDebugString() {
    return '[topLeft=${topLeft.toDebugString()}, '
        'topRight=${topRight.toDebugString()}, '
        'bottomRight=${bottomRight.toDebugString()}, '
        'bottomLeft=${bottomLeft.toDebugString()}]';
  }
}

class _RectifiedSize {
  const _RectifiedSize({
    required this.width,
    required this.height,
  });

  final int width;
  final int height;
}

class _Point {
  const _Point({
    required this.x,
    required this.y,
  });

  final double x;
  final double y;

  factory _Point.fromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      throw StateError('Crop point is invalid.');
    }

    final x = value['x'];
    final y = value['y'];
    if (x is! num || y is! num) {
      throw StateError('Crop point coordinate is invalid.');
    }

    return _Point(
      x: x.toDouble().clamp(0.0, 1.0).toDouble(),
      y: y.toDouble().clamp(0.0, 1.0).toDouble(),
    );
  }

  _Point scale(double scaleX, double scaleY) {
    return _Point(x: x * scaleX, y: y * scaleY);
  }

  _Point translate(double dx, double dy) {
    return _Point(x: x + dx, y: y + dy);
  }

  _Point clampTo(double maxX, double maxY) {
    return _Point(
      x: x.clamp(0.0, maxX).toDouble(),
      y: y.clamp(0.0, maxY).toDouble(),
    );
  }

  double distanceTo(_Point other) {
    final dx = x - other.x;
    final dy = y - other.y;
    return math.sqrt(dx * dx + dy * dy);
  }

  String toDebugString() {
    return '(${x.toStringAsFixed(2)}, ${y.toStringAsFixed(2)})';
  }
}

class _Homography {
  const _Homography({
    required this.a11,
    required this.a12,
    required this.a13,
    required this.a21,
    required this.a22,
    required this.a23,
    required this.a31,
    required this.a32,
  });

  final double a11;
  final double a12;
  final double a13;
  final double a21;
  final double a22;
  final double a23;
  final double a31;
  final double a32;

  factory _Homography.fromUnitSquareToQuad(_PixelQuad quad) {
    final x0 = quad.topLeft.x;
    final y0 = quad.topLeft.y;
    final x1 = quad.topRight.x;
    final y1 = quad.topRight.y;
    final x2 = quad.bottomRight.x;
    final y2 = quad.bottomRight.y;
    final x3 = quad.bottomLeft.x;
    final y3 = quad.bottomLeft.y;
    final sx = x0 - x1 + x2 - x3;
    final sy = y0 - y1 + y2 - y3;

    if (sx.abs() < 0.000001 && sy.abs() < 0.000001) {
      return _Homography(
        a11: x1 - x0,
        a12: x3 - x0,
        a13: x0,
        a21: y1 - y0,
        a22: y3 - y0,
        a23: y0,
        a31: 0,
        a32: 0,
      );
    }

    final dx1 = x1 - x2;
    final dx2 = x3 - x2;
    final dy1 = y1 - y2;
    final dy2 = y3 - y2;
    final denominator = dx1 * dy2 - dx2 * dy1;
    if (denominator.abs() < 0.000001) {
      throw StateError('Crop points are degenerate.');
    }

    final a31 = (sx * dy2 - dx2 * sy) / denominator;
    final a32 = (dx1 * sy - sx * dy1) / denominator;

    return _Homography(
      a11: x1 - x0 + a31 * x1,
      a12: x3 - x0 + a32 * x3,
      a13: x0,
      a21: y1 - y0 + a31 * y1,
      a22: y3 - y0 + a32 * y3,
      a23: y0,
      a31: a31,
      a32: a32,
    );
  }

  _Point map(double u, double v) {
    final denominator = a31 * u + a32 * v + 1;
    if (denominator.abs() < 0.000001) {
      return _Point(x: a13, y: a23);
    }

    return _Point(
      x: (a11 * u + a12 * v + a13) / denominator,
      y: (a21 * u + a22 * v + a23) / denominator,
    );
  }
}
