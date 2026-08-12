import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:scanner_app_mvp/app/app_routes.dart';
import 'package:scanner_app_mvp/core/theme/app_colors.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/document.dart';
import 'package:scanner_app_mvp/features/documents/domain/repositories/document_repository.dart';
import 'package:scanner_app_mvp/features/export_pdf/domain/export_file_action_service.dart';
import 'package:scanner_app_mvp/features/export_pdf/domain/models/export_record.dart';
import 'package:scanner_app_mvp/features/export_pdf/domain/pdf_export_service.dart';
import 'package:scanner_app_mvp/features/export_pdf/infrastructure/export_file_inspector.dart';
import 'package:scanner_app_mvp/shared/widgets/scan_page_preview.dart';

class ExportPage extends StatefulWidget {
  const ExportPage({
    required this.documentId,
    required this.documentRepository,
    required this.pdfExportService,
    required this.exportFileActionService,
    super.key,
  });

  final String documentId;
  final DocumentRepository documentRepository;
  final PdfExportService pdfExportService;
  final ExportFileActionService exportFileActionService;

  @override
  State<ExportPage> createState() => _ExportPageState();
}

class _ExportPageState extends State<ExportPage> {
  Document? _document;
  ExportRecord? _exportRecord;
  List<ExportRecord> _exportRecords = const [];
  Map<String, bool?> _fileExistsByExportId = const {};
  final Set<String> _sharingExportIds = <String>{};
  String? _errorMessage;
  PdfExportQuality _quality = PdfExportQuality.standard;
  bool _includeOcrText = true;
  bool _loading = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('导出PDF v9.6-share')),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _document == null
                ? const Center(child: Text('文档不存在，无法导出。'))
                : _ExportContent(
                    document: _document!,
                    exportRecord: _exportRecord,
                    exportRecords: _exportRecords,
                    fileExistsByExportId: _fileExistsByExportId,
                    sharingExportIds: _sharingExportIds,
                    errorMessage: _errorMessage,
                    quality: _quality,
                    includeOcrText: _includeOcrText,
                    exporting: _exporting,
                    onQualityChanged: _setQuality,
                    onIncludeOcrTextChanged: _setIncludeOcrText,
                    onExport: () {
                      _export();
                    },
                    onShare: _shareExport,
                    onBackHome: _backHome,
                  ),
      ),
    );
  }

  Future<void> _load() async {
    Document? document;
    try {
      document = await widget.documentRepository.getDocument(
        widget.documentId,
      );
      final history = await _readExportHistory();

      if (!mounted) {
        return;
      }

      setState(() {
        _document = document;
        _exportRecords = history.records;
        _fileExistsByExportId = history.fileExistsByExportId;
        _loading = false;
      });
    } catch (error, stackTrace) {
      debugPrint('ExportPage 读取文档或导出历史失败: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) {
        return;
      }

      setState(() {
        _document = document;
        _errorMessage = '读取导出历史失败，请稍后重试。';
        _loading = false;
      });
    }
  }

  Future<void> _export() async {
    if (_exporting || _document == null) {
      return;
    }

    setState(() {
      _exporting = true;
      _errorMessage = null;
      _exportRecord = null;
    });

    try {
      final record = await widget.pdfExportService.exportDocument(
        _document!.id,
        fileName: '${_document!.title}.pdf',
        includeOcrText: _includeOcrText,
        quality: _quality,
      );
      final history = await _readExportHistory();

      if (!mounted) {
        return;
      }

      setState(() {
        _exportRecord = record;
        _exportRecords = history.records;
        _fileExistsByExportId = history.fileExistsByExportId;
        _exporting = false;
      });
      _showMessage('导出成功');
    } catch (error, stackTrace) {
      debugPrint('ExportPage PDF 导出失败: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) {
        return;
      }

      setState(() {
        _errorMessage = 'PDF 导出或导出记录保存失败，请稍后重试。';
        _exporting = false;
      });
      _showMessage('PDF 导出失败，请检查页面提示。');
    }
  }

  Future<_ExportHistorySnapshot> _readExportHistory() async {
    final records = await widget.pdfExportService.getDocumentExports(
      widget.documentId,
    );
    final entries = await Future.wait(
      records.map((record) async {
        final exists = await exportFileExists(record.filePath);
        debugPrint(
          'ExportPage exportId=${record.id}, pdfPath=${record.filePath}, '
          'file exists=$exists',
        );
        return MapEntry(record.id, exists);
      }),
    );
    debugPrint(
      'ExportPage documentId=${widget.documentId}, '
      '重新读取到的 export records 数量=${records.length}',
    );
    return _ExportHistorySnapshot(
      records: records,
      fileExistsByExportId: Map.fromEntries(entries),
    );
  }

  Future<void> _shareExport(ExportRecord record) async {
    if (_sharingExportIds.contains(record.id)) {
      return;
    }

    final filePath = record.filePath.trim();
    debugPrint('ExportPage share exportId=${record.id}');
    debugPrint('ExportPage share filePath=$filePath');
    debugPrint('ExportPage share file size=${record.fileSizeBytes}');

    if (filePath.isEmpty) {
      _showMessage('文件路径为空');
      return;
    }

    try {
      final exists = await exportFileExists(filePath);
      debugPrint('ExportPage share file exists=$exists');
      if (exists != true) {
        if (!mounted) {
          return;
        }
        setState(() {
          _fileExistsByExportId = {
            ..._fileExistsByExportId,
            record.id: false,
          };
        });
        _showMessage('文件不存在，可能已被删除');
        return;
      }

      if (!mounted) {
        return;
      }
      setState(() {
        _sharingExportIds.add(record.id);
      });

      await widget.exportFileActionService.shareFile(filePath);
      if (!mounted) {
        return;
      }
      _showMessage('分享操作已完成');
    } on UnsupportedError catch (error) {
      debugPrint('ExportPage share unsupported: $error');
      if (!mounted) {
        return;
      }
      _showMessage('当前平台暂不支持分享 PDF');
    } catch (error, stackTrace) {
      debugPrint('ExportPage share failure: $error');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) {
        return;
      }
      _showMessage('分享失败：$error');
    } finally {
      if (mounted) {
        setState(() {
          _sharingExportIds.remove(record.id);
        });
      }
    }
  }

  void _setQuality(PdfExportQuality quality) {
    if (_exporting) {
      return;
    }
    setState(() {
      _quality = quality;
    });
  }

  void _setIncludeOcrText(bool value) {
    if (_exporting) {
      return;
    }
    setState(() {
      _includeOcrText = value;
    });
  }

  void _backHome() {
    Navigator.pushNamedAndRemoveUntil(
      context,
      AppRoutes.home,
      (route) => false,
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }
}

class _ExportContent extends StatelessWidget {
  const _ExportContent({
    required this.document,
    required this.exportRecord,
    required this.exportRecords,
    required this.fileExistsByExportId,
    required this.sharingExportIds,
    required this.errorMessage,
    required this.quality,
    required this.includeOcrText,
    required this.exporting,
    required this.onQualityChanged,
    required this.onIncludeOcrTextChanged,
    required this.onExport,
    required this.onShare,
    required this.onBackHome,
  });

  final Document document;
  final ExportRecord? exportRecord;
  final List<ExportRecord> exportRecords;
  final Map<String, bool?> fileExistsByExportId;
  final Set<String> sharingExportIds;
  final String? errorMessage;
  final PdfExportQuality quality;
  final bool includeOcrText;
  final bool exporting;
  final ValueChanged<PdfExportQuality> onQualityChanged;
  final ValueChanged<bool> onIncludeOcrTextChanged;
  final VoidCallback onExport;
  final ValueChanged<ExportRecord> onShare;
  final VoidCallback onBackHome;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
      children: [
        _PdfSummary(document: document),
        const SizedBox(height: 24),
        const Text(
          '文件名',
          style: TextStyle(
            color: AppColors.ink,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        _ReadOnlyField(text: '${document.title}.pdf'),
        const SizedBox(height: 24),
        const Text(
          '页面预览',
          style: TextStyle(
            color: AppColors.ink,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 112,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: document.pages.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final page = document.pages[index];
              return ScanPagePreview(
                page: page,
                pageLabel: '第${page.pageIndex + 1}页',
                compact: true,
              );
            },
          ),
        ),
        const SizedBox(height: 24),
        _ExportOptions(
          includeOcrText: includeOcrText,
          quality: quality,
          exporting: exporting,
          onQualityChanged: onQualityChanged,
          onIncludeOcrTextChanged: onIncludeOcrTextChanged,
        ),
        const SizedBox(height: 24),
        if (errorMessage != null) _ExportErrorCard(message: errorMessage!),
        if (errorMessage != null) const SizedBox(height: 12),
        if (exportRecord != null)
          _ExportResultCard(
            record: exportRecord!,
            fileExists: fileExistsByExportId[exportRecord!.id],
            sharing: sharingExportIds.contains(exportRecord!.id),
            onShare: onShare,
          ),
        const SizedBox(height: 20),
        SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: exporting ? null : onExport,
            icon: exporting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.picture_as_pdf),
            label: Text(exporting ? '导出中' : '生成PDF'),
          ),
        ),
        const SizedBox(height: 24),
        _ExportHistorySection(
          records: exportRecords,
          fileExistsByExportId: fileExistsByExportId,
          sharingExportIds: sharingExportIds,
          onShare: onShare,
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: onBackHome,
          child: const Text('返回首页'),
        ),
      ],
    );
  }
}

class _PdfSummary extends StatelessWidget {
  const _PdfSummary({required this.document});

  final Document document;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: Color(0x120F172A),
            offset: Offset(0, 8),
            blurRadius: 20,
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 64,
            height: 78,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFFEE2E2),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Text(
              'PDF',
              style: TextStyle(
                color: Color(0xFFDC2626),
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${document.title}.pdf',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${document.pageCount}页 · 图片型PDF',
                  style: const TextStyle(color: AppColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ReadOnlyField extends StatelessWidget {
  const _ReadOnlyField({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(text),
    );
  }
}

class _ExportOptions extends StatelessWidget {
  const _ExportOptions({
    required this.includeOcrText,
    required this.quality,
    required this.exporting,
    required this.onQualityChanged,
    required this.onIncludeOcrTextChanged,
  });

  final bool includeOcrText;
  final PdfExportQuality quality;
  final bool exporting;
  final ValueChanged<PdfExportQuality> onQualityChanged;
  final ValueChanged<bool> onIncludeOcrTextChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _OptionRow(label: '格式', value: 'PDF'),
        const SizedBox(height: 10),
        const _OptionRow(label: '页面顺序', value: '按扫描顺序'),
        const SizedBox(height: 10),
        _QualitySelector(
          selectedQuality: quality,
          exporting: exporting,
          onChanged: onQualityChanged,
        ),
        const SizedBox(height: 10),
        _OcrTextOption(
          includeOcrText: includeOcrText,
          exporting: exporting,
          onChanged: onIncludeOcrTextChanged,
        ),
      ],
    );
  }
}

class _QualitySelector extends StatelessWidget {
  const _QualitySelector({
    required this.selectedQuality,
    required this.exporting,
    required this.onChanged,
  });

  final PdfExportQuality selectedQuality;
  final bool exporting;
  final ValueChanged<PdfExportQuality> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'PDF质量',
            style: TextStyle(
              color: AppColors.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: PdfExportQuality.values.map((quality) {
              return ChoiceChip(
                label: Text(quality.label),
                selected: quality == selectedQuality,
                onSelected: exporting ? null : (_) => onChanged(quality),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          Text(
            selectedQuality.description,
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _OcrTextOption extends StatelessWidget {
  const _OcrTextOption({
    required this.includeOcrText,
    required this.exporting,
    required this.onChanged,
  });

  final bool includeOcrText;
  final bool exporting;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'OCR文本',
              style: TextStyle(
                color: AppColors.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Switch(
            value: includeOcrText,
            onChanged: exporting ? null : onChanged,
          ),
        ],
      ),
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(
              color: AppColors.ink,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          Text(
            value,
            style: const TextStyle(
              color: AppColors.primary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _ExportResultCard extends StatelessWidget {
  const _ExportResultCard({
    required this.record,
    required this.fileExists,
    required this.sharing,
    required this.onShare,
  });

  final ExportRecord record;
  final bool? fileExists;
  final bool sharing;
  final ValueChanged<ExportRecord> onShare;

  @override
  Widget build(BuildContext context) {
    const isDemoRecord = kIsWeb;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        border: Border.all(color: AppColors.softBlue),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.check_circle, color: AppColors.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  isDemoRecord ? '演示导出记录' : '导出成功',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: isDemoRecord
                      ? const Color(0xFFFFFBEB)
                      : const Color(0xFFDCFCE7),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  isDemoRecord ? 'Web Mock' : '真实文件',
                  style: TextStyle(
                    color: isDemoRecord ? Color(0xFF92400E) : Color(0xFF166534),
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _ResultRow(label: '文件名', value: record.fileName),
          _ResultRow(label: '页数', value: '${record.pageCount}页'),
          _ResultRow(label: '大小', value: _formatFileSize(record.fileSizeBytes)),
          _ResultRow(
            label: 'OCR文本',
            value: _ocrTextStatus(isDemoRecord),
          ),
          _ResultRow(label: '导出时间', value: _formatDateTime(record.exportedAt)),
          _ResultRow(
            label: '文件路径',
            value: record.filePath,
            valueMaxLines: 3,
          ),
          if (fileExists == false) ...[
            const SizedBox(height: 4),
            const _MissingExportFileNotice(),
          ],
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _copyFilePath(context),
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('复制文件路径'),
              ),
              if (record.filePath.trim().isNotEmpty)
                FilledButton.icon(
                  onPressed: kIsWeb || sharing ? null : () => onShare(record),
                  icon: sharing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.share, size: 18),
                  label: const Text('分享 PDF'),
                ),
            ],
          ),
          if (!isDemoRecord) ...[
            const SizedBox(height: 10),
            const Text(
              'PDF 保存在应用私有目录。普通文件管理器可能无法直接浏览，'
              '可使用“分享 PDF”发送到文件管理器、WPS、网盘或其他应用。',
              style: TextStyle(
                color: AppColors.muted,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ],
          if (isDemoRecord) ...[
            const SizedBox(height: 10),
            const Text(
              '当前为 Web 演示导出记录，不会在本地创建真实 PDF 文件。',
              style: TextStyle(
                color: AppColors.muted,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _copyFilePath(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: record.filePath));

    if (!context.mounted) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('文件路径已复制')),
    );
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) {
      return '$bytes B';
    }

    final kb = bytes / 1024;
    if (kb < 1024) {
      return '${kb.toStringAsFixed(1)} KB';
    }

    final mb = kb / 1024;
    return '${mb.toStringAsFixed(2)} MB';
  }

  String _formatDateTime(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    final second = value.second.toString().padLeft(2, '0');
    return '$year-$month-$day $hour:$minute:$second';
  }

  String _ocrTextStatus(bool isDemoRecord) {
    if (isDemoRecord && record.includeOcrText) {
      return '演示：包含 OCR 文本';
    }
    if (record.includeOcrText) {
      return '已包含 OCR 文本';
    }
    return '未包含 OCR 文本';
  }
}

class _ExportHistorySection extends StatelessWidget {
  const _ExportHistorySection({
    required this.records,
    required this.fileExistsByExportId,
    required this.sharingExportIds,
    required this.onShare,
  });

  final List<ExportRecord> records;
  final Map<String, bool?> fileExistsByExportId;
  final Set<String> sharingExportIds;
  final ValueChanged<ExportRecord> onShare;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '导出历史',
          style: TextStyle(
            color: AppColors.ink,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12),
        if (records.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: const Row(
              children: [
                Icon(Icons.history, color: AppColors.muted),
                SizedBox(width: 10),
                Text(
                  '暂无导出记录',
                  style: TextStyle(color: AppColors.muted),
                ),
              ],
            ),
          )
        else
          for (var index = 0; index < records.length; index++) ...[
            _ExportHistoryItem(
              record: records[index],
              fileExists: fileExistsByExportId[records[index].id],
              sharing: sharingExportIds.contains(records[index].id),
              onShare: onShare,
            ),
            if (index < records.length - 1) const SizedBox(height: 10),
          ],
      ],
    );
  }
}

class _ExportHistoryItem extends StatelessWidget {
  const _ExportHistoryItem({
    required this.record,
    required this.fileExists,
    required this.sharing,
    required this.onShare,
  });

  final ExportRecord record;
  final bool? fileExists;
  final bool sharing;
  final ValueChanged<ExportRecord> onShare;

  @override
  Widget build(BuildContext context) {
    final isMissing = fileExists == false;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isMissing ? const Color(0xFFFDA4AF) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.picture_as_pdf,
                color: isMissing ? const Color(0xFFE11D48) : AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  record.fileName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.ink,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${_formatDateTime(record.exportedAt)} · '
            '${_formatFileSize(record.fileSizeBytes)} · ${record.pageCount}页',
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
          const SizedBox(height: 8),
          Text(
            record.filePath,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.ink,
              fontSize: 12,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 8),
          if (kIsWeb)
            const Text(
              'Web 演示导出记录',
              style: TextStyle(color: Color(0xFF92400E), fontSize: 12),
            )
          else if (isMissing)
            const Text(
              '文件不存在，可能已被删除',
              style: TextStyle(
                color: Color(0xFFE11D48),
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            )
          else
            const Text(
              '文件已保存在应用目录',
              style: TextStyle(color: Color(0xFF166534), fontSize: 12),
            ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton.icon(
                onPressed: () => _copyFilePath(context),
                icon: const Icon(Icons.copy, size: 16),
                label: const Text('复制路径'),
              ),
              if (record.filePath.trim().isNotEmpty)
                FilledButton.icon(
                  onPressed: kIsWeb || sharing ? null : () => onShare(record),
                  icon: sharing
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.share, size: 16),
                  label: const Text('分享 PDF'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _copyFilePath(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: record.filePath));
    if (!context.mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('文件路径已复制')),
    );
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) {
      return '$bytes B';
    }
    final kb = bytes / 1024;
    if (kb < 1024) {
      return '${kb.toStringAsFixed(1)} KB';
    }
    return '${(kb / 1024).toStringAsFixed(2)} MB';
  }

  String _formatDateTime(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    return '$year-$month-$day $hour:$minute';
  }
}

class _MissingExportFileNotice extends StatelessWidget {
  const _MissingExportFileNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F2),
        borderRadius: BorderRadius.circular(8),
      ),
      child: const Text(
        '文件不存在，可能已被删除',
        style: TextStyle(
          color: Color(0xFFE11D48),
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({
    required this.label,
    required this.value,
    this.valueMaxLines = 1,
  });

  final String label;
  final String value;
  final int valueMaxLines;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.muted,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              value,
              maxLines: valueMaxLines,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.ink,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExportErrorCard extends StatelessWidget {
  const _ExportErrorCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F2),
        border: Border.all(color: const Color(0xFFFDA4AF)),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, color: Color(0xFFE11D48)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Color(0xFF9F1239),
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExportHistorySnapshot {
  const _ExportHistorySnapshot({
    required this.records,
    required this.fileExistsByExportId,
  });

  final List<ExportRecord> records;
  final Map<String, bool?> fileExistsByExportId;
}
