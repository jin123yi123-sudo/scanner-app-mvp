import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/edit/domain/models/annotation_stroke.dart';
import 'package:scanner_app_mvp/features/edit/domain/models/page_edit_operation.dart';
import 'package:scanner_app_mvp/features/edit/infrastructure/page_edit_render_service.dart';

void main() {
  const service = PageEditRenderService();

  PageEditOperation mosaic(Map<String, Object?> payload) => PageEditOperation(
        id: 'edit-1',
        documentId: 'doc-1',
        pageId: 'page-1',
        type: PageEditOperationType.mosaic,
        payload: payload,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

  PageEditOperation operation(
    PageEditOperationType type,
    Map<String, Object?> payload,
  ) =>
      PageEditOperation(
        id: 'edit-${type.name}',
        documentId: 'doc-1',
        pageId: 'page-1',
        type: type,
        payload: payload,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      );

  Uint8List sourceBytes({int width = 40, int height = 40}) {
    final image = img.Image(width: width, height: height);
    for (var y = 0; y < height; y += 1) {
      for (var x = 0; x < width; x += 1) {
        image.setPixelRgba(x, y, x * 6, y * 6, 120, 255);
      }
    }
    return Uint8List.fromList(img.encodePng(image));
  }

  test('black style produces fully opaque black pixels', () {
    final result = service.renderBytes(sourceBytes(), [
      mosaic({
        'left': 0.25,
        'top': 0.25,
        'width': 0.5,
        'height': 0.5,
        'style': 'black',
      }),
    ]);

    final pixel = img.decodeImage(result!)!.getPixel(20, 20);
    expect(
      [pixel.r.toInt(), pixel.g.toInt(), pixel.b.toInt(), pixel.a.toInt()],
      [0, 0, 0, 255],
    );
  });

  test('missing style remains a black redaction', () {
    final result = service.renderBytes(sourceBytes(), [
      mosaic({'left': 0, 'top': 0, 'width': 0.5, 'height': 0.5}),
    ]);

    final pixel = img.decodeImage(result!)!.getPixel(5, 5);
    expect(
      [pixel.r.toInt(), pixel.g.toInt(), pixel.b.toInt(), pixel.a.toInt()],
      [0, 0, 0, 255],
    );
  });

  test('unknown style remains a black redaction', () {
    final result = service.renderBytes(sourceBytes(), [
      mosaic({
        'left': 0,
        'top': 0,
        'width': 0.5,
        'height': 0.5,
        'style': 'unknown',
      }),
    ]);

    final pixel = img.decodeImage(result!)!.getPixel(5, 5);
    expect(pixel.r.toInt(), 0);
    expect(pixel.g.toInt(), 0);
    expect(pixel.b.toInt(), 0);
    expect(pixel.a.toInt(), 255);
  });

  test('pixelated style creates constant-color blocks without black fill', () {
    final result = service.renderBytes(sourceBytes(), [
      mosaic({
        'left': 0,
        'top': 0,
        'width': 1,
        'height': 1,
        'style': 'pixelated',
      }),
    ]);

    final image = img.decodeImage(result!)!;
    final first = image.getPixel(1, 1);
    final second = image.getPixel(5, 5);
    expect(first.r.toInt(), second.r.toInt());
    expect(first.g.toInt(), second.g.toInt());
    expect(first.b.toInt(), second.b.toInt());
    expect(first.r.toInt(), isNot(0));
  });

  test('out-of-range rectangles are clamped and source is unchanged', () {
    final source = sourceBytes();
    final original = Uint8List.fromList(source);
    final result = service.renderBytes(source, [
      mosaic({
        'left': -0.5,
        'top': 0.8,
        'width': 1.0,
        'height': 0.8,
        'style': 'black',
      }),
    ]);

    expect(result, isNotNull);
    expect(source, original);
    final pixel = img.decodeImage(result!)!.getPixel(1, 39);
    expect(pixel.r.toInt(), 0);
  });

  test('zero-size operations are ignored', () {
    final source = sourceBytes();
    final result = service.renderBytes(source, [
      mosaic({'left': 0.2, 'top': 0.2, 'width': 0, 'height': 0}),
    ]);

    final actual = img.decodeImage(result!)!.getPixel(10, 10);
    final expected = img.decodeImage(source)!.getPixel(10, 10);
    expect(actual.r.toInt(), expected.r.toInt());
    expect(actual.g.toInt(), expected.g.toInt());
    expect(actual.b.toInt(), expected.b.toInt());
    expect(actual.a.toInt(), expected.a.toInt());
  });

  test('pixels outside a mosaic selection remain unchanged', () {
    final source = sourceBytes();
    final result = service.renderBytes(source, [
      mosaic({
        'left': 0.5,
        'top': 0.5,
        'width': 0.5,
        'height': 0.5,
        'style': 'pixelated',
      }),
    ]);

    final actual = img.decodeImage(result!)!.getPixel(5, 5);
    final expected = img.decodeImage(source)!.getPixel(5, 5);
    expect(actual.r.toInt(), expected.r.toInt());
    expect(actual.g.toInt(), expected.g.toInt());
    expect(actual.b.toInt(), expected.b.toInt());
  });

  for (final color in [
    AnnotationColor.red,
    AnnotationColor.blue,
    AnnotationColor.black,
  ]) {
    test('${color.name} pen renders expected pixels', () {
      final stroke = AnnotationStroke(
        tool: AnnotationTool.pen,
        color: color,
        normalizedWidth: 0.1,
        opacity: 1,
        points: [AnnotationPoint(0.1, 0.5), AnnotationPoint(0.9, 0.5)],
      );
      final result = service.renderBytes(sourceBytes(), [
        operation(PageEditOperationType.annotation, {
          'strokes': [stroke.toJson()],
        }),
      ]);
      final pixel = img.decodeImage(result!)!.getPixel(20, 20);
      final expected = switch (color) {
        AnnotationColor.red => [255, 0, 0],
        AnnotationColor.blue => [33, 150, 243],
        AnnotationColor.black => [0, 0, 0],
        AnnotationColor.yellow => throw StateError('unreachable'),
      };
      expect(
        [pixel.r.toInt(), pixel.g.toInt(), pixel.b.toInt()],
        expected,
      );
    });
  }

  test('yellow highlighter alpha blends once with the source', () {
    final source = sourceBytes();
    final stroke = AnnotationStroke(
      tool: AnnotationTool.highlighter,
      color: AnnotationColor.yellow,
      normalizedWidth: 0.1,
      opacity: 0.5,
      points: [AnnotationPoint(0.1, 0.5), AnnotationPoint(0.9, 0.5)],
    );
    final result = service.renderBytes(source, [
      operation(PageEditOperationType.annotation, {
        'strokes': [stroke.toJson()],
      }),
    ]);
    final original = img.decodeImage(source)!.getPixel(20, 20);
    final pixel = img.decodeImage(result!)!.getPixel(20, 20);
    expect(pixel.r.toInt(), ((255 + original.r.toInt()) / 2).round());
    expect(pixel.g.toInt(), ((235 + original.g.toInt()) / 2).round());
    expect(pixel.b.toInt(), ((59 + original.b.toInt()) / 2).round());
  });

  test('normalized coordinates map at two image sizes', () {
    final stroke = AnnotationStroke(
      tool: AnnotationTool.pen,
      color: AnnotationColor.red,
      normalizedWidth: 0.04,
      opacity: 1,
      points: [AnnotationPoint(0.25, 0.5), AnnotationPoint(0.75, 0.5)],
    );
    for (final size in [(40, 40), (80, 60)]) {
      final result = service.renderBytes(
        sourceBytes(width: size.$1, height: size.$2),
        [
          operation(PageEditOperationType.annotation, {
            'strokes': [stroke.toJson()],
          }),
        ],
      );
      final pixel =
          img.decodeImage(result!)!.getPixel(size.$1 ~/ 2, size.$2 ~/ 2);
      expect(pixel.r.toInt(), 255);
      expect(pixel.g.toInt(), 0);
      expect(pixel.b.toInt(), 0);
    }
  });

  test('invalid strokes are ignored and input bytes remain unchanged', () {
    final source = sourceBytes();
    final original = Uint8List.fromList(source);
    final result = service.renderBytes(source, [
      operation(PageEditOperationType.annotation, {
        'strokes': [
          {'tool': 'pen', 'color': 'red', 'width': 0.1, 'points': []},
          'not a stroke',
        ],
      }),
    ]);
    expect(source, original);
    expect(img.decodeImage(result!)!.getPixel(20, 20).r.toInt(), 120);
  });

  test('transparent signature is alpha composed and input is unchanged',
      () async {
    final source = sourceBytes();
    final original = Uint8List.fromList(source);
    final signature = img.Image(width: 2, height: 2, numChannels: 4);
    for (var y = 0; y < 2; y += 1) {
      for (var x = 0; x < 2; x += 1) {
        signature.setPixelRgba(x, y, 255, 0, 0, 128);
      }
    }
    final page = ScanPage(
      id: 'page-1',
      documentId: 'doc-1',
      pageIndex: 0,
      originalImagePath: 'unused',
      imageBytes: source,
    );
    final result = await service.renderPage(
      page,
      [
        operation(PageEditOperationType.signature, {
          'signaturePath': 'snapshot.png',
          'left': 0.25,
          'top': 0.25,
          'width': 0.5,
          'height': 0.5,
        }),
      ],
      signatureResolver: (_) async =>
          Uint8List.fromList(img.encodePng(signature)),
    );
    final originalPixel = img.decodeImage(source)!.getPixel(20, 20);
    final pixel = img.decodeImage(result!)!.getPixel(20, 20);
    expect(pixel.r.toInt(), greaterThan(originalPixel.r.toInt()));
    expect(pixel.g.toInt(), lessThan(originalPixel.g.toInt()));
    expect(source, original);
  });

  test('shuffled operations still render mosaic then annotation then signature',
      () async {
    final stroke = AnnotationStroke(
      tool: AnnotationTool.pen,
      color: AnnotationColor.red,
      normalizedWidth: 0.2,
      opacity: 1,
      points: [AnnotationPoint(0.1, 0.5), AnnotationPoint(0.9, 0.5)],
    );
    final signature = img.Image(width: 2, height: 2, numChannels: 4)
      ..clear(img.ColorRgba8(0, 0, 255, 128));
    final page = ScanPage(
      id: 'page-1',
      documentId: 'doc-1',
      pageIndex: 0,
      originalImagePath: 'unused',
      imageBytes: sourceBytes(),
    );
    final result = await service.renderPage(
      page,
      [
        operation(PageEditOperationType.signature, {
          'signaturePath': 'snapshot.png',
          'left': 0,
          'top': 0,
          'width': 1,
          'height': 1,
        }),
        operation(PageEditOperationType.annotation, {
          'strokes': [stroke.toJson()],
        }),
        mosaic({
          'left': 0,
          'top': 0,
          'width': 1,
          'height': 1,
          'style': 'black',
        }),
      ],
      signatureResolver: (_) async =>
          Uint8List.fromList(img.encodePng(signature)),
    );
    final pixel = img.decodeImage(result!)!.getPixel(20, 20);
    expect(pixel.r.toInt(), closeTo(127, 1));
    expect(pixel.g.toInt(), 0);
    expect(pixel.b.toInt(), closeTo(128, 1));
  });

  test('missing and throwing signature resolvers preserve prior edits',
      () async {
    final stroke = AnnotationStroke(
      tool: AnnotationTool.pen,
      color: AnnotationColor.red,
      normalizedWidth: 0.1,
      opacity: 1,
      points: [AnnotationPoint(0.1, 0.5), AnnotationPoint(0.9, 0.5)],
    );
    final page = ScanPage(
      id: 'page-1',
      documentId: 'doc-1',
      pageIndex: 0,
      originalImagePath: 'unused',
      imageBytes: sourceBytes(),
    );
    final operations = [
      operation(PageEditOperationType.annotation, {
        'strokes': [stroke.toJson()],
      }),
      operation(PageEditOperationType.signature, {
        'signaturePath': 'missing.png',
        'left': 0,
        'top': 0,
        'width': 1,
        'height': 1,
      }),
    ];
    for (final resolver in <SignatureBytesResolver>[
      (_) async => null,
      (_) async => throw const FileSystemException('unreadable'),
    ]) {
      final result = await service.renderPage(
        page,
        operations,
        signatureResolver: resolver,
      );
      final pixel = img.decodeImage(result!)!.getPixel(20, 20);
      expect(
        [pixel.r.toInt(), pixel.g.toInt(), pixel.b.toInt()],
        [255, 0, 0],
      );
    }
  });

  test('malformed and non-finite mosaic rectangles are ignored', () {
    final source = sourceBytes();
    final result = service.renderBytes(source, [
      mosaic({'left': 'bad', 'top': 0, 'width': 1, 'height': 1}),
      mosaic({
        'left': 0,
        'top': double.nan,
        'width': 1,
        'height': double.infinity,
      }),
    ]);
    final actual = img.decodeImage(result!)!.getPixel(20, 20);
    final expected = img.decodeImage(source)!.getPixel(20, 20);
    expect(actual.r.toInt(), expected.r.toInt());
    expect(actual.g.toInt(), expected.g.toInt());
    expect(actual.b.toInt(), expected.b.toInt());
  });

  test('malformed signature rectangle is ignored while annotation remains',
      () async {
    final stroke = AnnotationStroke(
      tool: AnnotationTool.pen,
      color: AnnotationColor.blue,
      normalizedWidth: 0.1,
      opacity: 1,
      points: [AnnotationPoint(0.1, 0.5), AnnotationPoint(0.9, 0.5)],
    );
    final signature = img.Image(width: 2, height: 2)
      ..clear(img.ColorRgb8(255, 0, 0));
    final page = ScanPage(
      id: 'page-1',
      documentId: 'doc-1',
      pageIndex: 0,
      originalImagePath: 'unused',
      imageBytes: sourceBytes(),
    );
    final result = await service.renderPage(
      page,
      [
        operation(PageEditOperationType.annotation, {
          'strokes': [stroke.toJson()],
        }),
        operation(PageEditOperationType.signature, {
          'signaturePath': 'snapshot.png',
          'left': <Object>[],
          'top': double.nan,
          'width': 1,
          'height': double.infinity,
        }),
      ],
      signatureResolver: (_) async =>
          Uint8List.fromList(img.encodePng(signature)),
    );
    final pixel = img.decodeImage(result!)!.getPixel(20, 20);
    expect(
      [pixel.r.toInt(), pixel.g.toInt(), pixel.b.toInt()],
      [33, 150, 243],
    );
  });
}
