import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

@visibleForTesting
double resizedSignatureWidth({
  required double width,
  required Offset delta,
  required Size pageSize,
  required double signatureAspectRatio,
}) {
  if (pageSize.width <= 0 || signatureAspectRatio <= 0) return width;
  final widthDirection = pageSize.width;
  final heightDirection = pageSize.width / signatureAspectRatio;
  final directionLengthSquared =
      widthDirection * widthDirection + heightDirection * heightDirection;
  final projectedChange =
      (delta.dx * widthDirection + delta.dy * heightDirection) /
          directionLengthSquared;
  return width + projectedChange;
}

class SignaturePlacementEditor extends StatefulWidget {
  const SignaturePlacementEditor({
    required this.pageImageBytes,
    required this.signatureBytes,
    this.initialPlacement,
    super.key,
  });

  final Uint8List pageImageBytes;
  final Uint8List signatureBytes;
  final Map<String, double>? initialPlacement;

  @override
  State<SignaturePlacementEditor> createState() =>
      _SignaturePlacementEditorState();
}

class _SignaturePlacementEditorState extends State<SignaturePlacementEditor> {
  static const double _minimumWidth = 0.12;

  late double _left;
  late double _top;
  late double _width;
  late final double _aspectRatio;
  late final double _pageAspectRatio;

  double get _height => _width * _pageAspectRatio / _aspectRatio;

  @override
  void initState() {
    super.initState();
    final decodedSignature = img.decodeImage(widget.signatureBytes);
    _aspectRatio = decodedSignature == null || decodedSignature.height == 0
        ? 2
        : decodedSignature.width / decodedSignature.height;
    final decodedPage = img.decodeImage(widget.pageImageBytes);
    _pageAspectRatio = decodedPage == null || decodedPage.height == 0
        ? 0.75
        : decodedPage.width / decodedPage.height;
    _width = widget.initialPlacement?['width'] ?? 0.35;
    _left = widget.initialPlacement?['left'] ?? 0.325;
    _top = widget.initialPlacement?['top'] ?? 0.7;
    _clampPlacement();
  }

  void _clampPlacement() {
    final maximumWidth = math.min(1.0, _aspectRatio / _pageAspectRatio);
    _width = _width.clamp(
      math.min(_minimumWidth, maximumWidth),
      maximumWidth,
    );
    _left = _left.clamp(0, math.max(0, 1 - _width));
    _top = _top.clamp(0, math.max(0, 1 - _height));
  }

  void _move(DragUpdateDetails details, Size pageSize) {
    setState(() {
      _left += details.delta.dx / pageSize.width;
      _top += details.delta.dy / pageSize.height;
      _clampPlacement();
    });
  }

  void _resize(DragUpdateDetails details, Size pageSize) {
    setState(() {
      _width = resizedSignatureWidth(
        width: _width,
        delta: details.delta,
        pageSize: pageSize,
        signatureAspectRatio: _aspectRatio,
      );
      _clampPlacement();
    });
  }

  void _finish() {
    Navigator.pop(context, <String, double>{
      'left': _left,
      'top': _top,
      'width': _width,
      'height': _height,
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Cancel',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
        title: const Text('Place signature'),
        actions: [
          TextButton(onPressed: _finish, child: const Text('Done')),
        ],
      ),
      backgroundColor: Colors.black87,
      body: SafeArea(
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final availableRatio =
                  constraints.maxWidth / constraints.maxHeight;
              final pageSize = availableRatio > _pageAspectRatio
                  ? Size(
                      constraints.maxHeight * _pageAspectRatio,
                      constraints.maxHeight,
                    )
                  : Size(
                      constraints.maxWidth,
                      constraints.maxWidth / _pageAspectRatio,
                    );
              return SizedBox.fromSize(
                size: pageSize,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: Image.memory(
                        widget.pageImageBytes,
                        fit: BoxFit.fill,
                        errorBuilder: (_, __, ___) =>
                            const ColoredBox(color: Colors.white),
                      ),
                    ),
                    Positioned(
                      left: _left * pageSize.width,
                      top: _top * pageSize.height,
                      width: _width * pageSize.width,
                      height: _height * pageSize.height,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onPanUpdate: (details) => _move(details, pageSize),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: Theme.of(context).colorScheme.primary,
                              width: 1.5,
                            ),
                          ),
                          child: Stack(
                            fit: StackFit.expand,
                            clipBehavior: Clip.none,
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(4),
                                child: Image.memory(
                                  widget.signatureBytes,
                                  fit: BoxFit.fill,
                                ),
                              ),
                              Positioned(
                                right: -12,
                                bottom: -12,
                                width: 32,
                                height: 32,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onPanUpdate: (details) =>
                                      _resize(details, pageSize),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color:
                                          Theme.of(context).colorScheme.primary,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.south_east,
                                      color: Colors.white,
                                      size: 18,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
