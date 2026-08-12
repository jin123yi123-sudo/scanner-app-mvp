import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';

abstract class DocumentRectifyService {
  Future<ScanPage> rectifyPage(ScanPage page);
}
