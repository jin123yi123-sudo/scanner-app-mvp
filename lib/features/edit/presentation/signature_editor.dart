import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

class SignatureEditor extends StatefulWidget {
  const SignatureEditor({super.key});

  @override
  State<SignatureEditor> createState() => _SignatureEditorState();
}

class _SignatureEditorState extends State<SignatureEditor> {
  static const double _minimumPointDistance = 2.5;
  static const double _penWidth = 3;
  static const int _outputMaxDimension = 1600;
  static const int _cropPadding = 16;

  final List<List<Offset>> _strokes = <List<Offset>>[];
  Size _canvasSize = Size.zero;

  bool get _hasValidStroke => _strokes.any((stroke) => stroke.length > 1);

  void _startStroke(DragStartDetails details) {
    setState(() => _strokes.add(<Offset>[details.localPosition]));
  }

  void _appendPoint(DragUpdateDetails details) {
    final stroke = _strokes.last;
    final point = details.localPosition;
    if ((point - stroke.last).distance < _minimumPointDistance) {
      return;
    }
    setState(() => stroke.add(point));
  }

  void _undo() {
    if (_strokes.isEmpty) return;
    setState(_strokes.removeLast);
  }

  Future<void> _confirmClear() async {
    if (_strokes.isEmpty) return;
    final shouldClear = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear signature?'),
        content: const Text('This removes every stroke from the canvas.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (shouldClear == true && mounted) {
      setState(_strokes.clear);
    }
  }

  void _save() {
    final bytes = _encodeSignature();
    if (bytes != null) {
      Navigator.pop(context, bytes);
    }
  }

  Uint8List? _encodeSignature() {
    if (!_hasValidStroke || _canvasSize.isEmpty) return null;

    final scale = math.min(
      _outputMaxDimension / _canvasSize.width,
      _outputMaxDimension / _canvasSize.height,
    );
    final width = math.max(1, (_canvasSize.width * scale).round());
    final height = math.max(1, (_canvasSize.height * scale).round());
    final output = img.Image(width: width, height: height, numChannels: 4);
    img.fill(output, color: img.ColorRgba8(0, 0, 0, 0));
    final radius = math.max(1, (_penWidth * scale / 2).round());

    var minX = width;
    var minY = height;
    var maxX = 0;
    var maxY = 0;
    for (final stroke in _strokes.where((stroke) => stroke.length > 1)) {
      for (var index = 1; index < stroke.length; index++) {
        final start = stroke[index - 1] * scale;
        final end = stroke[index] * scale;
        img.drawLine(
          output,
          x1: start.dx.round(),
          y1: start.dy.round(),
          x2: end.dx.round(),
          y2: end.dy.round(),
          color: img.ColorRgba8(0, 0, 0, 255),
          thickness: radius * 2,
        );
        minX = math.min(minX, math.min(start.dx, end.dx).floor() - radius);
        minY = math.min(minY, math.min(start.dy, end.dy).floor() - radius);
        maxX = math.max(maxX, math.max(start.dx, end.dx).ceil() + radius);
        maxY = math.max(maxY, math.max(start.dy, end.dy).ceil() + radius);
      }
    }

    final left = math.max(0, minX - _cropPadding);
    final top = math.max(0, minY - _cropPadding);
    final right = math.min(width - 1, maxX + _cropPadding);
    final bottom = math.min(height - 1, maxY + _cropPadding);
    final cropped = img.copyCrop(
      output,
      x: left,
      y: top,
      width: right - left + 1,
      height: bottom - top + 1,
    );
    return Uint8List.fromList(img.encodePng(cropped));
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
        title: const Text('Create signature'),
        actions: [
          IconButton(
            tooltip: 'Undo',
            onPressed: _strokes.isEmpty ? null : _undo,
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: 'Clear',
            onPressed: _strokes.isEmpty ? null : _confirmClear,
            icon: const Icon(Icons.delete_outline),
          ),
          TextButton(
            onPressed: _hasValidStroke ? _save : null,
            child: const Text('Save'),
          ),
        ],
      ),
      body: ColoredBox(
        color: Colors.white,
        child: LayoutBuilder(
          builder: (context, constraints) {
            _canvasSize = constraints.biggest;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: _startStroke,
              onPanUpdate: _appendPoint,
              child: CustomPaint(
                painter: _SignaturePainter(_strokes, _penWidth),
                size: constraints.biggest,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SignaturePainter extends CustomPainter {
  const _SignaturePainter(this.strokes, this.penWidth);

  final List<List<Offset>> strokes;
  final double penWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.black
      ..strokeWidth = penWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final stroke in strokes) {
      if (stroke.length < 2) continue;
      final path = Path()..moveTo(stroke.first.dx, stroke.first.dy);
      for (final point in stroke.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePainter oldDelegate) => true;
}
