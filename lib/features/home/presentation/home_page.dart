import 'package:flutter/material.dart';
import 'package:scanner_app_mvp/app/app_routes.dart';
import 'package:scanner_app_mvp/core/theme/app_colors.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/document.dart';
import 'package:scanner_app_mvp/features/documents/domain/models/document_search_hit.dart';
import 'package:scanner_app_mvp/features/documents/domain/repositories/document_repository.dart';
import 'package:scanner_app_mvp/shared/widgets/mock_document_preview.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    required this.documentRepository,
    super.key,
  });

  final DocumentRepository documentRepository;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late Future<List<Document>> _documentsFuture;
  final TextEditingController _searchController = TextEditingController();
  Future<List<DocumentSearchHit>>? _searchFuture;
  String _searchQuery = '';
  DocumentSortOrder _sortOrder = DocumentSortOrder.updatedNewest;

  bool get _hasSearchQuery => _searchQuery.trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _documentsFuture = widget.documentRepository.listDocuments();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
            children: [
              const Text(
                '智能扫描',
                style: TextStyle(
                  color: AppColors.ink,
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '拍照扫描、OCR识别、PDF导出',
                style: TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 22),
              _ScanEntryCard(
                onTap: () => Navigator.pushNamed(context, AppRoutes.scanner),
              ),
              const SizedBox(height: 24),
              _SearchField(
                controller: _searchController,
                onChanged: _handleSearchChanged,
                onClear: _clearSearch,
              ),
              const SizedBox(height: 30),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _hasSearchQuery ? '搜索结果' : '历史文档',
                    style: const TextStyle(
                      color: AppColors.ink,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      _reload();
                    },
                    child: const Text('刷新'),
                  ),
                ],
              ),
              if (!_hasSearchQuery) ...[
                Align(
                  alignment: Alignment.centerRight,
                  child: _DocumentSortMenu(
                    value: _sortOrder,
                    onChanged: _changeSortOrder,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              _hasSearchQuery ? _buildSearchResults() : _buildDocumentList(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDocumentList() {
    return FutureBuilder<List<Document>>(
      future: _documentsFuture,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        final documents = snapshot.data!;
        if (documents.isEmpty) {
          return const _EmptyDocuments();
        }

        return Column(
          children: documents
              .map(
                (document) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _DocumentListItem(
                    document: document,
                    onTap: () => _openDocument(document),
                    onToggleFavorite: () => _toggleFavorite(document),
                    onRename: () => _renameDocument(document),
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _buildSearchResults() {
    final searchFuture = _searchFuture;
    if (searchFuture == null) {
      return const _EmptySearchResults();
    }

    return FutureBuilder<List<DocumentSearchHit>>(
      future: searchFuture,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const _SearchError();
        }

        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        final hits = snapshot.data!;
        if (hits.isEmpty) {
          return const _EmptySearchResults();
        }

        return Column(
          children: hits
              .map(
                (hit) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _SearchResultItem(
                    hit: hit,
                    query: _searchQuery.trim(),
                    onTap: () => _openSearchHit(hit),
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }

  void _handleSearchChanged(String value) {
    final trimmedQuery = value.trim();
    final searchFuture =
        trimmedQuery.isEmpty ? null : _searchDocuments(trimmedQuery);

    setState(() {
      _searchQuery = value;
      _searchFuture = searchFuture;
    });
  }

  void _clearSearch() {
    _searchController.clear();
    _handleSearchChanged('');
  }

  Future<List<DocumentSearchHit>> _searchDocuments(String query) async {
    debugPrint('Home search query=$query');
    try {
      final hits = await widget.documentRepository.searchDocuments(query);
      debugPrint('Home search hit count=${hits.length}');
      return hits;
    } catch (error) {
      debugPrint('Home search failed: $error');
      rethrow;
    }
  }

  void _openDocument(Document document) {
    Navigator.pushNamed(
      context,
      AppRoutes.edit,
      arguments: EditPageArgs(
        documentId: document.id,
      ),
    );
  }

  void _openSearchHit(DocumentSearchHit hit) {
    debugPrint('Home search selected documentId=${hit.documentId}');
    debugPrint('Home search selected matchedSource=${hit.matchedSource}');
    debugPrint('Home search selected pageIndex=${hit.pageIndex}');
    Navigator.pushNamed(
      context,
      AppRoutes.edit,
      arguments: EditPageArgs(
        documentId: hit.documentId,
        initialPageIndex: hit.pageIndex,
      ),
    );
  }

  Future<void> _reload() async {
    if (_hasSearchQuery) {
      final searchFuture = _searchDocuments(_searchQuery.trim());
      setState(() {
        _searchFuture = searchFuture;
      });
      try {
        await searchFuture;
      } catch (_) {
        // The search FutureBuilder renders the user-facing error state.
      }
      return;
    }

    setState(() {
      _documentsFuture = widget.documentRepository.listDocuments(
        sortOrder: _sortOrder,
      );
    });
    await _documentsFuture;
  }

  void _changeSortOrder(DocumentSortOrder value) {
    setState(() {
      _sortOrder = value;
      _documentsFuture = widget.documentRepository.listDocuments(
        sortOrder: value,
      );
    });
  }

  Future<void> _toggleFavorite(Document document) async {
    try {
      await widget.documentRepository.setDocumentFavorite(
        document.id,
        !document.isFavorite,
      );
      await _reload();
    } catch (_) {
      if (mounted) {
        _showMessage('收藏状态更新失败，请稍后重试');
      }
    }
  }

  Future<void> _renameDocument(Document document) async {
    final controller = TextEditingController(text: document.title);
    final title = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('重命名文档'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 80,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(hintText: '输入文档名称'),
          onSubmitted: (value) {
            if (value.trim().isNotEmpty) {
              Navigator.pop(context, value.trim());
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final value = controller.text.trim();
              if (value.isNotEmpty) {
                Navigator.pop(context, value);
              }
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title == document.title) {
      return;
    }

    try {
      await widget.documentRepository.renameDocument(document.id, title);
      await _reload();
      if (mounted) {
        _showMessage('文档已重命名');
      }
    } catch (_) {
      if (mounted) {
        _showMessage('重命名失败，请稍后重试');
      }
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }
}

class _DocumentSortMenu extends StatelessWidget {
  const _DocumentSortMenu({required this.value, required this.onChanged});

  final DocumentSortOrder value;
  final ValueChanged<DocumentSortOrder> onChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<DocumentSortOrder>(
      initialValue: value,
      tooltip: '文档排序',
      onSelected: onChanged,
      itemBuilder: (context) => const [
        PopupMenuItem(
          value: DocumentSortOrder.updatedNewest,
          child: Text('最近更新'),
        ),
        PopupMenuItem(
          value: DocumentSortOrder.createdNewest,
          child: Text('最近创建'),
        ),
        PopupMenuItem(
          value: DocumentSortOrder.titleAscending,
          child: Text('名称排序'),
        ),
      ],
      child: Chip(
        avatar: const Icon(Icons.sort, size: 18),
        label: Text(_sortLabel(value)),
      ),
    );
  }

  static String _sortLabel(DocumentSortOrder value) {
    switch (value) {
      case DocumentSortOrder.updatedNewest:
        return '最近更新';
      case DocumentSortOrder.createdNewest:
        return '最近创建';
      case DocumentSortOrder.titleAscending:
        return '名称排序';
    }
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      textInputAction: TextInputAction.search,
      onChanged: onChanged,
      decoration: InputDecoration(
        hintText: '搜索文档标题或 OCR 内容',
        prefixIcon: const Icon(Icons.search),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: '清空搜索',
                onPressed: onClear,
                icon: const Icon(Icons.close),
              ),
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

class _ScanEntryCard extends StatelessWidget {
  const _ScanEntryCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.primary,
        borderRadius: BorderRadius.circular(28),
        boxShadow: const [
          BoxShadow(
            color: Color(0x332563EB),
            offset: Offset(0, 14),
            blurRadius: 28,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.document_scanner, color: Colors.white, size: 46),
          const SizedBox(height: 18),
          const Text(
            '开始一次 Mock 扫描',
            style: TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            '先打通完整流程，不接真实相机和图像处理',
            style: TextStyle(color: AppColors.softBlue),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.dark,
              ),
              child: const Text('拍照扫描'),
            ),
          ),
        ],
      ),
    );
  }
}

class _DocumentListItem extends StatelessWidget {
  const _DocumentListItem({
    required this.document,
    required this.onTap,
    required this.onToggleFavorite,
    required this.onRename,
  });

  final Document document;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final VoidCallback onRename;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              MockDocumentPreview(
                pageLabel: '${document.pageCount}页',
                compact: true,
              ),
              const SizedBox(width: 14),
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
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${document.pageCount}页 · ${_formatTime(document.updatedAt)}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: document.isFavorite ? '取消收藏' : '收藏',
                onPressed: onToggleFavorite,
                icon: Icon(
                  document.isFavorite ? Icons.star : Icons.star_border,
                  color: document.isFavorite
                      ? const Color(0xFFF59E0B)
                      : AppColors.muted,
                ),
              ),
              PopupMenuButton<_DocumentAction>(
                tooltip: '更多操作',
                onSelected: (action) {
                  if (action == _DocumentAction.rename) {
                    onRename();
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: _DocumentAction.rename,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.edit_outlined),
                      title: Text('重命名'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatTime(DateTime value) {
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    final hour = value.hour.toString().padLeft(2, '0');
    final minute = value.minute.toString().padLeft(2, '0');
    return '$month-$day $hour:$minute';
  }
}

enum _DocumentAction { rename }

class _SearchResultItem extends StatelessWidget {
  const _SearchResultItem({
    required this.hit,
    required this.query,
    required this.onTap,
  });

  final DocumentSearchHit hit;
  final String query;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final snippet = hit.matchedSnippet.trim().isEmpty
        ? hit.documentTitle
        : hit.matchedSnippet.trim();

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _HighlightedText(
                      text: hit.documentTitle,
                      query: query,
                      maxLines: 1,
                      baseStyle: const TextStyle(
                        color: AppColors.ink,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                      highlightStyle: const TextStyle(
                        color: AppColors.ink,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        backgroundColor: Color(0xFFFFF3C4),
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: AppColors.muted),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _SearchMeta(
                    icon: _sourceIcon(hit.matchedSource),
                    label: _sourceLabel(hit.matchedSource),
                  ),
                  if (hit.matchedSource == DocumentSearchMatchedSource.ocr &&
                      hit.pageIndex != null)
                    _SearchMeta(
                      icon: Icons.description_outlined,
                      label: '第 ${hit.pageIndex! + 1} 页',
                    ),
                ],
              ),
              const SizedBox(height: 10),
              _HighlightedText(
                text: snippet,
                query: query,
                maxLines: 3,
                baseStyle: const TextStyle(
                  color: AppColors.muted,
                  height: 1.45,
                ),
                highlightStyle: const TextStyle(
                  color: AppColors.ink,
                  height: 1.45,
                  fontWeight: FontWeight.w800,
                  backgroundColor: Color(0xFFFFF3C4),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _sourceIcon(DocumentSearchMatchedSource source) {
    switch (source) {
      case DocumentSearchMatchedSource.title:
        return Icons.title;
      case DocumentSearchMatchedSource.ocr:
        return Icons.text_snippet_outlined;
    }
  }

  static String _sourceLabel(DocumentSearchMatchedSource source) {
    switch (source) {
      case DocumentSearchMatchedSource.title:
        return '标题命中';
      case DocumentSearchMatchedSource.ocr:
        return 'OCR 命中';
    }
  }
}

class _HighlightedText extends StatelessWidget {
  const _HighlightedText({
    required this.text,
    required this.query,
    required this.baseStyle,
    required this.highlightStyle,
    this.maxLines,
  });

  final String text;
  final String query;
  final TextStyle baseStyle;
  final TextStyle highlightStyle;
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    return RichText(
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      text: TextSpan(
        style: baseStyle,
        children: _buildSpans(),
      ),
    );
  }

  List<TextSpan> _buildSpans() {
    final trimmedQuery = query.trim();
    if (trimmedQuery.isEmpty || text.isEmpty) {
      return [TextSpan(text: text)];
    }

    final lowerText = text.toLowerCase();
    final lowerQuery = trimmedQuery.toLowerCase();
    final spans = <TextSpan>[];
    var cursor = 0;

    while (cursor < text.length) {
      final matchIndex = lowerText.indexOf(lowerQuery, cursor);
      if (matchIndex < 0) {
        spans.add(TextSpan(text: text.substring(cursor)));
        break;
      }
      if (matchIndex > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, matchIndex)));
      }
      final end = matchIndex + trimmedQuery.length;
      spans.add(
        TextSpan(
          text: text.substring(matchIndex, end),
          style: highlightStyle,
        ),
      );
      cursor = end;
    }

    return spans;
  }
}

class _SearchMeta extends StatelessWidget {
  const _SearchMeta({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: AppColors.primary),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            color: AppColors.ink,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _EmptySearchResults extends StatelessWidget {
  const _EmptySearchResults();

  @override
  Widget build(BuildContext context) {
    return const _MessagePanel(
      icon: Icons.search_off,
      title: '未找到相关文档',
    );
  }
}

class _SearchError extends StatelessWidget {
  const _SearchError();

  @override
  Widget build(BuildContext context) {
    return const _MessagePanel(
      icon: Icons.error_outline,
      title: '搜索失败，请稍后重试',
    );
  }
}

class _EmptyDocuments extends StatelessWidget {
  const _EmptyDocuments();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: const Column(
        children: [
          Icon(Icons.folder_open, size: 44, color: AppColors.muted),
          SizedBox(height: 12),
          Text(
            '暂无历史文档',
            style: TextStyle(
              color: AppColors.ink,
              fontWeight: FontWeight.w800,
            ),
          ),
          SizedBox(height: 4),
          Text(
            '点击拍照扫描开始创建第一份文档',
            style: TextStyle(color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _MessagePanel extends StatelessWidget {
  const _MessagePanel({
    required this.icon,
    required this.title,
  });

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Icon(icon, size: 44, color: AppColors.muted),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              color: AppColors.ink,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
