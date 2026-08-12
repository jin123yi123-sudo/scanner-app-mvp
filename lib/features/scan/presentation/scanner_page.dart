import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:scanner_app_mvp/app/app_routes.dart';
import 'package:scanner_app_mvp/core/theme/app_colors.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/document.dart';
import 'package:scanner_app_mvp/features/scan/domain/image_picker_service.dart';
import 'package:scanner_app_mvp/features/scan/domain/scanner_service.dart';
import 'package:scanner_app_mvp/shared/widgets/mock_document_preview.dart';

class ScannerPage extends StatefulWidget {
  const ScannerPage({
    required this.scannerService,
    required this.imagePickerService,
    super.key,
  });

  final ScannerService scannerService;
  final ImagePickerService imagePickerService;

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> {
  bool _isScanning = false;
  bool _isPickingImage = false;
  bool _isCapturingImage = false;
  Document? _capturedDocument;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.dark,
      appBar: AppBar(
        backgroundColor: AppColors.dark,
        foregroundColor: Colors.white,
        title: const Text('扫描文档'),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            const controlsReserve = kIsWeb ? 314.0 : 376.0;
            final previewHeight = (constraints.maxHeight - controlsReserve)
                .clamp(180.0, 460.0)
                .toDouble();

            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
              child: Column(
                children: [
                  _ScannerPreviewArea(
                    height: previewHeight,
                    hasCapturedDocument: _capturedDocument != null,
                  ),
                  const SizedBox(height: 16),
                  if (kIsWeb)
                    const _WebCameraHint()
                  else
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: FilledButton.icon(
                        onPressed: _isBusy ? null : _captureImage,
                        icon: _isCapturingImage
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.photo_camera_outlined),
                        label: Text(_isCapturingImage ? '拍照中' : '拍照扫描'),
                      ),
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: OutlinedButton.icon(
                      onPressed: _isBusy ? null : _pickImage,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white38),
                      ),
                      icon: _isPickingImage
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.photo_library_outlined),
                      label: Text(_isPickingImage ? '选择中' : '从相册/文件选择图片'),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      const _MockPageCounter(),
                      const Spacer(),
                      _MockShutterButton(
                        onTap: _isBusy ? null : _completeScan,
                      ),
                      const Spacer(),
                      SizedBox(
                        width: 88,
                        height: 50,
                        child: FilledButton(
                          onPressed: _isBusy ? null : _completeScan,
                          child: _isScanning
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text('完成'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    kIsWeb
                        ? 'Web 演示请使用文件选择；移动端可使用真实相机拍照。'
                        : _capturedDocument == null
                            ? '可拍照扫描纸张，也可从相册选择图片；未拍照时“完成”仍使用 Mock 流程。'
                            : '拍照已完成，点击“完成”进入编辑页。四角裁剪、滤镜、OCR 和 PDF 流程保持不变。',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white60, fontSize: 12),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  bool get _isBusy => _isScanning || _isPickingImage || _isCapturingImage;

  Future<void> _completeScan() async {
    if (_isBusy) {
      return;
    }

    final capturedDocument = _capturedDocument;
    if (capturedDocument != null) {
      _openEditPage(capturedDocument);
      return;
    }

    await _startMockScan();
  }

  Future<void> _startMockScan() async {
    if (_isBusy) {
      return;
    }

    setState(() {
      _isScanning = true;
    });

    final document = await widget.scannerService.scanMockDocument();

    if (!mounted) {
      return;
    }

    _openEditPage(document);
  }

  Future<void> _captureImage() async {
    if (_isBusy) {
      return;
    }

    setState(() {
      _isCapturingImage = true;
    });

    try {
      final document = await widget.imagePickerService.captureImageAsDocument();

      if (!mounted) {
        return;
      }

      setState(() {
        _isCapturingImage = false;
        _capturedDocument = document;
      });

      if (document == null) {
        _showMessage('已取消拍照，未创建文档。');
        return;
      }

      _openEditPage(document);
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isCapturingImage = false;
      });
      _showMessage('拍照失败，请检查相机权限后重试。');
    }
  }

  Future<void> _pickImage() async {
    if (_isBusy) {
      return;
    }

    setState(() {
      _isPickingImage = true;
    });

    try {
      final document = await widget.imagePickerService.pickImageAsDocument();

      if (!mounted) {
        return;
      }

      setState(() {
        _isPickingImage = false;
      });

      if (document == null) {
        _showMessage('已取消选择，未创建文档。');
        return;
      }

      _openEditPage(document);
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isPickingImage = false;
      });
      _showMessage('选择图片失败，请稍后重试。');
    }
  }

  void _openEditPage(Document document) {
    Navigator.pushReplacementNamed(
      context,
      AppRoutes.edit,
      arguments: EditPageArgs(documentId: document.id),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }
}

class _ScannerPreviewArea extends StatelessWidget {
  const _ScannerPreviewArea({
    required this.height,
    required this.hasCapturedDocument,
  });

  final double height;
  final bool hasCapturedDocument;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: height,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1220),
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Flexible(
            child: FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: 320,
                height: 360,
                child: MockDocumentPreview(
                  pageLabel: 'Mock 取景预览',
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 10,
            ),
            decoration: BoxDecoration(
              color: hasCapturedDocument
                  ? const Color(0xFF14532D)
                  : const Color(0xFF172554),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              hasCapturedDocument ? '已拍照，等待完成' : '等待扫描输入',
              style: const TextStyle(
                color: AppColors.softBlue,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WebCameraHint extends StatelessWidget {
  const _WebCameraHint();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 50),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0x14FFFFFF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white24),
      ),
      child: const Row(
        children: [
          Icon(Icons.info_outline, color: Colors.white70, size: 20),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Web 演示不启用真实相机，请使用文件选择。',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _MockPageCounter extends StatelessWidget {
  const _MockPageCounter();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64,
      height: 64,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFF1F2937),
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.description, color: Colors.white70),
          SizedBox(height: 2),
          Text('1页', style: TextStyle(color: Colors.white70, fontSize: 12)),
        ],
      ),
    );
  }
}

class _MockShutterButton extends StatelessWidget {
  const _MockShutterButton({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? 0.5 : 1,
        child: Container(
          width: 88,
          height: 88,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Container(
              width: 66,
              height: 66,
              decoration: const BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
