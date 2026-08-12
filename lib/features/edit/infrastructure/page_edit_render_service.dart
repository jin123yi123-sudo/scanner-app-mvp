import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/edit/domain/models/annotation_stroke.dart';
import 'package:scanner_app_mvp/features/edit/domain/models/page_edit_operation.dart';
import 'package:scanner_app_mvp/features/edit/infrastructure/page_edit_image_loader_stub.dart'
    if (dart.library.io) 'package:scanner_app_mvp/features/edit/infrastructure/page_edit_image_loader_io.dart';

typedef SignatureBytesResolver = Future<Uint8List?> Function(String path);
typedef SignatureFailureLogger = void Function(String path, Object error);

class PageEditRenderService {
  const PageEditRenderService();

  Future<Uint8List?> renderPage(
    ScanPage page,
    List<PageEditOperation> operations, {
    SignatureBytesResolver? signatureResolver,
    SignatureFailureLogger? onSignatureFailure,
  }) async {
    final rasterOperations = operations
        .where((operation) =>
            operation.type == PageEditOperationType.mosaic ||
            operation.type == PageEditOperationType.annotation ||
            operation.type == PageEditOperationType.signature)
        .toList(growable: false);
    if (rasterOperations.isEmpty) return page.displayImageBytes;

    final sourceBytes = page.displayImageBytes ??
        await loadPageEditImageBytes(page.displayImagePath);
    if (sourceBytes == null) return null;
    final synchronousOperations = rasterOperations
        .where((operation) => operation.type != PageEditOperationType.signature)
        .toList(growable: false);
    final initialRender = renderBytes(sourceBytes, synchronousOperations);
    if (initialRender == null) return null;
    var rendered = initialRender;
    if (signatureResolver == null) return rendered;

    for (final operation in rasterOperations.where(
      (operation) => operation.type == PageEditOperationType.signature,
    )) {
      final signaturePath = operation.payload['signaturePath'];
      if (signaturePath is! String || signaturePath.isEmpty) continue;
      try {
        final signatureBytes = await signatureResolver(signaturePath);
        if (signatureBytes == null) {
          onSignatureFailure?.call(
            signaturePath,
            StateError('Signature snapshot is unavailable'),
          );
          continue;
        }
        final signatureRender =
            _renderSignature(rendered, operation.payload, signatureBytes);
        if (signatureRender == null) {
          onSignatureFailure?.call(
            signaturePath,
            const FormatException('Signature snapshot is not a valid image'),
          );
          continue;
        }
        rendered = signatureRender;
      } catch (error) {
        onSignatureFailure?.call(signaturePath, error);
        // A missing or unreadable immutable snapshot must not discard other edits.
      }
    }
    return rendered;
  }

  Uint8List? renderBytes(
    Uint8List sourceBytes,
    List<PageEditOperation> operations,
  ) {
    final source = img.decodeImage(sourceBytes);
    if (source == null) return null;
    final output = img.Image.from(source);

    for (final operation in operations.where(
      (operation) => operation.type == PageEditOperationType.mosaic,
    )) {
      final rect = _pixelRect(output, operation.payload);
      if (rect == null) continue;
      final style = operation.payload['style']?.toString() ?? 'black';
      if (style == 'pixelated') {
        _pixelate(output, rect);
      } else {
        _fillBlack(output, rect);
      }
    }
    for (final operation in operations.where(
      (operation) => operation.type == PageEditOperationType.annotation,
    )) {
      _drawAnnotations(output, operation.payload);
    }

    return Uint8List.fromList(img.encodePng(output));
  }

  Uint8List? _renderSignature(
    Uint8List sourceBytes,
    Map<String, Object?> payload,
    Uint8List signatureBytes,
  ) {
    final source = img.decodeImage(sourceBytes);
    final signature = img.decodeImage(signatureBytes);
    if (source == null) return sourceBytes;
    if (signature == null) return null;
    final output = img.Image.from(source);
    final rect = _pixelRect(output, payload);
    if (rect == null) return sourceBytes;
    final resized = img.copyResize(
      signature,
      width: rect.width,
      height: rect.height,
      interpolation: img.Interpolation.linear,
    );
    for (var y = 0; y < resized.height; y += 1) {
      for (var x = 0; x < resized.width; x += 1) {
        final foreground = resized.getPixel(x, y);
        _blendPixel(
          output,
          rect.left + x,
          rect.top + y,
          foreground.r.toInt(),
          foreground.g.toInt(),
          foreground.b.toInt(),
          foreground.a.toInt() / 255,
        );
      }
    }
    return Uint8List.fromList(img.encodePng(output));
  }

  void _drawAnnotations(img.Image image, Map<String, Object?> payload) {
    final values = payload['strokes'];
    if (values is! List) return;
    for (final value in values) {
      if (value is! Map) continue;
      final stroke = AnnotationStroke.tryFromJson(
        value.map((key, value) => MapEntry(key.toString(), value)),
      );
      if (stroke == null ||
          stroke.normalizedWidth <= 0 ||
          stroke.opacity <= 0) {
        continue;
      }
      final color = switch (stroke.color) {
        AnnotationColor.red => (255, 0, 0),
        AnnotationColor.blue => (33, 150, 243),
        AnnotationColor.black => (0, 0, 0),
        AnnotationColor.yellow => (255, 235, 59),
      };
      final radius = (stroke.normalizedWidth *
              (image.width < image.height ? image.width : image.height) /
              2)
          .clamp(0.5, double.infinity);
      final mask = List<bool>.filled(image.width * image.height, false);
      for (var index = 1; index < stroke.points.length; index += 1) {
        final start = stroke.points[index - 1];
        final end = stroke.points[index];
        final startX = start.x * (image.width - 1);
        final startY = start.y * (image.height - 1);
        final endX = end.x * (image.width - 1);
        final endY = end.y * (image.height - 1);
        final distance = ((endX - startX).abs() + (endY - startY).abs()).ceil();
        for (var step = 0; step <= distance; step += 1) {
          final amount = distance == 0 ? 0.0 : step / distance;
          _markCircle(
            mask,
            image.width,
            image.height,
            startX + (endX - startX) * amount,
            startY + (endY - startY) * amount,
            radius,
          );
        }
      }
      for (var index = 0; index < mask.length; index += 1) {
        if (!mask[index]) continue;
        _blendPixel(
          image,
          index % image.width,
          index ~/ image.width,
          color.$1,
          color.$2,
          color.$3,
          stroke.opacity,
        );
      }
    }
  }

  void _markCircle(
    List<bool> mask,
    int imageWidth,
    int imageHeight,
    double centerX,
    double centerY,
    double radius,
  ) {
    final left = (centerX - radius).floor().clamp(0, imageWidth - 1);
    final right = (centerX + radius).ceil().clamp(0, imageWidth - 1);
    final top = (centerY - radius).floor().clamp(0, imageHeight - 1);
    final bottom = (centerY + radius).ceil().clamp(0, imageHeight - 1);
    for (var y = top; y <= bottom; y += 1) {
      for (var x = left; x <= right; x += 1) {
        final dx = x - centerX;
        final dy = y - centerY;
        if (dx * dx + dy * dy <= radius * radius) {
          mask[y * imageWidth + x] = true;
        }
      }
    }
  }

  void _blendPixel(
    img.Image image,
    int x,
    int y,
    int red,
    int green,
    int blue,
    double opacity,
  ) {
    if (opacity <= 0) return;
    final background = image.getPixel(x, y);
    final alpha = opacity.clamp(0.0, 1.0);
    final inverse = 1 - alpha;
    image.setPixelRgba(
      x,
      y,
      (red * alpha + background.r.toInt() * inverse).round(),
      (green * alpha + background.g.toInt() * inverse).round(),
      (blue * alpha + background.b.toInt() * inverse).round(),
      255,
    );
  }

  _PixelRect? _pixelRect(img.Image image, Map<String, Object?> payload) {
    final left = _fraction(payload['left']);
    final top = _fraction(payload['top']);
    final width = _fraction(payload['width']);
    final height = _fraction(payload['height']);
    if (left == null || top == null || width == null || height == null) {
      return null;
    }
    if (width <= 0 || height <= 0) return null;

    final x1 = (left * image.width).floor().clamp(0, image.width);
    final y1 = (top * image.height).floor().clamp(0, image.height);
    final x2 = ((left + width) * image.width).ceil().clamp(0, image.width);
    final y2 = ((top + height) * image.height).ceil().clamp(0, image.height);
    if (x2 <= x1 || y2 <= y1) return null;
    return _PixelRect(x1, y1, x2, y2);
  }

  double? _fraction(Object? value) {
    if (value is! num || !value.isFinite) return null;
    return value.toDouble().clamp(0.0, 1.0);
  }

  void _fillBlack(img.Image image, _PixelRect rect) {
    for (var y = rect.top; y < rect.bottom; y += 1) {
      for (var x = rect.left; x < rect.right; x += 1) {
        image.setPixelRgba(x, y, 0, 0, 0, 255);
      }
    }
  }

  void _pixelate(img.Image image, _PixelRect rect) {
    final shortestSide = rect.width < rect.height ? rect.width : rect.height;
    final blockSize = (shortestSide ~/ 12).clamp(10, 36);

    for (var blockY = rect.top; blockY < rect.bottom; blockY += blockSize) {
      final bottom = (blockY + blockSize).clamp(rect.top, rect.bottom);
      for (var blockX = rect.left; blockX < rect.right; blockX += blockSize) {
        final right = (blockX + blockSize).clamp(rect.left, rect.right);
        var red = 0;
        var green = 0;
        var blue = 0;
        var alpha = 0;
        var count = 0;
        for (var y = blockY; y < bottom; y += 1) {
          for (var x = blockX; x < right; x += 1) {
            final pixel = image.getPixel(x, y);
            red += pixel.r.toInt();
            green += pixel.g.toInt();
            blue += pixel.b.toInt();
            alpha += pixel.a.toInt();
            count += 1;
          }
        }
        if (count == 0) continue;
        final averageRed = red ~/ count;
        final averageGreen = green ~/ count;
        final averageBlue = blue ~/ count;
        final averageAlpha = alpha ~/ count;
        for (var y = blockY; y < bottom; y += 1) {
          for (var x = blockX; x < right; x += 1) {
            image.setPixelRgba(
              x,
              y,
              averageRed,
              averageGreen,
              averageBlue,
              averageAlpha,
            );
          }
        }
      }
    }
  }
}

class _PixelRect {
  const _PixelRect(this.left, this.top, this.right, this.bottom);

  final int left;
  final int top;
  final int right;
  final int bottom;

  int get width => right - left;
  int get height => bottom - top;
}
