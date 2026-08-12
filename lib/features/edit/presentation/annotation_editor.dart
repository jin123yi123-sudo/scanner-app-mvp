import 'package:flutter/material.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/edit/domain/models/annotation_stroke.dart';
import 'package:scanner_app_mvp/features/edit/presentation/annotation_geometry.dart';
import 'package:scanner_app_mvp/shared/widgets/scan_page_preview.dart';

class AnnotationEditor extends StatefulWidget {
  const AnnotationEditor({
    required this.page,
    required this.imageSize,
    super.key,
  });
  final ScanPage page;
  final Size imageSize;

  @override
  State<AnnotationEditor> createState() => _AnnotationEditorState();
}

class _AnnotationEditorState extends State<AnnotationEditor> {
  static const _minimumPointDistance = 2.0;
  final List<AnnotationStroke> _strokes = [];
  List<AnnotationPoint>? _activePoints;
  AnnotationTool _tool = AnnotationTool.pen;
  AnnotationColor _color = AnnotationColor.red;
  Size _canvasSize = Size.zero;
  Rect _imageRect = Rect.zero;

  double get _width => _tool == AnnotationTool.pen ? 0.006 : 0.025;
  double get _opacity => _tool == AnnotationTool.pen ? 1 : 0.35;
  AnnotationColor get _effectiveColor =>
      _tool == AnnotationTool.highlighter ? AnnotationColor.yellow : _color;

  void _start(DragStartDetails details) {
    final point = normalizeImagePoint(details.localPosition, _imageRect);
    if (point == null) return;
    setState(() => _activePoints = [_annotationPoint(point)]);
  }

  void _update(DragUpdateDetails details) {
    final points = _activePoints;
    if (points == null) return;
    final normalized = normalizeImagePoint(
      details.localPosition,
      _imageRect,
      clampOutside: true,
    );
    if (normalized == null) return;
    final last = Offset(
      _imageRect.left + points.last.x * _imageRect.width,
      _imageRect.top + points.last.y * _imageRect.height,
    );
    final current = Offset(
      _imageRect.left + normalized.dx * _imageRect.width,
      _imageRect.top + normalized.dy * _imageRect.height,
    );
    if ((current - last).distance < _minimumPointDistance) return;
    setState(() => points.add(_annotationPoint(normalized)));
  }

  void _end(DragEndDetails details) {
    final points = _activePoints;
    if (points != null && points.length > 1) {
      _strokes.add(
        AnnotationStroke(
          tool: _tool,
          color: _effectiveColor,
          normalizedWidth: _width,
          opacity: _opacity,
          points: points,
        ),
      );
    }
    setState(() => _activePoints = null);
  }

  void _cancel() {
    if (_activePoints == null) return;
    setState(() => _activePoints = null);
  }

  AnnotationPoint _annotationPoint(Offset point) =>
      AnnotationPoint(point.dx, point.dy);

  void _save() => Navigator.pop(context, <String, Object?>{
        'strokes': _strokes.map((stroke) => stroke.toJson()).toList(),
      });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('添加批注'),
        actions: [
          TextButton(
            onPressed: _strokes.isEmpty ? null : _save,
            child: const Text('保存'),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                _canvasSize = constraints.biggest;
                _imageRect = fittedContainRect(_canvasSize, widget.imageSize);
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: _start,
                  onPanUpdate: _update,
                  onPanEnd: _end,
                  onPanCancel: _cancel,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ScanPagePreview(page: widget.page),
                      CustomPaint(
                        painter: _AnnotationPainter(
                          strokes: _strokes,
                          activePoints: _activePoints,
                          activeColor: _effectiveColor,
                          activeWidth: _width,
                          activeOpacity: _opacity,
                          imageRect: _imageRect,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  ChoiceChip(
                    label: const Text('画笔'),
                    selected: _tool == AnnotationTool.pen,
                    onSelected: (_) =>
                        setState(() => _tool = AnnotationTool.pen),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('高亮'),
                    selected: _tool == AnnotationTool.highlighter,
                    onSelected: (_) =>
                        setState(() => _tool = AnnotationTool.highlighter),
                  ),
                  const SizedBox(width: 8),
                  for (final color in const [
                    AnnotationColor.red,
                    AnnotationColor.blue,
                    AnnotationColor.black,
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        avatar: CircleAvatar(backgroundColor: _colorOf(color)),
                        label: Text(_labelOf(color)),
                        selected:
                            _tool == AnnotationTool.pen && _color == color,
                        onSelected: (_) => setState(() {
                          _tool = AnnotationTool.pen;
                          _color = color;
                        }),
                      ),
                    ),
                  IconButton(
                    tooltip: '撤销',
                    onPressed: _strokes.isEmpty
                        ? null
                        : () => setState(_strokes.removeLast),
                    icon: const Icon(Icons.undo),
                  ),
                  IconButton(
                    tooltip: '清空',
                    onPressed: _strokes.isEmpty
                        ? null
                        : () => setState(_strokes.clear),
                    icon: const Icon(Icons.delete_sweep_outlined),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AnnotationPainter extends CustomPainter {
  const _AnnotationPainter({
    required this.strokes,
    required this.activePoints,
    required this.activeColor,
    required this.activeWidth,
    required this.activeOpacity,
    required this.imageRect,
  });
  final List<AnnotationStroke> strokes;
  final List<AnnotationPoint>? activePoints;
  final AnnotationColor activeColor;
  final double activeWidth;
  final double activeOpacity;
  final Rect imageRect;

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      _draw(canvas, stroke.points, stroke.color, stroke.normalizedWidth,
          stroke.opacity);
    }
    if (activePoints case final points?) {
      _draw(canvas, points, activeColor, activeWidth, activeOpacity);
    }
  }

  void _draw(Canvas canvas, List<AnnotationPoint> points, AnnotationColor color,
      double width, double opacity) {
    if (points.length < 2) return;
    final path = Path()
      ..moveTo(
        imageRect.left + points.first.x * imageRect.width,
        imageRect.top + points.first.y * imageRect.height,
      );
    for (final point in points.skip(1)) {
      path.lineTo(
        imageRect.left + point.x * imageRect.width,
        imageRect.top + point.y * imageRect.height,
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = _colorOf(color).withValues(alpha: opacity)
        ..strokeWidth = width * imageRect.shortestSide
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _AnnotationPainter oldDelegate) => true;
}

Color _colorOf(AnnotationColor color) => switch (color) {
      AnnotationColor.red => Colors.red,
      AnnotationColor.blue => Colors.blue,
      AnnotationColor.black => Colors.black,
      AnnotationColor.yellow => Colors.yellow,
    };

String _labelOf(AnnotationColor color) => switch (color) {
      AnnotationColor.red => '红',
      AnnotationColor.blue => '蓝',
      AnnotationColor.black => '黑',
      AnnotationColor.yellow => '黄',
    };
