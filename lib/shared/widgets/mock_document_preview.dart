import 'package:flutter/material.dart';
import 'package:scanner_app_mvp/core/theme/app_colors.dart';

class MockDocumentPreview extends StatelessWidget {
  const MockDocumentPreview({
    this.pageLabel,
    this.compact = false,
    super.key,
  });

  final String? pageLabel;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final lineCount = compact ? 4 : 10;

    return Container(
      width: compact ? 72 : double.infinity,
      height: compact ? 96 : 360,
      padding: EdgeInsets.all(compact ? 10 : 28),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ...List.generate(lineCount, (index) {
            final widthFactor = switch (index % 3) {
              0 => 0.86,
              1 => 0.68,
              _ => 0.78,
            };
            return FractionallySizedBox(
              widthFactor: widthFactor,
              child: Container(
                height: compact ? 4 : 6,
                margin: EdgeInsets.only(bottom: compact ? 7 : 13),
                decoration: BoxDecoration(
                  color: compact ? AppColors.border : const Color(0xFFCBD5E1),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            );
          }),
          const Spacer(),
          if (pageLabel != null)
            Text(
              pageLabel!,
              style: TextStyle(
                color: compact ? AppColors.muted : AppColors.primary,
                fontSize: compact ? 11 : 14,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }
}

