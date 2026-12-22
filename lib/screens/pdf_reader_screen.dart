import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../providers/quran_providers.dart';
import '../services/media_library_bridge.dart';
import '../services/media_library_models.dart';
import '../services/media_library_service.dart';
import '../widgets/media_library_dialogs.dart';
import '../widgets/web_pwa_widgets.dart';

/// Built-in PDF Reader with smooth pinch-to-zoom, page jump scrubber/dialog,
/// Star, Folders, Rename, Share, and per-page Pen / Highlighter / Eraser
/// annotation persisted in normalized page coordinates via Hive.
class PdfReaderScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;

  const PdfReaderScreen({super.key, required this.item});

  @override
  ConsumerState<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

enum _PdfReadingTheme { light, sepia, night }

class _PdfReaderScreenState extends ConsumerState<PdfReaderScreen> {
  static const List<Color> _penPalette = [
    Color(0xFFEF4444), // Crimson
    Color(0xFF047857), // Ibadia Emerald
    Color(0xFF2563EB), // Royal Blue
    Color(0xFFF59E0B), // Amber
    Color(0xFF111827), // Deep Ink
  ];
  static const List<Color> _highlighterPalette = [
    Color(0xFFFACC15), // Yellow
    Color(0xFF34D399), // Mint
    Color(0xFFFB7185), // Coral
    Color(0xFF38BDF8), // Sky
  ];

  // Warm sepia & inverted night ColorFilter matrices for comfortable reading
  static const List<double> _sepiaMatrix = [
    0.393, 0.769, 0.189, 0, 0,
    0.349, 0.686, 0.168, 0, 0,
    0.272, 0.534, 0.131, 0, 0,
    0, 0, 0, 1, 0,
  ];
  static const List<double> _nightMatrix = [
    -0.88, 0, 0, 0, 232,
    0, -0.88, 0, 0, 235,
    0, 0, -0.88, 0, 232,
    0, 0, 0, 1, 0,
  ];

  final TransformationController _transformCtrl = TransformationController();
  PdfDocHandle? _doc;
  bool _loading = true;
  String? _errorMessage;

  int _currentPage = 0;
  int _pageCount = 0;
  PdfPageSize _pageSize = const PdfPageSize(width: 595, height: 842);
  final Map<int, Uint8List> _pageCache = {};
  final Map<int, PdfPageSize> _sizeCache = {};
  bool _renderingPage = false;

  MediaItemMeta _meta = const MediaItemMeta();

  // Studio reader state: theme, rotation, bookmarks
  _PdfReadingTheme _readingTheme = _PdfReadingTheme.light;
  int _quarterTurns = 0;
  final Set<int> _bookmarkedPages = {};

  // Annotation state (normalized coordinates 0..1 per page)
  bool _annotateMode = false;
  bool _eraserMode = false;
  PdfInkTool _inkTool = PdfInkTool.pen;
  Color _penColor = const Color(0xFFEF4444);
  Color _highlighterColor = const Color(0xFFFACC15);
  double _penWidthNorm = 0.006;
  double _highlighterWidthNorm = 0.032;
  final Map<int, List<PdfPageStroke>> _allStrokes = {};
  final Map<int, List<PdfPageStroke>> _redoStacks = {};
  PdfPageStroke? _activeStroke;
  int _renderToken = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_initDocument());
  }

  @override
  void dispose() {
    _transformCtrl.dispose();
    final handle = _doc;
    _doc = null;
    if (handle != null) {
      unawaited(MediaLibraryBridge.instance.closePdfDocument(handle.docId));
    }
    super.dispose();
  }

  Future<void> _initDocument() async {
    try {
      final meta =
          await MediaLibraryService.instance.getMeta(widget.item.stableKey);
      final savedStrokes = await MediaLibraryService.instance
          .loadDocumentStrokes(widget.item.stableKey);
      final handle = await MediaLibraryBridge.instance.openPdfDocument(
        filePath: widget.item.path.isNotEmpty ? widget.item.path : null,
        contentUri:
            widget.item.contentUri.isNotEmpty ? widget.item.contentUri : null,
        webBytes: widget.item.webBytes != null
            ? Uint8List.fromList(widget.item.webBytes!)
            : null,
      );
      if (!mounted) {
        unawaited(MediaLibraryBridge.instance.closePdfDocument(handle.docId));
        return;
      }
      final startPage = handle.pageCount > 0
          ? meta.lastPdfPage.clamp(0, handle.pageCount - 1)
          : 0;
      setState(() {
        _meta = meta;
        _allStrokes.addAll(savedStrokes);
        _doc = handle;
        _pageCount = handle.pageCount;
        _currentPage = startPage;
        _pageSize = PdfPageSize(
          width: handle.firstPageWidth,
          height: handle.firstPageHeight,
        );
        _loading = false;
      });
      if (handle.pageCount > 0) {
        unawaited(_loadPage(startPage));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _loadPage(int pageIndex) async {
    final doc = _doc;
    if (doc == null || pageIndex < 0 || pageIndex >= _pageCount) return;
    final token = ++_renderToken;
    if (_sizeCache.containsKey(pageIndex)) {
      _pageSize = _sizeCache[pageIndex]!;
    } else {
      final sz =
          await MediaLibraryBridge.instance.getPdfPageSize(doc.docId, pageIndex);
      _sizeCache[pageIndex] = sz;
      if (mounted && token == _renderToken) {
        setState(() => _pageSize = sz);
      }
    }

    if (_pageCache.containsKey(pageIndex)) {
      if (mounted && token == _renderToken) {
        setState(() => _renderingPage = false);
      }
      _prefetchNeighbor(pageIndex + 1);
      return;
    }

    if (mounted) setState(() => _renderingPage = true);
    final bytes = await MediaLibraryBridge.instance.renderPdfPagePng(
      doc.docId,
      pageIndex,
      widthPx: 1280,
    );
    if (bytes != null) {
      _cachePageBytes(pageIndex, bytes);
    }
    if (!mounted || token != _renderToken) return;
    setState(() => _renderingPage = false);
    _prefetchNeighbor(pageIndex + 1);
  }

  void _cachePageBytes(int pageIndex, Uint8List bytes) {
    _pageCache[pageIndex] = bytes;
    if (_pageCache.length > 12) {
      int farthestKey = _pageCache.keys.first;
      int maxDist = -1;
      for (final k in _pageCache.keys) {
        final d = (k - _currentPage).abs();
        if (d > maxDist) {
          maxDist = d;
          farthestKey = k;
        }
      }
      _pageCache.remove(farthestKey);
    }
  }

  void _prefetchNeighbor(int pageIndex) {
    final doc = _doc;
    if (doc == null ||
        pageIndex < 0 ||
        pageIndex >= _pageCount ||
        _pageCache.containsKey(pageIndex)) {
      return;
    }
    unawaited(
      MediaLibraryBridge.instance
          .renderPdfPagePng(doc.docId, pageIndex, widthPx: 1280)
          .then((b) {
        if (b != null && mounted && _doc?.docId == doc.docId) {
          _cachePageBytes(pageIndex, b);
        }
      }),
    );
  }

  void _goToPage(int index) {
    if (_pageCount <= 0) return;
    final safe = index.clamp(0, _pageCount - 1);
    if (safe == _currentPage && _pageCache.containsKey(safe)) return;
    _transformCtrl.value = Matrix4.identity();
    setState(() {
      _currentPage = safe;
      _activeStroke = null;
    });
    unawaited(
      MediaLibraryService.instance.saveLastPdfPage(widget.item.stableKey, safe),
    );
    unawaited(_loadPage(safe));
  }

  Future<void> _saveFlattenedPdf(AppStrings t) async {
    if (kIsWeb) {
      if (widget.item.webBytes != null && widget.item.webBytes!.isNotEmpty) {
        final mode =
            await showSaveOriginalOrDuplicateDialog(context, strings: t);
        if (mode == SaveTargetMode.cancel || !mounted) return;
        await saveEditedMediaBytes(
          context,
          strings: t,
          item: widget.item,
          bytes: Uint8List.fromList(widget.item.webBytes!),
          mode: mode,
        );
      }
      return;
    }

    final mode = await showSaveOriginalOrDuplicateDialog(context, strings: t);
    if (mode == SaveTargetMode.cancel || !mounted) return;

    final payload = <String, dynamic>{};
    _allStrokes.forEach((pageIdx, list) {
      if (list.isNotEmpty) {
        payload[pageIdx.toString()] = list.map((s) => s.toNativeJson()).toList();
      }
    });

    final stem = widget.item.name.contains('.')
        ? widget.item.name.substring(0, widget.item.name.lastIndexOf('.'))
        : widget.item.name;
    final outName = mode == SaveTargetMode.overwriteOriginal
        ? widget.item.name
        : '${stem}_annotated.pdf';

    final res = await MediaLibraryBridge.instance.saveFlattenedPdf(
      filePath: widget.item.path,
      contentUri: widget.item.contentUri,
      strokesByPageJson: jsonEncode(payload),
      outputMode:
          mode == SaveTargetMode.overwriteOriginal ? 'overwrite' : 'duplicate',
      fileName: outName,
    );
    if (!mounted) return;
    final msg = !res.saved
        ? t.anyFileSaveFailed
        : res.overwritten
            ? t.anyFileOverwrittenNotice
            : res.fallbackDuplicate
                ? t.anyFileReadOnlyFallback
                : t.anyFileSavedToIbadia;
    showTopForegroundNotice(
      context,
      message: msg,
      textDirection: t.textDirection,
      icon: res.saved ? Icons.download_done_rounded : Icons.error_outline_rounded,
    );
  }

  Future<void> _showPageJumpDialog(AppStrings t) async {
    if (_pageCount <= 0) return;
    int draft = _currentPage;
    final ctrl = TextEditingController(text: '${_currentPage + 1}');
    final target = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Directionality(
          textDirection: t.textDirection,
          child: AlertDialog(
            title: Text(t.mediaJumpToPage),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: ctrl,
                  keyboardType: TextInputType.number,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: '${t.mediaPageLabel} (1–$_pageCount)',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onChanged: (v) {
                    final parsed = int.tryParse(v.trim());
                    if (parsed != null && parsed >= 1 && parsed <= _pageCount) {
                      setLocal(() => draft = parsed - 1);
                    }
                  },
                  onSubmitted: (_) {
                    final parsed = int.tryParse(ctrl.text.trim());
                    Navigator.pop(
                      ctx,
                      parsed != null
                          ? (parsed - 1).clamp(0, _pageCount - 1)
                          : draft,
                    );
                  },
                ),
                if (_pageCount > 1) ...[
                  const SizedBox(height: 12),
                  Slider(
                    value: draft.toDouble(),
                    min: 0,
                    max: (_pageCount - 1).toDouble(),
                    divisions: _pageCount > 1 ? _pageCount - 1 : null,
                    label: '${draft + 1}',
                    onChanged: (v) {
                      setLocal(() {
                        draft = v.round();
                        ctrl.text = '${draft + 1}';
                      });
                    },
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(t.closeLabel),
              ),
              FilledButton(
                onPressed: () {
                  final parsed = int.tryParse(ctrl.text.trim());
                  Navigator.pop(
                    ctx,
                    parsed != null
                        ? (parsed - 1).clamp(0, _pageCount - 1)
                        : draft,
                  );
                },
                child: Text(t.mediaJumpToPage),
              ),
            ],
          ),
        ),
      ),
    );
    ctrl.dispose();
    if (target != null && mounted) {
      _goToPage(target);
    }
  }

  List<PdfPageStroke> get _currentPageStrokes =>
      _allStrokes[_currentPage] ?? const [];

  void _persistCurrentPageStrokes() {
    unawaited(
      MediaLibraryService.instance.savePageStrokes(
        widget.item.stableKey,
        _currentPage,
        List<PdfPageStroke>.from(_currentPageStrokes),
      ),
    );
  }

  void _onDrawStart(Offset localPos, Size pageBox) {
    final norm = Offset(
      (localPos.dx / math.max(1.0, pageBox.width)).clamp(0.0, 1.0),
      (localPos.dy / math.max(1.0, pageBox.height)).clamp(0.0, 1.0),
    );
    if (_eraserMode) {
      _eraseAtNormalized(norm);
      return;
    }
    setState(() {
      _activeStroke = PdfPageStroke(
        tool: _inkTool,
        colorValue: (_inkTool == PdfInkTool.highlighter
                ? _highlighterColor
                : _penColor)
            .toARGB32(),
        widthNorm: _inkTool == PdfInkTool.highlighter
            ? _highlighterWidthNorm
            : _penWidthNorm,
        points: [
          [norm.dx, norm.dy],
        ],
      );
    });
  }

  void _onDrawUpdate(Offset localPos, Size pageBox) {
    final norm = Offset(
      (localPos.dx / math.max(1.0, pageBox.width)).clamp(0.0, 1.0),
      (localPos.dy / math.max(1.0, pageBox.height)).clamp(0.0, 1.0),
    );
    if (_eraserMode) {
      _eraseAtNormalized(norm);
      return;
    }
    final active = _activeStroke;
    if (active == null) return;
    final last = active.points.last;
    final dx = last[0] - norm.dx;
    final dy = last[1] - norm.dy;
    if (dx * dx + dy * dy < 0.00001) return;
    setState(() {
      _activeStroke = PdfPageStroke(
        tool: active.tool,
        colorValue: active.colorValue,
        widthNorm: active.widthNorm,
        points: [
          ...active.points,
          [norm.dx, norm.dy],
        ],
      );
    });
  }

  void _onDrawEnd() {
    final active = _activeStroke;
    if (active == null) return;
    final pts = active.points.length == 1
        ? [
            active.points.first,
            [
              (active.points.first[0] + 0.001).clamp(0.0, 1.0),
              (active.points.first[1] + 0.001).clamp(0.0, 1.0),
            ],
          ]
        : active.points;
    final finalized = PdfPageStroke(
      tool: active.tool,
      colorValue: active.colorValue,
      widthNorm: active.widthNorm,
      points: pts,
    );
    setState(() {
      _allStrokes[_currentPage] = [..._currentPageStrokes, finalized];
      _redoStacks.remove(_currentPage);
      _activeStroke = null;
    });
    _persistCurrentPageStrokes();
  }

  void _eraseAtNormalized(Offset norm) {
    final current = _currentPageStrokes;
    if (current.isEmpty) return;
    const double thresholdSq = 0.045 * 0.045;
    final kept = <PdfPageStroke>[];
    bool removed = false;
    for (final s in current) {
      bool hit = false;
      for (final p in s.points) {
        final dx = p[0] - norm.dx;
        final dy = p[1] - norm.dy;
        if (dx * dx + dy * dy <= thresholdSq) {
          hit = true;
          break;
        }
      }
      if (hit) {
        removed = true;
      } else {
        kept.add(s);
      }
    }
    if (removed) {
      setState(() {
        _allStrokes[_currentPage] = kept;
        _redoStacks.remove(_currentPage);
      });
      _persistCurrentPageStrokes();
    }
  }

  List<PdfPageStroke> get _currentRedoStack =>
      _redoStacks[_currentPage] ?? const [];

  void _undoStroke() {
    final current = _currentPageStrokes;
    if (current.isEmpty) return;
    final popped = current.last;
    setState(() {
      _allStrokes[_currentPage] = current.sublist(0, current.length - 1);
      _redoStacks[_currentPage] = [..._currentRedoStack, popped];
    });
    _persistCurrentPageStrokes();
  }

  void _redoStroke() {
    final stack = _currentRedoStack;
    if (stack.isEmpty) return;
    final restored = stack.last;
    setState(() {
      _redoStacks[_currentPage] = stack.sublist(0, stack.length - 1);
      _allStrokes[_currentPage] = [..._currentPageStrokes, restored];
    });
    _persistCurrentPageStrokes();
  }

  void _clearPageInk() {
    if (_currentPageStrokes.isEmpty) return;
    setState(() {
      _allStrokes[_currentPage] = const [];
      _redoStacks.remove(_currentPage);
    });
    _persistCurrentPageStrokes();
  }

  void _cycleReadingTheme() {
    setState(() {
      switch (_readingTheme) {
        case _PdfReadingTheme.light:
          _readingTheme = _PdfReadingTheme.sepia;
        case _PdfReadingTheme.sepia:
          _readingTheme = _PdfReadingTheme.night;
        case _PdfReadingTheme.night:
          _readingTheme = _PdfReadingTheme.light;
      }
    });
  }

  void _rotateView() {
    _transformCtrl.value = Matrix4.identity();
    setState(() {
      _quarterTurns = (_quarterTurns + 1) % 4;
    });
  }

  void _togglePageBookmark() {
    setState(() {
      if (_bookmarkedPages.contains(_currentPage)) {
        _bookmarkedPages.remove(_currentPage);
      } else {
        _bookmarkedPages.add(_currentPage);
      }
    });
  }

  Future<void> _showThumbnailsSheet(AppStrings t) async {
    if (_pageCount <= 0) return;
    bool onlyBookmarked = false;
    final target = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final sheetBg = isDark ? const Color(0xFF121A16) : const Color(0xFFF8FAF9);
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            final indices = onlyBookmarked
                ? (_bookmarkedPages.toList()..sort())
                : List<int>.generate(_pageCount, (i) => i);
            return Directionality(
              textDirection: t.textDirection,
              child: Container(
                height: MediaQuery.of(ctx).size.height * 0.72,
                decoration: BoxDecoration(
                  color: sheetBg,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(22)),
                ),
                child: Column(
                  children: [
                    const SizedBox(height: 8),
                    Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                      child: Row(
                        children: [
                          Text(
                            '${t.proThumbnails} ($_pageCount)',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Spacer(),
                          FilterChip(
                            selected: onlyBookmarked,
                            avatar: Icon(
                              Icons.bookmark_rounded,
                              size: 16,
                              color: onlyBookmarked
                                  ? const Color(0xFFF59E0B)
                                  : null,
                            ),
                            label: Text(
                              '${t.proBookmarks} (${_bookmarkedPages.length})',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            onSelected: (v) =>
                                setLocal(() => onlyBookmarked = v),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: indices.isEmpty
                          ? Center(
                              child: Text(
                                t.noMatchingItems,
                                style: const TextStyle(color: Colors.grey),
                              ),
                            )
                          : GridView.builder(
                              padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                                childAspectRatio: 0.74,
                              ),
                              itemCount: indices.length,
                              itemBuilder: (_, idx) {
                                final pageIdx = indices[idx];
                                final isCurrent = pageIdx == _currentPage;
                                final isBm = _bookmarkedPages.contains(pageIdx);
                                final hasInk =
                                    (_allStrokes[pageIdx] ?? const []).isNotEmpty;
                                final thumb = _pageCache[pageIdx];
                                return InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => Navigator.pop(ctx, pageIdx),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? const Color(0xFF1D2823)
                                          : Colors.white,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: isCurrent
                                            ? const Color(0xFF047857)
                                            : Colors.grey
                                                .withValues(alpha: 0.28),
                                        width: isCurrent ? 2.4 : 1,
                                      ),
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: Stack(
                                      fit: StackFit.expand,
                                      children: [
                                        if (thumb != null)
                                          Image.memory(
                                            thumb,
                                            fit: BoxFit.cover,
                                            gaplessPlayback: true,
                                          )
                                        else
                                          Center(
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.picture_as_pdf_rounded,
                                                  size: 26,
                                                  color: isCurrent
                                                      ? const Color(0xFF047857)
                                                      : Colors.grey
                                                          .withValues(alpha: 0.6),
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  '${pageIdx + 1}',
                                                  style: const TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        Positioned(
                                          bottom: 4,
                                          left: 4,
                                          right: 4,
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.spaceBetween,
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: isCurrent
                                                      ? const Color(0xFF047857)
                                                      : Colors.black
                                                          .withValues(alpha: 0.62),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  '${pageIdx + 1}',
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                              if (hasInk)
                                                Container(
                                                  width: 8,
                                                  height: 8,
                                                  decoration: const BoxDecoration(
                                                    color: Color(0xFFEF4444),
                                                    shape: BoxShape.circle,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                        if (isBm)
                                          const Positioned(
                                            top: 3,
                                            right: 3,
                                            child: Icon(
                                              Icons.bookmark_rounded,
                                              size: 18,
                                              color: Color(0xFFF59E0B),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
    if (target != null && mounted) {
      _goToPage(target);
    }
  }

  void _cycleStrokeWidth() {
    setState(() {
      if (_inkTool == PdfInkTool.highlighter) {
        _highlighterWidthNorm = _highlighterWidthNorm < 0.025
            ? 0.032
            : (_highlighterWidthNorm < 0.042 ? 0.048 : 0.020);
      } else {
        _penWidthNorm = _penWidthNorm < 0.005
            ? 0.006
            : (_penWidthNorm < 0.009 ? 0.011 : 0.0035);
      }
    });
  }

  String get _displayTitle {
    final custom = _meta.customTitle;
    return (custom != null && custom.trim().isNotEmpty)
        ? custom.trim()
        : widget.item.name;
  }

  Future<void> _toggleStar() async {
    final next = await MediaLibraryService.instance.toggleStar(widget.item.stableKey);
    if (!mounted) return;
    setState(() => _meta = next);
  }

  Future<void> _rename(AppStrings t) async {
    final name = await showMediaRenameDialog(
      context,
      strings: t,
      title: t.mediaRenameFile,
      currentName: _displayTitle,
    );
    if (name == null) return;
    final next = await MediaLibraryService.instance.setCustomTitle(
      widget.item.stableKey,
      name,
    );
    if (!mounted) return;
    setState(() => _meta = next);
  }

  Future<void> _assignFolders(AppStrings t) async {
    final updated = await showAssignMediaFoldersDialog(
      context,
      strings: t,
      itemKey: widget.item.stableKey,
      initialFolderIds: _meta.folderIds,
    );
    if (updated == null || !mounted) return;
    setState(() => _meta = _meta.copyWith(folderIds: updated));
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerBg = AppBranding.headerColor(isDark: isDark);
    final pageBytes = _pageCache[_currentPage];

    final themeBg = switch (_readingTheme) {
      _PdfReadingTheme.light =>
        isDark ? const Color(0xFF0E1311) : const Color(0xFFE7ECEA),
      _PdfReadingTheme.sepia => const Color(0xFFE6D6BA),
      _PdfReadingTheme.night => const Color(0xFF0B0E0D),
    };
    final themeLabel = switch (_readingTheme) {
      _PdfReadingTheme.light => t.proThemeLight,
      _PdfReadingTheme.sepia => t.proThemeSepia,
      _PdfReadingTheme.night => t.proThemeNight,
    };
    final themeIcon = switch (_readingTheme) {
      _PdfReadingTheme.light => Icons.light_mode_rounded,
      _PdfReadingTheme.sepia => Icons.auto_stories_rounded,
      _PdfReadingTheme.night => Icons.dark_mode_rounded,
    };
    final isPageBookmarked = _bookmarkedPages.contains(_currentPage);

    return Directionality(
      textDirection: t.textDirection,
      child: Scaffold(
        backgroundColor: themeBg,
        appBar: AppBar(
          backgroundColor: headerBg,
          foregroundColor: Colors.white,
          elevation: 0,
          titleSpacing: 4,
          title: GestureDetector(
            onTap: () => unawaited(_rename(t)),
            child: Text(
              _displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
            ),
          ),
          actions: [
            IconButton(
              tooltip: themeLabel,
              icon: Icon(themeIcon, color: Colors.white),
              onPressed: _cycleReadingTheme,
            ),
            IconButton(
              tooltip: t.proBookmark,
              icon: Icon(
                isPageBookmarked
                    ? Icons.bookmark_rounded
                    : Icons.bookmark_border_rounded,
                color: isPageBookmarked ? const Color(0xFFFACC15) : Colors.white,
              ),
              onPressed: _pageCount > 0 ? _togglePageBookmark : null,
            ),
            IconButton(
              tooltip: t.mediaAnnotateLabel,
              icon: Icon(
                _annotateMode ? Icons.draw_rounded : Icons.edit_outlined,
                color: _annotateMode ? const Color(0xFF6EE7B7) : Colors.white,
              ),
              onPressed: () => setState(() {
                _annotateMode = !_annotateMode;
                _activeStroke = null;
              }),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (act) {
                switch (act) {
                  case 'pages':
                    unawaited(_showThumbnailsSheet(t));
                  case 'rotate':
                    _rotateView();
                  case 'theme':
                    _cycleReadingTheme();
                  case 'flatten':
                    unawaited(_saveFlattenedPdf(t));
                  case 'jump':
                    unawaited(_showPageJumpDialog(t));
                  case 'star':
                    unawaited(_toggleStar());
                  case 'folder':
                    unawaited(_assignFolders(t));
                  case 'rename':
                    unawaited(_rename(t));
                  case 'share':
                    unawaited(
                      shareMediaItem(widget.item, displayTitle: _displayTitle),
                    );
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'pages',
                  child: _MenuRow(Icons.grid_view_rounded, t.proThumbnails),
                ),
                PopupMenuItem(
                  value: 'rotate',
                  child: _MenuRow(Icons.rotate_right_rounded, t.wbRotateRight90),
                ),
                PopupMenuItem(
                  value: 'theme',
                  child: _MenuRow(themeIcon, themeLabel),
                ),
                PopupMenuItem(
                  value: 'flatten',
                  child: _MenuRow(
                    Icons.save_alt_rounded,
                    t.anyFileSaveFlattenedPdf,
                  ),
                ),
                PopupMenuItem(
                  value: 'jump',
                  child: _MenuRow(Icons.find_in_page_rounded, t.mediaJumpToPage),
                ),
                PopupMenuItem(
                  value: 'star',
                  child: _MenuRow(
                    _meta.isStarred
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                    _meta.isStarred ? t.mediaUnstarLabel : t.mediaStarLabel,
                  ),
                ),
                PopupMenuItem(
                  value: 'folder',
                  child: _MenuRow(Icons.folder_outlined, t.mediaAddToFolder),
                ),
                PopupMenuItem(
                  value: 'rename',
                  child: _MenuRow(Icons.edit_rounded, t.mediaRenameFile),
                ),
                PopupMenuItem(
                  value: 'share',
                  child: _MenuRow(Icons.share_rounded, t.share),
                ),
              ],
            ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _errorMessage != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.picture_as_pdf_rounded,
                            size: 48,
                            color: Color(0xFFDC2626),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            t.mediaOpenError,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _errorMessage!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  )
                : Column(
                    children: [
                      if (_annotateMode) _buildAnnotationToolbar(t),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (ctx, box) {
                            final maxW = math.max(120.0, box.maxWidth - 20);
                            final maxH = math.max(120.0, box.maxHeight - 20);
                            final rawRatio = _pageSize.aspectRatio;
                            final isOddRot = _quarterTurns.isOdd;
                            final availW = isOddRot ? maxH : maxW;
                            final availH = isOddRot ? maxW : maxH;
                            double renderW = availW;
                            double renderH = renderW / rawRatio;
                            if (renderH > availH) {
                              renderH = availH;
                              renderW = renderH * rawRatio;
                            }
                            final pageBox = Size(renderW, renderH);

                            final Widget? renderedImg = pageBytes != null
                                ? Image.memory(
                                    pageBytes,
                                    fit: BoxFit.fill,
                                    gaplessPlayback: true,
                                  )
                                : null;
                            final Widget? filteredImg = renderedImg == null
                                ? null
                                : switch (_readingTheme) {
                                    _PdfReadingTheme.light => renderedImg,
                                    _PdfReadingTheme.sepia => ColorFiltered(
                                        colorFilter: const ColorFilter.matrix(
                                          _sepiaMatrix,
                                        ),
                                        child: renderedImg,
                                      ),
                                    _PdfReadingTheme.night => ColorFiltered(
                                        colorFilter: const ColorFilter.matrix(
                                          _nightMatrix,
                                        ),
                                        child: renderedImg,
                                      ),
                                  };

                            return GestureDetector(
                              onDoubleTap: _annotateMode
                                  ? null
                                  : () {
                                      final current = _transformCtrl.value
                                          .getMaxScaleOnAxis();
                                      _transformCtrl.value = current > 1.2
                                          ? Matrix4.identity()
                                          : (Matrix4.identity()
                                            ..scaleByDouble(2.0, 2.0, 1.0, 1.0));
                                    },
                              child: InteractiveViewer(
                                transformationController: _transformCtrl,
                                panEnabled: !_annotateMode,
                                scaleEnabled: !_annotateMode,
                                minScale: 1.0,
                                maxScale: 4.5,
                                child: Center(
                                  child: RotatedBox(
                                    quarterTurns: _quarterTurns,
                                    child: Container(
                                      width: renderW,
                                      height: renderH,
                                      decoration: BoxDecoration(
                                        color: _readingTheme ==
                                                _PdfReadingTheme.night
                                            ? const Color(0xFF181C1B)
                                            : _readingTheme ==
                                                    _PdfReadingTheme.sepia
                                                ? const Color(0xFFF6EBD5)
                                                : Colors.white,
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black
                                                .withValues(alpha: 0.22),
                                            blurRadius: 12,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          if (filteredImg != null) filteredImg,
                                          if (_renderingPage &&
                                              pageBytes == null)
                                            const Center(
                                              child:
                                                  CircularProgressIndicator(),
                                            ),
                                          // Normalized Ink Annotation Layer (stays aligned across zoom & rotation)
                                          IgnorePointer(
                                            ignoring: !_annotateMode,
                                            child: GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onTapDown: (d) {
                                                _onDrawStart(
                                                  d.localPosition,
                                                  pageBox,
                                                );
                                                _onDrawEnd();
                                              },
                                              onPanStart: (d) => _onDrawStart(
                                                d.localPosition,
                                                pageBox,
                                              ),
                                              onPanUpdate: (d) => _onDrawUpdate(
                                                d.localPosition,
                                                pageBox,
                                              ),
                                              onPanEnd: (_) => _onDrawEnd(),
                                              onPanCancel: _onDrawEnd,
                                              child: CustomPaint(
                                                painter: _PdfInkPainter(
                                                  strokes: _currentPageStrokes,
                                                  activeStroke: _activeStroke,
                                                ),
                                                size: pageBox,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      _buildBottomNavBar(t, headerBg, isDark),
                    ],
                  ),
      ),
    );
  }

  Widget _buildAnnotationToolbar(AppStrings t) {
    final palette = _inkTool == PdfInkTool.highlighter
        ? _highlighterPalette
        : _penPalette;
    final activeColor =
        _inkTool == PdfInkTool.highlighter ? _highlighterColor : _penColor;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      color: const Color(0xFF101915),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _ToolBtn(
              icon: Icons.edit_rounded,
              selected: !_eraserMode && _inkTool == PdfInkTool.pen,
              tooltip: t.mediaAnnotateLabel,
              onTap: () => setState(() {
                _eraserMode = false;
                _inkTool = PdfInkTool.pen;
              }),
            ),
            const SizedBox(width: 4),
            _ToolBtn(
              icon: Icons.border_color_rounded,
              selected: !_eraserMode && _inkTool == PdfInkTool.highlighter,
              tooltip: t.proHighlighter,
              onTap: () => setState(() {
                _eraserMode = false;
                _inkTool = PdfInkTool.highlighter;
              }),
            ),
            const SizedBox(width: 4),
            _ToolBtn(
              icon: Icons.cleaning_services_rounded,
              selected: _eraserMode,
              tooltip: t.clearLabel,
              onTap: () => setState(() => _eraserMode = !_eraserMode),
            ),
            const SizedBox(width: 8),
            for (final c in palette) ...[
              GestureDetector(
                onTap: () => setState(() {
                  _eraserMode = false;
                  if (_inkTool == PdfInkTool.highlighter) {
                    _highlighterColor = c;
                  } else {
                    _penColor = c;
                  }
                }),
                child: Container(
                  width: 24,
                  height: 24,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: activeColor == c && !_eraserMode
                          ? Colors.white
                          : Colors.white24,
                      width: activeColor == c && !_eraserMode ? 2.5 : 1,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(width: 8),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: t.wbMobileSizeSlider,
              onPressed: _cycleStrokeWidth,
              icon: const Icon(Icons.line_weight_rounded, color: Colors.white, size: 20),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: t.proUndo,
              onPressed: _currentPageStrokes.isEmpty ? null : _undoStroke,
              icon: Icon(
                Icons.undo_rounded,
                color: _currentPageStrokes.isEmpty ? Colors.white30 : Colors.white,
                size: 20,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: t.proRedo,
              onPressed: _currentRedoStack.isEmpty ? null : _redoStroke,
              icon: Icon(
                Icons.redo_rounded,
                color: _currentRedoStack.isEmpty ? Colors.white30 : Colors.white,
                size: 20,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: t.proClearPage,
              onPressed: _currentPageStrokes.isEmpty ? null : _clearPageInk,
              icon: Icon(
                Icons.delete_outline_rounded,
                color: _currentPageStrokes.isEmpty
                    ? Colors.white30
                    : const Color(0xFFFCA5A5),
                size: 20,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: t.anyFileSaveFlattenedPdf,
              onPressed: _doc == null ? null : () => unawaited(_saveFlattenedPdf(t)),
              icon: const Icon(
                Icons.save_alt_rounded,
                color: Color(0xFF6EE7B7),
                size: 20,
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF34D399),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              onPressed: () => setState(() {
                _annotateMode = false;
                _activeStroke = null;
              }),
              child: Text(
                t.mediaPanModeLabel,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomNavBar(AppStrings t, Color headerBg, bool isDark) {
    final bg = isDark ? const Color(0xFF141A17) : Colors.white;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: bg,
          border: Border(
            top: BorderSide(
              color: Colors.grey.withValues(alpha: 0.25),
            ),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_pageCount > 1)
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.5,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 6),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 12),
                ),
                child: Slider(
                  value: _currentPage.toDouble().clamp(0, (_pageCount - 1).toDouble()),
                  min: 0,
                  max: (_pageCount - 1).toDouble(),
                  activeColor: headerBg,
                  onChanged: (v) => _goToPage(v.round()),
                ),
              ),
            Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: t.proThumbnails,
                  onPressed: _pageCount > 0
                      ? () => unawaited(_showThumbnailsSheet(t))
                      : null,
                  icon: const Icon(Icons.grid_view_rounded, size: 20),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed:
                      _currentPage > 0 ? () => _goToPage(_currentPage - 1) : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Center(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => unawaited(_showPageJumpDialog(t)),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: headerBg.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _pageCount > 0
                              ? '${_currentPage + 1} / $_pageCount'
                              : '0 / 0',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: isDark ? Colors.white : headerBg,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: _currentPage + 1 < _pageCount
                      ? () => _goToPage(_currentPage + 1)
                      : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: t.wbRotateRight90,
                  onPressed: _pageCount > 0 ? _rotateView : null,
                  icon: const Icon(Icons.rotate_right_rounded, size: 20),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolBtn extends StatelessWidget {
  final IconData icon;
  final bool selected;
  final String tooltip;
  final VoidCallback onTap;

  const _ToolBtn({
    required this.icon,
    required this.selected,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0xFF047857) : Colors.white10,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Tooltip(
          message: tooltip,
          child: Padding(
            padding: const EdgeInsets.all(7),
            child: Icon(icon, color: Colors.white, size: 19),
          ),
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;

  const _MenuRow(this.icon, this.label);

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 10),
        Text(label),
      ],
    );
  }
}

class _PdfInkPainter extends CustomPainter {
  final List<PdfPageStroke> strokes;
  final PdfPageStroke? activeStroke;

  const _PdfInkPainter({required this.strokes, this.activeStroke});

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      _drawStroke(canvas, size, s);
    }
    if (activeStroke != null) {
      _drawStroke(canvas, size, activeStroke!);
    }
  }

  void _drawStroke(Canvas canvas, Size size, PdfPageStroke s) {
    if (s.points.isEmpty) return;
    final bool isHighlighter = s.tool == PdfInkTool.highlighter;
    final paint = Paint()
      ..color = Color(s.colorValue).withValues(alpha: isHighlighter ? 0.36 : 1.0)
      ..strokeWidth = (s.widthNorm * size.width).clamp(1.5, 48.0)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (s.points.length == 1) {
      final p = Offset(s.points[0][0] * size.width, s.points[0][1] * size.height);
      canvas.drawCircle(p, paint.strokeWidth / 2, paint..style = PaintingStyle.fill);
      return;
    }

    final path = Path()
      ..moveTo(s.points[0][0] * size.width, s.points[0][1] * size.height);
    for (int i = 1; i < s.points.length - 1; i++) {
      final p0x = s.points[i][0] * size.width;
      final p0y = s.points[i][1] * size.height;
      final p1x = s.points[i + 1][0] * size.width;
      final p1y = s.points[i + 1][1] * size.height;
      path.quadraticBezierTo(p0x, p0y, (p0x + p1x) / 2, (p0y + p1y) / 2);
    }
    final last = s.points.last;
    path.lineTo(last[0] * size.width, last[1] * size.height);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _PdfInkPainter old) =>
      old.strokes != strokes || old.activeStroke != activeStroke;
}
