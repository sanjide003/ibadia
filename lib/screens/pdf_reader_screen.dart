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

  // Annotation state (normalized coordinates 0..1 per page)
  bool _annotateMode = false;
  bool _eraserMode = false;
  PdfInkTool _inkTool = PdfInkTool.pen;
  Color _penColor = const Color(0xFFEF4444);
  Color _highlighterColor = const Color(0xFFFACC15);
  double _penWidthNorm = 0.006;
  double _highlighterWidthNorm = 0.032;
  final Map<int, List<PdfPageStroke>> _allStrokes = {};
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
    if (_pageCache.length > 8) {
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
      });
      _persistCurrentPageStrokes();
    }
  }

  void _undoStroke() {
    final current = _currentPageStrokes;
    if (current.isEmpty) return;
    setState(() {
      _allStrokes[_currentPage] = current.sublist(0, current.length - 1);
    });
    _persistCurrentPageStrokes();
  }

  void _clearPageInk() {
    if (_currentPageStrokes.isEmpty) return;
    setState(() {
      _allStrokes[_currentPage] = const [];
    });
    _persistCurrentPageStrokes();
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

    return Directionality(
      textDirection: t.textDirection,
      child: Scaffold(
        backgroundColor:
            isDark ? const Color(0xFF0E1311) : const Color(0xFFE7ECEA),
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
              tooltip: _meta.isStarred ? t.mediaUnstarLabel : t.mediaStarLabel,
              icon: Icon(
                _meta.isStarred
                    ? Icons.star_rounded
                    : Icons.star_border_rounded,
                color: _meta.isStarred ? const Color(0xFFFACC15) : Colors.white,
              ),
              onPressed: () => unawaited(_toggleStar()),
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
            IconButton(
              tooltip: t.anyFileSaveFlattenedPdf,
              icon: const Icon(Icons.save_alt_rounded, color: Colors.white),
              onPressed: _doc == null
                  ? null
                  : () => unawaited(_saveFlattenedPdf(t)),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (act) {
                switch (act) {
                  case 'flatten':
                    unawaited(_saveFlattenedPdf(t));
                  case 'jump':
                    unawaited(_showPageJumpDialog(t));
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
                            final ratio = _pageSize.aspectRatio;
                            double renderW = maxW;
                            double renderH = renderW / ratio;
                            if (renderH > maxH) {
                              renderH = maxH;
                              renderW = renderH * ratio;
                            }
                            final pageBox = Size(renderW, renderH);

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
                                  child: Container(
                                    width: renderW,
                                    height: renderH,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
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
                                        if (pageBytes != null)
                                          Image.memory(
                                            pageBytes,
                                            fit: BoxFit.fill,
                                            gaplessPlayback: true,
                                          ),
                                        if (_renderingPage && pageBytes == null)
                                          const Center(
                                            child: CircularProgressIndicator(),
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
              tooltip: 'Highlighter',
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
              tooltip: 'Width',
              onPressed: _cycleStrokeWidth,
              icon: const Icon(Icons.line_weight_rounded, color: Colors.white, size: 20),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: t.undoLabel,
              onPressed: _currentPageStrokes.isEmpty ? null : _undoStroke,
              icon: Icon(
                Icons.undo_rounded,
                color: _currentPageStrokes.isEmpty ? Colors.white30 : Colors.white,
                size: 20,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: t.mediaClearPageInk,
              onPressed: _currentPageStrokes.isEmpty ? null : _clearPageInk,
              icon: Icon(
                Icons.delete_outline_rounded,
                color: _currentPageStrokes.isEmpty
                    ? Colors.white30
                    : const Color(0xFFFCA5A5),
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          border: Border(
            top: BorderSide(
              color: Colors.grey.withValues(alpha: 0.25),
            ),
          ),
        ),
        child: Row(
          children: [
            IconButton(
              onPressed: _currentPage > 0 ? () => _goToPage(_currentPage - 1) : null,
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
                      vertical: 6,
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
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: isDark ? Colors.white : headerBg,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: _currentPage + 1 < _pageCount
                  ? () => _goToPage(_currentPage + 1)
                  : null,
              icon: const Icon(Icons.chevron_right_rounded),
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
