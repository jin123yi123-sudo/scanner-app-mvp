class AppRoutes {
  static const home = '/';
  static const scanner = '/scan';
  static const edit = '/edit';
  static const cropEdit = '/crop-edit';
  static const exportPdf = '/export';
}

class EditPageArgs {
  const EditPageArgs({
    required this.documentId,
    this.initialPageIndex,
  });

  final String documentId;
  final int? initialPageIndex;
}

class ExportPageArgs {
  const ExportPageArgs({required this.documentId});

  final String documentId;
}

class CropEditPageArgs {
  const CropEditPageArgs({
    required this.documentId,
    required this.pageId,
  });

  final String documentId;
  final String pageId;
}
