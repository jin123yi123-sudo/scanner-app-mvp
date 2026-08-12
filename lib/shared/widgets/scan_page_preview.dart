import 'package:flutter/material.dart';
import 'package:scanner_app_mvp/core/theme/app_colors.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/shared/widgets/mock_document_preview.dart';
import 'package:scanner_app_mvp/shared/widgets/platform_file_image_stub.dart'
    if (dart.library.io) 'package:scanner_app_mvp/shared/widgets/platform_file_image_io.dart';

class ScanPagePreview extends StatelessWidget {
  const ScanPagePreview({
    required this.page,
    this.pageLabel,
    this.compact = false,
    super.key,
  });

  final ScanPage page;
  final String? pageLabel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (!_hasRealImage) {
      return MockDocumentPreview(
        pageLabel: pageLabel,
        compact: compact,
      );
    }

    return Container(
      width: compact ? 72 : double.infinity,
      height: compact ? 96 : 360,
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(
          color: compact ? AppColors.border : AppColors.primary,
          width: compact ? 1 : 3,
        ),
        borderRadius: BorderRadius.circular(compact ? 10 : 18),
        boxShadow: compact
            ? null
            : const [
                BoxShadow(
                  color: Color(0x1A0F172A),
                  offset: Offset(0, 10),
                  blurRadius: 24,
                ),
              ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: Colors.white,
            child: _imageContent(),
          ),
          if (pageLabel != null)
            Positioned(
              left: compact ? 6 : 14,
              right: compact ? 6 : 14,
              bottom: compact ? 6 : 14,
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 6 : 10,
                  vertical: compact ? 3 : 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xE0FFFFFF),
                  borderRadius: BorderRadius.circular(compact ? 6 : 10),
                ),
                child: Text(
                  pageLabel!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.primary,
                    fontSize: compact ? 10 : 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _imageContent() {
    final imageBytes = page.displayImageBytes;
    final fit = compact ? BoxFit.cover : BoxFit.contain;

    if (imageBytes != null) {
      return Image.memory(
        imageBytes,
        width: double.infinity,
        height: double.infinity,
        fit: fit,
      );
    }

    return buildPlatformFileImage(
      page.displayImagePath,
      fit: fit,
    );
  }

  bool get _hasRealImage {
    final path = page.displayImagePath;
    return page.displayImageBytes != null ||
        (!path.startsWith('mock://') && !path.startsWith('memory://'));
  }
}
