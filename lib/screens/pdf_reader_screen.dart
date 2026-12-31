import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_branding.dart';
import '../core/config/app_flavor.dart';
import '../core/l10n/app_strings.dart';
import '../providers/quran_providers.dart';
import '../services/file_layer_prefs_service.dart';
import '../services/media_library_bridge.dart';
import '../services/media_library_models.dart';
import '../services/media_library_service.dart';
import '../widgets/media_library_dialogs.dart';
import '../widgets/pdf_annotation_controls.dart';
import '../widgets/standalone_apps_sheet.dart';
import '../widgets/web_pwa_widgets.dart';

/// Vertical continuous-scroll HiDPI PDF Studio with:
/// - 2-row top bar: single-line title on top, spaced action buttons below (Back, Pages, X/XX, Bookmark, Search, Rotate, Mask, Pencil, 3-dot)
/// - Reliable two-finger pinch zoom on both single-page and multi-page PDFs
/// - 3-step focal-point double-tap zoom (1.0x -> 1.75x -> 2.75x -> 4.0x -> 1.0x)
/// - Accurate offline PDF text search (Android object-table/ToUnicode + Web pdf.js)
/// - Share as PDF or High-Quality PNG (current page or all pages)
/// - Interactive Mask / Reveal overlay (Rectangle & Freehand Brush + Solid/Veil + per-mask Eye button)
/// - Black / White / Red quick palette + Color Studio (`More`) + visual multi-stage stroke size
/// - Dirty-only exit save prompt + auto-saved unsaved ink draft recovery
class PdfReaderScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;

  const PdfReaderScreen({super.key, required this.item});

  @override
  ConsumerState<PdfReaderScreen> createState() => _PdfReaderScreenState();
}

enum _PdfReadingTheme { light, sepia, night }

class _PdfReaderScreenState extends ConsumerState<PdfReaderScreen>
    with SingleTickerProviderStateMixin {
  static const List<Color> _quickColors = [
    Color(0xFF111827), // Black
    Color(0xFFEF4444), // Red
  ];
  static const List<Color> _maskColors = [
    Color(0xFF1F2937), // Slate Dark
    Color(0xFF0B0F14), // Black
    Color(0xFFFFFFFF), // White
  ];
  static const List<double> _doubleTapSteps = [1.0, 2.0, 4.0, 8.0];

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
  late final AnimationController _zoomAnimCtrl;
  Animation<Matrix4>? _zoomAnim;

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
  final Map<int, int> _hiResWidthCache = {};
  final Set<int> _inFlightPages = {};
  final Set<int> _inFlightHiRes = {};
  double _lastViewportWidth = 390;
  double _lastViewportHeight = 700;
  double _lastBaseRenderWidth = 1440;
  double _zoomScale = 1.0;
  int _pointerCount = 0;
  Offset? _doubleTapLocalPos;
  Timer? _hiResDebounce;
  Timer? _scrollSaveDebounce;
  Timer? _draftSaveDebounce;

  MediaItemMeta _meta = const MediaItemMeta();
  _PdfReadingTheme _readingTheme = _PdfReadingTheme.light;
  int _quarterTurns = 0;
  final Set<int> _bookmarkedPages = {};

  // Password / Security state (password stays strictly in memory for active session)
  bool _needsPassword = false;
  bool _isEncryptedPdf = false;
  String? _sessionPassword;
  String? _passwordError;
  bool _unlockingPassword = false;
  bool _passwordObscured = true;
  final TextEditingController _passwordCtrl = TextEditingController();

  // Offline search state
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
  bool _sizePanelExpanded = false;
  final TextEditingController _sizeCtrl = TextEditingController();
  List<int> _savedCustomColors = const [];
  final Map<int, List<PdfPageStroke>> _allStrokes = {};
  final Map<int, List<PdfPageStroke>> _redoStacks = {};
  PdfPageStroke? _activeStroke;
  int? _activeStrokePage;
  bool _hasUnsavedEdits = false;
  bool _savingExit = false;

  // Interactive Mask / Reveal state (persisted per PDF in Hive)
  bool _maskMode = false;
  PdfMaskKind _maskKind = PdfMaskKind.rect;
  PdfMaskStyle _maskStyle = PdfMaskStyle.solid;
  Color _maskColor = const Color(0xFF1F2937);
  bool _maskEraserMode = false;
  final Map<int, List<PdfMaskItem>> _allMasks = {};
  PdfMaskItem? _draftMask;
  int? _draftMaskPage;
  Offset? _draftMaskStartNorm;
  String? _selectedMaskId;
  int? _selectedMaskPage;
  bool _isDraggingMaskHandle = false;
  Offset? _maskDragLastNorm;
  FileLayerPrefs _layerPrefs = const FileLayerPrefs();

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    _zoomAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        final anim = _zoomAnim;
        if (anim != null) {
          _transformCtrl.value = anim.value;
        }
      });
    _scrollCtrl.addListener(_onScrollChanged);
    _transformCtrl.addListener(_onTransformChanged);
    unawaited(_loadLayerPrefs());
    unawaited(_initDocument());
  }

  Future<void> _loadLayerPrefs() async {
    final loaded = await FileLayerPrefsService.instance.load(_item.stableKey);
    if (!mounted) return;
    setState(() => _layerPrefs = loaded);
  }

  String _maskLayerKey(int pageIdx, String maskId) =>
      'pdf_mask_${pageIdx}_$maskId';

  String _strokeLayerKey(int pageIdx, int strokeIdx) =>
      'pdf_stroke_${pageIdx}_$strokeIdx';

  bool _isPdfLayerLocked(String key) => _layerPrefs.lockedIds.contains(key);

  @override
  void dispose() {
    _sessionPassword = null;
    _hiResDebounce?.cancel();
    _scrollSaveDebounce?.cancel();
    _draftSaveDebounce?.cancel();
    _zoomAnimCtrl.dispose();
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
    _passwordCtrl.dispose();
    _sizeCtrl.dispose();
    final handle = _doc;
    _doc = null;
    if (handle != null) {
      unawaited(MediaLibraryBridge.instance.closePdfDocument(handle.docId));
    }
    super.dispose();
  }

  Future<void> _initDocument({String? password}) async {
    try {
      final meta = await MediaLibraryService.instance.getMeta(_item.stableKey);
      final savedStrokes =
          await MediaLibraryService.instance.loadDocumentStrokes(_item.stableKey);
      final savedMasks =
          await MediaLibraryService.instance.loadDocumentMasks(_item.stableKey);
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
        password: password,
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
        _allMasks.clear();
        _allMasks.addAll(savedMasks);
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
        _needsPassword = false;
        _isEncryptedPdf = handle.isEncrypted || (password != null && password.isNotEmpty);
        _sessionPassword = (password != null && password.isNotEmpty) ? password : null;
        _passwordError = null;
        _unlockingPassword = false;
        _errorMessage = null;
        _loading = false;
      });
      _passwordCtrl.clear();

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
    } on PdfAuthException catch (e) {
      if (!mounted) return;
      final t = ref.read(stringsProvider);
      setState(() {
        _loading = false;
        _unlockingPassword = false;
        _needsPassword = true;
        _isEncryptedPdf = true;
        _errorMessage = null;
        _passwordError = e.isInvalidPassword ? t.pdfPasswordIncorrect : null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _unlockingPassword = false;
        _errorMessage = e.toString();
      });
    }
  }

  Future<void> _submitPassword(AppStrings t) async {
    final pwd = _passwordCtrl.text;
    if (pwd.isEmpty) {
      setState(() => _passwordError = t.pdfPasswordEmpty);
      return;
    }
    setState(() {
      _unlockingPassword = true;
      _passwordError = null;
    });
    await _initDocument(password: pwd);
  }

  // ----- Zoom (Two-Finger Pinch + 3-Step Focal-Point Double-Tap) -----

  void _handleDoubleTapZoom() {
    if (_annotateMode || _maskMode) return;
    final currentMatrix = _transformCtrl.value.clone();
    final curScale = currentMatrix.getMaxScaleOnAxis();

    int nextStep;
    if (curScale < 0.96) {
      nextStep = 0;
    } else if (curScale < 1.5) {
      nextStep = 1;
    } else if (curScale < 3.0) {
      nextStep = 2;
    } else if (curScale < 6.0) {
      nextStep = 3;
    } else {
      nextStep = 0;
    }
    final double targetScale = _doubleTapSteps[nextStep];

    Matrix4 targetMatrix;
    if (targetScale <= 1.01) {
      targetMatrix = Matrix4.identity();
    } else {
      final focal = _doubleTapLocalPos ??
          Offset(_lastViewportWidth / 2, _lastViewportHeight / 2);
      final inv = Matrix4.inverted(currentMatrix);
      final scenePoint = MatrixUtils.transformPoint(inv, focal);
      double tx = focal.dx - (scenePoint.dx * targetScale);
      double ty = focal.dy - (scenePoint.dy * targetScale);
      final minTx = _lastViewportWidth * (1.0 - targetScale);
      final minTy = _lastViewportHeight * (1.0 - targetScale);
      tx = tx.clamp(minTx, 0.0);
      ty = ty.clamp(minTy, 0.0);
      targetMatrix = Matrix4.identity()
        ..setEntry(0, 0, targetScale)
        ..setEntry(1, 1, targetScale)
        ..setEntry(0, 3, tx)
        ..setEntry(1, 3, ty);
    }

    _zoomAnim = Matrix4Tween(begin: currentMatrix, end: targetMatrix).animate(
      CurvedAnimation(parent: _zoomAnimCtrl, curve: Curves.easeOutCubic),
    );
    _zoomAnimCtrl.forward(from: 0.0);
  }

  void _resetZoomToFit() {
    final currentMatrix = _transformCtrl.value.clone();
    _zoomAnim = Matrix4Tween(
      begin: currentMatrix,
      end: Matrix4.identity(),
    ).animate(
      CurvedAnimation(parent: _zoomAnimCtrl, curve: Curves.easeOutCubic),
    );
    _zoomAnimCtrl.forward(from: 0.0);
  }

  void _onTransformChanged() {
    final scale = _transformCtrl.value.getMaxScaleOnAxis();
    final prevScale = _zoomScale;
    final wasZoomed = (prevScale - 1.0).abs() > 0.02;
    final isZoomed = (scale - 1.0).abs() > 0.02;
    final wasBadge = (prevScale - 1.0).abs() > 0.03;
    final isBadge = (scale - 1.0).abs() > 0.03;
    _zoomScale = scale;
    if ((wasZoomed != isZoomed ||
            wasBadge != isBadge ||
            (isBadge && (scale - prevScale).abs() > 0.02)) &&
        mounted) {
      setState(() {});
    }
    if (scale > 1.45) {
      _scheduleHiResUpgrade(_currentPage);
    }
  }

  void _scheduleHiResUpgrade(int pageIndex) {
    _hiResDebounce?.cancel();
    _hiResDebounce = Timer(const Duration(milliseconds: 240), () {
      if (!mounted || _zoomScale <= 1.45) return;
      unawaited(_loadHiResPage(pageIndex));
    });
  }

  // ----- Layout & Vertical Scroll -----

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
      if (_zoomScale > 1.45) {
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
        _inFlightHiRes.contains(pageIndex)) {
      return;
    }
    final targetW = math.min(
      4096,
      (_lastBaseRenderWidth * _zoomScale.clamp(1.6, 3.2)).round(),
    );
    final prevW = _hiResWidthCache[pageIndex];
    if (prevW != null && prevW >= targetW - 120 && _hiResCache.containsKey(pageIndex)) {
      return;
    }
    _inFlightHiRes.add(pageIndex);
    try {
      final bytes = await MediaLibraryBridge.instance
          .renderPdfPagePng(doc.docId, pageIndex, widthPx: targetW);
      if (bytes != null && mounted && _doc?.docId == doc.docId) {
        _putInLru(_hiResCache, pageIndex, bytes, maxEntries: 2);
        _hiResWidthCache[pageIndex] = targetW;
        _hiResWidthCache.removeWhere((k, _) => !_hiResCache.containsKey(k));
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
      MediaLibraryService.instance
          .saveLastPdfScroll(_item.stableKey, safe, offset),
    );
  }

  // ----- Offline-First PDF Text Search + On-Demand On-Device ML Kit OCR -----

  void _jumpToHit(PdfSearchHit hit, {bool animate = true}) {
    if (_pageCount <= 0) return;
    final safe = hit.pageIndex.clamp(0, _pageCount - 1);
    final pageTop = _offsetForPage(safe);
    final pageBox = _pageDisplaySize(safe, _lastViewportWidth);
    final focusY = hit.rects.isNotEmpty
        ? ((hit.rects.first.top + hit.rects.first.bottom) / 2.0)
        : (hit.focusY ?? 0.25);
    final desiredOffset = pageTop +
        (focusY * pageBox.height) -
        (_lastViewportHeight * 0.38);

    setState(() {
      _currentPage = safe;
      _activeInkPage = safe;
    });
    _ensurePageLoaded(safe);
    _prefetchNeighbors(safe);

    if (_scrollCtrl.hasClients) {
      final clamped = desiredOffset.clamp(0.0, _scrollCtrl.position.maxScrollExtent);
      if (animate) {
        unawaited(
          _scrollCtrl.animateTo(
            clamped,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
          ),
        );
      } else {
        _scrollCtrl.jumpTo(clamped);
      }
    }

    // If user is currently zoomed in and we have exact match bounds, pan horizontally into focus too
    if (_zoomScale > 1.05 && hit.rects.isNotEmpty) {
      final r = hit.rects.first;
      final cxNorm = (r.left + r.right) / 2.0;
      final sceneX = _hPadding + (cxNorm * pageBox.width);
      final current = _transformCtrl.value.clone();
      final scale = current.getMaxScaleOnAxis();
      final minTx = _lastViewportWidth * (1.0 - scale);
      final targetTx =
          ((_lastViewportWidth / 2.0) - (sceneX * scale)).clamp(minTx, 0.0);
      current.setEntry(0, 3, targetTx);
      _transformCtrl.value = current;
    }

    unawaited(
      MediaLibraryService.instance
          .saveLastPdfScroll(_item.stableKey, safe, pageTop),
    );
  }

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
    if (!AppFlavorConfig.currentSpec.canEditAnyFile) {
      unawaited(
        launchFullAnyFileStudio(
          context,
          textDirection: Directionality.of(context),
          featureLabel: 'PDF Text Search',
        ),
      );
      return;
    }
    setState(() {
      _searching = true;
      _lastSearchQuery = q;
    });
    final res = await MediaLibraryBridge.instance.searchPdfText(
      docId: _doc?.docId,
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
      _jumpToHit(hits.first);
    }
  }

  Future<void> _handlePageLongPress(
    AppStrings t,
    int pageIdx,
    Offset localPos,
    Size pageSize,
  ) async {
    if (_annotateMode || _maskMode || _isDraggingMaskHandle || _pointerCount >= 2) {
      return;
    }
    if (!AppFlavorConfig.currentSpec.canEditAnyFile) {
      unawaited(
        launchFullAnyFileStudio(
          context,
          textDirection: t.textDirection,
          featureLabel: 'PDF Text Selection',
        ),
      );
      return;
    }
    final yNorm = (localPos.dy / math.max(1.0, pageSize.height)).clamp(0.0, 1.0);
    unawaited(HapticFeedback.selectionClick());

    final res = await MediaLibraryBridge.instance.extractPdfPageText(
      docId: _doc?.docId,
      filePath: _item.path.isNotEmpty ? _item.path : null,
      contentUri: _item.contentUri.isNotEmpty ? _item.contentUri : null,
      pageIndex: pageIdx,
      yNorm: yNorm,
    );
    if (!mounted) return;
    final fullText = ((res['text'] as String?) ?? '').trim();
    final paragraph = ((res['paragraph'] as String?) ?? '').trim();
    if (fullText.isEmpty && paragraph.isEmpty) {
      showTopForegroundNotice(
        context,
        message: t.pdfLongPressNoText,
        textDirection: t.textDirection,
        icon: Icons.text_snippet_outlined,
      );
      return;
    }

    final hasDistinctParagraph =
        paragraph.isNotEmpty && fullText.isNotEmpty && paragraph != fullText;
    bool showFull = !hasDistinctParagraph;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final bg = isDark ? const Color(0xFF141D19) : Colors.white;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final displayed = showFull
                ? (fullText.isNotEmpty ? fullText : paragraph)
                : (paragraph.isNotEmpty ? paragraph : fullText);
            return Directionality(
              textDirection: t.textDirection,
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(22)),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 10),
                      Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.withValues(alpha: 0.4),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 12, 6),
                        child: Row(
                          children: [
                            const Icon(Icons.select_all_rounded, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${t.pdfSelectTextTitle} • ${pageIdx + 1}',
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            FilledButton.icon(
                              onPressed: () async {
                                await Clipboard.setData(
                                  ClipboardData(text: displayed),
                                );
                                if (!mounted) return;
                                showTopForegroundNotice(
                                  context,
                                  message: t.pdfCopiedNotice,
                                  textDirection: t.textDirection,
                                  icon: Icons.check_circle_outline_rounded,
                                );
                              },
                              icon: const Icon(Icons.copy_rounded, size: 15),
                              label: Text(
                                t.pdfCopyAllBtn,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (hasDistinctParagraph)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: Row(
                            children: [
                              ChoiceChip(
                                selected: !showFull,
                                label: Text(
                                  t.pdfShowParagraphBtn,
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                                onSelected: (_) =>
                                    setSheetState(() => showFull = false),
                              ),
                              const SizedBox(width: 8),
                              ChoiceChip(
                                selected: showFull,
                                label: Text(
                                  t.pdfShowFullPageBtn,
                                  style: const TextStyle(fontSize: 11.5),
                                ),
                                onSelected: (_) =>
                                    setSheetState(() => showFull = true),
                              ),
                            ],
                          ),
                        ),
                      const Divider(height: 1),
                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
                          child: Align(
                            alignment: Alignment.topLeft,
                            child: SelectableText(
                              displayed,
                              style: const TextStyle(
                                fontSize: 14.5,
                                height: 1.55,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _stepSearchHit(int delta) {
    if (_searchHits.isEmpty) return;
    final next =
        (_activeSearchIdx + delta + _searchHits.length) % _searchHits.length;
    setState(() => _activeSearchIdx = next);
    _jumpToHit(_searchHits[next]);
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

  Future<bool> _saveAppOnlyLocal(AppStrings t) async {
    _draftSaveDebounce?.cancel();
    await MediaLibraryService.instance.clearInkDraft(_item.stableKey);
    final pagesToSave = Set<int>.from(_allStrokes.keys);
    for (final p in pagesToSave) {
      await MediaLibraryService.instance
          .savePageStrokes(_item.stableKey, p, _allStrokes[p] ?? const []);
    }
    _persistMasks();
    if (mounted) {
      setState(() => _hasUnsavedEdits = false);
      showTopForegroundNotice(
        context,
        message: t.pdfSavedAppOnlyNotice,
        textDirection: t.textDirection,
        icon: Icons.bookmark_added_rounded,
      );
    }
    return true;
  }

  Future<bool> _saveFlattenedPdf(AppStrings t) async {
    if (!AppFlavorConfig.currentSpec.canEditAnyFile) {
      await launchFullAnyFileStudio(
        context,
        textDirection: t.textDirection,
        featureLabel: 'Save Flattened PDF',
      );
      return false;
    }
    if (kIsWeb) {
      if (_item.webBytes != null && _item.webBytes!.isNotEmpty) {
        final mode = await showSaveOriginalOrDuplicateDialog(
          context,
          strings: t,
          allowAppOnly: true,
        );
        if (mode == SaveTargetMode.cancel || !mounted) return false;
        if (mode == SaveTargetMode.appOnly) {
          return _saveAppOnlyLocal(t);
        }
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
          _persistMasks();
          if (mounted) setState(() => _hasUnsavedEdits = false);
        }
        return res.saved;
      }
      final mode = await showSaveOriginalOrDuplicateDialog(
        context,
        strings: t,
        allowAppOnly: true,
      );
      if (mode == SaveTargetMode.appOnly && mounted) {
        return _saveAppOnlyLocal(t);
      }
      return false;
    }

    final mode = await showSaveOriginalOrDuplicateDialog(
      context,
      strings: t,
      allowAppOnly: true,
    );
    if (mode == SaveTargetMode.cancel || !mounted) return false;
    if (mode == SaveTargetMode.appOnly) {
      return _saveAppOnlyLocal(t);
    }

    final payload = <String, dynamic>{};
    _allStrokes.forEach((pageIdx, list) {
      final visible = list.where((s) => !s.hidden && s.points.isNotEmpty).toList();
      if (visible.isNotEmpty) {
        payload[pageIdx.toString()] =
            visible.map((s) => s.toNativeJson()).toList();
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
    for (int idx = 0; idx < current.length; idx++) {
      final s = current[idx];
      if (_isPdfLayerLocked(_strokeLayerKey(pageIndex, idx))) {
        kept.add(s);
        continue;
      }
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

  Future<void> _clearPageInk(AppStrings t) async {
    final p = _activeInkPage;
    final count = _strokesFor(p).length;
    if (count == 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: t.textDirection,
        child: AlertDialog(
          title: Text(t.pdfClearInkConfirmTitle(count)),
          content: Text(t.pdfClearInkConfirmBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t.pdfClearConfirmCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t.pdfClearConfirmAction),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _allStrokes[p] = const [];
      _redoStacks.remove(p);
    });
    _markDirty();
  }

  // ----- Interactive Mask / Reveal Tool (Question Paper Valuation) -----

  List<PdfMaskItem> _masksFor(int pageIndex) =>
      _allMasks[pageIndex] ?? const [];

  void _persistMasks() {
    unawaited(
      MediaLibraryService.instance.saveDocumentMasks(_item.stableKey, _allMasks),
    );
  }

  void _onMaskStart(int pageIndex, Offset localPos, Size pageBox) {
    final norm = Offset(
      (localPos.dx / math.max(1.0, pageBox.width)).clamp(0.0, 1.0),
      (localPos.dy / math.max(1.0, pageBox.height)).clamp(0.0, 1.0),
    );
    if (_maskEraserMode) {
      _eraseMaskAt(pageIndex, norm);
      return;
    }
    final id = 'mk_${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _draftMaskPage = pageIndex;
      _draftMaskStartNorm = norm;
      if (_maskKind == PdfMaskKind.rect) {
        _draftMask = PdfMaskItem(
          id: id,
          kind: PdfMaskKind.rect,
          style: _maskStyle,
          colorValue: _maskColor.toARGB32(),
          left: norm.dx,
          top: norm.dy,
          right: norm.dx,
          bottom: norm.dy,
        );
      } else {
        _draftMask = PdfMaskItem(
          id: id,
          kind: PdfMaskKind.brush,
          style: _maskStyle,
          colorValue: _maskColor.toARGB32(),
          widthNorm: 0.055,
          points: [
            [norm.dx, norm.dy],
          ],
        );
      }
    });
  }

  void _onMaskUpdate(int pageIndex, Offset localPos, Size pageBox) {
    final norm = Offset(
      (localPos.dx / math.max(1.0, pageBox.width)).clamp(0.0, 1.0),
      (localPos.dy / math.max(1.0, pageBox.height)).clamp(0.0, 1.0),
    );
    if (_maskEraserMode) {
      _eraseMaskAt(pageIndex, norm);
      return;
    }
    final draft = _draftMask;
    if (draft == null || _draftMaskPage != pageIndex) return;
    if (draft.kind == PdfMaskKind.rect) {
      final start = _draftMaskStartNorm ?? norm;
      setState(() {
        _draftMask = draft.copyWith(
          left: start.dx,
          top: start.dy,
          right: norm.dx,
          bottom: norm.dy,
        );
      });
    } else {
      final last = draft.points.last;
      final dx = last[0] - norm.dx;
      final dy = last[1] - norm.dy;
      if (dx * dx + dy * dy < 0.00004) return;
      setState(() {
        _draftMask = draft.copyWith(
          points: [
            ...draft.points,
            [norm.dx, norm.dy],
          ],
        );
      });
    }
  }

  void _onMaskEnd() {
    final draft = _draftMask;
    final pageIdx = _draftMaskPage;
    if (draft == null || pageIdx == null) return;
    bool valid = false;
    if (draft.kind == PdfMaskKind.rect) {
      final w = (draft.right - draft.left).abs();
      final h = (draft.bottom - draft.top).abs();
      valid = w >= 0.025 && h >= 0.015;
    } else {
      valid = draft.points.length >= 2;
    }
    setState(() {
      if (valid) {
        _allMasks[pageIdx] = [..._masksFor(pageIdx), draft];
      }
      _draftMask = null;
      _draftMaskPage = null;
      _draftMaskStartNorm = null;
    });
    if (valid) _persistMasks();
  }

  void _toggleSingleMaskReveal(int pageIndex, String maskId) {
    final list = _masksFor(pageIndex);
    final updated = list
        .map((m) => m.id == maskId ? m.copyWith(revealed: !m.revealed) : m)
        .toList();
    setState(() => _allMasks[pageIndex] = updated);
    _persistMasks();
  }

  void _setAllPageMasksRevealed(int pageIndex, bool revealed) {
    final list = _masksFor(pageIndex);
    if (list.isEmpty) return;
    setState(() {
      _allMasks[pageIndex] =
          list.map((m) => m.copyWith(revealed: revealed)).toList();
    });
    _persistMasks();
  }

  void _eraseMaskAt(int pageIndex, Offset norm) {
    final list = _masksFor(pageIndex);
    if (list.isEmpty) return;
    final kept = <PdfMaskItem>[];
    bool removed = false;
    for (final m in list) {
      if (_isPdfLayerLocked(_maskLayerKey(pageIndex, m.id))) {
        kept.add(m);
        continue;
      }
      final b = m.normalizedBounds.inflate(0.015);
      if (b.contains(norm)) {
        removed = true;
      } else {
        kept.add(m);
      }
    }
    if (removed) {
      setState(() => _allMasks[pageIndex] = kept);
      _persistMasks();
    }
  }

  void _clearMaskSelection() {
    if (_selectedMaskId != null || _isDraggingMaskHandle) {
      setState(() {
        _selectedMaskId = null;
        _selectedMaskPage = null;
        _isDraggingMaskHandle = false;
        _maskDragLastNorm = null;
      });
    }
  }

  void _selectMask(int pageIndex, String maskId) {
    setState(() {
      _selectedMaskId = maskId;
      _selectedMaskPage = pageIndex;
    });
  }

  void _resizeOrMoveSelectedMask(
    int pageIndex,
    String maskId,
    _MaskHandle handle,
    Offset deltaNorm,
  ) {
    const double minW = 0.04;
    const double minH = 0.025;
    final list = _masksFor(pageIndex);
    final idx = list.indexWhere((m) => m.id == maskId);
    if (idx < 0) return;
    final current = list[idx];
    if (current.kind != PdfMaskKind.rect) return;
    final b = current.normalizedBounds;
    double l = b.left;
    double t = b.top;
    double r = b.right;
    double bt = b.bottom;

    switch (handle) {
      case _MaskHandle.move:
        final w = r - l;
        final h = bt - t;
        l = (l + deltaNorm.dx).clamp(0.0, 1.0 - w);
        t = (t + deltaNorm.dy).clamp(0.0, 1.0 - h);
        r = l + w;
        bt = t + h;
      case _MaskHandle.left:
        l = (l + deltaNorm.dx).clamp(0.0, r - minW);
      case _MaskHandle.right:
        r = (r + deltaNorm.dx).clamp(l + minW, 1.0);
      case _MaskHandle.top:
        t = (t + deltaNorm.dy).clamp(0.0, bt - minH);
      case _MaskHandle.bottom:
        bt = (bt + deltaNorm.dy).clamp(t + minH, 1.0);
      case _MaskHandle.topLeft:
        l = (l + deltaNorm.dx).clamp(0.0, r - minW);
        t = (t + deltaNorm.dy).clamp(0.0, bt - minH);
      case _MaskHandle.topRight:
        r = (r + deltaNorm.dx).clamp(l + minW, 1.0);
        t = (t + deltaNorm.dy).clamp(0.0, bt - minH);
      case _MaskHandle.bottomLeft:
        l = (l + deltaNorm.dx).clamp(0.0, r - minW);
        bt = (bt + deltaNorm.dy).clamp(t + minH, 1.0);
      case _MaskHandle.bottomRight:
        r = (r + deltaNorm.dx).clamp(l + minW, 1.0);
        bt = (bt + deltaNorm.dy).clamp(t + minH, 1.0);
    }

    final updated = List<PdfMaskItem>.from(list);
    updated[idx] = current.copyWith(left: l, top: t, right: r, bottom: bt);
    setState(() => _allMasks[pageIndex] = updated);
  }

  void _undoMask() {
    final list = _masksFor(_currentPage);
    if (list.isEmpty) return;
    final removedId = list.last.id;
    setState(() {
      _allMasks[_currentPage] = list.sublist(0, list.length - 1);
      if (_selectedMaskId == removedId) {
        _selectedMaskId = null;
        _selectedMaskPage = null;
      }
    });
    _persistMasks();
  }

  Future<void> _clearPageMasks(AppStrings t) async {
    final list = _masksFor(_currentPage);
    if (list.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: t.textDirection,
        child: AlertDialog(
          title: Text(t.pdfClearMasksConfirmTitle(list.length)),
          content: Text(t.pdfClearMasksConfirmBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(t.pdfClearConfirmCancel),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(t.pdfClearConfirmAction),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _allMasks.remove(_currentPage);
      if (_selectedMaskPage == _currentPage) {
        _selectedMaskId = null;
        _selectedMaskPage = null;
      }
    });
    _persistMasks();
  }

  Future<void> _showLayersSheet(AppStrings t) async {
    final Set<int> expandedPages = {_currentPage};
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            final bg = isDark ? const Color(0xFF141D19) : Colors.white;
            final pageSet = <int>{};
            _allMasks.forEach((p, list) {
              if (list.isNotEmpty) pageSet.add(p);
            });
            _allStrokes.forEach((p, list) {
              if (list.isNotEmpty) pageSet.add(p);
            });
            final pages = pageSet.toList()..sort();

            int totalAllMasks = 0;
            int totalAllStrokes = 0;
            for (final p in pages) {
              totalAllMasks += _masksFor(p).length;
              totalAllStrokes += _strokesFor(p).length;
            }
            final totalLayersAll = totalAllMasks + totalAllStrokes;

            Future<void> renameMask(int pIdx, int idx, PdfMaskItem m) async {
              final defName = '${t.pdfLayerDefaultMask} ${idx + 1}';
              final res = await showMediaRenameDialog(
                ctx,
                strings: t,
                title: t.pdfLayerRenameTitle,
                currentName: (m.name != null && m.name!.isNotEmpty)
                    ? m.name!
                    : defName,
              );
              if (res == null || res.trim().isEmpty || !mounted) return;
              final list = List<PdfMaskItem>.from(_masksFor(pIdx));
              if (idx < 0 || idx >= list.length) return;
              list[idx] = list[idx].copyWith(name: res.trim());
              setState(() => _allMasks[pIdx] = list);
              setSheetState(() {});
              _persistMasks();
            }

            Future<bool> confirmDeleteLayer(String layerName) async {
              final res = await showDialog<bool>(
                context: ctx,
                builder: (dCtx) => Directionality(
                  textDirection: t.textDirection,
                  child: AlertDialog(
                    title: Text(t.pdfLayerDeleteConfirmTitle(layerName)),
                    content: Text(t.pdfLayerDeleteConfirmBody),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dCtx, false),
                        child: Text(t.pdfClearConfirmCancel),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFDC2626),
                        ),
                        onPressed: () => Navigator.pop(dCtx, true),
                        child: Text(t.pdfLayerDeleteAction),
                      ),
                    ],
                  ),
                ),
              );
              return res ?? false;
            }

            Future<bool> confirmClearPage(int pIdx) async {
              final res = await showDialog<bool>(
                context: ctx,
                builder: (dCtx) => Directionality(
                  textDirection: t.textDirection,
                  child: AlertDialog(
                    title: Text(t.pdfLayerClearPageConfirmTitle(pIdx + 1)),
                    content: Text(t.pdfLayerClearPageConfirmBody),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dCtx, false),
                        child: Text(t.pdfClearConfirmCancel),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFDC2626),
                        ),
                        onPressed: () => Navigator.pop(dCtx, true),
                        child: Text(t.pdfLayerDeleteAction),
                      ),
                    ],
                  ),
                ),
              );
              return res ?? false;
            }

            Future<void> renameStroke(
              int pIdx,
              int idx,
              PdfPageStroke s,
            ) async {
              final defName = s.tool == PdfInkTool.highlighter
                  ? '${t.pdfLayerDefaultHighlighter} ${idx + 1}'
                  : '${t.pdfLayerDefaultPen} ${idx + 1}';
              final res = await showMediaRenameDialog(
                ctx,
                strings: t,
                title: t.pdfLayerRenameTitle,
                currentName: (s.name != null && s.name!.isNotEmpty)
                    ? s.name!
                    : defName,
              );
              if (res == null || res.trim().isEmpty || !mounted) return;
              final list = List<PdfPageStroke>.from(_strokesFor(pIdx));
              if (idx < 0 || idx >= list.length) return;
              list[idx] = list[idx].copyWith(name: res.trim());
              setState(() => _allStrokes[pIdx] = list);
              setSheetState(() {});
              _markDirty();
            }

            return Directionality(
              textDirection: t.textDirection,
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.78,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(22)),
                ),
                child: SafeArea(
                  top: false,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 10),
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
                            const Icon(Icons.layers_rounded, size: 20),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                t.pdfLayersLabel,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (totalLayersAll > 0)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF047857)
                                      .withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '${totalAllMasks}M • ${totalAllStrokes}P',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF047857),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      if (pages.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 36,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.layers_clear_rounded,
                                size: 38,
                                color: Colors.grey.shade500,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                t.pdfLayerEmptyAll,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.grey.shade600,
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        Flexible(
                          child: ListView(
                            shrinkWrap: true,
                            padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
                            children: [
                              for (final pIdx in pages) ...[
                                () {
                                  final masks = _masksFor(pIdx);
                                  final strokes = _strokesFor(pIdx);
                                  final isCurrent = pIdx == _currentPage;
                                  final isExpanded =
                                      expandedPages.contains(pIdx);
                                  final anyMaskRevealed =
                                      masks.any((m) => m.revealed);
                                  final allMasksRevealed = masks.isNotEmpty &&
                                      masks.every((m) => m.revealed);
                                  final allStrokesHidden =
                                      strokes.isNotEmpty &&
                                          strokes.every((s) => s.hidden);

                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    decoration: BoxDecoration(
                                      color: isCurrent
                                          ? const Color(0xFF047857)
                                              .withValues(
                                              alpha: isDark ? 0.16 : 0.06,
                                            )
                                          : Colors.grey.withValues(
                                              alpha: isDark ? 0.10 : 0.05,
                                            ),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: isCurrent
                                            ? const Color(0xFF047857)
                                                .withValues(alpha: 0.45)
                                            : Colors.grey
                                                .withValues(alpha: 0.2),
                                      ),
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        InkWell(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          onTap: () => setSheetState(() {
                                            if (isExpanded) {
                                              expandedPages.remove(pIdx);
                                            } else {
                                              expandedPages.add(pIdx);
                                            }
                                          }),
                                          child: Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                              8,
                                              6,
                                              4,
                                              6,
                                            ),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  isExpanded
                                                      ? Icons
                                                          .keyboard_arrow_down_rounded
                                                      : Icons
                                                          .keyboard_arrow_right_rounded,
                                                  size: 20,
                                                ),
                                                const SizedBox(width: 4),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        t.pdfLayerPageHeading(
                                                          pIdx + 1,
                                                        ),
                                                        style: TextStyle(
                                                          fontSize: 13.5,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: isCurrent
                                                              ? (isDark
                                                                  ? const Color(
                                                                      0xFF6EE7B7,
                                                                    )
                                                                  : const Color(
                                                                      0xFF047857,
                                                                    ))
                                                              : null,
                                                        ),
                                                      ),
                                                      Text(
                                                        '${masks.length}M • ${strokes.length}P',
                                                        style: TextStyle(
                                                          fontSize: 10.5,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: Colors
                                                              .grey.shade600,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                // Separate Mask Eye button on header
                                                if (masks.isNotEmpty)
                                                  IconButton(
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    constraints:
                                                        const BoxConstraints(
                                                      minWidth: 34,
                                                      minHeight: 34,
                                                    ),
                                                    tooltip: t
                                                        .pdfLayerMasksCountTooltip(
                                                      masks.length,
                                                    ),
                                                    icon: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                          allMasksRevealed
                                                              ? Icons
                                                                  .visibility_rounded
                                                              : anyMaskRevealed
                                                                  ? Icons
                                                                      .remove_red_eye_outlined
                                                                  : Icons
                                                                      .visibility_off_rounded,
                                                          size: 16,
                                                          color:
                                                              allMasksRevealed
                                                                  ? const Color(
                                                                      0xFF047857,
                                                                    )
                                                                  : const Color(
                                                                      0xFF0284C7,
                                                                    ),
                                                        ),
                                                        const SizedBox(
                                                          width: 1,
                                                        ),
                                                        const Text(
                                                          'M',
                                                          style: TextStyle(
                                                            fontSize: 8.5,
                                                            fontWeight:
                                                                FontWeight.w900,
                                                            color: Color(
                                                              0xFF0284C7,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    onPressed: () {
                                                      final revealAll =
                                                          !allMasksRevealed;
                                                      setState(() {
                                                        _allMasks[pIdx] = masks
                                                            .map(
                                                              (m) => m.copyWith(
                                                                revealed:
                                                                    revealAll,
                                                              ),
                                                            )
                                                            .toList();
                                                      });
                                                      setSheetState(() {});
                                                      _persistMasks();
                                                    },
                                                  ),
                                                // Separate Pen Eye button on header
                                                if (strokes.isNotEmpty)
                                                  IconButton(
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    constraints:
                                                        const BoxConstraints(
                                                      minWidth: 34,
                                                      minHeight: 34,
                                                    ),
                                                    tooltip: t
                                                        .pdfLayerPensCountTooltip(
                                                      strokes.length,
                                                    ),
                                                    icon: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                          allStrokesHidden
                                                              ? Icons
                                                                  .visibility_off_rounded
                                                              : Icons
                                                                  .visibility_rounded,
                                                          size: 16,
                                                          color:
                                                              allStrokesHidden
                                                                  ? Colors.grey
                                                                  : const Color(
                                                                      0xFF047857,
                                                                    ),
                                                        ),
                                                        const SizedBox(
                                                          width: 1,
                                                        ),
                                                        const Text(
                                                          'P',
                                                          style: TextStyle(
                                                            fontSize: 8.5,
                                                            fontWeight:
                                                                FontWeight.w900,
                                                            color: Color(
                                                              0xFF047857,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                    onPressed: () {
                                                      final showAll =
                                                          allStrokesHidden;
                                                      setState(() {
                                                        _allStrokes[pIdx] =
                                                            strokes
                                                                .map(
                                                                  (s) => s
                                                                      .copyWith(
                                                                    hidden:
                                                                        !showAll,
                                                                  ),
                                                                )
                                                                .toList();
                                                      });
                                                      setSheetState(() {});
                                                      _markDirty();
                                                    },
                                                  ),
                                                // Jump / Edit page
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  constraints:
                                                      const BoxConstraints(
                                                    minWidth: 32,
                                                    minHeight: 32,
                                                  ),
                                                  tooltip:
                                                      t.pdfLayerJumpEditTooltip,
                                                  icon: const Icon(
                                                    Icons.open_in_new_rounded,
                                                    size: 16,
                                                  ),
                                                  onPressed: () {
                                                    Navigator.pop(ctx);
                                                    _jumpToPage(pIdx);
                                                  },
                                                ),
                                                // Delete all layers on this page
                                                IconButton(
                                                  visualDensity:
                                                      VisualDensity.compact,
                                                  constraints:
                                                      const BoxConstraints(
                                                    minWidth: 32,
                                                    minHeight: 32,
                                                  ),
                                                  tooltip: t.pdfLayerDelete,
                                                  icon: const Icon(
                                                    Icons
                                                        .delete_outline_rounded,
                                                    size: 17,
                                                    color: Color(0xFFDC2626),
                                                  ),
                                                  onPressed: () async {
                                                    final ok =
                                                        await confirmClearPage(
                                                      pIdx,
                                                    );
                                                    if (!ok || !mounted) return;
                                                    final hadMasks =
                                                        _masksFor(pIdx)
                                                            .isNotEmpty;
                                                    final hadStrokes =
                                                        _strokesFor(pIdx)
                                                            .isNotEmpty;
                                                    setState(() {
                                                      _allMasks[pIdx] = [];
                                                      _allStrokes[pIdx] = [];
                                                      _redoStacks.remove(pIdx);
                                                      if (_selectedMaskPage ==
                                                          pIdx) {
                                                        _selectedMaskId = null;
                                                        _selectedMaskPage =
                                                            null;
                                                      }
                                                    });
                                                    setSheetState(() {});
                                                    if (hadMasks) {
                                                      _persistMasks();
                                                    }
                                                    if (hadStrokes) {
                                                      _markDirty();
                                                    }
                                                  },
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        if (isExpanded) ...[
                                          const Divider(height: 1),
                                          Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                              10,
                                              6,
                                              10,
                                              8,
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                if (masks.isNotEmpty) ...[
                                                  Padding(
                                                    padding: const EdgeInsets
                                                        .fromLTRB(4, 2, 4, 4),
                                                    child: Text(
                                                      '${t.pdfLayersMasksSection} (${masks.length})',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: Colors
                                                            .grey.shade600,
                                                      ),
                                                    ),
                                                  ),
                                                  for (int i = 0;
                                                      i < masks.length;
                                                      i++)
                                                    () {
                                                      final m = masks[i];
                                                      final label = (m.name !=
                                                                  null &&
                                                              m
                                                                  .name!
                                                                  .isNotEmpty)
                                                          ? m.name!
                                                          : '${t.pdfLayerDefaultMask} ${i + 1}';
                                                      final isSelected =
                                                          _selectedMaskId ==
                                                              m.id;
                                                      return Container(
                                                        margin: const EdgeInsets
                                                            .only(bottom: 5),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: isSelected
                                                              ? const Color(
                                                                  0xFF38BDF8,
                                                                ).withValues(
                                                                  alpha: 0.14,
                                                                )
                                                              : Colors.grey
                                                                  .withValues(
                                                                  alpha: 0.08,
                                                                ),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(10),
                                                          border: isSelected
                                                              ? Border.all(
                                                                  color: const Color(
                                                                    0xFF38BDF8,
                                                                  ),
                                                                )
                                                              : null,
                                                        ),
                                                        child: ListTile(
                                                          dense: true,
                                                          contentPadding:
                                                              const EdgeInsets
                                                                  .fromLTRB(
                                                            10,
                                                            0,
                                                            2,
                                                            0,
                                                          ),
                                                          onTap: m.kind ==
                                                                  PdfMaskKind
                                                                      .rect
                                                              ? () {
                                                                  Navigator.pop(
                                                                    ctx,
                                                                  );
                                                                  _jumpToPage(
                                                                    pIdx,
                                                                  );
                                                                  _selectMask(
                                                                    pIdx,
                                                                    m.id,
                                                                  );
                                                                }
                                                              : () {
                                                                  Navigator.pop(
                                                                    ctx,
                                                                  );
                                                                  _jumpToPage(
                                                                    pIdx,
                                                                  );
                                                                },
                                                          leading: Container(
                                                            width: 28,
                                                            height: 28,
                                                            decoration:
                                                                BoxDecoration(
                                                              color: Color(
                                                                m.colorValue,
                                                              ),
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                7,
                                                              ),
                                                              border:
                                                                  Border.all(
                                                                color: Colors
                                                                    .grey
                                                                    .withValues(
                                                                  alpha: 0.4,
                                                                ),
                                                              ),
                                                            ),
                                                            child: Icon(
                                                              m.style ==
                                                                      PdfMaskStyle
                                                                          .solid
                                                                  ? Icons
                                                                      .rectangle_rounded
                                                                  : Icons
                                                                      .blur_on_rounded,
                                                              size: 14,
                                                              color: Color(
                                                                        m.colorValue,
                                                                      ).computeLuminance() >
                                                                      0.6
                                                                  ? Colors
                                                                      .black87
                                                                  : Colors
                                                                      .white,
                                                            ),
                                                          ),
                                                          title: Text(
                                                            label,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style:
                                                                const TextStyle(
                                                              fontSize: 12.5,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                          ),
                                                          subtitle: Text(
                                                            '${m.kind == PdfMaskKind.rect ? t.pdfLblBox : t.pdfLblBrush} • ${m.style == PdfMaskStyle.solid ? t.pdfMaskSolid : t.pdfMaskBlur}',
                                                            style:
                                                                const TextStyle(
                                                              fontSize: 10,
                                                            ),
                                                          ),
                                                          trailing: Row(
                                                            mainAxisSize:
                                                                MainAxisSize
                                                                    .min,
                                                            children: [
                                                              IconButton(
                                                                visualDensity:
                                                                    VisualDensity
                                                                        .compact,
                                                                tooltip: t
                                                                    .pdfLayerRenameTitle,
                                                                icon:
                                                                    const Icon(
                                                                  Icons
                                                                      .edit_rounded,
                                                                  size: 16,
                                                                ),
                                                                onPressed: () =>
                                                                    unawaited(
                                                                  renameMask(
                                                                    pIdx,
                                                                    i,
                                                                    m,
                                                                  ),
                                                                ),
                                                              ),
                                                              IconButton(
                                                                visualDensity:
                                                                    VisualDensity
                                                                        .compact,
                                                                tooltip: m
                                                                        .revealed
                                                                    ? t.pdfMaskHideOne
                                                                    : t.pdfMaskRevealOne,
                                                                icon: Icon(
                                                                  m.revealed
                                                                      ? Icons
                                                                          .visibility_rounded
                                                                      : Icons
                                                                          .visibility_off_rounded,
                                                                  size: 17,
                                                                  color: m
                                                                          .revealed
                                                                      ? const Color(
                                                                          0xFF047857,
                                                                        )
                                                                      : const Color(
                                                                          0xFF0284C7,
                                                                        ),
                                                                ),
                                                                onPressed: () {
                                                                  _toggleSingleMaskReveal(
                                                                    pIdx,
                                                                    m.id,
                                                                  );
                                                                  setSheetState(
                                                                    () {},
                                                                  );
                                                                },
                                                              ),
                                                              IconButton(
                                                                visualDensity:
                                                                    VisualDensity
                                                                        .compact,
                                                                tooltip: _isPdfLayerLocked(_maskLayerKey(pIdx, m.id))
                                                                    ? 'Unlock'
                                                                    : 'Lock',
                                                                icon: Icon(
                                                                  _isPdfLayerLocked(_maskLayerKey(pIdx, m.id))
                                                                      ? Icons.lock_rounded
                                                                      : Icons.lock_open_rounded,
                                                                  size: 16,
                                                                  color: _isPdfLayerLocked(_maskLayerKey(pIdx, m.id))
                                                                      ? const Color(0xFFD97706)
                                                                      : Colors.grey.shade600,
                                                                ),
                                                                onPressed: () async {
                                                                  final updated = await FileLayerPrefsService
                                                                      .instance
                                                                      .toggleLock(
                                                                    _item.stableKey,
                                                                    _maskLayerKey(pIdx, m.id),
                                                                  );
                                                                  if (!mounted) return;
                                                                  setState(() => _layerPrefs = updated);
                                                                  setSheetState(() {});
                                                                },
                                                              ),
                                                              IconButton(
                                                                visualDensity:
                                                                    VisualDensity
                                                                        .compact,
                                                                tooltip: t
                                                                    .pdfLayerDelete,
                                                                icon:
                                                                    Icon(
                                                                  Icons
                                                                      .delete_outline_rounded,
                                                                  size: 17,
                                                                  color: _isPdfLayerLocked(_maskLayerKey(pIdx, m.id))
                                                                      ? Colors.grey.shade400
                                                                      : const Color(
                                                                          0xFFDC2626,
                                                                        ),
                                                                ),
                                                                onPressed:
                                                                    () async {
                                                                  if (_isPdfLayerLocked(_maskLayerKey(pIdx, m.id))) {
                                                                    showTopForegroundNotice(
                                                                      context,
                                                                      message: 'Layer is locked. Unlock it first.',
                                                                      textDirection: t.textDirection,
                                                                      icon: Icons.lock_rounded,
                                                                    );
                                                                    return;
                                                                  }
                                                                  final ok =
                                                                      await confirmDeleteLayer(
                                                                    label,
                                                                  );
                                                                  if (!ok ||
                                                                      !mounted) {
                                                                    return;
                                                                  }
                                                                  final updated =
                                                                      List<PdfMaskItem>.from(
                                                                    _masksFor(
                                                                      pIdx,
                                                                    ),
                                                                  );
                                                                  if (i < 0 ||
                                                                      i >=
                                                                          updated
                                                                              .length) {
                                                                    return;
                                                                  }
                                                                  updated
                                                                      .removeAt(
                                                                    i,
                                                                  );
                                                                  setState(() {
                                                                    _allMasks[
                                                                        pIdx] =
                                                                        updated;
                                                                    if (_selectedMaskId ==
                                                                        m.id) {
                                                                      _selectedMaskId =
                                                                          null;
                                                                      _selectedMaskPage =
                                                                          null;
                                                                    }
                                                                  });
                                                                  setSheetState(
                                                                    () {},
                                                                  );
                                                                  _persistMasks();
                                                                },
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                      );
                                                    }(),
                                                ],
                                                if (strokes.isNotEmpty) ...[
                                                  Padding(
                                                    padding: const EdgeInsets
                                                        .fromLTRB(4, 6, 4, 4),
                                                    child: Text(
                                                      '${t.pdfLayersDrawingsSection} (${strokes.length})',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontWeight:
                                                            FontWeight.w800,
                                                        color: Colors
                                                            .grey.shade600,
                                                      ),
                                                    ),
                                                  ),
                                                  for (int i = 0;
                                                      i < strokes.length;
                                                      i++)
                                                    () {
                                                      final s = strokes[i];
                                                      final isHl = s.tool ==
                                                          PdfInkTool
                                                              .highlighter;
                                                      final label = (s.name !=
                                                                  null &&
                                                              s
                                                                  .name!
                                                                  .isNotEmpty)
                                                          ? s.name!
                                                          : '${isHl ? t.pdfLayerDefaultHighlighter : t.pdfLayerDefaultPen} ${i + 1}';
                                                      return Container(
                                                        margin: const EdgeInsets
                                                            .only(bottom: 5),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: Colors.grey
                                                              .withValues(
                                                            alpha: 0.08,
                                                          ),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(10),
                                                        ),
                                                        child: ListTile(
                                                          dense: true,
                                                          contentPadding:
                                                              const EdgeInsets
                                                                  .fromLTRB(
                                                            10,
                                                            0,
                                                            2,
                                                            0,
                                                          ),
                                                          onTap: () {
                                                            Navigator.pop(ctx);
                                                            _jumpToPage(pIdx);
                                                          },
                                                          leading: Container(
                                                            width: 28,
                                                            height: 28,
                                                            decoration:
                                                                BoxDecoration(
                                                              color: Color(
                                                                s.colorValue,
                                                              ).withValues(
                                                                alpha: isHl
                                                                    ? 0.45
                                                                    : 1.0,
                                                              ),
                                                              borderRadius:
                                                                  BorderRadius
                                                                      .circular(
                                                                7,
                                                              ),
                                                              border:
                                                                  Border.all(
                                                                color: Colors
                                                                    .grey
                                                                    .withValues(
                                                                  alpha: 0.35,
                                                                ),
                                                              ),
                                                            ),
                                                            child: Icon(
                                                              isHl
                                                                  ? Icons
                                                                      .border_color_rounded
                                                                  : Icons
                                                                      .edit_rounded,
                                                              size: 14,
                                                              color: Color(
                                                                        s.colorValue,
                                                                      ).computeLuminance() >
                                                                      0.6
                                                                  ? Colors
                                                                      .black87
                                                                  : Colors
                                                                      .white,
                                                            ),
                                                          ),
                                                          title: Text(
                                                            label,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              fontSize: 12.5,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                              decoration: s
                                                                      .hidden
                                                                  ? TextDecoration
                                                                      .lineThrough
                                                                  : null,
                                                            ),
                                                          ),
                                                          subtitle: Text(
                                                            isHl
                                                                ? t.proHighlighter
                                                                : t.pdfLblPen,
                                                            style:
                                                                const TextStyle(
                                                              fontSize: 10,
                                                            ),
                                                          ),
                                                          trailing: Row(
                                                            mainAxisSize:
                                                                MainAxisSize
                                                                    .min,
                                                            children: [
                                                              IconButton(
                                                                visualDensity:
                                                                    VisualDensity
                                                                        .compact,
                                                                tooltip: t
                                                                    .pdfLayerRenameTitle,
                                                                icon:
                                                                    const Icon(
                                                                  Icons
                                                                      .edit_rounded,
                                                                  size: 16,
                                                                ),
                                                                onPressed: () =>
                                                                    unawaited(
                                                                  renameStroke(
                                                                    pIdx,
                                                                    i,
                                                                    s,
                                                                  ),
                                                                ),
                                                              ),
                                                              IconButton(
                                                                visualDensity:
                                                                    VisualDensity
                                                                        .compact,
                                                                tooltip: s
                                                                        .hidden
                                                                    ? t.pdfLayerShow
                                                                    : t.pdfLayerHide,
                                                                icon: Icon(
                                                                  s.hidden
                                                                      ? Icons
                                                                          .visibility_off_rounded
                                                                      : Icons
                                                                          .visibility_rounded,
                                                                  size: 17,
                                                                  color: s
                                                                          .hidden
                                                                      ? Colors
                                                                          .grey
                                                                      : const Color(
                                                                          0xFF047857,
                                                                        ),
                                                                ),
                                                                onPressed: () {
                                                                  final updated =
                                                                      List<PdfPageStroke>.from(
                                                                    _strokesFor(
                                                                      pIdx,
                                                                    ),
                                                                  );
                                                                  updated[i] =
                                                                      s.copyWith(
                                                                    hidden: !s
                                                                        .hidden,
                                                                  );
                                                                  setState(() {
                                                                    _allStrokes[
                                                                        pIdx] =
                                                                        updated;
                                                                  });
                                                                  setSheetState(
                                                                    () {},
                                                                  );
                                                                  _markDirty();
                                                                },
                                                              ),
                                                              IconButton(
                                                                visualDensity:
                                                                    VisualDensity
                                                                        .compact,
                                                                tooltip: _isPdfLayerLocked(_strokeLayerKey(pIdx, i))
                                                                    ? 'Unlock'
                                                                    : 'Lock',
                                                                icon: Icon(
                                                                  _isPdfLayerLocked(_strokeLayerKey(pIdx, i))
                                                                      ? Icons.lock_rounded
                                                                      : Icons.lock_open_rounded,
                                                                  size: 16,
                                                                  color: _isPdfLayerLocked(_strokeLayerKey(pIdx, i))
                                                                      ? const Color(0xFFD97706)
                                                                      : Colors.grey.shade600,
                                                                ),
                                                                onPressed: () async {
                                                                  final updated = await FileLayerPrefsService
                                                                      .instance
                                                                      .toggleLock(
                                                                    _item.stableKey,
                                                                    _strokeLayerKey(pIdx, i),
                                                                  );
                                                                  if (!mounted) return;
                                                                  setState(() => _layerPrefs = updated);
                                                                  setSheetState(() {});
                                                                },
                                                              ),
                                                              IconButton(
                                                                visualDensity:
                                                                    VisualDensity
                                                                        .compact,
                                                                tooltip: t
                                                                    .pdfLayerDelete,
                                                                icon:
                                                                    Icon(
                                                                  Icons
                                                                      .delete_outline_rounded,
                                                                  size: 17,
                                                                  color: _isPdfLayerLocked(_strokeLayerKey(pIdx, i))
                                                                      ? Colors.grey.shade400
                                                                      : const Color(
                                                                          0xFFDC2626,
                                                                        ),
                                                                ),
                                                                onPressed:
                                                                    () async {
                                                                  if (_isPdfLayerLocked(_strokeLayerKey(pIdx, i))) {
                                                                    showTopForegroundNotice(
                                                                      context,
                                                                      message: 'Layer is locked. Unlock it first.',
                                                                      textDirection: t.textDirection,
                                                                      icon: Icons.lock_rounded,
                                                                    );
                                                                    return;
                                                                  }
                                                                  final ok =
                                                                      await confirmDeleteLayer(
                                                                    label,
                                                                  );
                                                                  if (!ok ||
                                                                      !mounted) {
                                                                    return;
                                                                  }
                                                                  final updated =
                                                                      List<PdfPageStroke>.from(
                                                                    _strokesFor(
                                                                      pIdx,
                                                                    ),
                                                                  );
                                                                  if (i < 0 ||
                                                                      i >=
                                                                          updated
                                                                              .length) {
                                                                    return;
                                                                  }
                                                                  updated
                                                                      .removeAt(
                                                                    i,
                                                                  );
                                                                  setState(() {
                                                                    _allStrokes[
                                                                        pIdx] =
                                                                        updated;
                                                                  });
                                                                  setSheetState(
                                                                    () {},
                                                                  );
                                                                  _markDirty();
                                                                },
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                      );
                                                    }(),
                                                ],
                                              ],
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  );
                                }(),
                              ],
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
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
    final t = ref.read(stringsProvider);
    final next = await confirmUnstarAndToggle(
      context,
      strings: t,
      itemKey: _item.stableKey,
      currentlyStarred: _meta.isStarred,
    );
    if (next == null || !mounted) return;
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
                                final hasMasks = _masksFor(pageIdx).isNotEmpty;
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
                                              Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  if (hasMasks)
                                                    Container(
                                                      width: 8,
                                                      height: 8,
                                                      margin:
                                                          const EdgeInsets.only(
                                                        right: 3,
                                                      ),
                                                      decoration:
                                                          const BoxDecoration(
                                                        color: Color(0xFF38BDF8),
                                                        shape: BoxShape.circle,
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
                                            ],
                                          ),
                                        ),
                                        Positioned(
                                          top: 4,
                                          right: 4,
                                          child: Material(
                                            color: isBm
                                                ? const Color(0xFFF59E0B)
                                                    .withValues(alpha: 0.92)
                                                : Colors.black
                                                    .withValues(alpha: 0.44),
                                            shape: const CircleBorder(),
                                            child: InkWell(
                                              customBorder:
                                                  const CircleBorder(),
                                              onTap: () {
                                                setLocal(() {
                                                  if (_bookmarkedPages
                                                      .contains(pageIdx)) {
                                                    _bookmarkedPages
                                                        .remove(pageIdx);
                                                  } else {
                                                    _bookmarkedPages
                                                        .add(pageIdx);
                                                  }
                                                });
                                                if (mounted) {
                                                  setState(() {});
                                                }
                                              },
                                              child: Padding(
                                                padding:
                                                    const EdgeInsets.all(4),
                                                child: Icon(
                                                  isBm
                                                      ? Icons.bookmark_rounded
                                                      : Icons
                                                          .bookmark_border_rounded,
                                                  size: 15,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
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

  // ----- Two-Row Streamlined Header -----

  Widget _buildTopHeader(
    AppStrings t,
    Color headerBg,
    bool isDark,
    Color menuIconColor,
    bool isPageBookmarked,
    IconData themeIcon,
    String themeLabel,
  ) {
    final currentPageHasMasks = _masksFor(_currentPage).isNotEmpty;
    return Container(
      color: headerBg,
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Row 1: Back at start + Single-line File Name only
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 12, 0),
              child: Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: t.closeLabel,
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: Colors.white,
                      size: 21,
                    ),
                    onPressed: () => unawaited(_handleExitAttempt(t)),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    child: GestureDetector(
                      onTap: () => unawaited(_rename(t)),
                      child: Text(
                        _displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.8,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.1,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Row 2: Single scrollable action row ending with Print and 3-Dot More Menu
            SizedBox(
              height: 46,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  children: [
                    _HeaderIconBtn(
                      icon: Icons.grid_view_rounded,
                      label: t.pdfLblPages,
                      tooltip: t.proThumbnails,
                      onPressed: _pageCount > 0
                          ? () => unawaited(_showThumbnailsSheet(t))
                          : null,
                    ),
                    const SizedBox(width: 4),
                    if (_pageCount > 0) ...[
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => unawaited(_showPageJumpDialog(t)),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${_currentPage + 1} / $_pageCount',
                            style: const TextStyle(
                              fontSize: 11.4,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    _HeaderIconBtn(
                      icon: isPageBookmarked
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_border_rounded,
                      label: t.pdfLblMark,
                      color: isPageBookmarked
                          ? const Color(0xFFFACC15)
                          : Colors.white,
                      tooltip: t.proBookmark,
                      onPressed: _pageCount > 0 ? _togglePageBookmark : null,
                    ),
                    const SizedBox(width: 4),
                    _HeaderIconBtn(
                      icon: _searchOpen
                          ? Icons.search_off_rounded
                          : Icons.search_rounded,
                      label: t.pdfLblFind,
                      color: _searchOpen
                          ? const Color(0xFF6EE7B7)
                          : Colors.white,
                      tooltip: t.pdfSearchHint,
                      onPressed: _pageCount > 0
                          ? () {
                              if (!AppFlavorConfig.currentSpec.canEditAnyFile) {
                                unawaited(
                                  launchFullAnyFileStudio(
                                    context,
                                    textDirection: t.textDirection,
                                    featureLabel: 'PDF Text Search',
                                  ),
                                );
                                return;
                              }
                              setState(() {
                                _searchOpen = !_searchOpen;
                                if (!_searchOpen) {
                                  _searchCtrl.clear();
                                  _searchHits = const [];
                                  _activeSearchIdx = -1;
                                }
                              });
                            }
                          : null,
                    ),
                    const SizedBox(width: 4),
                    _HeaderIconBtn(
                      icon: Icons.rotate_right_rounded,
                      label: t.pdfLblRotate,
                      tooltip: t.wbRotateRight90,
                      onPressed: _pageCount > 0 ? _rotateView : null,
                    ),
                    const SizedBox(width: 4),
                    _HeaderIconBtn(
                      icon: Icons.visibility_off_rounded,
                      label: t.pdfMaskLabel,
                      color: _maskMode
                          ? const Color(0xFF38BDF8)
                          : currentPageHasMasks
                              ? const Color(0xFFBAE6FD)
                              : Colors.white,
                      tooltip: t.pdfMaskLabel,
                      onPressed: _pageCount > 0
                          ? () => setState(() {
                                _maskMode = !_maskMode;
                                if (_maskMode) {
                                  _annotateMode = false;
                                  _sizePanelExpanded = false;
                                  _activeStroke = null;
                                } else {
                                  _selectedMaskId = null;
                                  _selectedMaskPage = null;
                                }
                                _draftMask = null;
                                _draftMaskPage = null;
                              })
                          : null,
                    ),
                    const SizedBox(width: 4),
                    _HeaderIconBtn(
                      icon: _annotateMode
                          ? Icons.draw_rounded
                          : Icons.edit_outlined,
                      label: t.pdfLblDraw,
                      color: _annotateMode
                          ? const Color(0xFF6EE7B7)
                          : Colors.white,
                      tooltip: t.mediaAnnotateLabel,
                      onPressed: _pageCount > 0
                          ? () {
                              if (!AppFlavorConfig.currentSpec.canEditAnyFile) {
                                unawaited(
                                  launchFullAnyFileStudio(
                                    context,
                                    textDirection: t.textDirection,
                                    featureLabel: 'PDF Annotate',
                                  ),
                                );
                                return;
                              }
                              setState(() {
                                _annotateMode = !_annotateMode;
                                if (_annotateMode) {
                                  _maskMode = false;
                                  _draftMask = null;
                                  _selectedMaskId = null;
                                  _selectedMaskPage = null;
                                } else {
                                  _sizePanelExpanded = false;
                                }
                                _activeInkPage = _currentPage;
                                _activeStroke = null;
                              });
                            }
                          : null,
                    ),
                    const SizedBox(width: 4),
                    _HeaderIconBtn(
                      icon: Icons.layers_rounded,
                      label: t.pdfLayersLabel,
                      color: (currentPageHasMasks ||
                              _strokesFor(_currentPage).isNotEmpty)
                          ? const Color(0xFFBAE6FD)
                          : Colors.white,
                      tooltip: t.pdfLayersLabel,
                      onPressed: _pageCount > 0
                          ? () => unawaited(_showLayersSheet(t))
                          : null,
                    ),
                    const SizedBox(width: 2),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: t.pdfPrintDialogTitle,
                      icon: const Icon(
                        Icons.print_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                      onPressed: _pageCount > 0
                          ? () => unawaited(
                                showPdfPrintFlow(
                                  context,
                                  strings: t,
                                  item: _item,
                                  displayTitle: _displayTitle,
                                  strokesByPage: _allStrokes,
                                  masksByPage: _allMasks,
                                ),
                              )
                          : null,
                    ),
                    PopupMenuButton<String>(
                      tooltip: t.pdfLblMore,
                      padding: EdgeInsets.zero,
                      icon: const Icon(
                        Icons.more_vert_rounded,
                        size: 20.5,
                        color: Colors.white,
                      ),
                      onSelected: (act) {
                        switch (act) {
                          case 'flatten':
                            unawaited(_saveFlattenedPdf(t));
                          case 'theme':
                            _cycleReadingTheme();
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
                          case 'lock':
                            unawaited(() async {
                              final ok = await showPdfLockFlow(
                                context,
                                strings: t,
                                item: _item,
                                displayTitle: _displayTitle,
                              );
                              if (ok && mounted) {
                                final nowEnc = await MediaLibraryBridge.instance
                                    .checkPdfEncrypted(
                                  filePath:
                                      _item.path.isNotEmpty ? _item.path : null,
                                  contentUri: _item.contentUri.isNotEmpty
                                      ? _item.contentUri
                                      : null,
                                );
                                if (mounted) {
                                  setState(() => _isEncryptedPdf = nowEnc);
                                }
                              }
                            }());
                          case 'unlock':
                            unawaited(() async {
                              final ok = await showPdfRemovePasswordFlow(
                                context,
                                strings: t,
                                item: _item,
                                displayTitle: _displayTitle,
                                knownPassword: _sessionPassword,
                              );
                              if (ok && mounted) {
                                final nowEnc = await MediaLibraryBridge.instance
                                    .checkPdfEncrypted(
                                  filePath:
                                      _item.path.isNotEmpty ? _item.path : null,
                                  contentUri: _item.contentUri.isNotEmpty
                                      ? _item.contentUri
                                      : null,
                                );
                                if (mounted) {
                                  setState(() {
                                    _isEncryptedPdf = nowEnc;
                                    if (!nowEnc) _sessionPassword = null;
                                  });
                                }
                              }
                            }());
                          case 'share':
                            unawaited(
                              showPdfShareOptionsSheet(
                                context,
                                strings: t,
                                item: _item,
                                displayTitle: _displayTitle,
                                currentPageIndex: _currentPage,
                                openDocId: _doc?.docId,
                                totalPageCount: _pageCount,
                              ),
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
                          value: 'star',
                          child: _MenuRow(
                            _meta.isStarred
                                ? Icons.star_rounded
                                : Icons.star_border_rounded,
                            _meta.isStarred
                                ? t.mediaUnstarLabel
                                : t.mediaStarLabel,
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
                        if (MediaLibraryBridge.instance.isPdfSecuritySupported)
                          PopupMenuItem(
                            value: _isEncryptedPdf ? 'unlock' : 'lock',
                            child: _MenuRow(
                              _isEncryptedPdf
                                  ? Icons.lock_open_rounded
                                  : Icons.lock_rounded,
                              _isEncryptedPdf
                                  ? t.pdfRemovePasswordMenuLabel
                                  : t.pdfLockMenuLabel,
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
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerBg = AppBranding.headerColor(isDark: isDark);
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
    final toolBlocksScroll = _annotateMode ||
        _maskMode ||
        _isDraggingMaskHandle ||
        _pointerCount >= 2;

    return PopScope(
      canPop: !_hasUnsavedEdits,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_handleExitAttempt(t));
      },
      child: Directionality(
        textDirection: t.textDirection,
        child: Scaffold(
          backgroundColor: themeBg,
          body: Column(
            children: [
              _buildTopHeader(
                t,
                headerBg,
                isDark,
                menuIconColor,
                isPageBookmarked,
                themeIcon,
                themeLabel,
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _needsPassword
                        ? _buildPasswordGate(t, isDark)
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
                              if (_maskMode) _buildMaskToolbar(t),
                              if (_annotateMode) _buildAnnotationToolbar(t),
                              Expanded(
                                child: LayoutBuilder(
                                  builder: (ctx, box) {
                                    final dpr = MediaQuery.devicePixelRatioOf(ctx);
                                    _lastViewportWidth = box.maxWidth;
                                    _lastViewportHeight = box.maxHeight;
                                    _lastBaseRenderWidth = math
                                        .min(
                                          2400.0,
                                          (box.maxWidth * dpr)
                                              .clamp(1440.0, 2400.0),
                                        )
                                        .toDouble();

                                    final outerW = box.maxWidth;
                                    final outerH = box.maxHeight;
                                    final showZoomBadge =
                                        (_zoomScale - 1.0).abs() > 0.03 &&
                                            !_annotateMode &&
                                            !_maskMode;

                                    return Stack(
                                      children: [
                                        Listener(
                                          onPointerDown: (_) {
                                            final next = _pointerCount + 1;
                                            if (next >= 2 && _pointerCount < 2) {
                                              setState(
                                                () => _pointerCount = next,
                                              );
                                            } else {
                                              _pointerCount = next;
                                            }
                                          },
                                          onPointerUp: (_) {
                                            final next = (_pointerCount - 1)
                                                .clamp(0, 20);
                                            if (next < 2 && _pointerCount >= 2) {
                                              setState(
                                                () => _pointerCount = next,
                                              );
                                            } else {
                                              _pointerCount = next;
                                            }
                                          },
                                          onPointerCancel: (_) {
                                            if (_pointerCount != 0) {
                                              setState(() => _pointerCount = 0);
                                            }
                                          },
                                          child: GestureDetector(
                                            onDoubleTapDown: (d) =>
                                                _doubleTapLocalPos =
                                                    d.localPosition,
                                            onDoubleTap:
                                                (_annotateMode || _maskMode)
                                                    ? null
                                                    : _handleDoubleTapZoom,
                                            child: InteractiveViewer(
                                              constrained: true,
                                              transformationController:
                                                  _transformCtrl,
                                              panEnabled: !_annotateMode &&
                                                  !_maskMode &&
                                                  !_isDraggingMaskHandle &&
                                                  ((_zoomScale - 1.0).abs() > 0.02 ||
                                                      _pointerCount >= 2),
                                              scaleEnabled: !_annotateMode &&
                                                  !_maskMode &&
                                                  !_isDraggingMaskHandle,
                                              minScale: 0.2,
                                              maxScale: 8.0,
                                              boundaryMargin:
                                                  const EdgeInsets.all(2400),
                                              clipBehavior: Clip.none,
                                              child: SizedBox(
                                                width: outerW,
                                                height: outerH,
                                                child: Center(
                                                  child: SizedBox(
                                                    width: box.maxWidth,
                                                    height: outerH,
                                                    child: ListView.builder(
                                                      controller: _scrollCtrl,
                                                      physics: toolBlocksScroll
                                                          ? const NeverScrollableScrollPhysics()
                                                          : const BouncingScrollPhysics(),
                                                      padding: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: _hPadding,
                                                        vertical: _vPadding,
                                                      ),
                                                      itemCount: _pageCount,
                                                      itemBuilder:
                                                          (_, pageIdx) {
                                                        return _buildPdfPageItem(
                                                          t,
                                                          pageIdx,
                                                          box.maxWidth,
                                                        );
                                                      },
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        if (showZoomBadge)
                                          Positioned(
                                            top: 10,
                                            right: 12,
                                            child: Tooltip(
                                              message: t.pdfZoomResetTooltip,
                                              child: Material(
                                                color: Colors.black
                                                    .withValues(alpha: 0.68),
                                                borderRadius:
                                                    BorderRadius.circular(16),
                                                child: InkWell(
                                                  borderRadius:
                                                      BorderRadius.circular(16),
                                                  onTap: _resetZoomToFit,
                                                  child: Padding(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 10,
                                                      vertical: 5,
                                                    ),
                                                    child: Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(
                                                          _zoomScale < 0.99
                                                              ? Icons
                                                                  .zoom_out_rounded
                                                              : Icons
                                                                  .zoom_in_rounded,
                                                          size: 14,
                                                          color: const Color(
                                                            0xFF6EE7B7,
                                                          ),
                                                        ),
                                                        const SizedBox(width: 4),
                                                        Text(
                                                          '${(_zoomScale * 100).round()}%',
                                                          style:
                                                              const TextStyle(
                                                            color: Colors.white,
                                                            fontSize: 11.5,
                                                            fontWeight:
                                                                FontWeight.w800,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPasswordGate(AppStrings t, bool isDark) {
    final cardBg = isDark ? const Color(0xFF141D19) : Colors.white;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 380),
          padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: const Color(0xFF047857).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.lock_rounded,
                  size: 30,
                  color: Color(0xFF047857),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                t.pdfPasswordRequiredTitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 17.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                t.pdfPasswordRequiredBody,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.8,
                  color: isDark ? Colors.white70 : Colors.black54,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 18),
              TextField(
                controller: _passwordCtrl,
                obscureText: _passwordObscured,
                enabled: !_unlockingPassword,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => unawaited(_submitPassword(t)),
                decoration: InputDecoration(
                  labelText: t.pdfPasswordHint,
                  errorText: _passwordError,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _passwordObscured
                          ? Icons.visibility_rounded
                          : Icons.visibility_off_rounded,
                    ),
                    onPressed: () =>
                        setState(() => _passwordObscured = !_passwordObscured),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _unlockingPassword
                          ? null
                          : () => Navigator.of(context).maybePop(),
                      child: Text(t.pdfClearConfirmCancel),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF047857),
                      ),
                      onPressed: _unlockingPassword
                          ? null
                          : () => unawaited(_submitPassword(t)),
                      icon: _unlockingPassword
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.lock_open_rounded, size: 17),
                      label: Text(t.pdfPasswordUnlockBtn),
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

  Widget _buildSearchStrip(AppStrings t, bool isDark) {
    final bg = isDark ? const Color(0xFF141D19) : Colors.white;
    final trimmed = _searchCtrl.text.trim();
    final hasQuery = trimmed.isNotEmpty;
    final searchedThisQuery = hasQuery && _lastSearchQuery == trimmed;
    final showNoHit = searchedThisQuery && !_searching && _searchHits.isEmpty;

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
      decoration: BoxDecoration(
        color: bg,
        border: Border(
          bottom: BorderSide(color: Colors.grey.withValues(alpha: 0.25)),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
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
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (v) => unawaited(_runSearch(v)),
                ),
              ),
              const SizedBox(width: 4),
              if (_searching)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.keyboard_arrow_up_rounded),
                onPressed:
                    _searchHits.length > 1 ? () => _stepSearchHit(-1) : null,
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.keyboard_arrow_down_rounded),
                onPressed:
                    _searchHits.length > 1 ? () => _stepSearchHit(1) : null,
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.search_rounded),
                onPressed: () => unawaited(_runSearch(_searchCtrl.text)),
              ),
            ],
          ),
          if (_searchHits.isNotEmpty) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${_activeSearchIdx + 1}/${_searchHits.length}  •  p.${_searchHits[_activeSearchIdx].pageIndex + 1}',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ] else if (showNoHit) ...[
            const SizedBox(height: 5),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                !_searchHasText ? t.pdfNoTextNotice : t.pdfNoMatches,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: !_searchHasText ? Colors.orange : Colors.grey,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMaskToolbar(AppStrings t) {
    final pageMasks = _masksFor(_currentPage);
    final anyHidden = pageMasks.any((m) => !m.revealed);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      color: const Color(0xFF0F172A),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _ToolBtn(
                  icon: Icons.crop_square_rounded,
                  label: t.pdfLblBox,
                  selected: !_maskEraserMode && _maskKind == PdfMaskKind.rect,
                  tooltip: t.pdfMaskRect,
                  onTap: () => setState(() {
                    _maskEraserMode = false;
                    _maskKind = PdfMaskKind.rect;
                  }),
                ),
                const SizedBox(width: 5),
                _ToolBtn(
                  icon: Icons.brush_rounded,
                  label: t.pdfLblBrush,
                  selected: !_maskEraserMode && _maskKind == PdfMaskKind.brush,
                  tooltip: t.pdfMaskBrush,
                  onTap: () => setState(() {
                    _maskEraserMode = false;
                    _maskKind = PdfMaskKind.brush;
                  }),
                ),
                const SizedBox(width: 5),
                _ToolBtn(
                  icon: Icons.cleaning_services_rounded,
                  label: t.pdfLblErase,
                  selected: _maskEraserMode,
                  tooltip: t.pdfMaskErase,
                  onTap: () =>
                      setState(() => _maskEraserMode = !_maskEraserMode),
                ),
                const SizedBox(width: 8),
                // Clear icon-driven Solid vs Veil buttons
                _ToolBtn(
                  icon: Icons.rectangle_rounded,
                  label: t.pdfMaskSolid,
                  selected: _maskStyle == PdfMaskStyle.solid,
                  selectedColor: const Color(0xFF0284C7),
                  tooltip: t.pdfMaskSolid,
                  onTap: () => setState(() => _maskStyle = PdfMaskStyle.solid),
                ),
                const SizedBox(width: 5),
                _ToolBtn(
                  icon: Icons.blur_on_rounded,
                  label: t.pdfMaskBlur,
                  selected: _maskStyle == PdfMaskStyle.veil,
                  selectedColor: const Color(0xFF0284C7),
                  tooltip: t.pdfMaskBlur,
                  onTap: () => setState(() => _maskStyle = PdfMaskStyle.veil),
                ),
                const SizedBox(width: 8),
                for (final c in _maskColors)
                  GestureDetector(
                    onTap: () => setState(() {
                      _maskEraserMode = false;
                      _maskColor = c;
                    }),
                    child: Container(
                      width: 24,
                      height: 24,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: !_maskEraserMode &&
                                  (_maskColor.toARGB32() & 0xFFFFFF) ==
                                      (c.toARGB32() & 0xFFFFFF)
                              ? const Color(0xFF38BDF8)
                              : Colors.white38,
                          width: !_maskEraserMode &&
                                  (_maskColor.toARGB32() & 0xFFFFFF) ==
                                      (c.toARGB32() & 0xFFFFFF)
                              ? 2.6
                              : 1.2,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
                if (pageMasks.isNotEmpty) ...[
                  _ToolBtn(
                    icon: anyHidden
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                    label: anyHidden ? t.pdfLblShow : t.pdfLblHide,
                    selected: false,
                    iconColor: const Color(0xFF38BDF8),
                    tooltip: anyHidden ? t.pdfMaskShowAll : t.pdfMaskHideAll,
                    onTap: () =>
                        _setAllPageMasksRevealed(_currentPage, anyHidden),
                  ),
                  const SizedBox(width: 5),
                ],
                _ToolBtn(
                  icon: Icons.undo_rounded,
                  label: t.pdfLblUndo,
                  selected: false,
                  enabled: pageMasks.isNotEmpty,
                  tooltip: t.proUndo,
                  onTap: _undoMask,
                ),
                const SizedBox(width: 5),
                _ToolBtn(
                  icon: Icons.delete_outline_rounded,
                  label: t.pdfLblClear,
                  selected: false,
                  enabled: pageMasks.isNotEmpty,
                  iconColor: const Color(0xFFFCA5A5),
                  tooltip: t.pdfMaskClearPage,
                  onTap: () => unawaited(_clearPageMasks(t)),
                ),
                const SizedBox(width: 5),
                _ToolBtn(
                  icon: Icons.check_rounded,
                  label: t.pdfMaskDone,
                  selected: true,
                  selectedColor: const Color(0xFF0284C7),
                  tooltip: t.pdfMaskDone,
                  onTap: () => setState(() {
                    _maskMode = false;
                    _draftMask = null;
                    _selectedMaskId = null;
                    _selectedMaskPage = null;
                  }),
                ),
              ],
            ),
          ),
          if (_selectedMaskId != null) ...[
            const SizedBox(height: 4),
            Text(
              t.pdfMaskResizeHint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 10,
                color: Color(0xFFBAE6FD),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPdfPageItem(AppStrings t, int pageIdx, double viewportW) {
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

    final isSearchHitPage = _searchHits.isNotEmpty &&
        _activeSearchIdx >= 0 &&
        _searchHits[_activeSearchIdx].pageIndex == pageIdx;
    final pageMasks = _masksFor(pageIdx);
    final activeDraftMask = _draftMaskPage == pageIdx ? _draftMask : null;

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

              // Search Match Highlight Overlay (exact amber boxes for Web & matched hits)
              if (_searchHits.any((h) => h.pageIndex == pageIdx && h.rects.isNotEmpty))
                IgnorePointer(
                  child: RotatedBox(
                    quarterTurns: _quarterTurns,
                    child: SizedBox.expand(
                      child: CustomPaint(
                        painter: _PdfSearchHighlightPainter(
                          rects: _searchHits
                              .where((h) => h.pageIndex == pageIdx)
                              .expand((h) => h.rects)
                              .toList(),
                          isActivePage: isSearchHitPage,
                        ),
                      ),
                    ),
                  ),
                ),

              // Long-Press Paragraph Selection Layer (reading mode only)
              if (!_annotateMode && !_maskMode && !_isDraggingMaskHandle)
                RotatedBox(
                  quarterTurns: _quarterTurns,
                  child: LayoutBuilder(
                    builder: (_, lpBox) {
                      final lpSize = Size(lpBox.maxWidth, lpBox.maxHeight);
                      return GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onLongPressStart: (d) => unawaited(
                          _handlePageLongPress(
                            t,
                            pageIdx,
                            d.localPosition,
                            lpSize,
                          ),
                        ),
                        child: const SizedBox.expand(),
                      );
                    },
                  ),
                ),

              // Normalized Ink Annotation Layer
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

              // Interactive Mask Overlay + Tap-to-Select + 8-Handle Resize/Move + Floating Eye Buttons
              if (pageMasks.isNotEmpty || _maskMode)
                RotatedBox(
                  quarterTurns: _quarterTurns,
                  child: LayoutBuilder(
                    builder: (_, maskBox) {
                      final mSize = Size(maskBox.maxWidth, maskBox.maxHeight);
                      final selectedOnPage = _selectedMaskPage == pageIdx
                          ? pageMasks
                              .where((m) =>
                                  m.id == _selectedMaskId &&
                                  m.kind == PdfMaskKind.rect)
                              .toList()
                          : const <PdfMaskItem>[];
                      final selectedMask = selectedOnPage.isNotEmpty
                          ? selectedOnPage.first
                          : null;

                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          // Paint all masks & draft mask + handle mask drawing in Mask Mode
                          IgnorePointer(
                            ignoring: !_maskMode,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (d) {
                                final norm = Offset(
                                  (d.localPosition.dx /
                                          math.max(1.0, mSize.width))
                                      .clamp(0.0, 1.0),
                                  (d.localPosition.dy /
                                          math.max(1.0, mSize.height))
                                      .clamp(0.0, 1.0),
                                );
                                if (_maskEraserMode) {
                                  _eraseMaskAt(pageIdx, norm);
                                  return;
                                }
                                // Tap an existing rectangle mask to reveal its 8 resize handles
                                for (final m in pageMasks.reversed) {
                                  if (m.kind == PdfMaskKind.rect &&
                                      m.normalizedBounds.contains(norm)) {
                                    _selectMask(pageIdx, m.id);
                                    return;
                                  }
                                }
                                _clearMaskSelection();
                              },
                              onPanStart: (d) {
                                _clearMaskSelection();
                                _onMaskStart(pageIdx, d.localPosition, mSize);
                              },
                              onPanUpdate: (d) => _onMaskUpdate(
                                pageIdx,
                                d.localPosition,
                                mSize,
                              ),
                              onPanEnd: (_) => _onMaskEnd(),
                              onPanCancel: _onMaskEnd,
                              child: CustomPaint(
                                painter: _PdfMaskPainter(
                                  masks: pageMasks,
                                  draftMask: activeDraftMask,
                                  selectedMaskId: _selectedMaskId,
                                  maskMode: _maskMode,
                                ),
                                size: mSize,
                              ),
                            ),
                          ),
                          // Drag-to-move body & 8 Resize Handles ONLY when Mask Mode is ON
                          if (_maskMode &&
                              selectedMask != null &&
                              !_maskEraserMode)
                            ..._buildSelectedMaskHandles(
                              pageIdx,
                              selectedMask,
                              mSize,
                            ),
                          // Floating Eye Toggle Button next to each mask (ONLY interactive mask control in read mode!)
                          for (final m in pageMasks)
                            _buildMaskEyeButton(t, pageIdx, m, mSize),
                        ],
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

  List<Widget> _buildSelectedMaskHandles(
    int pageIdx,
    PdfMaskItem mask,
    Size pageSize,
  ) {
    final b = mask.normalizedBounds;
    final left = b.left * pageSize.width;
    final top = b.top * pageSize.height;
    final right = b.right * pageSize.width;
    final bottom = b.bottom * pageSize.height;
    final midX = (left + right) / 2;
    final midY = (top + bottom) / 2;

    Widget makeHandle(_MaskHandle handle, double cx, double cy, bool isCorner) {
      const double hit = 30;
      final isVertEdge =
          handle == _MaskHandle.left || handle == _MaskHandle.right;
      final visW = isCorner ? 14.0 : (isVertEdge ? 7.0 : 22.0);
      final visH = isCorner ? 14.0 : (isVertEdge ? 22.0 : 7.0);
      return Positioned(
        left: (cx - hit / 2).clamp(-6.0, pageSize.width - hit + 6.0),
        top: (cy - hit / 2).clamp(-6.0, pageSize.height - hit + 6.0),
        width: hit,
        height: hit,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (d) {
            setState(() => _isDraggingMaskHandle = true);
            _maskDragLastNorm = Offset(
              d.globalPosition.dx / math.max(1.0, pageSize.width * _zoomScale),
              d.globalPosition.dy / math.max(1.0, pageSize.height * _zoomScale),
            );
          },
          onPanUpdate: (d) {
            final cur = Offset(
              d.globalPosition.dx / math.max(1.0, pageSize.width * _zoomScale),
              d.globalPosition.dy / math.max(1.0, pageSize.height * _zoomScale),
            );
            final prev = _maskDragLastNorm ?? cur;
            _maskDragLastNorm = cur;
            _resizeOrMoveSelectedMask(pageIdx, mask.id, handle, cur - prev);
          },
          onPanEnd: (_) {
            setState(() => _isDraggingMaskHandle = false);
            _maskDragLastNorm = null;
            _persistMasks();
          },
          onPanCancel: () {
            setState(() => _isDraggingMaskHandle = false);
            _maskDragLastNorm = null;
            _persistMasks();
          },
          child: Center(
            child: Container(
              width: visW,
              height: visH,
              decoration: BoxDecoration(
                color: const Color(0xFF38BDF8),
                borderRadius: BorderRadius.circular(isCorner ? 10 : 4),
                border: Border.all(color: Colors.white, width: 1.8),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 3,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return [
      // Move interior
      Positioned(
        left: left,
        top: top,
        width: math.max(16.0, right - left),
        height: math.max(16.0, bottom - top),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _clearMaskSelection,
          onPanStart: (d) {
            setState(() => _isDraggingMaskHandle = true);
            _maskDragLastNorm = Offset(
              d.globalPosition.dx / math.max(1.0, pageSize.width * _zoomScale),
              d.globalPosition.dy / math.max(1.0, pageSize.height * _zoomScale),
            );
          },
          onPanUpdate: (d) {
            final cur = Offset(
              d.globalPosition.dx / math.max(1.0, pageSize.width * _zoomScale),
              d.globalPosition.dy / math.max(1.0, pageSize.height * _zoomScale),
            );
            final prev = _maskDragLastNorm ?? cur;
            _maskDragLastNorm = cur;
            _resizeOrMoveSelectedMask(
              pageIdx,
              mask.id,
              _MaskHandle.move,
              cur - prev,
            );
          },
          onPanEnd: (_) {
            setState(() => _isDraggingMaskHandle = false);
            _maskDragLastNorm = null;
            _persistMasks();
          },
          onPanCancel: () {
            setState(() => _isDraggingMaskHandle = false);
            _maskDragLastNorm = null;
            _persistMasks();
          },
        ),
      ),
      // 4 Corners
      makeHandle(_MaskHandle.topLeft, left, top, true),
      makeHandle(_MaskHandle.topRight, right, top, true),
      makeHandle(_MaskHandle.bottomLeft, left, bottom, true),
      makeHandle(_MaskHandle.bottomRight, right, bottom, true),
      // 4 Edge Handles (Left, Right, Top, Bottom)
      makeHandle(_MaskHandle.left, left, midY, false),
      makeHandle(_MaskHandle.right, right, midY, false),
      makeHandle(_MaskHandle.top, midX, top, false),
      makeHandle(_MaskHandle.bottom, midX, bottom, false),
    ];
  }

  Widget _buildMaskEyeButton(
    AppStrings t,
    int pageIdx,
    PdfMaskItem mask,
    Size pageSize,
  ) {
    final b = mask.normalizedBounds;
    const double btnSize = 18;
    final double rawLeft = (b.right * pageSize.width) - (btnSize * 0.4);
    final double rawTop = (b.top * pageSize.height) - (btnSize * 0.4);
    final double left =
        rawLeft.clamp(1.0, math.max(1.0, pageSize.width - btnSize - 1.0));
    final double top =
        rawTop.clamp(1.0, math.max(1.0, pageSize.height - btnSize - 1.0));

    final bgColor = mask.revealed
        ? const Color(0xFF047857).withValues(alpha: 0.42)
        : const Color(0xFF0F172A).withValues(alpha: 0.56);

    return Positioned(
      left: left,
      top: top,
      child: Tooltip(
        message: mask.revealed ? t.pdfMaskHideOne : t.pdfMaskRevealOne,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _toggleSingleMaskReveal(pageIdx, mask.id),
          child: Container(
            width: btnSize,
            height: btnSize,
            decoration: BoxDecoration(
              color: bgColor,
              shape: BoxShape.circle,
              border: Border.all(
                color: Colors.white.withValues(alpha: mask.revealed ? 0.35 : 0.5),
                width: 0.8,
              ),
            ),
            child: Icon(
              mask.revealed
                  ? Icons.visibility_rounded
                  : Icons.visibility_off_rounded,
              size: 10.5,
              color: Colors.white.withValues(alpha: mask.revealed ? 0.82 : 0.92),
            ),
          ),
        ),
      ),
    );
  }

  void _applyStrokeSize(double nextPx, {bool syncText = true}) {
    final isHl = _inkTool == PdfInkTool.highlighter;
    final minPx = isHl ? 6.0 : 1.0;
    final maxPx = isHl ? 48.0 : 28.0;
    final clamped = nextPx.clamp(minPx, maxPx).toDouble();
    setState(() {
      if (isHl) {
        _highlighterSizePx = clamped;
      } else {
        _penSizePx = clamped;
      }
    });
    if (syncText) {
      final s = clamped.round().toString();
      if (_sizeCtrl.text != s) {
        _sizeCtrl.text = s;
        _sizeCtrl.selection = TextSelection.fromPosition(
          TextPosition(offset: s.length),
        );
      }
    }
  }

  Widget _buildAnnotationToolbar(AppStrings t) {
    final isHl = _inkTool == PdfInkTool.highlighter;
    final activeColor = isHl ? _highlighterColor : _penColor;
    final isQuickSelected = _quickColors.any(
      (c) => (c.toARGB32() & 0xFFFFFF) == (activeColor.toARGB32() & 0xFFFFFF),
    );
    final activeSizePx = isHl ? _highlighterSizePx : _penSizePx;
    final minPx = isHl ? 6.0 : 1.0;
    final maxPx = isHl ? 48.0 : 28.0;
    final dotPreview = (activeSizePx / maxPx * 18.0).clamp(4.0, 18.0);
    final activePageStrokes = _strokesFor(_activeInkPage);
    final activeRedo = _redoFor(_activeInkPage);

    return Container(
      width: double.infinity,
      color: const Color(0xFF101915),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _ToolBtn(
                    icon: Icons.edit_rounded,
                    label: t.pdfLblPen,
                    selected: !_eraserMode && _inkTool == PdfInkTool.pen,
                    tooltip: t.mediaAnnotateLabel,
                    onTap: () => setState(() {
                      _eraserMode = false;
                      _inkTool = PdfInkTool.pen;
                      if (_sizePanelExpanded) {
                        _sizeCtrl.text = _penSizePx.round().toString();
                      }
                    }),
                  ),
                  const SizedBox(width: 5),
                  _ToolBtn(
                    icon: Icons.border_color_rounded,
                    label: t.pdfLblHighlight,
                    selected:
                        !_eraserMode && _inkTool == PdfInkTool.highlighter,
                    tooltip: t.proHighlighter,
                    onTap: () => setState(() {
                      _eraserMode = false;
                      _inkTool = PdfInkTool.highlighter;
                      if (_sizePanelExpanded) {
                        _sizeCtrl.text = _highlighterSizePx.round().toString();
                      }
                    }),
                  ),
                  const SizedBox(width: 5),
                  _ToolBtn(
                    icon: Icons.cleaning_services_rounded,
                    label: t.pdfLblErase,
                    selected: _eraserMode,
                    tooltip: t.clearLabel,
                    onTap: () => setState(() => _eraserMode = !_eraserMode),
                  ),
                  const SizedBox(width: 10),
                  // Strictly 2 Quick Colors ONLY: Black & Red
                  for (final c in _quickColors) ...[
                    GestureDetector(
                      onTap: () => setState(() {
                        _eraserMode = false;
                        if (isHl) {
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
                  // 3rd slot: Palette icon on top + compact 'More' label underneath
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () async {
                      final picked = await showPdfColorStudioDialog(
                        context,
                        strings: t,
                        currentColor: activeColor,
                        savedColors: _savedCustomColors,
                        onSavedColorsChanged: (updated) {
                          if (mounted) {
                            setState(() => _savedCustomColors = updated);
                          }
                          unawaited(
                            MediaLibraryService.instance
                                .savePdfCustomColors(updated),
                          );
                        },
                      );
                      if (picked != null && mounted) {
                        setState(() {
                          _eraserMode = false;
                          if (isHl) {
                            _highlighterColor = picked;
                          } else {
                            _penColor = picked;
                          }
                        });
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: !isQuickSelected && !_eraserMode
                            ? activeColor.withValues(alpha: 0.25)
                            : Colors.white12,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: !isQuickSelected && !_eraserMode
                              ? activeColor
                              : Colors.white30,
                          width: !isQuickSelected && !_eraserMode ? 1.8 : 1.0,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.palette_rounded,
                            size: 16,
                            color: !isQuickSelected && !_eraserMode
                                ? activeColor
                                : Colors.white,
                          ),
                          const SizedBox(height: 1),
                          Text(
                            t.pdfColorMore,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 8.5,
                              fontWeight: FontWeight.w700,
                              height: 1.0,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Dot-only circular size button (toggles inline strip below toolbar)
                  Tooltip(
                    message: t.pdfSizeLabel,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => setState(() {
                        _sizePanelExpanded = !_sizePanelExpanded;
                        if (_sizePanelExpanded) {
                          final s = activeSizePx.round().toString();
                          _sizeCtrl.text = s;
                          _sizeCtrl.selection = TextSelection.fromPosition(
                            TextPosition(offset: s.length),
                          );
                        }
                      }),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _sizePanelExpanded
                              ? const Color(0xFF047857)
                              : Colors.white12,
                          border: Border.all(
                            color: _sizePanelExpanded
                                ? const Color(0xFF6EE7B7)
                                : Colors.white30,
                            width: _sizePanelExpanded ? 1.6 : 1.0,
                          ),
                        ),
                        child: Center(
                          child: Container(
                            width: dotPreview,
                            height: dotPreview,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: activeColor,
                              border: activeColor.computeLuminance() < 0.12
                                  ? Border.all(color: Colors.white70, width: 1)
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _ToolBtn(
                    icon: Icons.undo_rounded,
                    label: t.pdfLblUndo,
                    selected: false,
                    enabled: activePageStrokes.isNotEmpty,
                    tooltip: t.proUndo,
                    onTap: _undoStroke,
                  ),
                  const SizedBox(width: 5),
                  _ToolBtn(
                    icon: Icons.redo_rounded,
                    label: t.pdfLblRedo,
                    selected: false,
                    enabled: activeRedo.isNotEmpty,
                    tooltip: t.proRedo,
                    onTap: _redoStroke,
                  ),
                  const SizedBox(width: 5),
                  _ToolBtn(
                    icon: Icons.delete_outline_rounded,
                    label: t.pdfLblClear,
                    selected: false,
                    enabled: activePageStrokes.isNotEmpty,
                    iconColor: const Color(0xFFFCA5A5),
                    tooltip: t.proClearPage,
                    onTap: () => unawaited(_clearPageInk(t)),
                  ),
                  const SizedBox(width: 5),
                  _ToolBtn(
                    icon: Icons.save_alt_rounded,
                    label: t.pdfLblSave,
                    selected: false,
                    enabled: _doc != null,
                    iconColor: _hasUnsavedEdits
                        ? const Color(0xFFFACC15)
                        : const Color(0xFF6EE7B7),
                    tooltip: t.anyFileSaveFlattenedPdf,
                    onTap: () => unawaited(_saveFlattenedPdf(t)),
                  ),
                ],
              ),
            ),
          ),
          if (_sizePanelExpanded)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
              decoration: BoxDecoration(
                color: const Color(0xFF0C1410),
                border: Border(
                  top: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    child: Container(
                      width: dotPreview.clamp(3.0, 20.0),
                      height: dotPreview.clamp(3.0, 20.0),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: activeColor,
                        border: activeColor.computeLuminance() < 0.12
                            ? Border.all(color: Colors.white70, width: 1)
                            : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    t.pdfSizeLabel,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 3,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 7,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 14,
                        ),
                        activeTrackColor: const Color(0xFF6EE7B7),
                        inactiveTrackColor: Colors.white24,
                        thumbColor: Colors.white,
                      ),
                      child: Slider(
                        min: minPx,
                        max: maxPx,
                        value: activeSizePx.clamp(minPx, maxPx),
                        onChanged: (v) => _applyStrokeSize(v),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 48,
                    height: 30,
                    child: TextField(
                      controller: _sizeCtrl,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(2),
                      ],
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 5,
                        ),
                        filled: true,
                        fillColor: Colors.white12,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(color: Colors.white24),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(color: Colors.white24),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: const BorderSide(
                            color: Color(0xFF6EE7B7),
                          ),
                        ),
                      ),
                      onChanged: (val) {
                        final parsed = double.tryParse(val);
                        if (parsed != null) {
                          _applyStrokeSize(parsed, syncText: false);
                        }
                      },
                      onSubmitted: (val) {
                        final parsed = double.tryParse(val);
                        _applyStrokeSize(parsed ?? activeSizePx);
                      },
                    ),
                  ),
                  const SizedBox(width: 2),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    padding: EdgeInsets.zero,
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: Colors.white70,
                    ),
                    onPressed: () => setState(() => _sizePanelExpanded = false),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

enum _MaskHandle {
  move,
  left,
  right,
  top,
  bottom,
  topLeft,
  topRight,
  bottomLeft,
  bottomRight,
}

class _HeaderIconBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final String tooltip;
  final Color color;
  final VoidCallback? onPressed;

  const _HeaderIconBtn({
    required this.icon,
    required this.label,
    required this.tooltip,
    this.color = Colors.white,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final fg = onPressed == null ? Colors.white38 : color;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 19.5, color: fg),
              const SizedBox(height: 1),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  color: fg,
                  height: 1.05,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ToolBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final bool enabled;
  final Color? selectedColor;
  final Color? iconColor;
  final String tooltip;
  final VoidCallback onTap;

  const _ToolBtn({
    required this.icon,
    required this.label,
    required this.selected,
    this.enabled = true,
    this.selectedColor,
    this.iconColor,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? (selectedColor ?? const Color(0xFF047857))
        : Colors.white10;
    final fg = !enabled ? Colors.white30 : (iconColor ?? Colors.white);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        borderRadius: BorderRadius.circular(9),
        onTap: enabled ? onTap : null,
        child: Tooltip(
          message: tooltip,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: fg, size: 17.5),
                const SizedBox(height: 1.5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                    color: fg,
                    height: 1.05,
                  ),
                ),
              ],
            ),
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
      if (s.hidden) continue;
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

class _PdfSearchHighlightPainter extends CustomPainter {
  final List<Rect> rects;
  final bool isActivePage;

  const _PdfSearchHighlightPainter({
    required this.rects,
    required this.isActivePage,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()
      ..color = const Color(0xFFF59E0B)
          .withValues(alpha: isActivePage ? 0.38 : 0.22)
      ..style = PaintingStyle.fill;
    final stroke = Paint()
      ..color = const Color(0xFFD97706)
          .withValues(alpha: isActivePage ? 0.85 : 0.45)
      ..strokeWidth = isActivePage ? 1.4 : 0.9
      ..style = PaintingStyle.stroke;

    for (final r in rects) {
      final padded = Rect.fromLTRB(
        (r.left * size.width) - 2,
        (r.top * size.height) - 1,
        (r.right * size.width) + 2,
        (r.bottom * size.height) + 1,
      );
      final rr = RRect.fromRectAndRadius(padded, const Radius.circular(3));
      canvas.drawRRect(rr, fill);
      canvas.drawRRect(rr, stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _PdfSearchHighlightPainter old) =>
      old.rects != rects || old.isActivePage != isActivePage;
}

class _PdfMaskPainter extends CustomPainter {
  final List<PdfMaskItem> masks;
  final PdfMaskItem? draftMask;
  final String? selectedMaskId;
  final bool maskMode;

  const _PdfMaskPainter({
    required this.masks,
    this.draftMask,
    this.selectedMaskId,
    this.maskMode = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (final m in masks) {
      _drawMask(
        canvas,
        size,
        m,
        isDraft: false,
        isSelected: m.id == selectedMaskId,
      );
    }
    if (draftMask != null) {
      _drawMask(
        canvas,
        size,
        draftMask!,
        isDraft: true,
        isSelected: false,
      );
    }
  }

  void _drawMask(
    Canvas canvas,
    Size size,
    PdfMaskItem m, {
    required bool isDraft,
    required bool isSelected,
  }) {
    final baseColor = Color(m.colorValue);
    final bool isSolid = m.style == PdfMaskStyle.solid;

    if (m.kind == PdfMaskKind.rect) {
      final b = m.normalizedBounds;
      final rect = Rect.fromLTRB(
        b.left * size.width,
        b.top * size.height,
        b.right * size.width,
        b.bottom * size.height,
      );
      final rr = RRect.fromRectAndRadius(rect, const Radius.circular(6));

      if (m.revealed) {
        // Hide border & tint completely while reading; show subtle guide only when selected or editing in Mask mode
        if (!isSelected && !maskMode) return;
        canvas.drawRRect(
          rr,
          Paint()
            ..color = const Color(0xFF10B981).withValues(alpha: 0.06)
            ..style = PaintingStyle.fill,
        );
        canvas.drawRRect(
          rr,
          Paint()
            ..color = isSelected
                ? const Color(0xFF38BDF8)
                : const Color(0xFF047857).withValues(alpha: 0.55)
            ..strokeWidth = isSelected ? 2.2 : 1.3
            ..style = PaintingStyle.stroke,
        );
      } else {
        final fillAlpha = isDraft ? 0.72 : (isSolid ? 1.0 : 0.88);
        canvas.drawRRect(
          rr,
          Paint()
            ..color = baseColor.withValues(alpha: fillAlpha)
            ..style = PaintingStyle.fill,
        );
        if (!isSolid) {
          canvas.save();
          canvas.clipRRect(rr);
          final hatchColor = baseColor.computeLuminance() > 0.6
              ? Colors.black.withValues(alpha: 0.14)
              : Colors.white.withValues(alpha: 0.14);
          final hatch = Paint()
            ..color = hatchColor
            ..strokeWidth = 2.0;
          for (double x = rect.left - rect.height; x < rect.right + 12; x += 12) {
            canvas.drawLine(
              Offset(x, rect.top),
              Offset(x + rect.height, rect.bottom),
              hatch,
            );
          }
          canvas.restore();
        }
        canvas.drawRRect(
          rr,
          Paint()
            ..color = isSelected
                ? const Color(0xFF38BDF8)
                : const Color(0xFF38BDF8).withValues(alpha: isDraft ? 0.9 : 0.45)
            ..strokeWidth = isSelected ? 2.4 : (isDraft ? 1.8 : 1.1)
            ..style = PaintingStyle.stroke,
        );
      }
    } else {
      if (m.points.isEmpty) return;
      if (m.revealed && !isSelected && !maskMode) return;
      final strokeW = (m.widthNorm * size.width).clamp(10.0, 72.0);
      final path = Path()
        ..moveTo(m.points[0][0] * size.width, m.points[0][1] * size.height);
      for (int i = 1; i < m.points.length - 1; i++) {
        final p0x = m.points[i][0] * size.width;
        final p0y = m.points[i][1] * size.height;
        final p1x = m.points[i + 1][0] * size.width;
        final p1y = m.points[i + 1][1] * size.height;
        path.quadraticBezierTo(p0x, p0y, (p0x + p1x) / 2, (p0y + p1y) / 2);
      }
      final last = m.points.last;
      path.lineTo(last[0] * size.width, last[1] * size.height);

      final paint = Paint()
        ..strokeWidth = strokeW
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      if (m.revealed) {
        paint.color = const Color(0xFF10B981).withValues(alpha: 0.14);
      } else {
        final alpha = isDraft ? 0.72 : (isSolid ? 1.0 : 0.86);
        paint.color = baseColor.withValues(alpha: alpha);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PdfMaskPainter old) =>
      old.masks != masks ||
      old.draftMask != draftMask ||
      old.selectedMaskId != selectedMaskId ||
      old.maskMode != maskMode;
}
