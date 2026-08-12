import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/scan/domain/scan_filter_type.dart';

abstract class ScanFilterService {
  Future<ScanPage> applyFilter(
    ScanPage page, {
    required ScanFilterType filterType,
  });
}
