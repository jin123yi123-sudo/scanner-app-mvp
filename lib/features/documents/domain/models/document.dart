import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';

class Document {
  const Document({
    required this.id,
    required this.title,
    required this.pages,
    required this.createdAt,
    required this.updatedAt,
    this.latestExportRecordId,
    this.status = 'ready',
    this.isFavorite = false,
  });

  final String id;
  final String title;
  final List<ScanPage> pages;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? latestExportRecordId;
  final String status;
  final bool isFavorite;

  int get pageCount => pages.length;

  Document copyWith({
    String? title,
    List<ScanPage>? pages,
    DateTime? updatedAt,
    String? latestExportRecordId,
    String? status,
    bool? isFavorite,
  }) {
    return Document(
      id: id,
      title: title ?? this.title,
      pages: pages ?? this.pages,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      latestExportRecordId: latestExportRecordId ?? this.latestExportRecordId,
      status: status ?? this.status,
      isFavorite: isFavorite ?? this.isFavorite,
    );
  }
}
