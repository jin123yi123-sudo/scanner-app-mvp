import 'package:flutter/foundation.dart'
    show debugPrint, debugPrintStack, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:scanner_app_mvp/app/app_routes.dart';
import 'package:scanner_app_mvp/core/theme/app_colors.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/document.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/scan_page.dart';
import 'package:scanner_app_mvp/features/documents/domain/repositories/document_repository.dart';
import 'package:scanner_app_mvp/features/edit/presentation/crop_edit_page.dart';
import 'package:scanner_app_mvp/features/edit/domain/models/page_edit_operation.dart';
import 'package:scanner_app_mvp/features/edit/infrastructure/page_edit_image_loader_stub.dart'
    if (dart.library.io) 'package:scanner_app_mvp/features/edit/infrastructure/page_edit_image_loader_io.dart';
import 'package:scanner_app_mvp/features/edit/infrastructure/page_edit_render_service.dart';
import 'package:scanner_app_mvp/features/edit/infrastructure/signature_storage.dart';
import 'package:scanner_app_mvp/features/edit/presentation/annotation_editor.dart';
import 'package:scanner_app_mvp/features/edit/presentation/signature_editor.dart';
import 'package:scanner_app_mvp/features/edit/presentation/signature_placement_editor.dart';
import 'package:scanner_app_mvp/features/ocr/domain/models/ocr_result.dart';
import 'package:scanner_app_mvp/features/ocr/domain/ocr_service.dart';
import 'package:scanner_app_mvp/features/scan/domain/document_rectify_service.dart';
import 'package:scanner_app_mvp/features/scan/domain/image_picker_service.dart';
import 'package:scanner_app_mvp/features/scan/domain/scan_filter_service.dart';
import 'package:scanner_app_mvp/features/scan/domain/scan_filter_type.dart';
import 'package:scanner_app_mvp/shared/widgets/scan_page_preview.dart';
import 'package:share_plus/share_plus.dart';

enum _OcrEditorStatus {
  unrecognized,
  generated,
  edited,
  saved,
}

enum _AddPageSource { camera, gallery }

class EditPage extends StatefulWidget {
  const EditPage({
    required this.documentId,
    this.initialPageIndex,
    required this.documentRepository,
    required this.ocrService,
    required this.documentRectifyService,
    required this.scanFilterService,
    required this.imagePickerService,
    super.key,
  });

  final String documentId;
  final int? initialPageIndex;
  final DocumentRepository documentRepository;
  final OcrService ocrService;
  final DocumentRectifyService documentRectifyService;
  final ScanFilterService scanFilterService;
  final ImagePickerService imagePickerService;

  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
  final TextEditingController _ocrTextController = TextEditingController();

  Document? _document;
  String? _currentPageId;
  List<OcrResult> _ocrResults = <OcrResult>[];
  String _lastSavedOcrText = '';
  _OcrEditorStatus _ocrStatus = _OcrEditorStatus.unrecognized;
  bool _loading = true;
  bool _recognizing = false;
  bool _savingOcr = false;
  bool _rectifying = false;
  bool _filtering = false;
  bool _addingPage = false;
  bool _managingPages = false;
  bool _sharingOcr = false;
  bool _syncingOcrText = false;
  List<PageEditOperation> _pageEditOperations = <PageEditOperation>[];
  bool _savingPageEdit = false;

  @override
  void initState() {
    super.initState();
    _ocrTextController.addListener(_handleOcrTextChanged);
    _load();
  }

  @override
  void dispose() {
    _ocrTextController
      ..removeListener(_handleOcrTextChanged)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('编辑扫描'),
        actions: [
          TextButton(
            onPressed: _document == null || _recognizing ? null : _recognize,
            child: Text(widget.ocrService.isMock ? '模拟 OCR' : '识别文字'),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _document == null
                ? const _DocumentMissing()
                : _EditContent(
                    document: _document!,
                    currentPage: _currentPage,
                    ocrResults: _ocrResults,
                    usingMockOcr: widget.ocrService.isMock,
                    ocrTextController: _ocrTextController,
                    ocrStatus: _ocrStatus,
                    recognizing: _recognizing,
                    savingOcr: _savingOcr,
                    rectifying: _rectifying,
                    filtering: _filtering,
                    addingPage: _addingPage,
                    managingPages: _managingPages,
                    sharingOcr: _sharingOcr,
                    showPreprocessHint: false,
                    showProofreadHint: false,
                    onGenerateOcr: _recognize,
                    onSaveOcrText: _saveOcrText,
                    onCopyCurrentOcrText: _copyCurrentOcrText,
                    onShareDocumentOcrText: _shareDocumentOcrText,
                    onApplyRectify: _applyRectify,
                    onApplyFilter: _applyFilter,
                    onAdjustCrop: _openCropEditor,
                    onSelectPage: _selectPage,
                    onAddPage: _showAddPageOptions,
                    onDeletePage: _confirmDeletePage,
                    onMovePageUp: (page) => _movePage(page, -1),
                    onMovePageDown: (page) => _movePage(page, 1),
                    onExport: () {
                      _handleExport();
                    },
                    pageEditOperations: _pageEditOperations,
                    savingPageEdit: _savingPageEdit,
                    onAddWatermark: _addWatermark,
                    onAddMosaic: _addMosaic,
                    onAddAnnotation: _addAnnotation,
                    onAddSignature: _addSignature,
                    onDeletePageEdit: _deletePageEdit,
                  ),
      ),
    );
  }

  ScanPage? get _currentPage {
    final pages = _document?.pages;
    if (pages == null || pages.isEmpty) {
      return null;
    }
    for (final page in pages) {
      if (page.id == _currentPageId) {
        return page;
      }
    }
    return pages.first;
  }

  Future<void> _load() async {
    final document = await widget.documentRepository.getDocument(
      widget.documentId,
    );
    final existingResults = await widget.ocrService.getDocumentResults(
      widget.documentId,
    );
    final currentPage = _selectedPageOf(
      document,
      _currentPageId,
      fallbackPageIndex: widget.initialPageIndex,
    );
    final currentResult = currentPage == null
        ? null
        : _findResultForPage(existingResults, currentPage.id);
    final currentText = _plainTextOfResult(currentResult);
    final pageEditOperations = currentPage == null
        ? <PageEditOperation>[]
        : await widget.documentRepository.listPageEditOperations(
            currentPage.id,
          );

    if (!mounted) {
      return;
    }

    _setOcrText(currentText);
    setState(() {
      _document = document;
      _currentPageId = currentPage?.id;
      _ocrResults = existingResults;
      _lastSavedOcrText = currentText;
      _ocrStatus = _editorStatusForResult(currentResult);
      _loading = false;
      _pageEditOperations = pageEditOperations;
    });
  }

  void _selectPage(ScanPage page) {
    if (page.id == _currentPageId) {
      return;
    }

    final currentResult = _findResultForPage(_ocrResults, page.id);
    final currentText = _plainTextOfResult(currentResult);
    _setOcrText(currentText);
    setState(() {
      _currentPageId = page.id;
      _lastSavedOcrText = currentText;
      _ocrStatus = _editorStatusForResult(currentResult);
      _pageEditOperations = <PageEditOperation>[];
    });
    _loadPageEditOperations(page.id);
  }

  Future<void> _loadPageEditOperations(String pageId) async {
    final operations =
        await widget.documentRepository.listPageEditOperations(pageId);
    if (!mounted || _currentPageId != pageId) return;
    setState(() => _pageEditOperations = operations);
  }

  Future<void> _addWatermark() async {
    final page = _currentPage;
    if (page == null || _savingPageEdit) return;
    final payload = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (context) => const _WatermarkDialog(),
    );
    if (payload == null) return;
    await _savePageEdit(PageEditOperationType.watermark, payload);
  }

  Future<void> _addMosaic() async {
    final page = _currentPage;
    if (page == null || _savingPageEdit) return;
    final payload = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (context) => _MosaicDialog(page: page),
    );
    if (payload == null) return;
    await _savePageEdit(PageEditOperationType.mosaic, payload);
  }

  Future<void> _addAnnotation() async {
    final page = _currentPage;
    if (page == null || _savingPageEdit) return;
    final pageBytes = page.displayImageBytes ??
        await loadPageEditImageBytes(page.displayImagePath);
    if (!mounted) return;
    final decodedPage = pageBytes == null ? null : img.decodeImage(pageBytes);
    if (decodedPage == null) {
      _showMessage('鏃犳硶璇诲彇褰撳墠椤甸潰鍥剧墖');
      return;
    }
    final payload = await Navigator.push<Map<String, Object?>>(
      context,
      MaterialPageRoute(
        builder: (_) => AnnotationEditor(
          page: page,
          imageSize: Size(
            decodedPage.width.toDouble(),
            decodedPage.height.toDouble(),
          ),
        ),
      ),
    );
    final strokes = payload?['strokes'];
    if (!mounted || strokes is! List || strokes.isEmpty) return;
    await _savePageEdit(PageEditOperationType.annotation, payload!);
  }

  Future<void> _addSignature() async {
    try {
      await _addSignatureFlow();
    } on UnsupportedError catch (error, stackTrace) {
      debugPrint('Signature storage is unsupported: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) {
        _showMessage('当前平台暂不支持保存常用签名');
      }
    } catch (error, stackTrace) {
      debugPrint('Signature storage failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (mounted) {
        _showMessage('常用签名读取或保存失败，请稍后重试');
      }
    }
  }

  Future<void> _addSignatureFlow() async {
    final page = _currentPage;
    if (page == null || _savingPageEdit) return;
    var signature = await loadStoredSignature();
    if (!mounted) return;
    if (signature != null) {
      final useExisting = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('使用已保存的签名？'),
          content: const Text('可以重复使用已保存的签名，或重新签名替换它。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('重新签名'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('使用签名'),
            ),
          ],
        ),
      );
      if (!mounted || useExisting == null) return;
      if (!useExisting) signature = null;
    }
    if (signature == null) {
      final bytes = await Navigator.push<Uint8List>(
        context,
        MaterialPageRoute(builder: (_) => const SignatureEditor()),
      );
      if (!mounted || bytes == null) return;
      signature = await saveSignature(bytes);
      if (!mounted) return;
    }
    final pageBytes = page.displayImageBytes ??
        await loadPageEditImageBytes(page.displayImagePath);
    if (!mounted) return;
    if (pageBytes == null) {
      _showMessage('无法读取当前页面图片');
      return;
    }
    final placement = await Navigator.push<Map<String, double>>(
      context,
      MaterialPageRoute(
        builder: (_) => SignaturePlacementEditor(
          pageImageBytes: pageBytes,
          signatureBytes: signature!.bytes,
        ),
      ),
    );
    if (!mounted || placement == null) return;
    final operationId = 'edit_${DateTime.now().microsecondsSinceEpoch}';
    StoredSignature? snapshot;
    try {
      snapshot = await saveSignatureSnapshot(operationId, signature.bytes);
      if (!mounted) {
        await deleteSignatureSnapshot(snapshot.path);
        return;
      }
      final saved = await _savePageEdit(
        PageEditOperationType.signature,
        <String, Object?>{
          'signaturePath': snapshot.path,
          ...placement,
        },
        operationId: operationId,
      );
      if (!saved) await deleteSignatureSnapshot(snapshot.path);
    } catch (_) {
      if (snapshot != null) await deleteSignatureSnapshot(snapshot.path);
      if (mounted) _showMessage('绛惧悕淇濆瓨澶辫触锛岃閲嶈瘯');
    }
  }

  Future<bool> _savePageEdit(
    PageEditOperationType type,
    Map<String, Object?> payload, {
    String? operationId,
  }) async {
    final page = _currentPage;
    if (page == null) return false;
    setState(() => _savingPageEdit = true);
    final now = DateTime.now();
    final operation = PageEditOperation(
      id: operationId ?? 'edit_${now.microsecondsSinceEpoch}',
      documentId: page.documentId,
      pageId: page.id,
      type: type,
      payload: payload,
      createdAt: now,
      updatedAt: now,
    );
    try {
      await widget.documentRepository.savePageEditOperation(operation);
    } catch (_) {
      if (mounted) {
        setState(() => _savingPageEdit = false);
        _showMessage('页面编辑保存失败，请重试');
      }
      return false;
    }
    if (mounted && _currentPageId == page.id) {
      setState(() => _pageEditOperations = [
            ..._pageEditOperations.where((item) => item.id != operation.id),
            operation,
          ]);
    }
    try {
      await _loadPageEditOperations(page.id);
    } catch (_) {
      if (mounted) _showMessage('编辑已保存，但列表刷新失败');
    } finally {
      if (mounted) setState(() => _savingPageEdit = false);
    }
    return true;
  }

  Future<void> _deletePageEdit(PageEditOperation operation) async {
    await widget.documentRepository.deletePageEditOperation(operation.id);
    if (operation.type == PageEditOperationType.signature) {
      final snapshotPath = operation.payload['signaturePath'];
      if (snapshotPath is String) {
        await deleteSignatureSnapshot(snapshotPath);
      }
    }
    await _loadPageEditOperations(operation.pageId);
  }

  Future<void> _showAddPageOptions() async {
    if (_addingPage || _managingPages || _document == null) {
      return;
    }

    final source = await showModalBottomSheet<_AddPageSource>(
      context: context,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!kIsWeb)
                ListTile(
                  leading: const Icon(Icons.photo_camera_outlined),
                  title: const Text('拍照添加页面'),
                  onTap: () => Navigator.pop(context, _AddPageSource.camera),
                ),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text(kIsWeb ? '从文件选择页面' : '从相册添加页面'),
                onTap: () => Navigator.pop(context, _AddPageSource.gallery),
              ),
            ],
          ),
        );
      },
    );

    if (!mounted || source == null) {
      return;
    }
    await _addPage(source);
  }

  Future<void> _addPage(_AddPageSource source) async {
    final document = _document;
    if (_addingPage || document == null) {
      return;
    }

    debugPrint('Add page start: documentId=${document.id}, source=$source');
    setState(() {
      _addingPage = true;
    });

    try {
      final updatedDocument = source == _AddPageSource.camera
          ? await widget.imagePickerService.captureImageAsPage(document.id)
          : await widget.imagePickerService.pickImageAsPage(document.id);

      if (!mounted) {
        return;
      }
      if (updatedDocument == null) {
        setState(() {
          _addingPage = false;
        });
        _showMessage('已取消添加页面');
        return;
      }

      final newPage = updatedDocument.pages.reduce(
        (current, page) => page.pageIndex > current.pageIndex ? page : current,
      );
      _currentPageId = newPage.id;
      await _load();
      if (!mounted) {
        return;
      }
      setState(() {
        _addingPage = false;
      });
      debugPrint('Add page success: documentId=${updatedDocument.id}');
      debugPrint('Add page new pageId=${newPage.id}');
      debugPrint('Add page pages count=${updatedDocument.pages.length}');
      _showMessage('页面添加成功，当前共 ${updatedDocument.pages.length} 页');
    } catch (error, stackTrace) {
      debugPrint('Add page failed: documentId=${document.id}, error=$error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) {
        return;
      }
      setState(() {
        _addingPage = false;
      });
      _showMessage('添加页面失败，请稍后重试');
    }
  }

  Future<void> _confirmDeletePage(ScanPage page) async {
    final document = _document;
    if (document == null || _managingPages) {
      return;
    }
    if (document.pages.length <= 1) {
      _showMessage('文档至少保留一页');
      return;
    }

    final orderedPages = _orderedPagesOf(document);
    final pagePosition = orderedPages.indexWhere((item) => item.id == page.id);
    if (pagePosition < 0) {
      _showMessage('未找到要删除的页面');
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('删除页面'),
          content: Text(
            '确定删除第 ${pagePosition + 1} 页吗？此操作不可恢复。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
    if (!mounted || confirmed != true) {
      return;
    }

    await _deletePage(page, pagePosition);
  }

  Future<void> _deletePage(ScanPage page, int pagePosition) async {
    final document = _document;
    if (document == null || _managingPages) {
      return;
    }

    debugPrint(
      'Delete page start: documentId=${document.id}, '
      'pageId=${page.id}, old index=${page.pageIndex}',
    );
    setState(() {
      _managingPages = true;
    });

    try {
      final remainingPages = _orderedPagesOf(document)
          .where((item) => item.id != page.id)
          .toList();
      final updatedPages = _reindexPages(remainingPages);
      final deletingSelectedPage = page.id == _currentPageId;
      final adjacentPosition = pagePosition < updatedPages.length
          ? pagePosition
          : updatedPages.length - 1;
      final selectedPageId = deletingSelectedPage
          ? updatedPages[adjacentPosition].id
          : _currentPageId;
      final updatedResults = _reindexOcrResults(
        _ocrResults,
        updatedPages,
      );
      final now = DateTime.now();
      final updatedDocument = document.copyWith(
        pages: updatedPages,
        updatedAt: now,
      );

      await widget.documentRepository.updateDocument(updatedDocument);
      debugPrint('Delete page repository update success');
      if (!mounted) {
        return;
      }

      if (deletingSelectedPage) {
        final selectedResult = _findResultForPage(
          updatedResults,
          selectedPageId!,
        );
        final selectedText = selectedResult?.plainText ?? '';
        _setOcrText(selectedText);
        _lastSavedOcrText = selectedText;
        _ocrStatus = selectedResult == null
            ? _OcrEditorStatus.unrecognized
            : _OcrEditorStatus.saved;
      }
      setState(() {
        _document = updatedDocument;
        _currentPageId = selectedPageId;
        _ocrResults = updatedResults;
        _managingPages = false;
      });

      final selectedPage = _selectedPageOf(updatedDocument, selectedPageId);
      debugPrint(
        'Delete page success: documentId=${document.id}, '
        'pages count=${updatedPages.length}, '
        'selected page index=${selectedPage?.pageIndex}',
      );
      _showMessage('第 ${pagePosition + 1} 页已删除');
    } catch (error, stackTrace) {
      debugPrint(
        'Delete page failed: documentId=${document.id}, error=$error',
      );
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) {
        return;
      }
      setState(() {
        _managingPages = false;
      });
      _showMessage('删除页面失败，请稍后重试');
    }
  }

  Future<void> _movePage(ScanPage page, int offset) async {
    final document = _document;
    if (document == null || _managingPages || offset == 0) {
      return;
    }

    final orderedPages = _orderedPagesOf(document);
    final oldPosition = orderedPages.indexWhere((item) => item.id == page.id);
    final newPosition = oldPosition + offset;
    if (oldPosition < 0 ||
        newPosition < 0 ||
        newPosition >= orderedPages.length) {
      return;
    }

    final direction = offset < 0 ? 'up' : 'down';
    debugPrint(
      'Move page $direction: documentId=${document.id}, '
      'pageId=${page.id}, old index=${oldPosition + 1}, '
      'new index=${newPosition + 1}',
    );
    setState(() {
      _managingPages = true;
    });

    try {
      final reorderedPages = [...orderedPages];
      final movingPage = reorderedPages.removeAt(oldPosition);
      reorderedPages.insert(newPosition, movingPage);
      final updatedPages = _reindexPages(reorderedPages);
      final updatedResults = _reindexOcrResults(
        _ocrResults,
        updatedPages,
      );
      final updatedDocument = document.copyWith(
        pages: updatedPages,
        updatedAt: DateTime.now(),
      );

      await widget.documentRepository.updateDocument(updatedDocument);
      debugPrint('Move page repository update success');
      if (!mounted) {
        return;
      }

      setState(() {
        _document = updatedDocument;
        _ocrResults = updatedResults;
        _managingPages = false;
      });
      final selectedPage = _currentPage;
      debugPrint(
        'Move page $direction success: documentId=${document.id}, '
        'pages count=${updatedPages.length}, '
        'selected page index=${selectedPage?.pageIndex}',
      );
      _showMessage(offset < 0 ? '页面已上移' : '页面已下移');
    } catch (error, stackTrace) {
      debugPrint(
        'Move page $direction failed: '
        'documentId=${document.id}, error=$error',
      );
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) {
        return;
      }
      setState(() {
        _managingPages = false;
      });
      _showMessage('调整页面顺序失败，请稍后重试');
    }
  }

  List<ScanPage> _orderedPagesOf(Document document) {
    return [...document.pages]
      ..sort((a, b) => a.pageIndex.compareTo(b.pageIndex));
  }

  List<ScanPage> _reindexPages(List<ScanPage> pages) {
    return List.generate(
      pages.length,
      (index) => pages[index].copyWith(pageIndex: index),
    );
  }

  List<OcrResult> _reindexOcrResults(
    List<OcrResult> results,
    List<ScanPage> pages,
  ) {
    final pageIndexes = {for (final page in pages) page.id: page.pageIndex};
    return results
        .where((result) => pageIndexes.containsKey(result.pageId))
        .map(
          (result) => result.copyWith(
            pageIndex: pageIndexes[result.pageId],
          ),
        )
        .toList()
      ..sort((a, b) => a.pageIndex.compareTo(b.pageIndex));
  }

  Future<void> _recognize() async {
    final document = _document;
    final currentPage = _currentPage;
    if (_recognizing || document == null || currentPage == null) {
      return;
    }

    final existingResult = _findResultForPage(_ocrResults, currentPage.id);
    final hadExistingText = _resultHasText(existingResult) ||
        _ocrTextController.text.trim().isNotEmpty;
    debugPrint(
      'OCR button clicked: '
      'pageIndex=${currentPage.pageIndex}, '
      'pageId=${currentPage.id}, '
      'hadExistingText=$hadExistingText',
    );

    var userConfirmedOverwrite = true;
    if (hadExistingText) {
      userConfirmedOverwrite = await _confirmOverwriteOcr();
      debugPrint(
        'user confirmed overwrite $userConfirmedOverwrite',
      );
      if (!mounted || !userConfirmedOverwrite) {
        return;
      }
    } else {
      debugPrint('user confirmed overwrite true');
    }

    final requestedPageId = currentPage.id;
    setState(() {
      _recognizing = true;
    });

    try {
      final results = await widget.ocrService.recognizeDocument(
        document.id,
        pageId: requestedPageId,
      );
      final recognizedResult = _findResultForPage(results, requestedPageId);
      final recognizedText = _plainTextOfResult(recognizedResult);
      final recognizedLength = _visibleTextLength(recognizedText);
      final visiblePageId = _currentPageId ?? requestedPageId;
      final visibleResult = _findResultForPage(results, visiblePageId);
      final visibleText = _plainTextOfResult(visibleResult);
      final visibleStatus = _editorStatusForResult(
        visibleResult,
        recognizedStatus: visiblePageId == requestedPageId
            ? _OcrEditorStatus.generated
            : _OcrEditorStatus.saved,
      );

      if (!mounted) {
        return;
      }

      debugPrint('recognized length=$recognizedLength');
      debugPrint(
        'OCR status after save=${_pageOcrStatusLabel(recognizedResult)}',
      );

      _setOcrText(visibleText);
      setState(() {
        _ocrResults = results;
        _lastSavedOcrText = visibleText;
        _ocrStatus = visibleStatus;
        _recognizing = false;
      });
      _showMessage('OCR 识别完成，共识别 $recognizedLength 字');
    } catch (error, stackTrace) {
      debugPrint('EditPage OCR failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) {
        return;
      }

      setState(() {
        _recognizing = false;
      });
      _showMessage(_ocrFailureMessage(error));
    }
  }

  Future<void> _saveOcrText() async {
    final document = _document;
    final currentPage = _currentPage;
    final plainText = _ocrTextController.text.trimRight();

    if (_savingOcr || document == null || currentPage == null) {
      return;
    }
    if (plainText.trim().isEmpty) {
      _showMessage('请先输入或生成 OCR 文本');
      return;
    }

    setState(() {
      _savingOcr = true;
    });

    final now = DateTime.now();
    final existingResult = _findResultForPage(_ocrResults, currentPage.id);
    final savedResult = existingResult?.copyWith(
          plainText: plainText,
          status: 'success',
          recognizedAt: now,
        ) ??
        OcrResult(
          id: 'ocr_${currentPage.id}',
          documentId: document.id,
          pageId: currentPage.id,
          pageIndex: currentPage.pageIndex,
          plainText: plainText,
          status: 'success',
          recognizedAt: now,
        );
    final updatedResults = [
      ..._ocrResults.where((result) => result.pageId != currentPage.id),
      savedResult,
    ]..sort((a, b) => a.pageIndex.compareTo(b.pageIndex));

    try {
      await widget.documentRepository.saveOcrResults(updatedResults);
      await widget.documentRepository.updateDocument(
        document.copyWith(updatedAt: now),
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _ocrResults = updatedResults;
        _lastSavedOcrText = plainText;
        _ocrStatus = _OcrEditorStatus.saved;
        _savingOcr = false;
      });
      debugPrint(
        'OCR status after save=${_pageOcrStatusLabel(savedResult)}',
      );
      _showMessage('OCR 文本已保存');
    } catch (error, stackTrace) {
      debugPrint(
        'EditPage rectify failed: '
        'pageId=${currentPage.id}, pageIndex=${currentPage.pageIndex}, '
        'error=$error',
      );
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) {
        return;
      }

      setState(() {
        _savingOcr = false;
      });
      _showMessage('保存失败，请稍后重试');
    }
  }

  Future<void> _copyCurrentOcrText() async {
    final currentPage = _currentPage;
    if (currentPage == null) {
      return;
    }

    final text = _ocrTextController.text.trimRight();
    if (text.trim().isEmpty) {
      _showMessage('当前页没有可复制的 OCR 文本');
      return;
    }

    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) {
      return;
    }
    _showMessage('已复制当前页 OCR 文本');
  }

  Future<void> _shareDocumentOcrText() async {
    final document = _document;
    if (_sharingOcr || document == null) {
      return;
    }

    final fullText = _buildDocumentOcrText(document);
    if (fullText.trim().isEmpty) {
      _showMessage('当前文档还没有可导出的 OCR 文本');
      return;
    }

    setState(() {
      _sharingOcr = true;
    });

    try {
      final result = await SharePlus.instance.share(
        ShareParams(
          title: '${document.title} OCR 全文',
          text: fullText,
        ),
      );
      debugPrint('OCR text share result=${result.status}, raw=${result.raw}');
      if (!mounted) {
        return;
      }
      setState(() {
        _sharingOcr = false;
      });
      final message = switch (result.status) {
        ShareResultStatus.success => 'OCR 全文已发送到系统分享',
        ShareResultStatus.dismissed => '已取消分享 OCR 全文',
        ShareResultStatus.unavailable => '系统分享不可用，可先复制当前页文本',
      };
      _showMessage(message);
    } catch (error, stackTrace) {
      debugPrint('OCR text share failed: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) {
        return;
      }
      setState(() {
        _sharingOcr = false;
      });
      _showMessage('OCR 全文分享失败，可先复制当前页文本');
    }
  }

  Future<void> _applyRectify() async {
    final document = _document;
    final currentPage = _currentPage;

    if (_rectifying || document == null || currentPage == null) {
      return;
    }
    if (!_hasManualCrop(currentPage)) {
      _showMessage('请先调整并保存四个边角点');
      return;
    }

    setState(() {
      _rectifying = true;
    });

    try {
      debugPrint(
        'EditPage rectify start: '
        'pageId=${currentPage.id}, pageIndex=${currentPage.pageIndex}',
      );
      final filterToRestore = ScanFilterType.fromCode(
        currentPage.enhancementMode,
      );
      var updatedPage = await widget.documentRectifyService.rectifyPage(
        currentPage,
      );
      if (filterToRestore != ScanFilterType.original) {
        debugPrint(
          'EditPage rectify restoring filter: '
          'pageId=${currentPage.id}, filter=${filterToRestore.code}',
        );
        updatedPage = await widget.scanFilterService.applyFilter(
          updatedPage,
          filterType: filterToRestore,
        );
      }
      final now = DateTime.now();
      final updatedPages = document.pages.map((page) {
        return page.id == updatedPage.id ? updatedPage : page;
      }).toList();
      final updatedDocument = document.copyWith(
        pages: updatedPages,
        updatedAt: now,
      );

      await widget.documentRepository.updateDocument(updatedDocument);

      if (!mounted) {
        return;
      }

      setState(() {
        _document = updatedDocument;
        _rectifying = false;
      });
      debugPrint(
        'EditPage rectify success: '
        'pageId=${updatedPage.id}, pageIndex=${updatedPage.pageIndex}, '
        'correctedImagePath=${updatedPage.correctedImagePath}, '
        'croppedImagePath=${updatedPage.croppedImagePath}, '
        'enhancementMode=${updatedPage.enhancementMode}',
      );
      _showMessage(
        filterToRestore == ScanFilterType.original
            ? '裁剪矫正已应用'
            : '裁剪矫正已应用，并保留${filterToRestore.label}滤镜',
      );
    } catch (error, stackTrace) {
      debugPrint(
        'EditPage rectify failed: '
        'pageId=${currentPage.id}, pageIndex=${currentPage.pageIndex}, '
        'error=$error',
      );
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) {
        return;
      }

      setState(() {
        _rectifying = false;
      });
      _showMessage('裁剪矫正失败，请确认图片和四角点有效后重试');
    }
  }

  Future<void> _applyFilter(ScanFilterType filterType) async {
    final document = _document;
    final currentPage = _currentPage;

    if (_filtering || document == null || currentPage == null) {
      return;
    }

    setState(() {
      _filtering = true;
    });

    try {
      final updatedPage = await widget.scanFilterService.applyFilter(
        currentPage,
        filterType: filterType,
      );
      final now = DateTime.now();
      final updatedPages = document.pages.map((page) {
        return page.id == updatedPage.id ? updatedPage : page;
      }).toList();
      final updatedDocument = document.copyWith(
        pages: updatedPages,
        updatedAt: now,
      );

      await widget.documentRepository.updateDocument(updatedDocument);

      if (!mounted) {
        return;
      }

      setState(() {
        _document = updatedDocument;
        _filtering = false;
      });
      _showMessage('${filterType.label}滤镜已保存');
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _filtering = false;
      });
      _showMessage('滤镜处理失败，请确认图片仍可访问后重试');
    }
  }

  Future<void> _openCropEditor(ScanPage page) async {
    final documentId = widget.documentId.trim();
    final pageId = page.id.trim();
    if (documentId.isEmpty || pageId.isEmpty) {
      _showMessage('无法进入四角裁剪：缺少文档或页面参数');
      return;
    }

    final cropEditRoute = Uri(
      path: AppRoutes.cropEdit,
      queryParameters: {
        'documentId': documentId,
        'pageId': pageId,
      },
    ).toString();

    final updated = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute<bool>(
        settings: RouteSettings(
          name: cropEditRoute,
          arguments: CropEditPageArgs(
            documentId: documentId,
            pageId: pageId,
          ),
        ),
        builder: (context) {
          return CropEditPage(
            documentId: documentId,
            pageId: pageId,
            documentRepository: widget.documentRepository,
          );
        },
      ),
    );

    if (!mounted || updated != true) {
      return;
    }

    await _load();
    if (!mounted) {
      return;
    }

    final reloadedPage = _currentPage;
    final cropPointsMissing =
        reloadedPage == null || !_hasManualCrop(reloadedPage);
    debugPrint(
      'EditPage reload 后 page.cropPointsJson 是否为空: $cropPointsMissing',
    );
    _showMessage(
      cropPointsMissing ? '裁剪区域保存后未能重新加载，请重试' : '裁剪区域已保存',
    );
  }

  void _handleOcrTextChanged() {
    if (_syncingOcrText || _loading) {
      return;
    }

    final nextStatus = _statusForText(_ocrTextController.text);
    setState(() {
      _ocrStatus = nextStatus;
    });
  }

  void _setOcrText(String text) {
    _syncingOcrText = true;
    _ocrTextController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _syncingOcrText = false;
  }

  _OcrEditorStatus _statusForText(String text) {
    if (_lastSavedOcrText.isEmpty && text.trim().isEmpty) {
      return _OcrEditorStatus.unrecognized;
    }
    if (text != _lastSavedOcrText) {
      return _OcrEditorStatus.edited;
    }
    return _OcrEditorStatus.saved;
  }

  ScanPage? _selectedPageOf(
    Document? document,
    String? selectedPageId, {
    int? fallbackPageIndex,
  }) {
    if (document == null || document.pages.isEmpty) {
      return null;
    }
    for (final page in document.pages) {
      if (page.id == selectedPageId) {
        return page;
      }
    }
    if (fallbackPageIndex != null) {
      final orderedPages = _orderedPagesOf(document);
      for (final page in orderedPages) {
        if (page.pageIndex == fallbackPageIndex) {
          return page;
        }
      }
      final clampedPosition = fallbackPageIndex.clamp(
        0,
        orderedPages.length - 1,
      );
      return orderedPages[clampedPosition];
    }
    return document.pages.first;
  }

  OcrResult? _findResultForPage(List<OcrResult> results, String pageId) {
    for (final result in results) {
      if (result.pageId == pageId) {
        return result;
      }
    }
    return null;
  }

  String _plainTextOfResult(OcrResult? result) {
    return result?.plainText ?? '';
  }

  bool _resultHasText(OcrResult? result) {
    return _plainTextOfResult(result).trim().isNotEmpty;
  }

  _OcrEditorStatus _editorStatusForResult(
    OcrResult? result, {
    _OcrEditorStatus recognizedStatus = _OcrEditorStatus.saved,
  }) {
    if (!_resultHasText(result)) {
      return _OcrEditorStatus.unrecognized;
    }
    return recognizedStatus;
  }

  String _pageOcrStatusLabel(OcrResult? result) {
    return _resultHasText(result) ? '已识别' : '未识别';
  }

  int _visibleTextLength(String text) {
    return text.replaceAll(RegExp(r'\s+'), '').length;
  }

  String _buildDocumentOcrText(Document document) {
    final orderedPages = _orderedPagesOf(document);
    final sections = <String>[];
    for (var index = 0; index < orderedPages.length; index += 1) {
      final page = orderedPages[index];
      final text = _ocrTextForPage(page).trimRight();
      if (text.trim().isEmpty) {
        continue;
      }
      sections.add('第 ${index + 1} 页\n$text');
    }

    if (sections.isEmpty) {
      return '';
    }
    return '${document.title}\nOCR 全文\n\n${sections.join('\n\n')}';
  }

  String _ocrTextForPage(ScanPage page) {
    if (page.id == _currentPage?.id) {
      return _ocrTextController.text;
    }
    return _plainTextOfResult(_findResultForPage(_ocrResults, page.id));
  }

  int _countUnrecognizedPages(Document document) {
    var count = 0;
    for (final page in document.pages) {
      final result = _findResultForPage(_ocrResults, page.id);
      if (!_resultHasText(result)) {
        count += 1;
      }
    }
    return count;
  }

  Future<bool> _confirmOverwriteOcr() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('重新识别文字？'),
          content: const Text('重新识别会覆盖当前 OCR 文本，是否继续？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('继续识别'),
            ),
          ],
        );
      },
    );
    return confirmed == true;
  }

  String _ocrFailureMessage(Object error) {
    final detail = error.toString();
    if (detail.contains('No text was recognized')) {
      return '未识别到文字，可先调整裁剪/滤镜后重试，或手动输入文本';
    }
    if (detail.contains('OCR image file is unavailable') ||
        detail.contains('Source image') ||
        detail.contains('file')) {
      return 'OCR 图片文件不可用，请确认图片仍存在后重试';
    }
    return 'OCR 识别失败，请稍后重试或手动编辑文本';
  }

  Future<void> _handleExport() async {
    final document = _document;
    if (document == null) {
      return;
    }

    final unrecognizedPageCount = _countUnrecognizedPages(document);
    debugPrint(
      'export clicked with unrecognized page count=$unrecognizedPageCount',
    );

    if (unrecognizedPageCount > 0) {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) {
          return AlertDialog(
            title: const Text('导出提示'),
            content: Text(
              '当前文档还有 $unrecognizedPageCount 页未识别文字，PDF 仍可正常导出。',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('继续导出'),
              ),
            ],
          );
        },
      );
      if (!mounted) {
        return;
      }
    }

    Navigator.pushNamed(
      context,
      AppRoutes.exportPdf,
      arguments: ExportPageArgs(documentId: document.id),
    );
  }

  bool _hasManualCrop(ScanPage page) {
    return page.cropPointsJson?.contains('"source":"manual_crop"') ?? false;
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }
}

class _EditContent extends StatelessWidget {
  const _EditContent({
    required this.document,
    required this.currentPage,
    required this.ocrResults,
    required this.usingMockOcr,
    required this.ocrTextController,
    required this.ocrStatus,
    required this.recognizing,
    required this.savingOcr,
    required this.rectifying,
    required this.filtering,
    required this.addingPage,
    required this.managingPages,
    required this.sharingOcr,
    this.showPreprocessHint = false,
    this.showProofreadHint = false,
    required this.onGenerateOcr,
    required this.onSaveOcrText,
    required this.onCopyCurrentOcrText,
    required this.onShareDocumentOcrText,
    required this.onApplyRectify,
    required this.onApplyFilter,
    required this.onAdjustCrop,
    required this.onSelectPage,
    required this.onAddPage,
    required this.onDeletePage,
    required this.onMovePageUp,
    required this.onMovePageDown,
    required this.onExport,
    required this.pageEditOperations,
    required this.savingPageEdit,
    required this.onAddWatermark,
    required this.onAddMosaic,
    required this.onAddAnnotation,
    required this.onAddSignature,
    required this.onDeletePageEdit,
  });

  final Document document;
  final ScanPage? currentPage;
  final List<OcrResult> ocrResults;
  final bool usingMockOcr;
  final TextEditingController ocrTextController;
  final _OcrEditorStatus ocrStatus;
  final bool recognizing;
  final bool savingOcr;
  final bool rectifying;
  final bool filtering;
  final bool addingPage;
  final bool managingPages;
  final bool sharingOcr;
  final bool showPreprocessHint;
  final bool showProofreadHint;
  final VoidCallback onGenerateOcr;
  final VoidCallback onSaveOcrText;
  final VoidCallback onCopyCurrentOcrText;
  final VoidCallback onShareDocumentOcrText;
  final VoidCallback onApplyRectify;
  final ValueChanged<ScanFilterType> onApplyFilter;
  final ValueChanged<ScanPage> onAdjustCrop;
  final ValueChanged<ScanPage> onSelectPage;
  final VoidCallback onAddPage;
  final ValueChanged<ScanPage> onDeletePage;
  final ValueChanged<ScanPage> onMovePageUp;
  final ValueChanged<ScanPage> onMovePageDown;
  final VoidCallback onExport;
  final List<PageEditOperation> pageEditOperations;
  final bool savingPageEdit;
  final VoidCallback onAddWatermark;
  final VoidCallback onAddMosaic;
  final VoidCallback onAddAnnotation;
  final VoidCallback onAddSignature;
  final ValueChanged<PageEditOperation> onDeletePageEdit;

  @override
  Widget build(BuildContext context) {
    final selectedPage = currentPage;
    final orderedPages = [...document.pages]
      ..sort((a, b) => a.pageIndex.compareTo(b.pageIndex));
    final selectedPosition = orderedPages.indexWhere(
      (page) => page.id == selectedPage?.id,
    );
    final selectedPageNumber = selectedPosition < 0 ? 0 : selectedPosition + 1;
    final currentResult = selectedPage == null
        ? null
        : _findResultForPage(ocrResults, selectedPage.id);
    final currentStatusLabel = _ocrStatusLabel(
      result: currentResult,
      selected: true,
      editorStatus: ocrStatus,
    );
    final currentCharacterCount = _visibleTextLength(ocrTextController.text);
    final hasAnyDocumentOcrText = _hasAnyDocumentOcrText(
      pages: orderedPages,
      results: ocrResults,
      selectedPageId: selectedPage?.id,
      selectedPageText: ocrTextController.text,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
      children: [
        Text(
          document.title,
          style: const TextStyle(
            color: AppColors.ink,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '共 ${document.pageCount} 页 · '
          '当前第 $selectedPageNumber 页 · '
          '${_cropStatusText(selectedPage)}',
          style: const TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 18),
        if (selectedPage == null)
          const SizedBox.shrink()
        else
          SizedBox(
            height: 300,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onAdjustCrop(selectedPage),
              child: _PageEditPreview(
                page: selectedPage,
                operations: pageEditOperations,
              ),
            ),
          ),
        if (selectedPage != null) ...[
          if (showPreprocessHint) ...[
            const SizedBox(height: 6),
            const Text(
              '建议先应用裁剪矫正和扫描滤镜，可提升识别准确率',
              style: TextStyle(
                color: AppColors.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (showProofreadHint) ...[
            const SizedBox(height: 6),
            const Text(
              'OCR 结果可能存在错字，请以人工校对为准',
              style: TextStyle(
                color: AppColors.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: () => onAdjustCrop(selectedPage),
                        icon: const Icon(Icons.crop),
                        label: const Text('进入四角裁剪'),
                      ),
                    ),
                  ),
                  if (_hasManualCrop(selectedPage)) ...[
                    const SizedBox(width: 12),
                    _CropStatusBadge(
                      rectified: _hasRectifiedImage(selectedPage),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 48,
                child: OutlinedButton.icon(
                  onPressed: !_hasManualCrop(selectedPage) || rectifying
                      ? null
                      : onApplyRectify,
                  icon: rectifying
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.crop_rotate),
                  label: Text(rectifying ? '矫正中' : '应用裁剪矫正'),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 18),
        _FilterSection(
          currentFilter: ScanFilterType.fromCode(
            selectedPage?.enhancementMode,
          ),
          filtering: filtering,
          hasPage: selectedPage != null,
          onApplyFilter: onApplyFilter,
        ),
        const SizedBox(height: 18),
        _PagePrivacyEdits(
          operations: pageEditOperations,
          busy: savingPageEdit,
          onAddWatermark: onAddWatermark,
          onAddMosaic: onAddMosaic,
          onAddAnnotation: onAddAnnotation,
          onAddSignature: onAddSignature,
          onDelete: onDeletePageEdit,
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Text(
                '文档页面（共 ${document.pageCount} 页）',
                style: const TextStyle(
                  color: AppColors.ink,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            SizedBox(
              height: 44,
              child: OutlinedButton.icon(
                onPressed: addingPage || managingPages ? null : onAddPage,
                icon: addingPage
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_photo_alternate_outlined),
                label: Text(addingPage ? '添加中' : '添加页面'),
              ),
            ),
          ],
        ),
        Text(
          '当前第 $selectedPageNumber 页',
          style: const TextStyle(
            color: AppColors.muted,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 176,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: orderedPages.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final page = orderedPages[index];
              final selected = page.id == selectedPage?.id;
              final pageResult = _findResultForPage(
                ocrResults,
                page.id,
              );
              final ocrStatusLabel = _ocrStatusLabel(
                result: pageResult,
                selected: selected,
                editorStatus: ocrStatus,
              );
              return _PageManagementCard(
                page: page,
                pageNumber: index + 1,
                selected: selected,
                ocrStatusLabel: ocrStatusLabel,
                busy: managingPages,
                canMoveUp: index > 0,
                canMoveDown: index < orderedPages.length - 1,
                onSelect: () => onSelectPage(page),
                onMoveUp: () => onMovePageUp(page),
                onMoveDown: () => onMovePageDown(page),
                onDelete: () => onDeletePage(page),
              );
            },
          ),
        ),
        const SizedBox(height: 24),
        _OcrEditorSection(
          controller: ocrTextController,
          status: ocrStatus,
          currentPageNumber: selectedPageNumber,
          statusLabel: currentStatusLabel,
          characterCount: currentCharacterCount,
          lastRecognizedAt: currentResult?.recognizedAt,
          recognizing: recognizing,
          saving: savingOcr,
          sharing: sharingOcr,
          hasPage: selectedPage != null,
          hasAnyDocumentText: hasAnyDocumentOcrText,
          showPreprocessHint:
              selectedPage != null && !_hasRectifiedImage(selectedPage),
          showProofreadHint: selectedPage != null,
          usingMockOcr: usingMockOcr,
          onGenerate: onGenerateOcr,
          onSave: onSaveOcrText,
          onCopyCurrent: onCopyCurrentOcrText,
          onShareDocument: onShareDocumentOcrText,
        ),
        const SizedBox(height: 18),
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: onExport,
            icon: const Icon(Icons.picture_as_pdf),
            label: const Text('确认并导出'),
          ),
        ),
      ],
    );
  }

  static String _cropStatusText(ScanPage? page) {
    if (page != null && _hasManualCrop(page)) {
      return '已设置裁剪区域';
    }
    return '待调整裁剪区域';
  }

  static bool _hasManualCrop(ScanPage page) {
    return page.cropPointsJson?.contains('"source":"manual_crop"') ?? false;
  }

  static bool _hasRectifiedImage(ScanPage page) {
    return page.correctedImageBytes != null || page.correctedImagePath != null;
  }

  static OcrResult? _findResultForPage(List<OcrResult> results, String pageId) {
    for (final result in results) {
      if (result.pageId == pageId) {
        return result;
      }
    }
    return null;
  }

  static String _ocrStatusLabel({
    required OcrResult? result,
    required bool selected,
    required _OcrEditorStatus editorStatus,
  }) {
    if (selected && editorStatus == _OcrEditorStatus.edited) {
      return '已编辑';
    }
    final plainText = result?.plainText ?? '';
    return plainText.trim().isEmpty ? '未识别' : '已识别';
  }

  static int _visibleTextLength(String text) {
    return text.replaceAll(RegExp(r'\s+'), '').length;
  }

  static bool _hasAnyDocumentOcrText({
    required List<ScanPage> pages,
    required List<OcrResult> results,
    required String? selectedPageId,
    required String selectedPageText,
  }) {
    if (selectedPageText.trim().isNotEmpty) {
      return true;
    }
    for (final page in pages) {
      if (page.id == selectedPageId) {
        continue;
      }
      final result = _findResultForPage(results, page.id);
      if ((result?.plainText ?? '').trim().isNotEmpty) {
        return true;
      }
    }
    return false;
  }
}

class _PageManagementCard extends StatelessWidget {
  const _PageManagementCard({
    required this.page,
    required this.pageNumber,
    required this.selected,
    required this.ocrStatusLabel,
    required this.busy,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onSelect,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onDelete,
  });

  final ScanPage page;
  final int pageNumber;
  final bool selected;
  final String ocrStatusLabel;
  final bool busy;
  final bool canMoveUp;
  final bool canMoveDown;
  final VoidCallback onSelect;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: busy ? null : onSelect,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 224,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ScanPagePreview(
                      page: page,
                      pageLabel: '第$pageNumber页',
                      compact: true,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '第 $pageNumber 页',
                            style: const TextStyle(
                              color: AppColors.ink,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 4),
                          if (selected)
                            const Text(
                              '当前选中',
                              style: TextStyle(
                                color: AppColors.primary,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          const SizedBox(height: 4),
                          Text(
                            _statusText(page, ocrStatusLabel: ocrStatusLabel),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 11,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: '上移',
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 44,
                    ),
                    onPressed: busy || !canMoveUp ? null : onMoveUp,
                    icon: const Icon(Icons.arrow_back, size: 20),
                  ),
                  IconButton(
                    tooltip: '下移',
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 44,
                    ),
                    onPressed: busy || !canMoveDown ? null : onMoveDown,
                    icon: const Icon(Icons.arrow_forward, size: 20),
                  ),
                  IconButton(
                    tooltip: '删除页面',
                    constraints: const BoxConstraints.tightFor(
                      width: 44,
                      height: 44,
                    ),
                    onPressed: busy ? null : onDelete,
                    color: Colors.red.shade700,
                    icon: const Icon(Icons.delete_outline, size: 20),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _statusText(
    ScanPage page, {
    required String ocrStatusLabel,
  }) {
    final statuses = <String>[];
    if (_EditContent._hasRectifiedImage(page)) {
      statuses.add('已矫正');
    } else if (_EditContent._hasManualCrop(page)) {
      statuses.add('已裁剪');
    } else {
      statuses.add('原图');
    }
    final filter = ScanFilterType.fromCode(page.enhancementMode);
    if (filter != ScanFilterType.original) {
      statuses.add('已滤镜');
    }
    statuses.add('OCR：$ocrStatusLabel');
    return statuses.join(' · ');
  }
}

class _WatermarkDialog extends StatefulWidget {
  const _WatermarkDialog();

  @override
  State<_WatermarkDialog> createState() => _WatermarkDialogState();
}

class _WatermarkDialogState extends State<_WatermarkDialog> {
  final TextEditingController _controller = TextEditingController();
  double _opacity = 0.35;
  String _position = 'bottom';

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('添加文字水印'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            maxLength: 80,
            decoration: const InputDecoration(hintText: '例如：仅供内部使用'),
          ),
          Row(
            children: [
              const Text('透明度'),
              Expanded(
                child: Slider(
                  value: _opacity,
                  min: 0.15,
                  max: 0.8,
                  onChanged: (value) => setState(() => _opacity = value),
                ),
              ),
            ],
          ),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'top', label: Text('顶部')),
              ButtonSegment(value: 'center', label: Text('中央')),
              ButtonSegment(value: 'bottom', label: Text('底部')),
            ],
            selected: {_position},
            onSelectionChanged: (values) =>
                setState(() => _position = values.first),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final value = _controller.text.trim();
            if (value.isEmpty) return;
            final y = switch (_position) {
              'top' => 0.12,
              'center' => 0.5,
              _ => 0.88,
            };
            Navigator.pop(context, {
              'text': value,
              'x': 0.5,
              'y': y,
              'position': _position,
              'opacity': _opacity,
            });
          },
          child: const Text('添加'),
        ),
      ],
    );
  }
}

class _MosaicDialog extends StatefulWidget {
  const _MosaicDialog({required this.page});

  final ScanPage page;

  @override
  State<_MosaicDialog> createState() => _MosaicDialogState();
}

class _MosaicDialogState extends State<_MosaicDialog> {
  Offset? _start;
  Offset? _end;
  Size _canvasSize = Size.zero;
  String _style = 'pixelated';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('拖动框选遮挡区域'),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'pixelated',
                  icon: Icon(Icons.grid_on),
                  label: Text('像素马赛克'),
                ),
                ButtonSegment(
                  value: 'black',
                  icon: Icon(Icons.crop_square),
                  label: Text('黑色遮挡'),
                ),
              ],
              selected: {_style},
              onSelectionChanged: (values) =>
                  setState(() => _style = values.first),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 360,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  _canvasSize = constraints.biggest;
                  return GestureDetector(
                    onPanStart: (details) => setState(() {
                      _start = details.localPosition;
                      _end = details.localPosition;
                    }),
                    onPanUpdate: (details) => setState(() {
                      _end = Offset(
                        details.localPosition.dx.clamp(0, _canvasSize.width),
                        details.localPosition.dy.clamp(0, _canvasSize.height),
                      );
                    }),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(
                          color: const Color(0xFFE5E7EB),
                          child: ScanPagePreview(page: widget.page),
                        ),
                        if (_start != null && _end != null)
                          Positioned.fromRect(
                            rect: Rect.fromPoints(_start!, _end!),
                            child: _MosaicSelectionOverlay(style: _style),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _selectionPayload == null
              ? null
              : () => Navigator.pop(context, _selectionPayload),
          child: const Text('保存'),
        ),
      ],
    );
  }

  Map<String, Object?>? get _selectionPayload {
    if (_start == null || _end == null || _canvasSize.isEmpty) return null;
    final rect = Rect.fromPoints(_start!, _end!);
    if (rect.width < 12 || rect.height < 12) return null;
    return {
      'left': (rect.left / _canvasSize.width).clamp(0.0, 1.0),
      'top': (rect.top / _canvasSize.height).clamp(0.0, 1.0),
      'width': (rect.width / _canvasSize.width).clamp(0.04, 1.0),
      'height': (rect.height / _canvasSize.height).clamp(0.04, 1.0),
      'style': _style,
    };
  }
}

class _MosaicSelectionOverlay extends StatelessWidget {
  const _MosaicSelectionOverlay({required this.style});

  final String style;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: style == 'black'
            ? Colors.black
            : Colors.black.withValues(alpha: 0.34),
        border: Border.all(color: AppColors.primary, width: 2),
      ),
      child: style == 'black'
          ? null
          : const CustomPaint(painter: _PixelGridPainter()),
    );
  }
}

class _PixelGridPainter extends CustomPainter {
  const _PixelGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const blockSize = 12.0;
    final light = Paint()..color = Colors.white.withValues(alpha: 0.18);
    final dark = Paint()..color = Colors.black.withValues(alpha: 0.18);
    for (var y = 0.0; y < size.height; y += blockSize) {
      for (var x = 0.0; x < size.width; x += blockSize) {
        final useLight =
            ((x / blockSize).floor() + (y / blockSize).floor()).isEven;
        canvas.drawRect(
          Rect.fromLTWH(x, y, blockSize, blockSize),
          useLight ? light : dark,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PixelGridPainter oldDelegate) => false;
}

class _PageEditPreview extends StatefulWidget {
  const _PageEditPreview({required this.page, required this.operations});

  final ScanPage page;
  final List<PageEditOperation> operations;

  @override
  State<_PageEditPreview> createState() => _PageEditPreviewState();
}

class _PageEditPreviewState extends State<_PageEditPreview> {
  static const _renderService = PageEditRenderService();
  late Future<Uint8List?> _renderFuture;
  String? _signatureRevision;
  bool _checkingSignatureRevision = false;

  @override
  void initState() {
    super.initState();
    _renderFuture = _renderWithCurrentRevision();
  }

  @override
  void didUpdateWidget(covariant _PageEditPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page ||
        _operationSignature(oldWidget.operations) !=
            _operationSignature(widget.operations)) {
      _renderFuture = _renderWithCurrentRevision();
    } else {
      _refreshIfSignatureChanged();
    }
  }

  Future<Uint8List?> _renderWithCurrentRevision() async {
    _signatureRevision = await _resolveSignatureRevision();
    return _render();
  }

  Future<String> _resolveSignatureRevision() async {
    final revisions = <String>[];
    for (final operation in widget.operations.where(
      (operation) => operation.type == PageEditOperationType.signature,
    )) {
      final path = operation.payload['signaturePath'];
      if (path is! String || path.isEmpty) continue;
      try {
        revisions.add('$path:${await pageEditImageRevision(path)}');
      } catch (_) {
        revisions.add('$path:unavailable');
      }
    }
    return revisions.join('|');
  }

  Future<void> _refreshIfSignatureChanged() async {
    if (_checkingSignatureRevision) return;
    _checkingSignatureRevision = true;
    try {
      final revision = await _resolveSignatureRevision();
      if (!mounted || revision == _signatureRevision) return;
      setState(() {
        _signatureRevision = revision;
        _renderFuture = _render();
      });
    } finally {
      _checkingSignatureRevision = false;
    }
  }

  Future<Uint8List?> _render() => _renderService.renderPage(
        widget.page,
        widget.operations,
        signatureResolver: loadPageEditImageBytes,
      );

  String _operationSignature(List<PageEditOperation> operations) => operations
      .map((operation) =>
          '${operation.id}:${operation.updatedAt.microsecondsSinceEpoch}:'
          '${operation.payloadJson}')
      .join('|');

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => Stack(
        fit: StackFit.expand,
        children: [
          FutureBuilder<Uint8List?>(
            future: _renderFuture,
            builder: (context, snapshot) {
              final bytes = snapshot.data;
              if (bytes != null) {
                return ColoredBox(
                  color: Colors.white,
                  child: Image.memory(bytes, fit: BoxFit.contain),
                );
              }
              return ScanPagePreview(
                page: widget.page,
                pageLabel: '扫描预览 · 点击调整边角',
              );
            },
          ),
          if (_hasMosaicOperations)
            FutureBuilder<Uint8List?>(
              future: _renderFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Positioned(
                    top: 12,
                    right: 12,
                    child: SizedBox.square(
                      dimension: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  );
                }
                if (snapshot.hasError || snapshot.data == null) {
                  return const Positioned(
                    top: 12,
                    right: 12,
                    child: Tooltip(
                      message: '马赛克预览生成失败，当前显示原扫描图',
                      child: Icon(Icons.warning_amber_rounded),
                    ),
                  );
                }
                return const SizedBox.shrink();
              },
            ),
          ...widget.operations
              .where(
            (operation) => operation.type == PageEditOperationType.watermark,
          )
              .map((operation) {
            final payload = operation.payload;
            final text = payload['text']?.toString() ?? '';
            final opacity = ((payload['opacity'] as num?)?.toDouble() ?? 0.35)
                .clamp(0.0, 1.0)
                .toDouble();
            final y = ((payload['y'] as num?)?.toDouble() ?? 0.88)
                .clamp(0.05, 0.95)
                .toDouble();
            return Positioned(
              left: 12,
              right: 12,
              top: constraints.maxHeight * y - 18,
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.red.withValues(alpha: opacity),
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  bool get _hasMosaicOperations => widget.operations.any(
        (operation) => operation.type == PageEditOperationType.mosaic,
      );
}

class _PagePrivacyEdits extends StatelessWidget {
  const _PagePrivacyEdits({
    required this.operations,
    required this.busy,
    required this.onAddWatermark,
    required this.onAddMosaic,
    required this.onAddAnnotation,
    required this.onAddSignature,
    required this.onDelete,
  });

  final List<PageEditOperation> operations;
  final bool busy;
  final VoidCallback onAddWatermark;
  final VoidCallback onAddMosaic;
  final VoidCallback onAddAnnotation;
  final VoidCallback onAddSignature;
  final ValueChanged<PageEditOperation> onDelete;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '批注、签名与隐私',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : onAddMosaic,
                    icon: const Icon(Icons.blur_on),
                    label: const Text('添加马赛克'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : onAddWatermark,
                    icon: const Icon(Icons.branding_watermark_outlined),
                    label: const Text('添加水印'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : onAddAnnotation,
                    icon: const Icon(Icons.draw_outlined),
                    label: const Text('添加批注'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : onAddSignature,
                    icon: const Icon(Icons.gesture),
                    label: const Text('添加签名'),
                  ),
                ),
              ],
            ),
            if (operations.isNotEmpty) ...[
              const SizedBox(height: 10),
              ...operations.map(
                (operation) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    switch (operation.type) {
                      PageEditOperationType.mosaic => Icons.blur_on,
                      PageEditOperationType.watermark => Icons.text_fields,
                      PageEditOperationType.annotation => Icons.draw_outlined,
                      PageEditOperationType.signature => Icons.gesture,
                    },
                  ),
                  title: Text(_pageEditOperationLabel(operation)),
                  trailing: IconButton(
                    tooltip: '删除',
                    onPressed: busy ? null : () => onDelete(operation),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
              ),
              const Text(
                '提示：马赛克仅遮挡预览内容，已有 OCR 文本仍可能包含原文字。',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _pageEditOperationLabel(PageEditOperation operation) {
  return switch (operation.type) {
    PageEditOperationType.annotation =>
      '批注（${(operation.payload['strokes'] as List?)?.length ?? 0} 条笔画）',
    PageEditOperationType.signature => '签名',
    PageEditOperationType.mosaic => '马赛克遮挡',
    PageEditOperationType.watermark => '水印：${operation.payload['text'] ?? ''}',
  };
}

class _FilterSection extends StatelessWidget {
  const _FilterSection({
    required this.currentFilter,
    required this.filtering,
    required this.hasPage,
    required this.onApplyFilter,
  });

  static const List<ScanFilterType> _orderedFilters = [
    ScanFilterType.colorScan,
    ScanFilterType.enhance,
    ScanFilterType.blackWhite,
    ScanFilterType.grayscale,
    ScanFilterType.original,
  ];

  final ScanFilterType currentFilter;
  final bool filtering;
  final bool hasPage;
  final ValueChanged<ScanFilterType> onApplyFilter;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '滤镜/增强',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              _FilterStatusBadge(
                label: filtering ? '处理中' : currentFilter.label,
                busy: filtering,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _orderedFilters.map((filterType) {
              return ChoiceChip(
                label: Text(filterType.label),
                selected: currentFilter == filterType,
                onSelected: !hasPage || filtering
                    ? null
                    : (_) => onApplyFilter(filterType),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          const Text(
            '切换后会保存到当前扫描页，导出 PDF 时优先使用处理后的图片。',
            style: TextStyle(
              color: AppColors.muted,
              fontSize: 12,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _FilterStatusBadge extends StatelessWidget {
  const _FilterStatusBadge({
    required this.label,
    required this.busy,
  });

  final String label;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: busy ? const Color(0xFFFFFBEB) : const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy) ...[
            const SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 6),
          ],
          Text(
            label,
            style: TextStyle(
              color: busy ? const Color(0xFF92400E) : AppColors.primary,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _OcrEditorSection extends StatelessWidget {
  const _OcrEditorSection({
    required this.controller,
    required this.status,
    required this.currentPageNumber,
    required this.statusLabel,
    required this.characterCount,
    required this.lastRecognizedAt,
    required this.recognizing,
    required this.saving,
    required this.sharing,
    required this.hasPage,
    required this.hasAnyDocumentText,
    required this.showPreprocessHint,
    required this.showProofreadHint,
    required this.usingMockOcr,
    required this.onGenerate,
    required this.onSave,
    required this.onCopyCurrent,
    required this.onShareDocument,
  });

  final TextEditingController controller;
  final _OcrEditorStatus status;
  final int currentPageNumber;
  final String statusLabel;
  final int characterCount;
  final DateTime? lastRecognizedAt;
  final bool recognizing;
  final bool saving;
  final bool sharing;
  final bool hasPage;
  final bool hasAnyDocumentText;
  final bool showPreprocessHint;
  final bool showProofreadHint;
  final bool usingMockOcr;
  final VoidCallback onGenerate;
  final VoidCallback onSave;
  final VoidCallback onCopyCurrent;
  final VoidCallback onShareDocument;

  @override
  Widget build(BuildContext context) {
    final busy = recognizing || saving || sharing;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'OCR 文本',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              _OcrStatusBadge(status: status),
            ],
          ),
          if (hasPage) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _OcrInfoChip(label: '当前第 $currentPageNumber 页'),
                _OcrInfoChip(label: 'OCR 状态：$statusLabel'),
                _OcrInfoChip(label: '识别文字数：$characterCount 字'),
                if (lastRecognizedAt != null)
                  _OcrInfoChip(
                    label: '上次识别：${_formatDateTime(lastRecognizedAt!)}',
                  ),
              ],
            ),
          ],
          if (usingMockOcr) ...[
            const SizedBox(height: 6),
            const Text(
              '当前平台使用模拟 OCR',
              style: TextStyle(
                color: AppColors.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (hasPage && characterCount == 0) ...[
            const SizedBox(height: 6),
            const Text(
              '当前页尚未识别文字',
              style: TextStyle(
                color: AppColors.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (showPreprocessHint) ...[
            const SizedBox(height: 6),
            const Text(
              '建议先应用裁剪矫正和扫描滤镜，可提升识别准确率',
              style: TextStyle(
                color: AppColors.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          if (showProofreadHint) ...[
            const SizedBox(height: 6),
            const Text(
              'OCR 结果可能存在错字，请以人工校对为准',
              style: TextStyle(
                color: AppColors.muted,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          TextField(
            controller: controller,
            enabled: hasPage && !busy,
            minLines: 5,
            maxLines: 10,
            textInputAction: TextInputAction.newline,
            decoration: InputDecoration(
              hintText: hasPage ? '当前页尚未识别文字，可识别文字或手动输入。' : '当前文档没有可识别页面。',
              filled: true,
              fillColor: const Color(0xFFF8FAFC),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppColors.primary),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: !hasPage || busy ? null : onGenerate,
                    icon: recognizing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.auto_awesome),
                    label: Text(
                      recognizing
                          ? '正在识别文字...'
                          : status == _OcrEditorStatus.unrecognized
                              ? '识别文字'
                              : '重新识别',
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: FilledButton.icon(
                    onPressed: !hasPage || busy ? null : onSave,
                    icon: saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.save),
                    label: Text(saving ? '保存中' : '保存 OCR 文本'),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: !hasPage || busy || characterCount == 0
                    ? null
                    : onCopyCurrent,
                icon: const Icon(Icons.content_copy, size: 18),
                label: const Text('复制当前页'),
              ),
              OutlinedButton.icon(
                onPressed: !hasAnyDocumentText || busy ? null : onShareDocument,
                icon: sharing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.ios_share, size: 18),
                label: Text(sharing ? '分享中' : '分享全文 OCR'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _formatDateTime(DateTime value) {
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    return '${value.year}-$month-$day $hour:$minute';
  }
}

class _OcrStatusBadge extends StatelessWidget {
  const _OcrStatusBadge({required this.status});

  final _OcrEditorStatus status;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: status.backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        status.label,
        style: TextStyle(
          color: status.foregroundColor,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _OcrInfoChip extends StatelessWidget {
  const _OcrInfoChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.border),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: AppColors.muted,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

extension _OcrEditorStatusView on _OcrEditorStatus {
  String get label {
    return switch (this) {
      _OcrEditorStatus.unrecognized => '未识别',
      _OcrEditorStatus.generated => '已识别',
      _OcrEditorStatus.edited => '已编辑',
      _OcrEditorStatus.saved => '已识别',
    };
  }

  Color get backgroundColor {
    return switch (this) {
      _OcrEditorStatus.unrecognized => const Color(0xFFF1F5F9),
      _OcrEditorStatus.generated => const Color(0xFFEFF6FF),
      _OcrEditorStatus.edited => const Color(0xFFFFFBEB),
      _OcrEditorStatus.saved => const Color(0xFFDCFCE7),
    };
  }

  Color get foregroundColor {
    return switch (this) {
      _OcrEditorStatus.unrecognized => AppColors.muted,
      _OcrEditorStatus.generated => AppColors.primary,
      _OcrEditorStatus.edited => const Color(0xFF92400E),
      _OcrEditorStatus.saved => const Color(0xFF166534),
    };
  }
}

class _CropStatusBadge extends StatelessWidget {
  const _CropStatusBadge({required this.rectified});

  final bool rectified;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.softBlue),
      ),
      child: Text(
        rectified ? '已矫正' : '已设置裁剪区域',
        style: const TextStyle(
          color: AppColors.primary,
          fontSize: 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _DocumentMissing extends StatelessWidget {
  const _DocumentMissing();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Text('文档不存在，请返回首页重新扫描。'),
    );
  }
}
