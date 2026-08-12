import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:scanner_app_mvp/core/theme/app_colors.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/document.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/documents/domain/repositories/document_repository.dart';
import 'package:scanner_app_mvp/shared/widgets/platform_file_image_provider_stub.dart'
    if (dart.library.io) 'package:scanner_app_mvp/shared/widgets/platform_file_image_provider_io.dart';

class CropEditPage extends StatefulWidget {
  const CropEditPage({
    required this.documentId,
    required this.pageId,
    required this.documentRepository,
    super.key,
  });

  final String documentId;
  final String pageId;
  final DocumentRepository documentRepository;

  @override
  State<CropEditPage> createState() => _CropEditPageState();
}

class _CropEditPageState extends State<CropEditPage> {
  Document? _document;
  ScanPage? _page;
  List<Offset> _corners = _defaultCorners();
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    debugPrint('CropEditPage documentId=${widget.documentId}');
    debugPrint('CropEditPage pageId=${widget.pageId}');
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('调整边角'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _page == null || _document == null
              ? const _CropPageMissing()
              : _CropEditContent(
                  page: _page!,
                  corners: _corners,
                  edgeDetectionStatus: _edgeDetectionStatus(
                    _page!.cropPointsJson,
                  ),
                  saving: _saving,
                  onCornersChanged: (corners) {
                    setState(() {
                      _corners = corners;
                    });
                  },
                  onCancel: () => Navigator.pop(context, false),
                  onSave: _saveCropPoints,
                ),
    );
  }

  Future<void> _load() async {
    final document = await widget.documentRepository.getDocument(
      widget.documentId,
    );

    if (!mounted) {
      return;
    }

    final page = _findPage(document);
    setState(() {
      _document = document;
      _page = page;
      _corners = _cornersFromJson(page?.cropPointsJson);
      _loading = false;
    });
  }

  ScanPage? _findPage(Document? document) {
    if (document == null) {
      return null;
    }

    for (final page in document.pages) {
      if (page.id == widget.pageId) {
        return page;
      }
    }
    return null;
  }

  Future<void> _saveCropPoints() async {
    final document = _document;
    final page = _page;
    if (_saving || document == null || page == null) {
      return;
    }
    if (document.id != widget.documentId ||
        page.id != widget.pageId ||
        page.documentId != widget.documentId) {
      debugPrint(
        'CropEditPage 保存参数不一致: '
        'document=${document.id}, page=${page.id}, pageDocument=${page.documentId}',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('裁剪区域保存失败，请重新进入裁剪页')),
      );
      return;
    }

    setState(() {
      _saving = true;
    });

    final now = DateTime.now();
    final cropPointsJson = _cropPointsToJson(_corners, now);
    debugPrint(
      'CropEditPage save: pageId=${page.id}, pageIndex=${page.pageIndex}',
    );
    debugPrint(
      'CropEditPage crop points normalized=${_cornersToDebugString(_corners)}',
    );
    debugPrint('CropEditPage 保存前 cropPointsJson=$cropPointsJson');
    final updatedPage = page.copyWith(
      cropPointsJson: cropPointsJson,
      scanStatus: 'cropped',
    );
    final updatedPages = document.pages.map((item) {
      return item.id == updatedPage.id ? updatedPage : item;
    }).toList();

    try {
      await widget.documentRepository.updateDocument(
        document.copyWith(
          pages: updatedPages,
          updatedAt: now,
        ),
      );
      debugPrint('CropEditPage repository update 已完成');

      final savedDocument = await widget.documentRepository.getDocument(
        widget.documentId,
      );
      final savedPage = _findPage(savedDocument);
      if (savedPage?.cropPointsJson != cropPointsJson) {
        throw StateError('cropPointsJson 保存后回读不一致');
      }

      if (!mounted) {
        return;
      }

      Navigator.pop(context, true);
    } catch (error, stackTrace) {
      debugPrint('CropEditPage 保存裁剪区域失败: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) {
        return;
      }

      setState(() {
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('裁剪区域保存失败，请重试')),
      );
    }
  }

  static List<Offset> _cornersFromJson(String? cropPointsJson) {
    if (cropPointsJson == null || cropPointsJson.trim().isEmpty) {
      return _defaultCorners();
    }

    try {
      final value = jsonDecode(cropPointsJson);
      if (value is! Map<String, dynamic>) {
        return _defaultCorners();
      }

      final points = value['points'];
      if (points is! Map<String, dynamic>) {
        return _defaultCorners();
      }

      return [
        _pointFromJson(points['topLeft']),
        _pointFromJson(points['topRight']),
        _pointFromJson(points['bottomRight']),
        _pointFromJson(points['bottomLeft']),
      ];
    } catch (_) {
      return _defaultCorners();
    }
  }

  static _CropEdgeStatus _edgeDetectionStatus(String? cropPointsJson) {
    if (cropPointsJson != null && cropPointsJson.trim().isNotEmpty) {
      try {
        final value = jsonDecode(cropPointsJson);
        if (value is Map<String, dynamic>) {
          final source = value['source'];
          if (source == 'auto_edge') {
            return const _CropEdgeStatus(
              label: '自动识别',
              message: '已自动识别文档边缘，可拖动四角微调',
            );
          }
          if (source == 'manual_crop') {
            return const _CropEdgeStatus(
              label: '手动裁剪',
              message: '已保存手动裁剪区域',
            );
          }
        }
      } catch (_) {
        // Invalid detection data falls back to the existing manual crop flow.
      }
    }
    return const _CropEdgeStatus(
      label: '默认裁剪框',
      message: '未识别到清晰边缘，已进入手动裁剪模式',
    );
  }

  static Offset _pointFromJson(Object? value) {
    if (value is! Map<String, dynamic>) {
      return Offset.zero;
    }

    final x = value['x'];
    final y = value['y'];
    if (x is! num || y is! num) {
      return Offset.zero;
    }

    return Offset(
      _clampUnit(x.toDouble()),
      _clampUnit(y.toDouble()),
    );
  }

  static String _cropPointsToJson(List<Offset> corners, DateTime updatedAt) {
    return jsonEncode({
      'version': 1,
      'source': 'manual_crop',
      'unit': 'normalized',
      'points': {
        'topLeft': _pointToJson(corners[0]),
        'topRight': _pointToJson(corners[1]),
        'bottomRight': _pointToJson(corners[2]),
        'bottomLeft': _pointToJson(corners[3]),
      },
      'updatedAt': updatedAt.toIso8601String(),
    });
  }

  static String _cornersToDebugString(List<Offset> corners) {
    if (corners.length < 4) {
      return corners.map(_pointToDebugString).join(', ');
    }

    return '[topLeft=${_pointToDebugString(corners[0])}, '
        'topRight=${_pointToDebugString(corners[1])}, '
        'bottomRight=${_pointToDebugString(corners[2])}, '
        'bottomLeft=${_pointToDebugString(corners[3])}]';
  }

  static String _pointToDebugString(Offset point) {
    return '(${point.dx.toStringAsFixed(4)}, ${point.dy.toStringAsFixed(4)})';
  }

  static Map<String, double> _pointToJson(Offset point) {
    return {
      'x': _roundUnit(point.dx),
      'y': _roundUnit(point.dy),
    };
  }

  static List<Offset> _defaultCorners() {
    return const [
      Offset(0.08, 0.08),
      Offset(0.92, 0.08),
      Offset(0.92, 0.92),
      Offset(0.08, 0.92),
    ];
  }

  static double _roundUnit(double value) {
    return (_clampUnit(value) * 10000).roundToDouble() / 10000;
  }

  static double _clampUnit(double value) {
    return value.clamp(0.0, 1.0).toDouble();
  }
}

class _CropEditContent extends StatelessWidget {
  const _CropEditContent({
    required this.page,
    required this.corners,
    required this.edgeDetectionStatus,
    required this.saving,
    required this.onCornersChanged,
    required this.onCancel,
    required this.onSave,
  });

  final ScanPage page;
  final List<Offset> corners;
  final _CropEdgeStatus edgeDetectionStatus;
  final bool saving;
  final ValueChanged<List<Offset>> onCornersChanged;
  final VoidCallback onCancel;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.auto_fix_high_outlined,
                  color: AppColors.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        edgeDetectionStatus.label,
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        edgeDetectionStatus.message,
                        style: const TextStyle(
                          color: AppColors.ink,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: CropCornerEditor(
              page: page,
              corners: corners,
              onChanged: onCornersChanged,
            ),
          ),
        ),
        SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: OutlinedButton(
                    onPressed: saving ? null : onCancel,
                    child: const Text('取消'),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: FilledButton(
                    onPressed: saving ? null : onSave,
                    child: Text(saving ? '保存中' : '保存裁剪区域'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CropEdgeStatus {
  const _CropEdgeStatus({required this.label, required this.message});

  final String label;
  final String message;
}

class CropCornerEditor extends StatefulWidget {
  const CropCornerEditor({
    required this.page,
    required this.corners,
    required this.onChanged,
    super.key,
  });

  final ScanPage page;
  final List<Offset> corners;
  final ValueChanged<List<Offset>> onChanged;

  @override
  State<CropCornerEditor> createState() => _CropCornerEditorState();
}

class _CropCornerEditorState extends State<CropCornerEditor> {
  Object? _lastImageSource;
  ImageProvider<Object>? _imageProvider;
  ImageStream? _imageStream;
  ImageStreamListener? _imageStreamListener;
  Size? _imageSize;
  Rect? _lastLoggedImageRect;

  @override
  void initState() {
    super.initState();
    _syncImageSource();
  }

  @override
  void didUpdateWidget(covariant CropCornerEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncImageSource();
  }

  @override
  void dispose() {
    _removeImageStreamListener();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final fallbackWidth = MediaQuery.sizeOf(context).width - 24;
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : math.max(1.0, fallbackWidth);
        final fallbackHeight = (width * 1.32).clamp(320.0, 560.0).toDouble();
        final height = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : fallbackHeight;
        final containerSize = Size(width, height);
        final imageRect = _calculateContainRect(containerSize, _imageSize);
        if (_imageSize != null && _lastLoggedImageRect != imageRect) {
          _lastLoggedImageRect = imageRect;
          debugPrint(
            'CropEditPage displayed image rect='
            'left=${imageRect.left.toStringAsFixed(2)}, '
            'top=${imageRect.top.toStringAsFixed(2)}, '
            'width=${imageRect.width.toStringAsFixed(2)}, '
            'height=${imageRect.height.toStringAsFixed(2)}, '
            'pageId=${widget.page.id}, pageIndex=${widget.page.pageIndex}',
          );
        }

        return SizedBox(
          width: width,
          height: height,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              border: Border.all(color: const Color(0xFF334155), width: 1),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fromRect(
                  rect: imageRect,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: _CropImageLayer(imageProvider: _imageProvider),
                  ),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _CropPolygonPainter(
                        corners: widget.corners,
                        imageRect: imageRect,
                      ),
                    ),
                  ),
                ),
                ...List.generate(widget.corners.length, (index) {
                  return _CornerHandle(
                    index: index,
                    point: widget.corners[index],
                    imageRect: imageRect,
                    onChanged: _updateCorner,
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  void _syncImageSource() {
    final imageBytes = widget.page.imageBytes;
    final imageSource = imageBytes ?? widget.page.originalImagePath;
    if (identical(imageSource, _lastImageSource) ||
        imageSource == _lastImageSource) {
      return;
    }

    _lastImageSource = imageSource;
    _imageProvider = _buildImageProvider();
    _imageSize = null;
    _lastLoggedImageRect = null;
    _removeImageStreamListener();
    _resolveImageSize();
  }

  ImageProvider<Object>? _buildImageProvider() {
    final imageBytes = widget.page.imageBytes;
    if (imageBytes != null && imageBytes.isNotEmpty) {
      return MemoryImage(imageBytes);
    }

    final path = widget.page.originalImagePath;
    if (path.startsWith('mock://') || path.startsWith('memory://')) {
      return null;
    }

    return createPlatformFileImageProvider(path);
  }

  void _resolveImageSize() {
    final imageProvider = _imageProvider;
    if (imageProvider == null) {
      return;
    }

    final imageStream = imageProvider.resolve(const ImageConfiguration());
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (imageInfo, _) {
        final size = Size(
          imageInfo.image.width.toDouble(),
          imageInfo.image.height.toDouble(),
        );
        debugPrint(
          'CropEditPage original image width=${size.width.toInt()}, '
          'height=${size.height.toInt()}, '
          'pageId=${widget.page.id}, pageIndex=${widget.page.pageIndex}',
        );
        if (!mounted) {
          return;
        }
        setState(() {
          _imageSize = size;
        });
      },
      onError: (exception, stackTrace) {
        debugPrint(
          'CropEditPage image size resolve failed: '
          'pageId=${widget.page.id}, pageIndex=${widget.page.pageIndex}, '
          'error=$exception',
        );
      },
    );
    _imageStream = imageStream;
    _imageStreamListener = listener;
    imageStream.addListener(listener);
  }

  void _removeImageStreamListener() {
    final imageStream = _imageStream;
    final imageStreamListener = _imageStreamListener;
    if (imageStream != null && imageStreamListener != null) {
      imageStream.removeListener(imageStreamListener);
    }
    _imageStream = null;
    _imageStreamListener = null;
  }

  Rect _calculateContainRect(Size containerSize, Size? imageSize) {
    if (imageSize == null ||
        imageSize.width <= 0 ||
        imageSize.height <= 0 ||
        containerSize.width <= 0 ||
        containerSize.height <= 0) {
      return Offset.zero & containerSize;
    }

    final scale = math.min(
      containerSize.width / imageSize.width,
      containerSize.height / imageSize.height,
    );
    final displayWidth = imageSize.width * scale;
    final displayHeight = imageSize.height * scale;

    return Rect.fromLTWH(
      (containerSize.width - displayWidth) / 2,
      (containerSize.height - displayHeight) / 2,
      displayWidth,
      displayHeight,
    );
  }

  void _updateCorner(int index, Offset point) {
    final updated = [...widget.corners];
    updated[index] = point;
    widget.onChanged(updated);
  }
}

class _CropImageLayer extends StatelessWidget {
  const _CropImageLayer({required this.imageProvider});

  final ImageProvider<Object>? imageProvider;

  @override
  Widget build(BuildContext context) {
    if (imageProvider != null) {
      return ColoredBox(
        color: Colors.black,
        child: Image(
          image: imageProvider!,
          width: double.infinity,
          height: double.infinity,
          fit: BoxFit.contain,
        ),
      );
    }

    return Container(
      color: const Color(0xFF0F172A),
      padding: const EdgeInsets.all(32),
      child: const _CropImagePlaceholder(),
    );
  }
}

class _CropImagePlaceholder extends StatelessWidget {
  const _CropImagePlaceholder();

  @override
  Widget build(BuildContext context) {
    return const CustomPaint(
      painter: _CropImagePlaceholderPainter(),
      child: SizedBox.expand(),
    );
  }
}

class _CropImagePlaceholderPainter extends CustomPainter {
  const _CropImagePlaceholderPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paperRect = Rect.fromLTWH(0, 0, size.width, size.height);
    final paperPaint = Paint()..color = Colors.white;
    final linePaint = Paint()
      ..color = const Color(0xFFCBD5E1)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 6;

    canvas.drawRRect(
      RRect.fromRectAndRadius(paperRect, const Radius.circular(6)),
      paperPaint,
    );

    final left = size.width * 0.12;
    final top = size.height * 0.14;
    final lineGap = math.max(14.0, size.height * 0.065);
    final widths = <double>[0.76, 0.55, 0.68, 0.82, 0.48, 0.72, 0.62];

    for (var index = 0; index < widths.length; index += 1) {
      final y = top + lineGap * index;
      if (y > size.height * 0.86) {
        break;
      }
      canvas.drawLine(
        Offset(left, y),
        Offset(left + size.width * widths[index], y),
        linePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CropImagePlaceholderPainter oldDelegate) {
    return false;
  }
}

class _CornerHandle extends StatelessWidget {
  const _CornerHandle({
    required this.index,
    required this.point,
    required this.imageRect,
    required this.onChanged,
  });

  final int index;
  final Offset point;
  final Rect imageRect;
  final void Function(int index, Offset point) onChanged;

  @override
  Widget build(BuildContext context) {
    const hitSize = 48.0;
    const outerDotSize = 26.0;
    const innerDotSize = 10.0;
    final safeWidth = math.max(1.0, imageRect.width);
    final safeHeight = math.max(1.0, imageRect.height);

    return Positioned(
      left: imageRect.left + point.dx * safeWidth - hitSize / 2,
      top: imageRect.top + point.dy * safeHeight - hitSize / 2,
      child: MouseRegion(
        cursor: SystemMouseCursors.move,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (details) {
            final nextPoint = Offset(
              _clampUnit(point.dx + details.delta.dx / safeWidth),
              _clampUnit(point.dy + details.delta.dy / safeHeight),
            );
            onChanged(index, nextPoint);
          },
          child: SizedBox(
            width: hitSize,
            height: hitSize,
            child: Center(
              child: Container(
                width: outerDotSize,
                height: outerDotSize,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x66000000),
                      blurRadius: 10,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
                child: Container(
                  width: innerDotSize,
                  height: innerDotSize,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static double _clampUnit(double value) {
    return value.clamp(0.0, 1.0).toDouble();
  }
}

class _CropPolygonPainter extends CustomPainter {
  const _CropPolygonPainter({
    required this.corners,
    required this.imageRect,
  });

  final List<Offset> corners;
  final Rect imageRect;

  @override
  void paint(Canvas canvas, Size size) {
    if (corners.length != 4 || imageRect.isEmpty) {
      return;
    }

    final scaled = corners.map((point) {
      return Offset(
        imageRect.left + point.dx * imageRect.width,
        imageRect.top + point.dy * imageRect.height,
      );
    }).toList();
    final path = Path()
      ..moveTo(scaled[0].dx, scaled[0].dy)
      ..lineTo(scaled[1].dx, scaled[1].dy)
      ..lineTo(scaled[2].dx, scaled[2].dy)
      ..lineTo(scaled[3].dx, scaled[3].dy)
      ..close();

    final fillPaint = Paint()
      ..color = const Color(0x332563EB)
      ..style = PaintingStyle.fill;
    final linePaint = Paint()
      ..color = AppColors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5;
    final vertexPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    canvas.drawPath(path, fillPaint);
    canvas.drawPath(path, linePaint);
    for (final point in scaled) {
      canvas.drawCircle(point, 4, vertexPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _CropPolygonPainter oldDelegate) {
    return oldDelegate.corners != corners || oldDelegate.imageRect != imageRect;
  }
}

class _CropPageMissing extends StatelessWidget {
  const _CropPageMissing();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Text('未找到可编辑的扫描页，请返回编辑页重试。'),
    );
  }
}
