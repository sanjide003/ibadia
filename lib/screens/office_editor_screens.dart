import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../providers/quran_providers.dart';
import '../services/media_library_bridge.dart';
import '../services/media_library_models.dart';
import '../services/media_library_service.dart';
import '../services/office_zip_codec.dart';
import '../widgets/media_library_dialogs.dart';
import '../widgets/web_pwa_widgets.dart';

// Shared fallback view for legacy binary Office formats (.doc, .xls, .ppt, .odt, .ods, .odp)
class _LegacyOfficeFallbackView extends StatelessWidget {
  final AppStrings strings;
  final MediaLibraryItem item;
  final Color accent;

  const _LegacyOfficeFallbackView({
    required this.strings,
    required this.item,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 82,
              height: 82,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Icon(
                MediaFormatMeta.icon(item.kind),
                size: 44,
                color: accent,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              item.name,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: cs.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              strings.anyFileLegacyBinaryNote,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
            ),
            if (!kIsWeb) ...[
              const SizedBox(height: 18),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  final ok = await MediaLibraryBridge.instance.openExternalApp(
                    filePath: item.path,
                    contentUri: item.contentUri,
                    mimeType: item.mimeType,
                  );
                  if (!ok && context.mounted) {
                    showTopForegroundNotice(
                      context,
                      message: strings.mediaOpenError,
                      textDirection: strings.textDirection,
                    );
                  }
                },
                icon: const Icon(Icons.open_in_new_rounded, size: 18),
                label: Text(strings.anyFileOpenExternal),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// 1. EXCEL / CSV SPREADSHEET VIEWER & EDITOR
// =============================================================================

class ExcelEditorScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;
  final MediaItemMeta initialMeta;

  const ExcelEditorScreen({
    super.key,
    required this.item,
    this.initialMeta = const MediaItemMeta(),
  });

  @override
  ConsumerState<ExcelEditorScreen> createState() => _ExcelEditorScreenState();
}

class _ExcelEditorScreenState extends ConsumerState<ExcelEditorScreen> {
  late MediaItemMeta _meta;
  OfficeSpreadsheet? _book;
  int _activeSheetIdx = 0;
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  bool _legacyFallback = false;
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _meta = widget.initialMeta;
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final ext = widget.item.effectiveExtension;
    if (MediaFormatMeta.isLegacyBinaryOffice(ext)) {
      if (mounted) {
        setState(() {
          _loading = false;
          _legacyFallback = true;
        });
      }
      return;
    }
    try {
      final bytes = await readMediaItemBytes(widget.item);
      if (bytes == null || bytes.isEmpty) {
        if (mounted) {
          setState(() {
            _loading = false;
            _legacyFallback = true;
          });
        }
        return;
      }
      final book = ext == 'csv'
          ? OfficeZipCodec.parseCsv(bytes)
          : OfficeZipCodec.parseXlsx(bytes);
      if (mounted) {
        setState(() {
          _book = book;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _legacyFallback = true;
        });
      }
    }
  }

  OfficeSheet? get _sheet {
    final b = _book;
    if (b == null || b.sheets.isEmpty) return null;
    return b.sheets[_activeSheetIdx.clamp(0, b.sheets.length - 1)];
  }

  String get _displayTitle =>
      _meta.customTitle?.trim().isNotEmpty == true
          ? _meta.customTitle!.trim()
          : widget.item.name;

  Future<void> _editCell(AppStrings t, int rowIdx, int colIdx) async {
    final s = _sheet;
    if (s == null) return;
    while (s.rows[rowIdx].length <= colIdx) {
      s.rows[rowIdx].add('');
    }
    final nextVal = await showMediaRenameDialog(
      context,
      strings: t,
      title: '${t.anyFileEditCell} (R${rowIdx + 1} C${colIdx + 1})',
      currentName: s.rows[rowIdx][colIdx],
    );
    if (nextVal == null || !mounted) return;
    setState(() {
      s.rows[rowIdx][colIdx] = nextVal;
      _dirty = true;
    });
  }

  void _addRow() {
    final s = _sheet;
    if (s == null) return;
    final colCount = s.rows.isNotEmpty ? s.rows.first.length.clamp(1, 50) : 3;
    setState(() {
      s.rows.add(List<String>.filled(colCount, ''));
      _dirty = true;
    });
  }

  void _deleteLastRow() {
    final s = _sheet;
    if (s == null || s.rows.length <= 1) return;
    setState(() {
      s.rows.removeLast();
      _dirty = true;
    });
  }

  Future<void> _save(AppStrings t) async {
    final b = _book;
    if (b == null || _saving) return;
    final mode = await showSaveOriginalOrDuplicateDialog(context, strings: t);
    if (mode == SaveTargetMode.cancel || !mounted) return;
    setState(() => _saving = true);
    try {
      final bytes = b.isXlsx
          ? OfficeZipCodec.encodeXlsx(b)
          : OfficeZipCodec.encodeCsv(b.sheets.first.rows);
      final res = await saveEditedMediaBytes(
        context,
        strings: t,
        item: widget.item,
        bytes: bytes,
        mode: mode,
      );
      if (res.saved && mounted) {
        setState(() => _dirty = false);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppStrings(ref.watch(languageProvider));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerBg = AppBranding.headerColor(isDark: isDark);
    final accent = MediaFormatMeta.accent(MediaKind.excel);
    final cs = Theme.of(context).colorScheme;
    final sheet = _sheet;

    final int colCount = sheet == null || sheet.rows.isEmpty
        ? 0
        : sheet.rows.fold<int>(1, (m, r) => r.length > m ? r.length : m);

    final q = _searchQuery.trim().toLowerCase();
    final visibleRowIndices = <int>[];
    if (sheet != null) {
      for (int i = 0; i < sheet.rows.length; i++) {
        if (q.isEmpty ||
            i == 0 ||
            sheet.rows[i].any((cell) => cell.toLowerCase().contains(q))) {
          visibleRowIndices.add(i);
        }
      }
    }

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirmDiscardUnsavedChanges(context, strings: t);
        if (leave && context.mounted) Navigator.pop(context);
      },
      child: Directionality(
        textDirection: t.textDirection,
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: headerBg,
            foregroundColor: Colors.white,
            title: Text(
              _displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
            ),
            actions: [
              if (!kIsWeb)
                IconButton(
                  icon: const Icon(Icons.open_in_new_rounded),
                  tooltip: t.anyFileOpenExternal,
                  onPressed: () => MediaLibraryBridge.instance.openExternalApp(
                    filePath: widget.item.path,
                    contentUri: widget.item.contentUri,
                    mimeType: widget.item.mimeType,
                  ),
                ),
              IconButton(
                icon: Icon(
                  _meta.isStarred
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  color: _meta.isStarred ? const Color(0xFFFACC15) : Colors.white,
                ),
                onPressed: () async {
                  final u = await MediaLibraryService.instance
                      .toggleStar(widget.item.stableKey);
                  if (mounted) setState(() => _meta = u);
                },
              ),
              if (!_legacyFallback)
                IconButton(
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_rounded),
                  tooltip: t.anyFileSaveChanges,
                  onPressed: _saving ? null : () => _save(t),
                ),
            ],
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : _legacyFallback || sheet == null
                  ? _LegacyOfficeFallbackView(
                      strings: t,
                      item: widget.item,
                      accent: accent,
                    )
                  : Column(
                      children: [
                        // Search + Add/Delete Row toolbar
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _searchCtrl,
                                  onChanged: (v) =>
                                      setState(() => _searchQuery = v),
                                  decoration: InputDecoration(
                                    hintText: t.anyFileSearchCells,
                                    prefixIcon: const Icon(
                                      Icons.search_rounded,
                                      size: 18,
                                    ),
                                    isDense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              IconButton.filledTonal(
                                tooltip: t.anyFileAddRow,
                                icon: const Icon(Icons.add_rounded, size: 20),
                                onPressed: _addRow,
                              ),
                              IconButton.outlined(
                                tooltip: t.anyFileDeleteRow,
                                icon: const Icon(
                                  Icons.remove_rounded,
                                  size: 20,
                                ),
                                onPressed:
                                    sheet.rows.length > 1 ? _deleteLastRow : null,
                              ),
                            ],
                          ),
                        ),
                        // Multi-sheet tab strip
                        if (_book!.sheets.length > 1)
                          SizedBox(
                            height: 40,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              itemCount: _book!.sheets.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (_, i) {
                                final active = i == _activeSheetIdx;
                                return ChoiceChip(
                                  selected: active,
                                  label: Text(_book!.sheets[i].name),
                                  onSelected: (_) =>
                                      setState(() => _activeSheetIdx = i),
                                );
                              },
                            ),
                          ),
                        const SizedBox(height: 4),
                        // Editable Grid
                        Expanded(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.vertical,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: DataTable(
                                headingRowColor: WidgetStateProperty.all(
                                  accent.withValues(alpha: 0.14),
                                ),
                                border: TableBorder.all(
                                  color: cs.outlineVariant.withValues(alpha: 0.5),
                                ),
                                columnSpacing: 18,
                                horizontalMargin: 12,
                                columns: [
                                  const DataColumn(label: Text('#')),
                                  for (int c = 0; c < colCount; c++)
                                    DataColumn(
                                      label: Text(
                                        String.fromCharCode(65 + (c % 26)) +
                                            (c >= 26 ? '${c ~/ 26}' : ''),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                    ),
                                ],
                                rows: visibleRowIndices.map((rIdx) {
                                  final row = sheet.rows[rIdx];
                                  return DataRow(
                                    cells: [
                                      DataCell(
                                        Text(
                                          '${rIdx + 1}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                      for (int c = 0; c < colCount; c++)
                                        DataCell(
                                          ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              maxWidth: 220,
                                            ),
                                            child: Text(
                                              c < row.length ? row[c] : '',
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontWeight: rIdx == 0
                                                    ? FontWeight.w700
                                                    : FontWeight.w400,
                                              ),
                                            ),
                                          ),
                                          onTap: () => _editCell(t, rIdx, c),
                                        ),
                                    ],
                                  );
                                }).toList(),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
        ),
      ),
    );
  }
}

// =============================================================================
// 2. WORD / TEXT / MARKDOWN / JSON / RTF READER & EDITOR
// =============================================================================

class WordTextEditorScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;
  final MediaItemMeta initialMeta;

  const WordTextEditorScreen({
    super.key,
    required this.item,
    this.initialMeta = const MediaItemMeta(),
  });

  @override
  ConsumerState<WordTextEditorScreen> createState() =>
      _WordTextEditorScreenState();
}

class _WordTextEditorScreenState extends ConsumerState<WordTextEditorScreen> {
  late MediaItemMeta _meta;
  final TextEditingController _ctrl = TextEditingController();
  Uint8List? _originalBytes;
  bool _isDocx = false;
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  bool _legacyFallback = false;
  double _fontSize = 15.5;

  @override
  void initState() {
    super.initState();
    _meta = widget.initialMeta;
    _load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final ext = widget.item.effectiveExtension;
    if (MediaFormatMeta.isLegacyBinaryOffice(ext)) {
      if (mounted) {
        setState(() {
          _loading = false;
          _legacyFallback = true;
        });
      }
      return;
    }
    try {
      final bytes = await readMediaItemBytes(widget.item);
      if (bytes == null) {
        if (mounted) {
          setState(() {
            _loading = false;
            _legacyFallback = true;
          });
        }
        return;
      }
      _originalBytes = bytes;
      _isDocx = ext == 'docx';
      final text = _isDocx
          ? OfficeZipCodec.readDocxText(bytes)
          : utf8.decode(bytes, allowMalformed: true);
      _ctrl.text = text;
      if (mounted) setState(() => _loading = false);
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _legacyFallback = true;
        });
      }
    }
  }

  String get _displayTitle =>
      _meta.customTitle?.trim().isNotEmpty == true
          ? _meta.customTitle!.trim()
          : widget.item.name;

  int get _wordCount {
    final trimmed = _ctrl.text.trim();
    if (trimmed.isEmpty) return 0;
    return trimmed.split(RegExp(r'\s+')).length;
  }

  Future<void> _save(AppStrings t) async {
    if (_saving) return;
    final mode = await showSaveOriginalOrDuplicateDialog(context, strings: t);
    if (mode == SaveTargetMode.cancel || !mounted) return;
    setState(() => _saving = true);
    try {
      Uint8List bytes;
      if (_isDocx && _originalBytes != null) {
        bytes = OfficeZipCodec.writeDocxText(_originalBytes!, _ctrl.text);
      } else {
        bytes = Uint8List.fromList(utf8.encode(_ctrl.text));
      }
      final res = await saveEditedMediaBytes(
        context,
        strings: t,
        item: widget.item,
        bytes: bytes,
        mode: mode,
      );
      if (res.saved && mounted) {
        setState(() => _dirty = false);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppStrings(ref.watch(languageProvider));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerBg = AppBranding.headerColor(isDark: isDark);
    final accent = MediaFormatMeta.accent(MediaKind.word);
    final cs = Theme.of(context).colorScheme;

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirmDiscardUnsavedChanges(context, strings: t);
        if (leave && context.mounted) Navigator.pop(context);
      },
      child: Directionality(
        textDirection: t.textDirection,
        child: Scaffold(
          appBar: AppBar(
            backgroundColor: headerBg,
            foregroundColor: Colors.white,
            title: Text(
              _displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
            ),
            actions: [
              if (!_legacyFallback) ...[
                IconButton(
                  icon: const Icon(Icons.text_decrease_rounded, size: 20),
                  onPressed: () =>
                      setState(() => _fontSize = (_fontSize - 1.5).clamp(11, 30)),
                ),
                IconButton(
                  icon: const Icon(Icons.text_increase_rounded, size: 20),
                  onPressed: () =>
                      setState(() => _fontSize = (_fontSize + 1.5).clamp(11, 30)),
                ),
              ],
              if (!kIsWeb)
                IconButton(
                  icon: const Icon(Icons.open_in_new_rounded),
                  tooltip: t.anyFileOpenExternal,
                  onPressed: () => MediaLibraryBridge.instance.openExternalApp(
                    filePath: widget.item.path,
                    contentUri: widget.item.contentUri,
                    mimeType: widget.item.mimeType,
                  ),
                ),
              if (!_legacyFallback)
                IconButton(
                  icon: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_rounded),
                  tooltip: t.anyFileSaveChanges,
                  onPressed: _saving ? null : () => _save(t),
                ),
            ],
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : _legacyFallback
                  ? _LegacyOfficeFallbackView(
                      strings: t,
                      item: widget.item,
                      accent: accent,
                    )
                  : Column(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                            child: TextField(
                              controller: _ctrl,
                              maxLines: null,
                              expands: true,
                              textAlignVertical: TextAlignVertical.top,
                              style: TextStyle(
                                fontSize: _fontSize,
                                height: 1.55,
                                color: cs.onSurface,
                              ),
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                hintText: t.anyFileNoTextExtracted,
                              ),
                              onChanged: (_) {
                                if (!_dirty) {
                                  setState(() => _dirty = true);
                                } else {
                                  setState(() {});
                                }
                              },
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHighest
                                .withValues(alpha: 0.4),
                            border: Border(
                              top: BorderSide(
                                color: cs.outlineVariant.withValues(alpha: 0.4),
                              ),
                            ),
                          ),
                          child: SafeArea(
                            top: false,
                            child: Row(
                              children: [
                                Text(
                                  '$_wordCount ${t.anyFileWordsCount}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  widget.item.effectiveExtension.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w800,
                                    color: accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
        ),
      ),
    );
  }
}

// =============================================================================
// 3. POWERPOINT (.PPTX) SLIDE VIEWER, PRESENTER & EDITOR
// =============================================================================

class PptViewerEditorScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;
  final MediaItemMeta initialMeta;

  const PptViewerEditorScreen({
    super.key,
    required this.item,
    this.initialMeta = const MediaItemMeta(),
  });

  @override
  ConsumerState<PptViewerEditorScreen> createState() =>
      _PptViewerEditorScreenState();
}

class _PptViewerEditorScreenState extends ConsumerState<PptViewerEditorScreen> {
  late MediaItemMeta _meta;
  Uint8List? _originalBytes;
  List<OfficeSlide> _slides = [];
  int _currentSlide = 0;
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  bool _legacyFallback = false;
  bool _presenting = false;
  final PageController _pageCtrl = PageController();

  @override
  void initState() {
    super.initState();
    _meta = widget.initialMeta;
    _load();
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final ext = widget.item.effectiveExtension;
    if (MediaFormatMeta.isLegacyBinaryOffice(ext)) {
      if (mounted) {
        setState(() {
          _loading = false;
          _legacyFallback = true;
        });
      }
      return;
    }
    try {
      final bytes = await readMediaItemBytes(widget.item);
      if (bytes == null || bytes.isEmpty) {
        if (mounted) {
          setState(() {
            _loading = false;
            _legacyFallback = true;
          });
        }
        return;
      }
      _originalBytes = bytes;
      final slides = OfficeZipCodec.readPptxSlides(bytes);
      if (mounted) {
        setState(() {
          _slides = slides;
          _loading = false;
          _legacyFallback = slides.isEmpty;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _legacyFallback = true;
        });
      }
    }
  }

  String get _displayTitle =>
      _meta.customTitle?.trim().isNotEmpty == true
          ? _meta.customTitle!.trim()
          : widget.item.name;

  Future<void> _editSlide(AppStrings t, int index) async {
    final slide = _slides[index];
    final titleCtrl = TextEditingController(text: slide.title);
    final bodyCtrl = TextEditingController(text: slide.body);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: t.textDirection,
        child: AlertDialog(
          title: Text('${t.anyFileSlideLabel} ${slide.number}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: InputDecoration(
                    labelText: 'Title',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: bodyCtrl,
                  maxLines: 6,
                  decoration: InputDecoration(
                    labelText: 'Content',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t.anyFileCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t.whiteboardDoneLabel),
            ),
          ],
        ),
      ),
    );
    final newTitle = titleCtrl.text;
    final newBody = bodyCtrl.text;
    titleCtrl.dispose();
    bodyCtrl.dispose();
    if (saved == true && mounted) {
      setState(() {
        _slides[index] = slide.copyWith(title: newTitle, body: newBody);
        _dirty = true;
      });
    }
  }

  Future<void> _save(AppStrings t) async {
    if (_originalBytes == null || _saving) return;
    final mode = await showSaveOriginalOrDuplicateDialog(context, strings: t);
    if (mode == SaveTargetMode.cancel || !mounted) return;
    setState(() => _saving = true);
    try {
      final bytes = OfficeZipCodec.writePptxSlides(_originalBytes!, _slides);
      final res = await saveEditedMediaBytes(
        context,
        strings: t,
        item: widget.item,
        bytes: bytes,
        mode: mode,
      );
      if (res.saved && mounted) {
        setState(() => _dirty = false);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppStrings(ref.watch(languageProvider));
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerBg = AppBranding.headerColor(isDark: isDark);
    final accent = MediaFormatMeta.accent(MediaKind.ppt);
    final cs = Theme.of(context).colorScheme;

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirmDiscardUnsavedChanges(context, strings: t);
        if (leave && context.mounted) Navigator.pop(context);
      },
      child: Directionality(
        textDirection: t.textDirection,
        child: Scaffold(
          backgroundColor: _presenting ? const Color(0xFF0B1110) : null,
          appBar: _presenting
              ? null
              : AppBar(
                  backgroundColor: headerBg,
                  foregroundColor: Colors.white,
                  title: Text(
                    _displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  actions: [
                    if (!_legacyFallback)
                      IconButton(
                        icon: const Icon(Icons.play_arrow_rounded),
                        tooltip: t.anyFilePresentMode,
                        onPressed: () => setState(() => _presenting = true),
                      ),
                    if (!kIsWeb)
                      IconButton(
                        icon: const Icon(Icons.open_in_new_rounded),
                        tooltip: t.anyFileOpenExternal,
                        onPressed: () =>
                            MediaLibraryBridge.instance.openExternalApp(
                          filePath: widget.item.path,
                          contentUri: widget.item.contentUri,
                          mimeType: widget.item.mimeType,
                        ),
                      ),
                    if (!_legacyFallback)
                      IconButton(
                        icon: _saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.save_rounded),
                        tooltip: t.anyFileSaveChanges,
                        onPressed: _saving ? null : () => _save(t),
                      ),
                  ],
                ),
          body: _loading
              ? const Center(child: CircularProgressIndicator())
              : _legacyFallback
                  ? _LegacyOfficeFallbackView(
                      strings: t,
                      item: widget.item,
                      accent: accent,
                    )
                  : Stack(
                      children: [
                        Column(
                          children: [
                            Expanded(
                              child: PageView.builder(
                                controller: _pageCtrl,
                                itemCount: _slides.length,
                                onPageChanged: (i) =>
                                    setState(() => _currentSlide = i),
                                itemBuilder: (_, i) {
                                  final slide = _slides[i];
                                  return Center(
                                    child: Padding(
                                      padding: EdgeInsets.all(
                                        _presenting ? 24 : 18,
                                      ),
                                      child: AspectRatio(
                                        aspectRatio: 16 / 9,
                                        child: Material(
                                          elevation: 8,
                                          borderRadius:
                                              BorderRadius.circular(18),
                                          color: _presenting
                                              ? const Color(0xFF15201D)
                                              : cs.surface,
                                          child: InkWell(
                                            borderRadius:
                                                BorderRadius.circular(18),
                                            onTap: _presenting
                                                ? null
                                                : () => _editSlide(t, i),
                                            child: Container(
                                              padding: const EdgeInsets.all(24),
                                              decoration: BoxDecoration(
                                                borderRadius:
                                                    BorderRadius.circular(18),
                                                border: Border.all(
                                                  color: accent.withValues(
                                                    alpha: 0.45,
                                                  ),
                                                  width: 1.5,
                                                ),
                                              ),
                                              child: SingleChildScrollView(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Row(
                                                      children: [
                                                        Text(
                                                          '${t.anyFileSlideLabel} ${slide.number}',
                                                          style: TextStyle(
                                                            fontSize: 11.5,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                            color: accent,
                                                          ),
                                                        ),
                                                        const Spacer(),
                                                        if (!_presenting)
                                                          Icon(
                                                            Icons.edit_rounded,
                                                            size: 16,
                                                            color: cs
                                                                .onSurfaceVariant,
                                                          ),
                                                      ],
                                                    ),
                                                    const SizedBox(height: 10),
                                                    Text(
                                                      slide.title,
                                                      style: TextStyle(
                                                        fontSize:
                                                            _presenting ? 26 : 20,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: _presenting
                                                            ? Colors.white
                                                            : cs.onSurface,
                                                      ),
                                                    ),
                                                    if (slide.body.isNotEmpty) ...[
                                                      const SizedBox(height: 12),
                                                      Text(
                                                        slide.body,
                                                        style: TextStyle(
                                                          fontSize: _presenting
                                                              ? 18
                                                              : 14.5,
                                                          height: 1.5,
                                                          color: _presenting
                                                              ? Colors.white70
                                                              : cs.onSurfaceVariant,
                                                        ),
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                            SafeArea(
                              top: false,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(
                                  '${_currentSlide + 1} / ${_slides.length}',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: _presenting
                                        ? Colors.white70
                                        : cs.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_presenting)
                          Positioned(
                            top: 14,
                            right: 14,
                            child: SafeArea(
                              child: IconButton.filled(
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () =>
                                    setState(() => _presenting = false),
                              ),
                            ),
                          ),
                      ],
                    ),
        ),
      ),
    );
  }
}
