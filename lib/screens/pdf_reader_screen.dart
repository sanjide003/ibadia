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
import '../widgets/pdf_annotation_controls.dart';
import '../widgets/web_pwa_widgets.dart';

/// Vertical continuous-scroll HiDPI PDF Studio with:
/// - Zoom-aware crisp rendering (up to 3200px PNG on zoomed view)
/// - Streamlined top bar only (no bottom bar)
/// - Offline PDF text search & match navigation
/// - Black / White / Red quick palette + Color Studio (`More`) with Hex & saved colors
/// - Visual multi-stage stroke size control with exact numeric editing
/// - Dirty-only exit save prompt + auto-saved unsaved ink draft recovery
/// - Exact scroll position auto-resume per PDF
class PdfReaderScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;

  const PdfReaderScreen({super.key, required this.item});

  @override
  ConsumerState<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

enum _PdfReadingTheme { light, sepia, night }

class _PdfReaderScreenState extends ConsumerState<PdfReaderScreen> {
  static const List<Color> _quickColors = [
    Color(0xFF111827), // Black
    Color(0xFFFFFFFF), // White
    Color(0xFFEF4444), // Red
  ];
  static const double _pageGap = 12.0;
  static const double _hPadding = 10.0;
  static const double _vPadding = 10.0;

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

  late MediaLibraryItem _item;
  final ScrollController _scrollCtrl = ScrollController();
  final TransformationController _transformCtrl = TransformationController();
  final TextEditingController _searchCtrl = TextEditingController();

  PdfDocHandle? _doc;
  bool _loading = true;
  String? _errorMessage;

  int _currentPage = 0;
  int _activeInkPage = 0;
  int _pageCount = 0;
  PdfPageSize _firstPageSize = const PdfPageSize(width: 595, height: 842);
  final Map<int, PdfPageSize> _sizeCache = {};
  final Map<int, Uint8List> _pageCache = {};
  final Map<int, Uint8List> _hiResCache = {};
  final Set<int> _inFlightPages = {};
  final Set<int> _inFlightHiRes = {};
  double _lastViewportWidth = 390;
  double _lastBaseRenderWidth = 1440;
  double _zoomScale = 1.0;
  Timer? _hiResDebounce;
  Timer? _scrollSaveDebounce;
  Timer? _draftSaveDebounce;

  MediaItemMeta _meta = const MediaItemMeta();
  _PdfReadingTheme _readingTheme = _PdfReadingTheme.light;
  int _quarterTurns = 0;
  final Set<int> _bookmarkedPages = {};

  // Search state
  bool _searchOpen = false;
  bool _searching = false;
  bool _searchHasText = true;
  List<PdfSearchHit> _searchHits = const [];
  int _activeSearchIdx = -1;
  String _lastSearchQuery = '';

  // Annotation state
  bool _annotateMode = false;
  bool _eraserMode = false;
  PdfInkTool _inkTool = PdfInkTool.pen;
  Color _penColor = const Color(0xFFEF4444);
  Color _highlighterColor = const Color(0xFFFACC15);
  double _penSizePx = 4.0;
  double _highlighterSizePx = 18.0;
  List<int> _savedCustomColors = const [];
  final Map<int, List<PdfPageStroke>> _allStrokes = {};
  final Map<int, List<PdfPageStroke>> _redoStacks = {};
  PdfPageStroke? _activeStroke;
  int? _activeStrokePage;
  bool _hasUnsavedEdits = false;
  bool _savingExit = false;

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    _scrollCtrl.addListener(_onScrollChanged);
    _transformCtrl.addListener(_onTransformChanged);
    unawaited(_initDocument());
  }

  @override
  void dispose() {
    _hiResDebounce?.cancel();
    _scrollSaveDebounce?.cancel();
    _draftSaveDebounce?.cancel();
    if (_doc != null && _pageCount > 0 && _scrollCtrl.hasClients) {
      unawaited(
        MediaLibraryService.instance.saveLastPdfScroll(
          _item.stableKey,
          _currentPage,
          _scrollCtrl.offset,
        ),
      );
    }
    _scrollCtrl.dispose();
    _transformCtrl.dispose();
    _searchCtrl.dispose();
    final handle = _doc;
    _doc = null;
    if (handle != null) {
      unawaited(MediaLibraryBridge.instance.closePdfDocument(handle.docId));
    }
    super.dispose();
  }

  Future<void> _initDocument() async {
    try {
      final meta = await MediaLibraryService.instance.getMeta(_item.stableKey);
      final savedStrokes =
          await MediaLibraryService.instance.loadDocumentStrokes(_item.stableKey);
      final savedCustomColors =
          await MediaLibraryService.instance.loadPdfCustomColors();
      final draft =
          await MediaLibraryService.instance.loadInkDraft(_item.stableKey);
      final handle = await MediaLibraryBridge.instance.openPdfDocument(
        filePath: _item.path.isNotEmpty ? _item.path : null,
        contentUri: _item.contentUri.isNotEmpty ? _item.contentUri : null,
        webBytes: _item.webBytes != null
            ? Uint8List.fromList(_item.webBytes!)
            : null,
      );
      if (!mounted) {
        unawaited(MediaLibraryBridge.instance.closePdfDocument(handle.docId));
        return;
      }

      final startPage = handle.pageCount > 0
          ? meta.lastPdfPage.clamp(0, handle.pageCount - 1)
          : 0;
      final restoredDraft = draft != null && draft.isNotEmpty;

      setState(() {
        _meta = meta;
        _savedCustomColors = savedCustomColors;
        _allStrokes.clear();
        if (restoredDraft) {
          _allStrokes.addAll(draft);
          _hasUnsavedEdits = true;
        } else {
          _allStrokes.addAll(savedStrokes);
          _hasUnsavedEdits = false;
        }
        _doc = handle;
        _pageCount = handle.pageCount;
        _currentPage = startPage;
        _activeInkPage = startPage;
        _firstPageSize = PdfPageSize(
          width: handle.firstPageWidth,
          height: handle.firstPageHeight,
        );
        if (handle.pageCount > 0) {
          _sizeCache[0] = _firstPageSize;
        }
        _loading = false;
      });

      if (handle.pageCount > 0) {
        _ensurePageLoaded(startPage);
        _prefetchNeighbors(startPage);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !_scrollCtrl.hasClients) return;
          final targetOffset = meta.lastPdfScrollOffset > 4.0
              ? meta.lastPdfScrollOffset
              : _offsetForPage(startPage);
          final maxScroll = _scrollCtrl.position.maxScrollExtent;
          if (targetOffset > 0) {
            _scrollCtrl.jumpTo(targetOffset.clamp(0.0, maxScroll));
          }
        });
      }

      if (restoredDraft && mounted) {
        final t = ref.read(stringsProvider);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          showTopForegroundNotice(
            context,
            message: t.pdfDraftRestoredNotice,
            textDirection: t.textDirection,
            icon: Icons.restore_rounded,
          );
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = e.toString();
      });
    }
  }

  double _pageSlotWidth(double viewportW) =>
      math.max(120.0, viewportW - (_hPadding * 2));

  Size _pageDisplaySize(int pageIndex, double viewportW) {
    final slotW = _pageSlotWidth(viewportW);
    final sz = _sizeCache[pageIndex] ?? _firstPageSize;
    final ratio = _quarterTurns.isOdd
        ? (1.0 / math.max(0.25, sz.aspectRatio)).clamp(0.25, 4.0)
        : sz.aspectRatio;
    final h = (slotW / ratio).clamp(120.0, 2200.0);
    return Size(slotW, h);
  }

  double _offsetForPage(int pageIndex) {
    double offset = _vPadding;
    for (int i = 0; i < pageIndex && i < _pageCount; i++) {
      offset += _pageDisplaySize(i, _lastViewportWidth).height + _pageGap;
    }
    return offset;
  }

  int _pageAtOffset(double scrollOffset) {
    if (_pageCount <= 0) return 0;
    final probe = scrollOffset + 120.0;
    double acc = _vPadding;
    for (int i = 0; i < _pageCount; i++) {
      final h = _pageDisplaySize(i, _lastViewportWidth).height;
      if (probe < acc + h + (_pageGap / 2)) return i;
      acc += h + _pageGap;
    }
    return _pageCount - 1;
  }

  void _onScrollChanged() {
    if (!_scrollCtrl.hasClients || _pageCount <= 0) return;
    final offset = _scrollCtrl.offset;
    final visible = _pageAtOffset(offset);
    if (visible != _currentPage) {
      setState(() {
        _currentPage = visible;
        if (!_annotateMode) _activeInkPage = visible;
      });
      _ensurePageLoaded(visible);
      _prefetchNeighbors(visible);
      if (_zoomScale > 1.55) {
        _scheduleHiResUpgrade(visible);
      }
    }
    _scrollSaveDebounce?.cancel();
    _scrollSaveDebounce = Timer(const Duration(milliseconds: 600), () {
      if (!mounted || !_scrollCtrl.hasClients) return;
      unawaited(
        MediaLibraryService.instance.saveLastPdfScroll(
          _item.stableKey,
          _currentPage,
          _scrollCtrl.offset,
        ),
      );
    });
  }

  void _onTransformChanged() {
    final scale = _transformCtrl.value.getMaxScaleOnAxis();
    final wasZoomed = _zoomScale > 1.02;
    final isZoomed = scale > 1.02;
    _zoomScale = scale;
    if (wasZoomed != isZoomed && mounted) {
      setState(() {});
    }
    if (scale > 1.55) {
      _scheduleHiResUpgrade(_currentPage);
    }
  }

  void _scheduleHiResUpgrade(int pageIndex) {
    _hiResDebounce?.cancel();
    _hiResDebounce = Timer(const Duration(milliseconds: 260), () {
      if (!mounted || _zoomScale <= 1.55) return;
      unawaited(_loadHiResPage(pageIndex));
    });
  }

  void _ensurePageLoaded(int pageIndex) {
    final doc = _doc;
    if (doc == null || pageIndex < 0 || pageIndex >= _pageCount) return;
    if (!_sizeCache.containsKey(pageIndex)) {
      unawaited(
        MediaLibraryBridge.instance
            .getPdfPageSize(doc.docId, pageIndex)
            .then((sz) {
          if (!mounted || _doc?.docId != doc.docId) return;
          final prev = _sizeCache[pageIndex];
          _sizeCache[pageIndex] = sz;
          if (prev == null || (prev.aspectRatio - sz.aspectRatio).abs() > 0.01) {
            setState(() {});
          }
        }),
      );
    }
    if (_pageCache.containsKey(pageIndex) || _inFlightPages.contains(pageIndex)) {
      return;
    }
    _inFlightPages.add(pageIndex);
    final widthPx = _lastBaseRenderWidth.round().clamp(1440, 2400);
    unawaited(
      MediaLibraryBridge.instance
          .renderPdfPagePng(doc.docId, pageIndex, widthPx: widthPx)
          .then((bytes) {
        _inFlightPages.remove(pageIndex);
        if (bytes == null || !mounted || _doc?.docId != doc.docId) return;
        _putInLru(_pageCache, pageIndex, bytes, maxEntries: 10);
        setState(() {});
      }).catchError((_) {
        _inFlightPages.remove(pageIndex);
      }),
    );
  }

  Future<void> _loadHiResPage(int pageIndex) async {
    final doc = _doc;
    if (doc == null ||
        kIsWeb ||
        pageIndex < 0 ||
        pageIndex >= _pageCount ||
        _hiResCache.containsKey(pageIndex) ||
        _inFlightHiRes.contains(pageIndex)) {
      return;
    }
    _inFlightHiRes.add(pageIndex);
    final targetW = math.min(
      3200,
      (_lastBaseRenderWidth * _zoomScale.clamp(1.5, 2.4)).round(),
    );
    try {
      final bytes = await MediaLibraryBridge.instance
          .renderPdfPagePng(doc.docId, pageIndex, widthPx: targetW);
      if (bytes != null && mounted && _doc?.docId == doc.docId) {
        _putInLru(_hiResCache, pageIndex, bytes, maxEntries: 2);
        setState(() {});
      }
    } finally {
      _inFlightHiRes.remove(pageIndex);
    }
  }

  void _putInLru(
    Map<int, Uint8List> map,
    int pageIndex,
    Uint8List bytes, {
    required int maxEntries,
  }) {
    map[pageIndex] = bytes;
    while (map.length > maxEntries) {
      int farthest = map.keys.first;
      int maxDist = -1;
      for (final k in map.keys) {
        final d = (k - _currentPage).abs();
        if (d > maxDist) {
          maxDist = d;
          farthest = k;
        }
      }
      map.remove(farthest);
    }
  }

  void _prefetchNeighbors(int pageIndex) {
    if (pageIndex + 1 < _pageCount) _ensurePageLoaded(pageIndex + 1);
    if (pageIndex - 1 >= 0) _ensurePageLoaded(pageIndex - 1);
  }

  void _jumpToPage(int index, {bool animate = true}) {
    if (_pageCount <= 0) return;
    final safe = index.clamp(0, _pageCount - 1);
    final offset = _offsetForPage(safe);
    setState(() {
      _currentPage = safe;
      _activeInkPage = safe;
    });
    _ensurePageLoaded(safe);
    _prefetchNeighbors(safe);
    if (_scrollCtrl.hasClients) {
      final clamped = offset.clamp(0.0, _scrollCtrl.position.maxScrollExtent);
      if (animate) {
        unawaited(
          _scrollCtrl.animateTo(
            clamped,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          ),
        );
      } else {
        _scrollCtrl.jumpTo(clamped);
      }
    }
    unawaited(
      MediaLibraryService.instance.saveLastPdfScroll(_item.stableKey, safe, offset),
    );
  }

  // ----- Offline PDF Search -----

  Future<void> _runSearch(String rawQuery) async {
    final q = rawQuery.trim();
    if (q.isEmpty) {
      setState(() {
        _searchHits = const [];
        _activeSearchIdx = -1;
        _searching = false;
        _searchHasText = true;
        _lastSearchQuery = '';
      });
      return;
    }
    setState(() {
      _searching = true;
      _lastSearchQuery = q;
    });
    final res = await MediaLibraryBridge.instance.searchPdfText(
      filePath: _item.path.isNotEmpty ? _item.path : null,
      contentUri: _item.contentUri.isNotEmpty ? _item.contentUri : null,
      query: q,
    );
    if (!mounted || _lastSearchQuery != q) return;
    final hasText = (res['hasText'] as bool?) ?? false;
    final hits = (res['hits'] as List<PdfSearchHit>?) ?? const [];
    setState(() {
      _searching = false;
      _searchHasText = hasText;
      _searchHits = hits;
      _activeSearchIdx = hits.isNotEmpty ? 0 : -1;
    });
    if (hits.isNotEmpty) {
      _jumpToPage(hits.first.pageIndex);
    }
  }

  void _stepSearchHit(int delta) {
    if (_searchHits.isEmpty) return;
    final next = (_activeSearchIdx + delta + _searchHits.length) %
        _searchHits.length;
    setState(() => _activeSearchIdx = next);
    _jumpToPage(_searchHits[next].pageIndex);
  }

  // ----- Save / Draft Recovery / Dirty-Only Exit Guard -----

  void _markDirty() {
    if (!_hasUnsavedEdits) {
      setState(() => _hasUnsavedEdits = true);
    }
    _draftSaveDebounce?.cancel();
    _draftSaveDebounce = Timer(const Duration(milliseconds: 500), () {
      if (!mounted || !_hasUnsavedEdits) return;
      unawaited(
        MediaLibraryService.instance.saveInkDraft(_item.stableKey, _allStrokes),
      );
    });
  }

  Future<bool> _saveFlattenedPdf(AppStrings t) async {
    if (kIsWeb) {
      if (_item.webBytes != null && _item.webBytes!.isNotEmpty) {
        final mode =
            await showSaveOriginalOrDuplicateDialog(context, strings: t);
        if (mode == SaveTargetMode.cancel || !mounted) return false;
        final res = await saveEditedMediaBytes(
          context,
          strings: t,
          item: _item,
          bytes: Uint8List.fromList(_item.webBytes!),
          mode: mode,
        );
        if (res.saved) {
          _draftSaveDebounce?.cancel();
          await MediaLibraryService.instance.clearInkDraft(_item.stableKey);
          for (final entry in _allStrokes.entries) {
            await MediaLibraryService.instance
                .savePageStrokes(_item.stableKey, entry.key, entry.value);
          }
          if (mounted) setState(() => _hasUnsavedEdits = false);
        }
        return res.saved;
      }
      return false;
    }

    final mode = await showSaveOriginalOrDuplicateDialog(context, strings: t);
    if (mode == SaveTargetMode.cancel || !mounted) return false;

    final payload = <String, dynamic>{};
    _allStrokes.forEach((pageIdx, list) {
      if (list.isNotEmpty) {
        payload[pageIdx.toString()] =
            list.map((s) => s.toNativeJson()).toList();
      }
    });

    final outName = mode == SaveTargetMode.overwriteOriginal
        ? _item.name
        : '${_item.baseName}_annotated.pdf';

    final res = await MediaLibraryBridge.instance.saveFlattenedPdf(
      filePath: _item.path,
      contentUri: _item.contentUri,
      strokesByPageJson: jsonEncode(payload),
      outputMode:
          mode == SaveTargetMode.overwriteOriginal ? 'overwrite' : 'duplicate',
      fileName: outName,
    );
    if (!mounted) return false;

    if (res.saved) {
      _draftSaveDebounce?.cancel();
      await MediaLibraryService.instance.clearInkDraft(_item.stableKey);
      // Persist clean snapshot to Hive only when saved (keeps ink aligned on reopen)
      final pagesToSave = Set<int>.from(_allStrokes.keys);
      for (final p in pagesToSave) {
        await MediaLibraryService.instance
            .savePageStrokes(_item.stableKey, p, _allStrokes[p] ?? const []);
      }
      if (mounted) setState(() => _hasUnsavedEdits = false);
    }

    if (!mounted) return res.saved;
    final msg = !res.saved
        ? t.anyFileSaveFailed
        : res.overwritten
            ? t.pdfSavedOkNotice
            : res.fallbackDuplicate
                ? t.anyFileReadOnlyFallback
                : t.anyFileSavedToIbadia;
    showTopForegroundNotice(
      context,
      message: msg,
      textDirection: t.textDirection,
      icon: res.saved ? Icons.download_done_rounded : Icons.error_outline_rounded,
    );
    return res.saved;
  }

  Future<void> _handleExitAttempt(AppStrings t) async {
    if (_savingExit) return;
    if (!_hasUnsavedEdits) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: t.textDirection,
        child: AlertDialog(
          title: Text(t.anyFileUnsavedTitle),
          content: Text(t.anyFileUnsavedBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: Text(t.anyFileCancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'discard'),
              child: Text(
                t.anyFileDiscardBtn,
                style: const TextStyle(color: Color(0xFFDC2626)),
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'save'),
              child: Text(t.pdfSaveAndExitBtn),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null || choice == 'cancel') return;
    if (choice == 'discard') {
      _draftSaveDebounce?.cancel();
      await MediaLibraryService.instance.clearInkDraft(_item.stableKey);
      if (mounted) {
        setState(() => _hasUnsavedEdits = false);
        Navigator.of(context).pop();
      }
      return;
    }
    if (choice == 'save') {
      _savingExit = true;
      final ok = await _saveFlattenedPdf(t);
      _savingExit = false;
      if (ok && mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  // ----- Annotations -----

  List<PdfPageStroke> _strokesFor(int pageIndex) =>
      _allStrokes[pageIndex] ?? const [];

  List<PdfPageStroke> _redoFor(int pageIndex) =>
      _redoStacks[pageIndex] ?? const [];

  void _onDrawStart(int pageIndex, Offset localPos, Size pageBox) {
    _activeInkPage = pageIndex;
    final norm = Offset(
      (localPos.dx / math.max(1.0, pageBox.width)).clamp(0.0, 1.0),
      (localPos.dy / math.max(1.0, pageBox.height)).clamp(0.0, 1.0),
    );
    if (_eraserMode) {
      _eraseAtNormalized(pageIndex, norm);
      return;
    }
    final widthNorm = (_inkTool == PdfInkTool.highlighter
            ? _highlighterSizePx
            : _penSizePx) /
        math.max(240.0, pageBox.width);
    setState(() {
      _activeStrokePage = pageIndex;
      _activeStroke = PdfPageStroke(
        tool: _inkTool,
        colorValue: (_inkTool == PdfInkTool.highlighter
                ? _highlighterColor
                : _penColor)
            .toARGB32(),
        widthNorm: widthNorm.clamp(0.001, 0.08),
        points: [
          [norm.dx, norm.dy],
        ],
      );
    });
  }

  void _onDrawUpdate(int pageIndex, Offset localPos, Size pageBox) {
    final norm = Offset(
      (localPos.dx / math.max(1.0, pageBox.width)).clamp(0.0, 1.0),
      (localPos.dy / math.max(1.0, pageBox.height)).clamp(0.0, 1.0),
    );
    if (_eraserMode) {
      _eraseAtNormalized(pageIndex, norm);
      return;
    }
    final active = _activeStroke;
    if (active == null || _activeStrokePage != pageIndex) return;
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
    final pageIdx = _activeStrokePage;
    if (active == null || pageIdx == null) return;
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
      _allStrokes[pageIdx] = [..._strokesFor(pageIdx), finalized];
      _redoStacks.remove(pageIdx);
      _activeStroke = null;
      _activeStrokePage = null;
    });
    _markDirty();
  }

  void _eraseAtNormalized(int pageIndex, Offset norm) {
    final current = _strokesFor(pageIndex);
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
        _allStrokes[pageIndex] = kept;
        _redoStacks.remove(pageIndex);
      });
      _markDirty();
    }
  }

  void _undoStroke() {
    final p = _activeInkPage;
    final current = _strokesFor(p);
    if (current.isEmpty) return;
    final popped = current.last;
    setState(() {
      _allStrokes[p] = current.sublist(0, current.length - 1);
      _redoStacks[p] = [..._redoFor(p), popped];
    });
    _markDirty();
  }

  void _redoStroke() {
    final p = _activeInkPage;
    final stack = _redoFor(p);
    if (stack.isEmpty) return;
    final restored = stack.last;
    setState(() {
      _redoStacks[p] = stack.sublist(0, stack.length - 1);
      _allStrokes[p] = [..._strokesFor(p), restored];
    });
    _markDirty();
  }

  void _clearPageInk() {
    final p = _activeInkPage;
    if (_strokesFor(p).isEmpty) return;
    setState(() {
      _allStrokes[p] = const [];
      _redoStacks.remove(p);
    });
    _markDirty();
  }

  // ----- Reader Helpers -----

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
    setState(() => _quarterTurns = (_quarterTurns + 1) % 4);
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

  String get _displayTitle {
    final custom = _meta.customTitle;
    return (custom != null && custom.trim().isNotEmpty)
        ? custom.trim()
        : _item.name;
  }

  Future<void> _toggleStar() async {
    final next = await MediaLibraryService.instance.toggleStar(_item.stableKey);
    if (!mounted) return;
    setState(() => _meta = next);
  }

  Future<void> _rename(AppStrings t) async {
    final newFullName = await showLockedExtensionRenameDialog(
      context,
      strings: t,
      item: _item,
      currentDisplayName: _displayTitle,
    );
    if (newFullName == null || !mounted) return;
    if (kIsWeb || _item.path.isEmpty) {
      final next = await MediaLibraryService.instance
          .setCustomTitle(_item.stableKey, newFullName);
      if (!mounted) return;
      setState(() => _meta = next);
      return;
    }
    final oldKey = _item.stableKey;
    final res = await MediaLibraryBridge.instance.renameDeviceFile(
      filePath: _item.path,
      contentUri: _item.contentUri,
      newFullFileName: newFullName,
    );
    if (!mounted) return;
    if (res.renamed) {
      final updated = _item.copyWith(
        name: res.newName.isNotEmpty ? res.newName : newFullName,
        path: res.newPath.isNotEmpty ? res.newPath : _item.path,
        contentUri:
            res.contentUri.isNotEmpty ? res.contentUri : _item.contentUri,
      );
      await MediaLibraryService.instance.migrateItemKey(oldKey, updated.stableKey);
      if (!mounted) return;
      setState(() {
        _item = updated;
        _meta = _meta.copyWith(clearCustomTitle: true);
      });
      showTopForegroundNotice(
        context,
        message: t.anyFileRenamedOk,
        textDirection: t.textDirection,
        icon: Icons.check_circle_rounded,
      );
    } else if (res.fallbackMetaOnly) {
      final next = await MediaLibraryService.instance
          .setCustomTitle(_item.stableKey, newFullName);
      if (!mounted) return;
      setState(() => _meta = next);
      showTopForegroundNotice(
        context,
        message: t.anyFileRenameFallbackMeta,
        textDirection: t.textDirection,
        icon: Icons.info_outline_rounded,
      );
    } else {
      showTopForegroundNotice(
        context,
        message: t.anyFileRenameFailed,
        textDirection: t.textDirection,
        icon: Icons.error_outline_rounded,
      );
    }
  }

  Future<void> _assignFolders(AppStrings t) async {
    final updated = await showAssignMediaFoldersDialog(
      context,
      strings: t,
      itemKey: _item.stableKey,
      initialFolderIds: _meta.folderIds,
    );
    if (updated == null || !mounted) return;
    setState(() => _meta = _meta.copyWith(folderIds: updated));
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
                    divisions: _pageCount - 1,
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
      _jumpToPage(target);
    }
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
        final sheetBg =
            isDark ? const Color(0xFF121A16) : const Color(0xFFF8FAF9);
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
                                final hasInk = _strokesFor(pageIdx).isNotEmpty;
                                final thumb = _pageCache[pageIdx];
                                if (thumb == null) _ensurePageLoaded(pageIdx);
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
                                                      : Colors.grey.withValues(
                                                          alpha: 0.6,
                                                        ),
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
                                                      : Colors.black.withValues(
                                                          alpha: 0.62,
                                                        ),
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
                                                  decoration:
                                                      const BoxDecoration(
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
      _jumpToPage(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerBg = AppBranding.headerColor(isDark: isDark);
    // Explicit high-contrast 3-dot menu icon color per user preference.
    final menuIconColor = isDark ? Colors.white : const Color(0xFF111827);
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

    return PopScope(
      canPop: !_hasUnsavedEdits,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_handleExitAttempt(t));
      },
      child: Directionality(
        textDirection: t.textDirection,
        child: Scaffold(
          backgroundColor: themeBg,
          appBar: AppBar(
            backgroundColor: headerBg,
            foregroundColor: Colors.white,
            elevation: 0,
            titleSpacing: 0,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () => unawaited(_handleExitAttempt(t)),
            ),
            title: GestureDetector(
              onTap: () => unawaited(_rename(t)),
              child: Text(
                _displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            actions: [
              // 4-square Pages / Thumbnails Grid
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: t.proThumbnails,
                icon: const Icon(Icons.grid_view_rounded, size: 20),
                onPressed: _pageCount > 0
                    ? () => unawaited(_showThumbnailsSheet(t))
                    : null,
              ),
              // Compact X / XX Page Counter Chip
              if (_pageCount > 0)
                Center(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => unawaited(_showPageJumpDialog(t)),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${_currentPage + 1}/$_pageCount',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              // Search / Find
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: t.pdfSearchHint,
                icon: Icon(
                  _searchOpen ? Icons.search_off_rounded : Icons.search_rounded,
                  size: 20,
                  color: _searchOpen ? const Color(0xFF6EE7B7) : Colors.white,
                ),
                onPressed: _pageCount > 0
                    ? () => setState(() {
                          _searchOpen = !_searchOpen;
                          if (!_searchOpen) {
                            _searchCtrl.clear();
                            _searchHits = const [];
                            _activeSearchIdx = -1;
                          }
                        })
                    : null,
              ),
              // Rotate 90°
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: t.wbRotateRight90,
                icon: const Icon(Icons.rotate_right_rounded, size: 20),
                onPressed: _pageCount > 0 ? _rotateView : null,
              ),
              // Pencil / Annotate Toggle
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: t.mediaAnnotateLabel,
                icon: Icon(
                  _annotateMode ? Icons.draw_rounded : Icons.edit_outlined,
                  size: 20,
                  color: _annotateMode ? const Color(0xFF6EE7B7) : Colors.white,
                ),
                onPressed: _pageCount > 0
                    ? () => setState(() {
                          _annotateMode = !_annotateMode;
                          _activeInkPage = _currentPage;
                          _activeStroke = null;
                        })
                    : null,
              ),
              // 3-Dot Overflow Menu (Black icons in Light, White icons in Dark)
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert_rounded, size: 20),
                onSelected: (act) {
                  switch (act) {
                    case 'flatten':
                      unawaited(_saveFlattenedPdf(t));
                    case 'theme':
                      _cycleReadingTheme();
                    case 'bookmark':
                      _togglePageBookmark();
                    case 'star':
                      unawaited(_toggleStar());
                    case 'info':
                      unawaited(
                        showMediaInfoDialog(
                          context,
                          strings: t,
                          item: _item,
                          displayTitle: _displayTitle,
                        ),
                      );
                    case 'folder':
                      unawaited(_assignFolders(t));
                    case 'rename':
                      unawaited(_rename(t));
                    case 'share':
                      unawaited(
                        shareMediaItem(_item, displayTitle: _displayTitle),
                      );
                    case 'external':
                      unawaited(
                        MediaLibraryBridge.instance
                            .openExternalApp(
                              filePath: _item.path,
                              contentUri: _item.contentUri,
                              mimeType: _item.mimeType,
                            )
                            .then((ok) {
                          if (!ok && mounted) {
                            showTopForegroundNotice(
                              context,
                              message: t.anyFileNoExternalApp,
                              textDirection: t.textDirection,
                              icon: Icons.error_outline_rounded,
                            );
                          }
                        }),
                      );
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'flatten',
                    child: _MenuRow(
                      Icons.save_alt_rounded,
                      t.anyFileSaveFlattenedPdf,
                      menuIconColor,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'theme',
                    child: _MenuRow(themeIcon, themeLabel, menuIconColor),
                  ),
                  PopupMenuItem(
                    value: 'bookmark',
                    child: _MenuRow(
                      isPageBookmarked
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_border_rounded,
                      t.proBookmark,
                      menuIconColor,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'star',
                    child: _MenuRow(
                      _meta.isStarred
                          ? Icons.star_rounded
                          : Icons.star_border_rounded,
                      _meta.isStarred ? t.mediaUnstarLabel : t.mediaStarLabel,
                      menuIconColor,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'info',
                    child: _MenuRow(
                      Icons.info_outline_rounded,
                      t.anyFileInfoTitle,
                      menuIconColor,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'folder',
                    child: _MenuRow(
                      Icons.folder_outlined,
                      t.mediaAddToFolder,
                      menuIconColor,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'rename',
                    child: _MenuRow(
                      Icons.edit_rounded,
                      t.mediaRenameFile,
                      menuIconColor,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'share',
                    child: _MenuRow(
                      Icons.share_rounded,
                      t.share,
                      menuIconColor,
                    ),
                  ),
                  if (!kIsWeb)
                    PopupMenuItem(
                      value: 'external',
                      child: _MenuRow(
                        Icons.open_in_new_rounded,
                        t.anyFileOpenExternal,
                        menuIconColor,
                      ),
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
                        if (_searchOpen) _buildSearchStrip(t, isDark),
                        if (_annotateMode) _buildAnnotationToolbar(t),
                        Expanded(
                          child: LayoutBuilder(
                            builder: (ctx, box) {
                              final dpr = MediaQuery.devicePixelRatioOf(ctx);
                              _lastViewportWidth = box.maxWidth;
                              _lastBaseRenderWidth = math
                                  .min(
                                    2400.0,
                                    (box.maxWidth * dpr).clamp(1440.0, 2400.0),
                                  )
                                  .toDouble();

                              return GestureDetector(
                                onDoubleTap: _annotateMode
                                    ? null
                                    : () {
                                        final cur = _transformCtrl.value
                                            .getMaxScaleOnAxis();
                                        _transformCtrl.value = cur > 1.2
                                            ? Matrix4.identity()
                                            : (Matrix4.identity()
                                              ..scaleByDouble(
                                                2.2,
                                                2.2,
                                                1.0,
                                                1.0,
                                              ));
                                      },
                                child: InteractiveViewer(
                                  transformationController: _transformCtrl,
                                  panEnabled:
                                      !_annotateMode && _zoomScale > 1.02,
                                  scaleEnabled: !_annotateMode,
                                  minScale: 1.0,
                                  maxScale: 4.5,
                                  child: ListView.builder(
                                    controller: _scrollCtrl,
                                    physics: _annotateMode
                                        ? const NeverScrollableScrollPhysics()
                                        : const BouncingScrollPhysics(),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: _hPadding,
                                      vertical: _vPadding,
                                    ),
                                    itemCount: _pageCount,
                                    itemBuilder: (_, pageIdx) {
                                      return _buildPdfPageItem(
                                        pageIdx,
                                        box.maxWidth,
                                      );
                                    },
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
        ),
      ),
    );
  }

  Widget _buildSearchStrip(AppStrings t, bool isDark) {
    final bg = isDark ? const Color(0xFF141D19) : Colors.white;
    final hasQuery = _searchCtrl.text.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
      decoration: BoxDecoration(
        color: bg,
        border: Border(
          bottom: BorderSide(color: Colors.grey.withValues(alpha: 0.25)),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _searchCtrl,
              autofocus: true,
              textInputAction: TextInputAction.search,
              style: const TextStyle(fontSize: 13.5),
              decoration: InputDecoration(
                isDense: true,
                hintText: t.pdfSearchHint,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onSubmitted: (v) => unawaited(_runSearch(v)),
            ),
          ),
          const SizedBox(width: 6),
          if (_searching)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else if (hasQuery && !_searchHasText)
            Flexible(
              child: Text(
                t.pdfNoTextNotice,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.5, color: Colors.orange),
              ),
            )
          else if (_searchHits.isNotEmpty)
            Text(
              '${_activeSearchIdx + 1}/${_searchHits.length}',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
            )
          else if (hasQuery && _lastSearchQuery == _searchCtrl.text.trim())
            Text(
              t.pdfNoMatches,
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.keyboard_arrow_up_rounded),
            onPressed: _searchHits.length > 1 ? () => _stepSearchHit(-1) : null,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
            onPressed: _searchHits.length > 1 ? () => _stepSearchHit(1) : null,
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.search_rounded),
            onPressed: () => unawaited(_runSearch(_searchCtrl.text)),
          ),
        ],
      ),
    );
  }

  Widget _buildPdfPageItem(int pageIdx, double viewportW) {
    final pageBox = _pageDisplaySize(pageIdx, viewportW);
    final bytes = _hiResCache[pageIdx] ?? _pageCache[pageIdx];
    if (!_pageCache.containsKey(pageIdx)) {
      _ensurePageLoaded(pageIdx);
    }

    final Widget? rawImg = bytes != null
        ? Image.memory(
            bytes,
            fit: BoxFit.fill,
            gaplessPlayback: true,
            filterQuality: FilterQuality.high,
          )
        : null;
    final Widget? filteredImg = rawImg == null
        ? null
        : switch (_readingTheme) {
            _PdfReadingTheme.light => rawImg,
            _PdfReadingTheme.sepia => ColorFiltered(
                colorFilter: const ColorFilter.matrix(_sepiaMatrix),
                child: rawImg,
              ),
            _PdfReadingTheme.night => ColorFiltered(
                colorFilter: const ColorFilter.matrix(_nightMatrix),
                child: rawImg,
              ),
          };

    final pageBg = _readingTheme == _PdfReadingTheme.night
        ? const Color(0xFF181C1B)
        : _readingTheme == _PdfReadingTheme.sepia
            ? const Color(0xFFF6EBD5)
            : Colors.white;

    final isSearchHitPage =
        _searchHits.isNotEmpty &&
        _activeSearchIdx >= 0 &&
        _searchHits[_activeSearchIdx].pageIndex == pageIdx;

    return Padding(
      padding: const EdgeInsets.only(bottom: _pageGap),
      child: Center(
        child: Container(
          width: pageBox.width,
          height: pageBox.height,
          decoration: BoxDecoration(
            color: pageBg,
            borderRadius: BorderRadius.circular(4),
            border: isSearchHitPage
                ? Border.all(color: const Color(0xFFF59E0B), width: 2.5)
                : null,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.16),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (filteredImg != null)
                RotatedBox(quarterTurns: _quarterTurns, child: filteredImg)
              else
                const Center(child: CircularProgressIndicator(strokeWidth: 2)),
              // Normalized Ink Annotation Layer (aligned across zoom & rotation)
              IgnorePointer(
                ignoring: !_annotateMode,
                child: RotatedBox(
                  quarterTurns: _quarterTurns,
                  child: LayoutBuilder(
                    builder: (_, innerBox) {
                      final inkSize = Size(
                        innerBox.maxWidth,
                        innerBox.maxHeight,
                      );
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: (d) {
                          _onDrawStart(pageIdx, d.localPosition, inkSize);
                          _onDrawEnd();
                        },
                        onPanStart: (d) =>
                            _onDrawStart(pageIdx, d.localPosition, inkSize),
                        onPanUpdate: (d) =>
                            _onDrawUpdate(pageIdx, d.localPosition, inkSize),
                        onPanEnd: (_) => _onDrawEnd(),
                        onPanCancel: _onDrawEnd,
                        child: CustomPaint(
                          painter: _PdfInkPainter(
                            strokes: _strokesFor(pageIdx),
                            activeStroke: _activeStrokePage == pageIdx
                                ? _activeStroke
                                : null,
                          ),
                          size: inkSize,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAnnotationToolbar(AppStrings t) {
    final activeColor =
        _inkTool == PdfInkTool.highlighter ? _highlighterColor : _penColor;
    final isQuickSelected = _quickColors.any(
      (c) => (c.toARGB32() & 0xFFFFFF) == (activeColor.toARGB32() & 0xFFFFFF),
    );
    final activeSizePx =
        _inkTool == PdfInkTool.highlighter ? _highlighterSizePx : _penSizePx;
    final activePageStrokes = _strokesFor(_activeInkPage);
    final activeRedo = _redoFor(_activeInkPage);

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
            const SizedBox(width: 10),
            // Strictly 3 Quick Colors ONLY: Black, White, Red
            for (final c in _quickColors) ...[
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
                  width: 26,
                  height: 26,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: !_eraserMode &&
                              (activeColor.toARGB32() & 0xFFFFFF) ==
                                  (c.toARGB32() & 0xFFFFFF)
                          ? const Color(0xFF6EE7B7)
                          : Colors.white38,
                      width: !_eraserMode &&
                              (activeColor.toARGB32() & 0xFFFFFF) ==
                                  (c.toARGB32() & 0xFFFFFF)
                          ? 2.8
                          : 1.2,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            // More Button -> Full Color Studio Dialog
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () async {
                final picked = await showPdfColorStudioDialog(
                  context,
                  strings: t,
                  currentColor: activeColor,
                  savedColors: _savedCustomColors,
                  onSavedColorsChanged: (updated) {
                    if (mounted) setState(() => _savedCustomColors = updated);
                    unawaited(
                      MediaLibraryService.instance.savePdfCustomColors(updated),
                    );
                  },
                );
                if (picked != null && mounted) {
                  setState(() {
                    _eraserMode = false;
                    if (_inkTool == PdfInkTool.highlighter) {
                      _highlighterColor = picked;
                    } else {
                      _penColor = picked;
                    }
                  });
                }
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: !isQuickSelected && !_eraserMode
                      ? activeColor.withValues(alpha: 0.25)
                      : Colors.white12,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: !isQuickSelected && !_eraserMode
                        ? activeColor
                        : Colors.white30,
                    width: !isQuickSelected && !_eraserMode ? 1.8 : 1.0,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.palette_rounded,
                      size: 15,
                      color: !isQuickSelected && !_eraserMode
                          ? activeColor
                          : Colors.white,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      t.pdfColorMore,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            // Visual multi-stage stroke size control + exact numeric edit
            PdfStrokeSizeButton(
              strings: t,
              sizePx: activeSizePx,
              isHighlighter: _inkTool == PdfInkTool.highlighter,
              activeColor: activeColor,
              onChanged: (nextPx) => setState(() {
                if (_inkTool == PdfInkTool.highlighter) {
                  _highlighterSizePx = nextPx;
                } else {
                  _penSizePx = nextPx;
                }
              }),
            ),
            const SizedBox(width: 6),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: t.proUndo,
              onPressed: activePageStrokes.isEmpty ? null : _undoStroke,
              icon: Icon(
                Icons.undo_rounded,
                color: activePageStrokes.isEmpty
                    ? Colors.white30
                    : Colors.white,
                size: 20,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: t.proRedo,
              onPressed: activeRedo.isEmpty ? null : _redoStroke,
              icon: Icon(
                Icons.redo_rounded,
                color: activeRedo.isEmpty ? Colors.white30 : Colors.white,
                size: 20,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: t.proClearPage,
              onPressed: activePageStrokes.isEmpty ? null : _clearPageInk,
              icon: Icon(
                Icons.delete_outline_rounded,
                color: activePageStrokes.isEmpty
                    ? Colors.white30
                    : const Color(0xFFFCA5A5),
                size: 20,
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: t.anyFileSaveFlattenedPdf,
              onPressed:
                  _doc == null ? null : () => unawaited(_saveFlattenedPdf(t)),
              icon: Icon(
                Icons.save_alt_rounded,
                color: _hasUnsavedEdits
                    ? const Color(0xFFFACC15)
                    : const Color(0xFF6EE7B7),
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
  final Color iconColor;

  const _MenuRow(this.icon, this.label, this.iconColor);

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: iconColor),
        const SizedBox(width: 10),
        Flexible(child: Text(label)),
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
      ..strokeWidth = (s.widthNorm * size.width).clamp(1.2, 56.0)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    if (s.points.length == 1) {
      final p = Offset(
        s.points[0][0] * size.width,
        s.points[0][1] * size.height,
      );
      canvas.drawCircle(
        p,
        paint.strokeWidth / 2,
        paint..style = PaintingStyle.fill,
      );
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
