import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../providers/quran_providers.dart';
import '../services/fast_media_loader.dart';
import '../services/file_layer_prefs_service.dart';
import '../services/media_library_models.dart';
import '../services/media_library_service.dart';
import '../widgets/image_filter_utils.dart';
import '../widgets/media_library_dialogs.dart';
import '../widgets/studio_canvas_controls.dart';
import '../widgets/whiteboard_image_editor.dart';

enum _EditorTab { none, crop, filters, adjust, text, draw }

enum _DrawTool { pen, highlighter, rect, circle, line, eraser }

enum _AdjustParam {
  brightness,
  contrast,
  saturation,
  exposure,
  warmth,
  tint,
  highlights,
  shadows,
  sharpness,
  vignette,
  fade,
}

enum _TextDesignPreset { classic, badge, pill, outline, glow, quote }

enum _TextSubTab { style, design, font, color, bg, size }

class _MarkupStroke {
  final _DrawTool tool;
  final Color color;
  final double widthNorm;
  final List<Offset> points; // normalized 0..1 relative to cropped image

  const _MarkupStroke({
    this.tool = _DrawTool.pen,
    required this.color,
    required this.widthNorm,
    required this.points,
  });
}

class _TextLayerItem {
  final String id;
  final String text;
  final Offset posNorm; // center point 0..1 relative to cropped image
  final double fontSizeNorm; // fraction of image width (0.02 .. 0.22)
  final double scale;
  final double rotation; // radians
  final String fontFamily;
  final _TextDesignPreset design;
  final Color color;
  final Color? bgColor;
  final bool shadowEnabled;
  final bool outlineEnabled;
  final bool bold;
  final bool italic;
  final bool underline;
  final TextAlign align;

  const _TextLayerItem({
    required this.id,
    required this.text,
    this.posNorm = const Offset(0.5, 0.5),
    this.fontSizeNorm = 0.075,
    this.scale = 1.0,
    this.rotation = 0.0,
    this.fontFamily = 'PlusJakartaSans',
    this.design = _TextDesignPreset.classic,
    this.color = Colors.white,
    this.bgColor,
    this.shadowEnabled = true,
    this.outlineEnabled = false,
    this.bold = true,
    this.italic = false,
    this.underline = false,
    this.align = TextAlign.center,
  });

  _TextLayerItem copyWith({
    String? text,
    Offset? posNorm,
    double? fontSizeNorm,
    double? scale,
    double? rotation,
    String? fontFamily,
    _TextDesignPreset? design,
    Color? color,
    Color? bgColor,
    bool clearBgColor = false,
    bool? shadowEnabled,
    bool? outlineEnabled,
    bool? bold,
    bool? italic,
    bool? underline,
    TextAlign? align,
  }) {
    return _TextLayerItem(
      id: id,
      text: text ?? this.text,
      posNorm: posNorm ?? this.posNorm,
      fontSizeNorm: fontSizeNorm ?? this.fontSizeNorm,
      scale: scale ?? this.scale,
      rotation: rotation ?? this.rotation,
      fontFamily: fontFamily ?? this.fontFamily,
      design: design ?? this.design,
      color: color ?? this.color,
      bgColor: clearBgColor ? null : (bgColor ?? this.bgColor),
      shadowEnabled: shadowEnabled ?? this.shadowEnabled,
      outlineEnabled: outlineEnabled ?? this.outlineEnabled,
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      align: align ?? this.align,
    );
  }
}

class _ImageEditSnapshot {
  final double cropL, cropT, cropR, cropB;
  final double rotationDeg;
  final bool flipX;
  final bool flipY;
  final double stretchX;
  final double stretchY;
  final WhiteboardImageFilter filter;
  final List<_MarkupStroke> strokes;
  final List<_TextLayerItem> textLayers;

  const _ImageEditSnapshot({
    required this.cropL,
    required this.cropT,
    required this.cropR,
    required this.cropB,
    required this.rotationDeg,
    required this.flipX,
    required this.flipY,
    required this.stretchX,
    required this.stretchY,
    required this.filter,
    required this.strokes,
    required this.textLayers,
  });
}

/// Full-screen Image Editor Studio for AnyFile:
/// - Default neutral Pan & Zoom view (no tool active on launch)
/// - Raw Listener Hold-to-Compare Original (fixes AppBar hold interruption)
/// - Inline 2-Row Bottom Dock (zero popups for Crop, Stretch, Filters, Adjust, Text, Draw)
/// - Pan & zoom image directly inside selected Aspect Ratio crop frame
/// - 8 categorized offline Filter Packs (32 presets) with live miniature previews
/// - Single-line Adjust icons + single long inline slider (11 tuning params)
/// - Full editable Text Studio: drag, resize, rotate, double-tap edit, fonts, designs, colors
/// - Inline Draw with Pen, Highlighter, Shapes & Eraser
class ImageEditorScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;
  final MediaItemMeta initialMeta;
  final List<MediaLibraryItem>? queue;
  final Uint8List? initialThumbnail;
  final Map<String, Uint8List?>? thumbsMap;

  const ImageEditorScreen({
    super.key,
    required this.item,
    this.initialMeta = const MediaItemMeta(),
    this.queue,
    this.initialThumbnail,
    this.thumbsMap,
  });

  @override
  ConsumerState<ImageEditorScreen> createState() => _ImageEditorScreenState();
}

class _ImageEditorScreenState extends ConsumerState<ImageEditorScreen> {
  late MediaLibraryItem _currentItem;
  late List<MediaLibraryItem> _queue;
  int _queueIndex = 0;
  late MediaItemMeta _meta;

  final TransformationController _viewTransformCtrl = TransformationController();
  double _viewZoomScale = 1.0;
  FileLayerPrefs _layerPrefs = const FileLayerPrefs();
  final Map<String, ui.Image> _previewCache = {};
  final Set<String> _prefetchInFlight = {};
  Uint8List? _currentThumb;
  int _loadToken = 0;

  // Neutral Pan/Zoom left-right gallery swipe tracking
  int _swipePointerCount = 0;
  Offset _swipeStartPos = Offset.zero;
  int _swipeStartMs = 0;
  bool _swipeEligible = false;
  double _swipeDragDx = 0.0;

  ui.Image? _image;
  bool _loading = true;
  bool _saving = false;
  bool _error = false;

  // Default: neutral Pan & Zoom mode (confirmed user preference)
  _EditorTab _activeTab = _EditorTab.none;
  bool _compareOriginal = false;

  // Crop / Transform state
  double _cropL = 0.0;
  double _cropT = 0.0;
  double _cropR = 1.0;
  double _cropB = 1.0;
  double? _cropRatio; // null = Free
  double _rotationDeg = 0.0;
  bool _flipX = false;
  bool _flipY = false;
  double _stretchX = 1.0;
  double _stretchY = 1.0;
  bool _showStretchSliders = false;

  // Crop gesture temp state (for pinch-zoom & drag inside aspect frame)
  double _cropPinchStartScale = 1.0;
  Rect _cropPinchStartRect = const Rect.fromLTRB(0, 0, 1, 1);
  Offset _cropPinchStartFocal = Offset.zero;
  int? _activeCropCorner; // 0=TL, 1=TR, 2=BR, 3=BL

  // Filters & Adjust state
  ImageFilterPack _activePack = ImageFilterPack.basic;
  _AdjustParam _activeAdjust = _AdjustParam.brightness;
  WhiteboardImageFilter _filter = WhiteboardImageFilter.original;

  // Text Studio state
  final List<_TextLayerItem> _textLayers = [];
  String? _selectedTextId;
  _TextSubTab _textSubTab = _TextSubTab.design;
  int _textIdCounter = 0;

  // Draw state
  final List<_MarkupStroke> _strokes = [];
  _MarkupStroke? _activeStroke;
  _DrawTool _drawTool = _DrawTool.pen;
  Color _penColor = const Color(0xFFEF4444);
  double _widthNorm = 0.008;

  // Undo / Redo stacks
  final List<_ImageEditSnapshot> _undoStack = [];
  final List<_ImageEditSnapshot> _redoStack = [];

  static const List<Color> _paletteColors = [
    Color(0xFFFFFFFF),
    Color(0xFF111827),
    Color(0xFFEF4444),
    Color(0xFFF97316),
    Color(0xFFFACC15),
    Color(0xFF10B981),
    Color(0xFF047857),
    Color(0xFF06B6D4),
    Color(0xFF3B82F6),
    Color(0xFF6366F1),
    Color(0xFF8B5CF6),
    Color(0xFFEC4899),
    Color(0xFF78350F),
    Color(0xFF9CA3AF),
  ];

  static const List<(String, String)> _bundledFonts = [
    ('Modern', 'PlusJakartaSans'),
    ('Amiri', 'Amiri'),
    ('Nastaliq', 'IndoPakNastaleeq'),
    ('Malayalam', 'NotoSansMalayalam'),
    ('Arabic', 'NotoSansArabic'),
    ('Quran', 'AmiriQuran'),
  ];

  static const List<(String, double?)> _aspectPresets = [
    ('Free', null),
    ('1:1', 1.0),
    ('4:5', 4.0 / 5.0),
    ('4:3', 4.0 / 3.0),
    ('3:2', 3.0 / 2.0),
    ('16:9', 16.0 / 9.0),
    ('9:16', 9.0 / 16.0),
    ('A4', 1.0 / 1.414),
  ];

  @override
  void initState() {
    super.initState();
    _currentItem = widget.item;
    final incoming = widget.queue ?? const [];
    _queue = incoming.isNotEmpty
        ? List<MediaLibraryItem>.from(incoming)
        : [widget.item];
    _queueIndex =
        _queue.indexWhere((e) => e.stableKey == _currentItem.stableKey);
    if (_queueIndex < 0) _queueIndex = 0;
    _meta = widget.initialMeta;
    _currentThumb =
        widget.thumbsMap?[_currentItem.stableKey] ?? widget.initialThumbnail;
    _viewTransformCtrl.addListener(_onViewTransformChanged);
    unawaited(_loadLayerPrefs());
    unawaited(_loadImage());
  }

  void _onViewTransformChanged() {
    final s = _viewTransformCtrl.value.getMaxScaleOnAxis();
    if ((s - _viewZoomScale).abs() > 0.015 && mounted) {
      setState(() => _viewZoomScale = s);
    }
  }

  Future<void> _loadLayerPrefs() async {
    final loaded =
        await FileLayerPrefsService.instance.load(_currentItem.stableKey);
    if (!mounted) return;
    setState(() => _layerPrefs = loaded);
  }

  String _textLayerKey(String id) => 'img_txt_$id';

  String _strokeLayerKey(int index) => 'img_stroke_$index';

  bool _isLayerHidden(String key) => _layerPrefs.hiddenIds.contains(key);

  bool _isLayerLocked(String key) => _layerPrefs.lockedIds.contains(key);

  List<_TextLayerItem> get _visibleTextLayers => [
        for (final l in _textLayers)
          if (!_isLayerHidden(_textLayerKey(l.id))) l,
      ];

  List<_MarkupStroke> get _visibleStrokes => [
        for (int i = 0; i < _strokes.length; i++)
          if (!_isLayerHidden(_strokeLayerKey(i))) _strokes[i],
      ];

  Future<void> _openLayersSheet(AppStrings t) async {
    final entries = <StudioLayerEntry>[
      // Top-most text layers first
      for (int i = _textLayers.length - 1; i >= 0; i--)
        () {
          final l = _textLayers[i];
          final key = _textLayerKey(l.id);
          return StudioLayerEntry(
            id: 'txt:$i',
            title: l.text.trim().isEmpty ? 'Text Layer ${i + 1}' : l.text.trim(),
            subtitle: 'Text Layer',
            icon: Icons.text_fields_rounded,
            isHidden: _isLayerHidden(key),
            isLocked: _isLayerLocked(key),
            isSelected: l.id == _selectedTextId,
            canReorder: _textLayers.length > 1,
            canDelete: true,
          );
        }(),
      for (int i = _strokes.length - 1; i >= 0; i--)
        () {
          final s = _strokes[i];
          final key = _strokeLayerKey(i);
          return StudioLayerEntry(
            id: 'str:$i',
            title: '${s.tool.name.toUpperCase()} Stroke ${i + 1}',
            subtitle: '${s.points.length} points',
            icon: s.tool == _DrawTool.highlighter
                ? Icons.border_color_rounded
                : Icons.draw_rounded,
            isHidden: _isLayerHidden(key),
            isLocked: _isLayerLocked(key),
            canReorder: false,
            canDelete: true,
          );
        }(),
      StudioLayerEntry(
        id: 'bg',
        title: 'Background Photo',
        subtitle: _image != null ? '${_image!.width} × ${_image!.height} px' : '',
        icon: Icons.photo_outlined,
        isHidden: _isLayerHidden('img_bg'),
        isLocked: _isLayerLocked('img_bg'),
        canHide: false,
        canReorder: false,
        canDelete: false,
      ),
    ];

    await showUnifiedLayersSheet(
      context,
      title: 'Image Layers',
      accent: const Color(0xFF047857),
      entries: entries,
      emptyMessage: 'No layers yet.',
      onSelect: (id) {
        if (id.startsWith('txt:')) {
          final idx = int.tryParse(id.substring(4));
          if (idx == null || idx < 0 || idx >= _textLayers.length) return;
          setState(() {
            _activeTab = _EditorTab.text;
            _selectedTextId = _textLayers[idx].id;
          });
        }
      },
      onToggleHide: (id) async {
        String? key;
        if (id.startsWith('txt:')) {
          final idx = int.tryParse(id.substring(4));
          if (idx != null && idx >= 0 && idx < _textLayers.length) {
            key = _textLayerKey(_textLayers[idx].id);
          }
        } else if (id.startsWith('str:')) {
          final idx = int.tryParse(id.substring(4));
          if (idx != null && idx >= 0 && idx < _strokes.length) {
            key = _strokeLayerKey(idx);
          }
        }
        if (key == null) return;
        final updated = await FileLayerPrefsService.instance
            .toggleHide(_currentItem.stableKey, key);
        if (!mounted) return;
        setState(() => _layerPrefs = updated);
      },
      onToggleLock: (id) async {
        String? key;
        if (id == 'bg') {
          key = 'img_bg';
        } else if (id.startsWith('txt:')) {
          final idx = int.tryParse(id.substring(4));
          if (idx != null && idx >= 0 && idx < _textLayers.length) {
            key = _textLayerKey(_textLayers[idx].id);
          }
        } else if (id.startsWith('str:')) {
          final idx = int.tryParse(id.substring(4));
          if (idx != null && idx >= 0 && idx < _strokes.length) {
            key = _strokeLayerKey(idx);
          }
        }
        if (key == null) return;
        final updated = await FileLayerPrefsService.instance
            .toggleLock(_currentItem.stableKey, key);
        if (!mounted) return;
        setState(() => _layerPrefs = updated);
      },
      onMoveUp: (id) {
        if (!id.startsWith('txt:')) return;
        final idx = int.tryParse(id.substring(4));
        if (idx == null || idx < 0 || idx >= _textLayers.length - 1) return;
        _pushHistory();
        setState(() {
          final item = _textLayers.removeAt(idx);
          _textLayers.insert(idx + 1, item);
        });
      },
      onMoveDown: (id) {
        if (!id.startsWith('txt:')) return;
        final idx = int.tryParse(id.substring(4));
        if (idx == null || idx <= 0 || idx >= _textLayers.length) return;
        _pushHistory();
        setState(() {
          final item = _textLayers.removeAt(idx);
          _textLayers.insert(idx - 1, item);
        });
      },
      onDelete: (id) {
        if (id.startsWith('txt:')) {
          final idx = int.tryParse(id.substring(4));
          if (idx == null || idx < 0 || idx >= _textLayers.length) return;
          if (_isLayerLocked(_textLayerKey(_textLayers[idx].id))) return;
          _pushHistory();
          setState(() {
            final removed = _textLayers.removeAt(idx);
            if (_selectedTextId == removed.id) _selectedTextId = null;
          });
        } else if (id.startsWith('str:')) {
          final idx = int.tryParse(id.substring(4));
          if (idx == null || idx < 0 || idx >= _strokes.length) return;
          if (_isLayerLocked(_strokeLayerKey(idx))) return;
          _pushHistory();
          setState(() => _strokes.removeAt(idx));
        }
      },
    );
  }

  @override
  void dispose() {
    _loadToken++;
    _viewTransformCtrl.removeListener(_onViewTransformChanged);
    _viewTransformCtrl.dispose();
    for (final img in _previewCache.values) {
      img.dispose();
    }
    _previewCache.clear();
    _image = null;
    super.dispose();
  }

  _ImageEditSnapshot _captureSnapshot() => _ImageEditSnapshot(
        cropL: _cropL,
        cropT: _cropT,
        cropR: _cropR,
        cropB: _cropB,
        rotationDeg: _rotationDeg,
        flipX: _flipX,
        flipY: _flipY,
        stretchX: _stretchX,
        stretchY: _stretchY,
        filter: _filter,
        strokes: List<_MarkupStroke>.from(_strokes),
        textLayers: List<_TextLayerItem>.from(_textLayers),
      );

  void _pushHistory() {
    _undoStack.add(_captureSnapshot());
    if (_undoStack.length > 35) _undoStack.removeAt(0);
    _redoStack.clear();
  }

  void _restoreSnapshot(_ImageEditSnapshot s) {
    setState(() {
      _cropL = s.cropL;
      _cropT = s.cropT;
      _cropR = s.cropR;
      _cropB = s.cropB;
      _rotationDeg = s.rotationDeg;
      _flipX = s.flipX;
      _flipY = s.flipY;
      _stretchX = s.stretchX;
      _stretchY = s.stretchY;
      _filter = s.filter;
      _strokes
        ..clear()
        ..addAll(s.strokes);
      _textLayers
        ..clear()
        ..addAll(s.textLayers);
      _activeStroke = null;
      if (_selectedTextId != null &&
          !_textLayers.any((e) => e.id == _selectedTextId)) {
        _selectedTextId = null;
      }
    });
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_captureSnapshot());
    _restoreSnapshot(_undoStack.removeLast());
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_captureSnapshot());
    _restoreSnapshot(_redoStack.removeLast());
  }

  Future<Uint8List?> _readItemBytesFast(MediaLibraryItem item) async {
    if (!kIsWeb && item.path.isNotEmpty) {
      final fast = await readFastLocalFileBytes(item.path);
      if (fast != null && fast.isNotEmpty) return fast;
    }
    return readMediaItemBytes(item);
  }

  void _trimPreviewCache() {
    final keep = <String>{_currentItem.stableKey};
    if (_queueIndex > 0) keep.add(_queue[_queueIndex - 1].stableKey);
    if (_queueIndex < _queue.length - 1) {
      keep.add(_queue[_queueIndex + 1].stableKey);
    }
    final toRemove = _previewCache.keys.where((k) => !keep.contains(k)).toList();
    for (final k in toRemove) {
      _previewCache.remove(k)?.dispose();
    }
  }

  Future<void> _prefetchNeighbors() async {
    final indices = <int>[
      if (_queueIndex + 1 < _queue.length) _queueIndex + 1,
      if (_queueIndex - 1 >= 0) _queueIndex - 1,
    ];
    for (final idx in indices) {
      if (!mounted) return;
      final item = _queue[idx];
      final key = item.stableKey;
      if (_previewCache.containsKey(key) || _prefetchInFlight.contains(key)) {
        continue;
      }
      _prefetchInFlight.add(key);
      try {
        final bytes = await _readItemBytesFast(item);
        if (bytes == null || bytes.isEmpty || !mounted) continue;
        final decoded = await decodeUiImageBytes(bytes, targetWidth: 1600);
        if (decoded == null) continue;
        if (!mounted || (idx - _queueIndex).abs() > 1) {
          decoded.dispose();
          continue;
        }
        _previewCache[key]?.dispose();
        _previewCache[key] = decoded;
        _trimPreviewCache();
      } catch (_) {
        // Ignore silent prefetch failures.
      } finally {
        _prefetchInFlight.remove(key);
      }
    }
  }

  Future<void> _loadImage() async {
    final token = ++_loadToken;
    final item = _currentItem;
    final key = item.stableKey;

    final cached = _previewCache[key];
    if (cached != null) {
      _viewTransformCtrl.value = Matrix4.identity();
      setState(() {
        _image = cached;
        _loading = false;
        _error = false;
        _currentThumb = widget.thumbsMap?[key] ??
            (key == widget.item.stableKey ? widget.initialThumbnail : null);
      });
      _trimPreviewCache();
      unawaited(_prefetchNeighbors());
      return;
    }

    setState(() {
      _loading = true;
      _error = false;
      _image = null;
      _currentThumb = widget.thumbsMap?[key] ??
          (key == widget.item.stableKey ? widget.initialThumbnail : null);
    });

    try {
      final bytes = await _readItemBytesFast(item);
      if (bytes == null || bytes.isEmpty) {
        if (mounted && token == _loadToken) {
          setState(() {
            _loading = false;
            _error = true;
          });
        }
        return;
      }
      final decoded = await decodeUiImageBytes(bytes, targetWidth: 1800);
      if (!mounted || token != _loadToken) {
        decoded?.dispose();
        return;
      }
      if (decoded == null) {
        setState(() {
          _loading = false;
          _error = true;
        });
        return;
      }
      _previewCache[key]?.dispose();
      _previewCache[key] = decoded;
      _trimPreviewCache();
      _viewTransformCtrl.value = Matrix4.identity();
      setState(() {
        _image = decoded;
        _loading = false;
      });
      unawaited(_prefetchNeighbors());
    } catch (_) {
      if (mounted && token == _loadToken) {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
    }
  }

  void _resetAllEditsState() {
    _cropL = 0.0;
    _cropT = 0.0;
    _cropR = 1.0;
    _cropB = 1.0;
    _cropRatio = null;
    _rotationDeg = 0.0;
    _flipX = false;
    _flipY = false;
    _stretchX = 1.0;
    _stretchY = 1.0;
    _showStretchSliders = false;
    _filter = WhiteboardImageFilter.original;
    _strokes.clear();
    _activeStroke = null;
    _textLayers.clear();
    _selectedTextId = null;
    _undoStack.clear();
    _redoStack.clear();
    _viewTransformCtrl.value = Matrix4.identity();
  }

  Future<void> _switchToImageIndex(int nextIdx) async {
    if (nextIdx < 0 || nextIdx >= _queue.length || nextIdx == _queueIndex) {
      return;
    }
    if (_hasEdits) {
      final t = ref.read(stringsProvider);
      final leave = await confirmDiscardUnsavedChanges(context, strings: t);
      if (!leave || !mounted) return;
    }
    final nextItem = _queue[nextIdx];
    final metaFuture = MediaLibraryService.instance.getMeta(nextItem.stableKey);
    setState(() {
      _queueIndex = nextIdx;
      _currentItem = nextItem;
      _resetAllEditsState();
      _swipeDragDx = 0.0;
    });
    unawaited(_loadImage());
    final nextMeta = await metaFuture;
    if (mounted && _currentItem.stableKey == nextItem.stableKey) {
      setState(() => _meta = nextMeta);
    }
  }

  bool get _hasEdits =>
      _cropL > 0.001 ||
      _cropT > 0.001 ||
      _cropR < 0.999 ||
      _cropB < 0.999 ||
      _rotationDeg.abs() > 0.1 ||
      _flipX ||
      _flipY ||
      (_stretchX - 1.0).abs() > 0.01 ||
      (_stretchY - 1.0).abs() > 0.01 ||
      !_filter.isIdentity ||
      _strokes.isNotEmpty ||
      _textLayers.isNotEmpty;

  String get _displayTitle =>
      _meta.customTitle?.trim().isNotEmpty == true
          ? _meta.customTitle!.trim()
          : _currentItem.name;

  _TextLayerItem? get _selectedText {
    final id = _selectedTextId;
    if (id == null) return null;
    for (final item in _textLayers) {
      if (item.id == id) return item;
    }
    return null;
  }

  void _updateSelectedText(_TextLayerItem updated, {bool recordHistory = false}) {
    final idx = _textLayers.indexWhere((e) => e.id == updated.id);
    if (idx < 0) return;
    if (recordHistory) _pushHistory();
    setState(() {
      _textLayers[idx] = updated;
    });
  }

  void _applyAspectPreset(double? targetRatio) {
    final img = _image;
    if (img == null) return;
    _pushHistory();
    if (targetRatio == null) {
      setState(() {
        _cropRatio = null;
        _cropL = 0.0;
        _cropT = 0.0;
        _cropR = 1.0;
        _cropB = 1.0;
      });
      return;
    }
    final double imgRatio = img.width / math.max(1.0, img.height.toDouble());
    double l = 0.0, t = 0.0, r = 1.0, b = 1.0;
    if (targetRatio > imgRatio) {
      final fracH = (imgRatio / targetRatio).clamp(0.12, 1.0);
      final pad = (1.0 - fracH) / 2.0;
      t = pad;
      b = 1.0 - pad;
    } else {
      final fracW = (targetRatio / imgRatio).clamp(0.12, 1.0);
      final pad = (1.0 - fracW) / 2.0;
      l = pad;
      r = 1.0 - pad;
    }
    setState(() {
      _cropRatio = targetRatio;
      _cropL = l;
      _cropT = t;
      _cropR = r;
      _cropB = b;
    });
  }

  void _resetCropAndTransform() {
    _pushHistory();
    setState(() {
      _cropRatio = null;
      _cropL = 0.0;
      _cropT = 0.0;
      _cropR = 1.0;
      _cropB = 1.0;
      _rotationDeg = 0.0;
      _flipX = false;
      _flipY = false;
      _stretchX = 1.0;
      _stretchY = 1.0;
    });
  }

  Future<void> _openTextInputDialog(AppStrings t, {_TextLayerItem? existing}) async {
    final ctrl = TextEditingController(text: existing?.text ?? '');
    final entered = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: t.textDirection,
        child: AlertDialog(
          title: Text(t.ieTextDialogTitle),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            maxLines: 3,
            minLines: 1,
            decoration: InputDecoration(
              hintText: t.ieTextDefaultSample,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(t.anyFileCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: Text(existing == null ? t.ieTextAddBtn : t.ieTextEditBtn),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (!mounted || entered == null || entered.isEmpty) return;

    _pushHistory();
    if (existing != null) {
      _updateSelectedText(existing.copyWith(text: entered));
    } else {
      final newId = 'txt_${++_textIdCounter}_${DateTime.now().millisecondsSinceEpoch}';
      final created = _TextLayerItem(
        id: newId,
        text: entered,
        posNorm: const Offset(0.5, 0.5),
      );
      setState(() {
        _textLayers.add(created);
        _selectedTextId = newId;
        _activeTab = _EditorTab.text;
      });
    }
  }

  void _applyTextDesign(_TextLayerItem item, _TextDesignPreset preset) {
    _pushHistory();
    _TextLayerItem next;
    switch (preset) {
      case _TextDesignPreset.classic:
        next = item.copyWith(
          design: preset,
          clearBgColor: true,
          shadowEnabled: true,
          outlineEnabled: false,
        );
        break;
      case _TextDesignPreset.badge:
        next = item.copyWith(
          design: preset,
          bgColor: item.color.computeLuminance() > 0.5
              ? const Color(0xCC111827)
              : const Color(0xDDFFFFFF),
          shadowEnabled: false,
          outlineEnabled: false,
        );
        break;
      case _TextDesignPreset.pill:
        next = item.copyWith(
          design: preset,
          bgColor: const Color(0xE6047857),
          color: Colors.white,
          shadowEnabled: true,
          outlineEnabled: false,
        );
        break;
      case _TextDesignPreset.outline:
        next = item.copyWith(
          design: preset,
          clearBgColor: true,
          outlineEnabled: true,
          shadowEnabled: false,
        );
        break;
      case _TextDesignPreset.glow:
        next = item.copyWith(
          design: preset,
          clearBgColor: true,
          shadowEnabled: true,
          outlineEnabled: false,
        );
        break;
      case _TextDesignPreset.quote:
        next = item.copyWith(
          design: preset,
          bgColor: const Color(0x88000000),
          italic: true,
          shadowEnabled: true,
          outlineEnabled: false,
        );
        break;
    }
    _updateSelectedText(next);
  }

  double _getAdjustValue(_AdjustParam param) {
    switch (param) {
      case _AdjustParam.brightness:
        return _filter.brightness;
      case _AdjustParam.contrast:
        return _filter.contrast;
      case _AdjustParam.saturation:
        return _filter.saturation;
      case _AdjustParam.exposure:
        return _filter.exposure;
      case _AdjustParam.warmth:
        return _filter.warmth;
      case _AdjustParam.tint:
        return _filter.tint;
      case _AdjustParam.highlights:
        return _filter.highlights;
      case _AdjustParam.shadows:
        return _filter.shadows;
      case _AdjustParam.sharpness:
        return _filter.sharpness;
      case _AdjustParam.vignette:
        return _filter.vignette;
      case _AdjustParam.fade:
        return _filter.fade;
    }
  }

  (double, double) _adjustRange(_AdjustParam param) {
    switch (param) {
      case _AdjustParam.sharpness:
      case _AdjustParam.vignette:
      case _AdjustParam.fade:
        return (0.0, 1.0);
      default:
        return (-1.0, 1.0);
    }
  }

  void _setAdjustValue(_AdjustParam param, double v) {
    setState(() {
      switch (param) {
        case _AdjustParam.brightness:
          _filter = _filter.copyWith(presetId: 'custom', brightness: v);
          break;
        case _AdjustParam.contrast:
          _filter = _filter.copyWith(presetId: 'custom', contrast: v);
          break;
        case _AdjustParam.saturation:
          _filter = _filter.copyWith(
            presetId: 'custom',
            saturation: v,
            grayscale: false,
          );
          break;
        case _AdjustParam.exposure:
          _filter = _filter.copyWith(presetId: 'custom', exposure: v);
          break;
        case _AdjustParam.warmth:
          _filter = _filter.copyWith(presetId: 'custom', warmth: v);
          break;
        case _AdjustParam.tint:
          _filter = _filter.copyWith(presetId: 'custom', tint: v);
          break;
        case _AdjustParam.highlights:
          _filter = _filter.copyWith(presetId: 'custom', highlights: v);
          break;
        case _AdjustParam.shadows:
          _filter = _filter.copyWith(presetId: 'custom', shadows: v);
          break;
        case _AdjustParam.sharpness:
          _filter = _filter.copyWith(presetId: 'custom', sharpness: v);
          break;
        case _AdjustParam.vignette:
          _filter = _filter.copyWith(presetId: 'custom', vignette: v);
          break;
        case _AdjustParam.fade:
          _filter = _filter.copyWith(presetId: 'custom', fade: v);
          break;
      }
    });
  }

  String _adjustLabel(_AdjustParam param, AppStrings t) {
    switch (param) {
      case _AdjustParam.brightness:
        return t.ieTuneBrightness;
      case _AdjustParam.contrast:
        return t.ieTuneContrast;
      case _AdjustParam.saturation:
        return t.ieTuneSaturation;
      case _AdjustParam.exposure:
        return t.ieTuneExposure;
      case _AdjustParam.warmth:
        return t.ieTuneWarmth;
      case _AdjustParam.tint:
        return t.ieTuneTint;
      case _AdjustParam.highlights:
        return t.ieTuneHighlights;
      case _AdjustParam.shadows:
        return t.ieTuneShadows;
      case _AdjustParam.sharpness:
        return t.ieTuneSharpness;
      case _AdjustParam.vignette:
        return t.ieTuneVignette;
      case _AdjustParam.fade:
        return t.ieTuneFade;
    }
  }

  IconData _adjustIcon(_AdjustParam param) {
    switch (param) {
      case _AdjustParam.brightness:
        return Icons.wb_sunny_outlined;
      case _AdjustParam.contrast:
        return Icons.contrast_rounded;
      case _AdjustParam.saturation:
        return Icons.palette_outlined;
      case _AdjustParam.exposure:
        return Icons.exposure_rounded;
      case _AdjustParam.warmth:
        return Icons.thermostat_rounded;
      case _AdjustParam.tint:
        return Icons.gradient_rounded;
      case _AdjustParam.highlights:
        return Icons.highlight_rounded;
      case _AdjustParam.shadows:
        return Icons.brightness_2_outlined;
      case _AdjustParam.sharpness:
        return Icons.details_rounded;
      case _AdjustParam.vignette:
        return Icons.vignette_rounded;
      case _AdjustParam.fade:
        return Icons.blur_on_rounded;
    }
  }

  void _eraseStrokeAt(Offset normPt) {
    final hitIdx = _strokes.lastIndexWhere((st) {
      for (final p in st.points) {
        if ((p - normPt).distance < 0.045) return true;
      }
      return false;
    });
    if (hitIdx >= 0) {
      _pushHistory();
      setState(() => _strokes.removeAt(hitIdx));
    }
  }

  Future<void> _saveImage(AppStrings t) async {
    final previewImg = _image;
    if (previewImg == null || _saving) return;

    final mode = await showSaveOriginalOrDuplicateDialog(
      context,
      strings: t,
    );
    if (mode == SaveTargetMode.cancel || !mounted) return;

    setState(() => _saving = true);
    ui.Image? hiResImg;
    try {
      // Decode higher-resolution source for final export so edits stay crisp.
      final srcBytes = await _readItemBytesFast(_currentItem);
      if (srcBytes != null && srcBytes.isNotEmpty) {
        hiResImg = await decodeUiImageBytes(srcBytes, targetWidth: 2800);
      }
      final img = hiResImg ?? previewImg;

      final double srcW = (_cropR - _cropL).clamp(0.02, 1.0) * img.width;
      final double srcH = (_cropB - _cropT).clamp(0.02, 1.0) * img.height;
      final double drawW = (srcW * _stretchX).clamp(64.0, 2600.0);
      final double drawH = (srcH * _stretchY).clamp(64.0, 2600.0);
      final double rad = _rotationDeg * math.pi / 180.0;
      final double cosA = math.cos(rad).abs();
      final double sinA = math.sin(rad).abs();
      final double outW = (drawW * cosA + drawH * sinA).clamp(64.0, 2800.0);
      final double outH = (drawW * sinA + drawH * cosA).clamp(64.0, 2800.0);

      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, outW, outH));
      canvas.save();
      canvas.translate(outW / 2, outH / 2);
      if (_rotationDeg.abs() > 0.01) canvas.rotate(rad);
      if (_flipX || _flipY) {
        canvas.scale(_flipX ? -1.0 : 1.0, _flipY ? -1.0 : 1.0);
      }
      final src = Rect.fromLTRB(
        _cropL * img.width,
        _cropT * img.height,
        _cropR * img.width,
        _cropB * img.height,
      );
      final dst = Rect.fromCenter(
        center: Offset.zero,
        width: drawW,
        height: drawH,
      );
      final paint = Paint()
        ..isAntiAlias = true
        ..filterQuality = FilterQuality.high
        ..colorFilter = _filter.toColorFilter();
      canvas.drawImageRect(img, src, dst, paint);
      _filter.paintOverlays(canvas, dst);
      _paintMarkupList(canvas, dst, _strokes, maxStroke: 54.0);
      _paintTextLayers(canvas, dst, _textLayers);
      canvas.restore();

      final picture = recorder.endRecording();
      final outImg = await picture.toImage(outW.round(), outH.round());
      final byteData = await outImg.toByteData(format: ui.ImageByteFormat.png);
      outImg.dispose();
      picture.dispose();
      if (byteData == null || !mounted) return;
      final pngBytes = byteData.buffer.asUint8List();

      final stem = _currentItem.name.contains('.')
          ? _currentItem.name.substring(0, _currentItem.name.lastIndexOf('.'))
          : _currentItem.name;
      final targetName = mode == SaveTargetMode.overwriteOriginal
          ? _currentItem.name
          : '$stem.png';

      await saveEditedMediaBytes(
        context,
        strings: t,
        item: _currentItem,
        bytes: pngBytes,
        mode: mode,
        suggestedFileName: targetName,
      );
    } finally {
      hiResImg?.dispose();
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final headerBg = AppBranding.headerColor(isDark: isDark);

    return PopScope(
      canPop: !_hasEdits,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await confirmDiscardUnsavedChanges(context, strings: t);
        if (leave && context.mounted) Navigator.pop(context);
      },
      child: Directionality(
        textDirection: t.textDirection,
        child: Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: headerBg,
            foregroundColor: Colors.white,
            titleSpacing: 4,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _displayTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (_queue.length > 1)
                  Text(
                    '${_queueIndex + 1} / ${_queue.length}',
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: Colors.white70,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'Layers',
                icon: const Icon(Icons.layers_rounded, size: 20),
                onPressed: _image == null ? null : () => _openLayersSheet(t),
              ),
              IconButton(
                tooltip: t.proUndo,
                icon: const Icon(Icons.undo_rounded, size: 20),
                onPressed: _undoStack.isEmpty ? null : _undo,
              ),
              IconButton(
                tooltip: t.proRedo,
                icon: const Icon(Icons.redo_rounded, size: 20),
                onPressed: _redoStack.isEmpty ? null : _redo,
              ),
              // Raw Listener fixes Hold-to-Compare losing gesture arena in AppBar!
              Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) {
                  if (!_compareOriginal) {
                    setState(() => _compareOriginal = true);
                  }
                },
                onPointerUp: (_) {
                  if (_compareOriginal) {
                    setState(() => _compareOriginal = false);
                  }
                },
                onPointerCancel: (_) {
                  if (_compareOriginal) {
                    setState(() => _compareOriginal = false);
                  }
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  child: Tooltip(
                    message: t.ieHoldCompareHint,
                    child: Icon(
                      Icons.compare_rounded,
                      size: 21,
                      color: _compareOriginal
                          ? const Color(0xFF6EE7B7)
                          : Colors.white,
                    ),
                  ),
                ),
              ),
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
                onPressed: _loading || _error || _saving
                    ? null
                    : () => _saveImage(t),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_vert_rounded),
                onSelected: (act) async {
                  if (act == 'star') {
                    final updated = await confirmUnstarAndToggle(
                      context,
                      strings: t,
                      itemKey: _currentItem.stableKey,
                      currentlyStarred: _meta.isStarred,
                    );
                    if (updated != null && mounted) {
                      setState(() => _meta = updated);
                    }
                  } else if (act == 'share') {
                    await shareMediaItem(
                      _currentItem,
                      displayTitle: _displayTitle,
                    );
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'star',
                    child: Row(
                      children: [
                        Icon(
                          _meta.isStarred
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
                          size: 18,
                          color: _meta.isStarred
                              ? const Color(0xFFF59E0B)
                              : null,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          _meta.isStarred
                              ? t.mediaUnstarLabel
                              : t.mediaStarLabel,
                        ),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'share',
                    child: Row(
                      children: [
                        const Icon(Icons.share_rounded, size: 18),
                        const SizedBox(width: 10),
                        Text(t.share),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
          body: _loading
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    if (_currentThumb != null && _currentThumb!.isNotEmpty)
                      Center(
                        child: Image.memory(
                          _currentThumb!,
                          fit: BoxFit.contain,
                          gaplessPlayback: true,
                        ),
                      ),
                    const Positioned(
                      top: 12,
                      right: 14,
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white70,
                        ),
                      ),
                    ),
                    if (_currentThumb == null || _currentThumb!.isEmpty)
                      const Center(
                        child: CircularProgressIndicator(color: Colors.white),
                      ),
                  ],
                )
              : _error || _image == null
                  ? Center(
                      child: Text(
                        t.mediaOpenError,
                        style: const TextStyle(color: Colors.white70),
                      ),
                    )
                  : Column(
                      children: [
                        // Main Canvas Viewport
                        Expanded(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              _buildCanvasArea(t),
                              if (_compareOriginal)
                                Positioned(
                                  top: 12,
                                  left: 0,
                                  right: 0,
                                  child: IgnorePointer(
                                    child: Center(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.black
                                              .withValues(alpha: 0.78),
                                          borderRadius:
                                              BorderRadius.circular(16),
                                          border: Border.all(
                                            color: const Color(0xFF6EE7B7),
                                          ),
                                        ),
                                        child: Text(
                                          t.wbFilterOriginal,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        // Upper Contextual Row (inline, zero popups!)
                        if (_activeTab != _EditorTab.none)
                          _buildContextualDock(t),
                        // Primary 5-Tab Bottom Bar
                        Container(
                          color: const Color(0xFF0A0F0D),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 5,
                          ),
                          child: SafeArea(
                            top: false,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                _BottomTabBtn(
                                  icon: Icons.crop_rotate_rounded,
                                  label: t.ieTabCrop,
                                  active: _activeTab == _EditorTab.crop,
                                  onTap: () => _toggleTab(_EditorTab.crop),
                                ),
                                _BottomTabBtn(
                                  icon: Icons.auto_fix_high_rounded,
                                  label: t.ieTabFilters,
                                  active: _activeTab == _EditorTab.filters,
                                  onTap: () => _toggleTab(_EditorTab.filters),
                                ),
                                _BottomTabBtn(
                                  icon: Icons.tune_rounded,
                                  label: t.ieTabAdjust,
                                  active: _activeTab == _EditorTab.adjust,
                                  onTap: () => _toggleTab(_EditorTab.adjust),
                                ),
                                _BottomTabBtn(
                                  icon: Icons.text_fields_rounded,
                                  label: t.ieTabText,
                                  active: _activeTab == _EditorTab.text,
                                  onTap: () => _toggleTab(_EditorTab.text),
                                ),
                                _BottomTabBtn(
                                  icon: Icons.draw_rounded,
                                  label: t.ieTabDraw,
                                  active: _activeTab == _EditorTab.draw,
                                  onTap: () => _toggleTab(_EditorTab.draw),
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

  void _toggleTab(_EditorTab tab) {
    setState(() {
      _activeTab = _activeTab == tab ? _EditorTab.none : tab;
      if (_activeTab != _EditorTab.crop) {
        _showStretchSliders = false;
      }
      if (_activeTab == _EditorTab.text &&
          _selectedTextId == null &&
          _textLayers.isNotEmpty) {
        _selectedTextId = _textLayers.last.id;
      }
    });
  }

  Widget _buildCanvasArea(AppStrings t) {
    final img = _image!;
    if (_compareOriginal) {
      return InteractiveViewer(
        minScale: 0.2,
        maxScale: 8.0,
        boundaryMargin: const EdgeInsets.all(2400),
        clipBehavior: Clip.none,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: CustomPaint(
              size: Size(img.width.toDouble(), img.height.toDouble()),
              painter: _FullImagePainter(
                image: img,
                cropL: 0.0,
                cropT: 0.0,
                cropR: 1.0,
                cropB: 1.0,
                rotationDeg: 0.0,
                flipX: false,
                flipY: false,
                stretchX: 1.0,
                stretchY: 1.0,
                filter: WhiteboardImageFilter.original,
                strokes: const [],
                textLayers: const [],
              ),
            ),
          ),
        ),
      );
    }

    if (_activeTab == _EditorTab.crop) {
      return _buildInlineCropCanvas(img);
    }

    if (_activeTab == _EditorTab.draw) {
      return _buildDrawCanvas(img);
    }

    if (_activeTab == _EditorTab.text) {
      return _buildTextStudioCanvas(t, img);
    }

    // Neutral Pan & Zoom (none), Filters, or Adjust tabs: full smooth pinch-zoom!
    // In neutral Pan & Zoom at ~1.0x scale, single-finger left/right swipe navigates gallery.
    final canGallerySwipe =
        _activeTab == _EditorTab.none && _queue.length > 1;
    final viewer = InteractiveViewer(
      transformationController: _viewTransformCtrl,
      minScale: 0.2,
      maxScale: 8.0,
      boundaryMargin: const EdgeInsets.all(2400),
      clipBehavior: Clip.none,
      child: Center(
        child: Transform.translate(
          offset: Offset(_swipeDragDx, 0),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: CustomPaint(
              size: Size(img.width.toDouble(), img.height.toDouble()),
              painter: _FullImagePainter(
                image: img,
                cropL: _cropL,
                cropT: _cropT,
                cropR: _cropR,
                cropB: _cropB,
                rotationDeg: _rotationDeg,
                flipX: _flipX,
                flipY: _flipY,
                stretchX: _stretchX,
                stretchY: _stretchY,
                filter: _filter,
                strokes: _visibleStrokes,
                textLayers: _visibleTextLayers,
              ),
            ),
          ),
        ),
      ),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        if (canGallerySwipe)
          Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (e) {
              _swipePointerCount++;
              if (_swipePointerCount == 1) {
                final scale = _viewTransformCtrl.value.getMaxScaleOnAxis();
                _swipeEligible = scale <= 1.05;
                _swipeStartPos = e.position;
                _swipeStartMs = DateTime.now().millisecondsSinceEpoch;
              } else {
                _swipeEligible = false;
                if (_swipeDragDx != 0.0) {
                  setState(() => _swipeDragDx = 0.0);
                }
              }
            },
            onPointerMove: (e) {
              if (!_swipeEligible || _swipePointerCount != 1) return;
              final dx = e.position.dx - _swipeStartPos.dx;
              final dy = e.position.dy - _swipeStartPos.dy;
              if (dx.abs() > 14 && dx.abs() > dy.abs() * 1.4) {
                final clamped = dx.clamp(-140.0, 140.0);
                if ((clamped - _swipeDragDx).abs() > 1.0) {
                  setState(() => _swipeDragDx = clamped);
                }
              }
            },
            onPointerUp: (e) {
              final wasEligible = _swipeEligible && _swipePointerCount == 1;
              _swipePointerCount =
                  (_swipePointerCount - 1).clamp(0, 10);
              final dx = e.position.dx - _swipeStartPos.dx;
              final dy = e.position.dy - _swipeStartPos.dy;
              final elapsed =
                  math.max(1, DateTime.now().millisecondsSinceEpoch - _swipeStartMs);
              final velX = (dx / elapsed) * 1000.0;
              _swipeEligible = false;
              if (_swipeDragDx != 0.0) {
                setState(() => _swipeDragDx = 0.0);
              }
              if (wasEligible &&
                  dx.abs() > dy.abs() * 1.3 &&
                  (dx.abs() > 75 || (dx.abs() > 40 && velX.abs() > 380))) {
                final nextIdx = dx < 0 ? _queueIndex + 1 : _queueIndex - 1;
                if (nextIdx >= 0 && nextIdx < _queue.length) {
                  unawaited(_switchToImageIndex(nextIdx));
                }
              }
            },
            onPointerCancel: (_) {
              _swipePointerCount =
                  (_swipePointerCount - 1).clamp(0, 10);
              _swipeEligible = false;
              if (_swipeDragDx != 0.0) {
                setState(() => _swipeDragDx = 0.0);
              }
            },
            child: viewer,
          )
        else
          viewer,
        Positioned(
          top: 10,
          right: 10,
          child: ZoomResetChip(
            scale: _viewZoomScale,
            onReset: () {
              setState(() => _viewZoomScale = 1.0);
              _viewTransformCtrl.value = Matrix4.identity();
            },
          ),
        ),
        if (_activeTab == _EditorTab.none && !_hasEdits)
          Positioned(
            bottom: 10,
            left: 16,
            right: 16,
            child: IgnorePointer(
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.56),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    _queue.length > 1 ? t.ieSwipeHint : t.iePanZoomHint,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Inline Crop Studio: shows FULL image with live crop overlay.
  /// Dragging or pinching inside the frame pans/zooms the image inside the chosen aspect ratio!
  /// Dragging any corner handle adjusts the crop rectangle cleanly.
  Widget _buildInlineCropCanvas(ui.Image img) {
    return LayoutBuilder(
      builder: (_, box) {
        const pad = 20.0;
        final availW = math.max(80.0, box.maxWidth - pad * 2);
        final availH = math.max(80.0, box.maxHeight - pad * 2);
        final natAspect = (img.width * _stretchX) /
            math.max(1.0, img.height.toDouble() * _stretchY);
        double dw = availW;
        double dh = dw / natAspect;
        if (dh > availH) {
          dh = availH;
          dw = dh * natAspect;
        }
        final imgLeft = (box.maxWidth - dw) / 2;
        final imgTop = (box.maxHeight - dh) / 2;
        final cropRectPx = Rect.fromLTRB(
          imgLeft + _cropL * dw,
          imgTop + _cropT * dh,
          imgLeft + _cropR * dw,
          imgTop + _cropB * dh,
        );

        void moveCorner(int corner, Offset localPos) {
          double nx = ((localPos.dx - imgLeft) / dw).clamp(0.0, 1.0);
          double ny = ((localPos.dy - imgTop) / dh).clamp(0.0, 1.0);
          const minSize = 0.08;
          double l = _cropL, t = _cropT, r = _cropR, b = _cropB;
          if (corner == 0) {
            l = nx.clamp(0.0, r - minSize);
            t = ny.clamp(0.0, b - minSize);
          } else if (corner == 1) {
            r = nx.clamp(l + minSize, 1.0);
            t = ny.clamp(0.0, b - minSize);
          } else if (corner == 2) {
            r = nx.clamp(l + minSize, 1.0);
            b = ny.clamp(t + minSize, 1.0);
          } else if (corner == 3) {
            l = nx.clamp(0.0, r - minSize);
            b = ny.clamp(t + minSize, 1.0);
          }
          if (_cropRatio != null) {
            final targetNormRatio = _cropRatio! / math.max(0.05, natAspect);
            final curW = r - l;
            double wantH = curW / math.max(0.05, targetNormRatio);
            if (corner == 0 || corner == 1) {
              wantH = wantH.clamp(minSize, b);
              t = b - wantH;
              if (l + wantH * targetNormRatio > 1.0 && corner == 1) {
                r = 1.0;
              }
            } else {
              wantH = wantH.clamp(minSize, 1.0 - t);
              b = t + wantH;
            }
            final actualW = (b - t) * targetNormRatio;
            if (corner == 0 || corner == 3) {
              l = (r - actualW).clamp(0.0, r - minSize);
            } else {
              r = (l + actualW).clamp(l + minSize, 1.0);
            }
          }
          setState(() {
            _cropL = l;
            _cropT = t;
            _cropR = r;
            _cropB = b;
          });
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onScaleStart: (details) {
            final local = details.localFocalPoint;
            // Check corner handles first (generous 30px hit target)
            final corners = [
              cropRectPx.topLeft,
              cropRectPx.topRight,
              cropRectPx.bottomRight,
              cropRectPx.bottomLeft,
            ];
            _activeCropCorner = null;
            for (int i = 0; i < corners.length; i++) {
              if ((corners[i] - local).distance <= 32.0) {
                _activeCropCorner = i;
                _pushHistory();
                return;
              }
            }
            // Otherwise pan/zoom the image inside the aspect frame!
            _cropPinchStartScale = 1.0;
            _cropPinchStartRect = Rect.fromLTRB(_cropL, _cropT, _cropR, _cropB);
            _cropPinchStartFocal = local;
            _pushHistory();
          },
          onScaleUpdate: (details) {
            if (_activeCropCorner != null && details.pointerCount == 1) {
              moveCorner(_activeCropCorner!, details.localFocalPoint);
              return;
            }
            final start = _cropPinchStartRect;
            final double s = details.scale.clamp(0.45, 4.0);
            // Zooming IN (s > 1) shrinks crop window; Zooming OUT widens crop window.
            final double inv = _cropPinchStartScale / s;
            double newW = (start.width * inv).clamp(0.10, 1.0);
            double newH = (start.height * inv).clamp(0.10, 1.0);
            if (_cropRatio != null) {
              final targetNormRatio = _cropRatio! / math.max(0.05, natAspect);
              if (newW / newH > targetNormRatio) {
                newW = (newH * targetNormRatio).clamp(0.10, 1.0);
                newH = (newW / targetNormRatio).clamp(0.10, 1.0);
              } else {
                newH = (newW / targetNormRatio).clamp(0.10, 1.0);
                newW = (newH * targetNormRatio).clamp(0.10, 1.0);
              }
            }
            // Dragging image RIGHT shifts crop window LEFT
            final dxNorm = -(details.localFocalPoint.dx - _cropPinchStartFocal.dx) / dw;
            final dyNorm = -(details.localFocalPoint.dy - _cropPinchStartFocal.dy) / dh;
            final cx = (start.center.dx + dxNorm).clamp(newW / 2, 1.0 - newW / 2);
            final cy = (start.center.dy + dyNorm).clamp(newH / 2, 1.0 - newH / 2);
            setState(() {
              _cropL = (cx - newW / 2).clamp(0.0, 1.0 - newW);
              _cropT = (cy - newH / 2).clamp(0.0, 1.0 - newH);
              _cropR = (_cropL + newW).clamp(newW, 1.0);
              _cropB = (_cropT + newH).clamp(newH, 1.0);
            });
          },
          onScaleEnd: (_) {
            _activeCropCorner = null;
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                left: imgLeft,
                top: imgTop,
                width: dw,
                height: dh,
                child: CustomPaint(
                  painter: _FullImagePainter(
                    image: img,
                    cropL: 0.0,
                    cropT: 0.0,
                    cropR: 1.0,
                    cropB: 1.0,
                    rotationDeg: _rotationDeg,
                    flipX: _flipX,
                    flipY: _flipY,
                    stretchX: _stretchX,
                    stretchY: _stretchY,
                    filter: _filter,
                    strokes: _strokes,
                    textLayers: _textLayers,
                  ),
                ),
              ),
              CustomPaint(
                painter: _CropFrameOverlayPainter(
                  cropRect: cropRectPx,
                  fullRect: Rect.fromLTWH(imgLeft, imgTop, dw, dh),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildDrawCanvas(ui.Image img) {
    return LayoutBuilder(
      builder: (_, box) {
        final double sw =
            (_cropR - _cropL).clamp(0.05, 1.0) * img.width * _stretchX;
        final double sh =
            (_cropB - _cropT).clamp(0.05, 1.0) * img.height * _stretchY;
        final double fit = math
            .min(
              box.maxWidth / math.max(1.0, sw),
              box.maxHeight / math.max(1.0, sh),
            )
            .clamp(0.05, 10.0);
        final double dw = sw * fit;
        final double dh = sh * fit;

        Offset normalize(Offset local) => Offset(
              (local.dx / math.max(1.0, dw)).clamp(0.0, 1.0),
              (local.dy / math.max(1.0, dh)).clamp(0.0, 1.0),
            );

        return Center(
          child: SizedBox(
            width: dw,
            height: dh,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (d) {
                final pt = normalize(d.localPosition);
                if (_drawTool == _DrawTool.eraser) {
                  _eraseStrokeAt(pt);
                  return;
                }
                setState(() {
                  _activeStroke = _MarkupStroke(
                    tool: _drawTool,
                    color: _penColor,
                    widthNorm: _drawTool == _DrawTool.highlighter
                        ? _widthNorm * 3.0
                        : _widthNorm,
                    points: [pt],
                  );
                });
              },
              onPanUpdate: (d) {
                final pt = normalize(d.localPosition);
                if (_drawTool == _DrawTool.eraser) {
                  _eraseStrokeAt(pt);
                  return;
                }
                final a = _activeStroke;
                if (a == null) return;
                setState(() {
                  if (a.tool == _DrawTool.rect ||
                      a.tool == _DrawTool.circle ||
                      a.tool == _DrawTool.line) {
                    _activeStroke = _MarkupStroke(
                      tool: a.tool,
                      color: a.color,
                      widthNorm: a.widthNorm,
                      points: [a.points.first, pt],
                    );
                  } else {
                    _activeStroke = _MarkupStroke(
                      tool: a.tool,
                      color: a.color,
                      widthNorm: a.widthNorm,
                      points: [...a.points, pt],
                    );
                  }
                });
              },
              onPanEnd: (_) {
                final a = _activeStroke;
                if (a != null && a.points.length >= 2) {
                  _pushHistory();
                  setState(() {
                    _strokes.add(a);
                    _activeStroke = null;
                  });
                } else {
                  setState(() => _activeStroke = null);
                }
              },
              child: CustomPaint(
                painter: _FullImagePainter(
                  image: img,
                  cropL: _cropL,
                  cropT: _cropT,
                  cropR: _cropR,
                  cropB: _cropB,
                  rotationDeg: _rotationDeg,
                  flipX: _flipX,
                  flipY: _flipY,
                  stretchX: _stretchX,
                  stretchY: _stretchY,
                  filter: _filter,
                  strokes: [
                    ..._visibleStrokes,
                    if (_activeStroke != null) _activeStroke!,
                  ],
                  textLayers: _visibleTextLayers,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Interactive Text Studio Canvas: select, drag, resize/rotate corner handle, or double-tap any text!
  Widget _buildTextStudioCanvas(AppStrings t, ui.Image img) {
    return LayoutBuilder(
      builder: (_, box) {
        final double sw =
            (_cropR - _cropL).clamp(0.05, 1.0) * img.width * _stretchX;
        final double sh =
            (_cropB - _cropT).clamp(0.05, 1.0) * img.height * _stretchY;
        final double fit = math
            .min(
              box.maxWidth / math.max(1.0, sw),
              box.maxHeight / math.max(1.0, sh),
            )
            .clamp(0.05, 10.0);
        final double dw = sw * fit;
        final double dh = sh * fit;

        return Center(
          child: SizedBox(
            width: dw,
            height: dh,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => setState(() => _selectedTextId = null),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _FullImagePainter(
                        image: img,
                        cropL: _cropL,
                        cropT: _cropT,
                        cropR: _cropR,
                        cropB: _cropB,
                        rotationDeg: _rotationDeg,
                        flipX: _flipX,
                        flipY: _flipY,
                        stretchX: _stretchX,
                        stretchY: _stretchY,
                        filter: _filter,
                        strokes: _visibleStrokes,
                        textLayers: const [], // rendered interactively above
                      ),
                    ),
                  ),
                  for (final layer in _visibleTextLayers)
                    _buildInteractiveTextNode(t, layer, dw, dh),
                  if (_textLayers.isEmpty)
                    Positioned(
                      bottom: 12,
                      left: 12,
                      right: 12,
                      child: IgnorePointer(
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.65),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Text(
                              t.ieTextTapHint,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 11,
                              ),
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
  }

  Widget _buildInteractiveTextNode(
    AppStrings t,
    _TextLayerItem layer,
    double dw,
    double dh,
  ) {
    final selected = layer.id == _selectedTextId;
    final px = layer.posNorm.dx * dw;
    final py = layer.posNorm.dy * dh;
    final fontPx = (layer.fontSizeNorm * dw * layer.scale).clamp(10.0, 220.0);

    final style = _buildTextStyle(layer, fontPx);
    final decoration = _buildTextBoxDecoration(layer);
    final pad = layer.design == _TextDesignPreset.pill
        ? const EdgeInsets.symmetric(horizontal: 14, vertical: 6)
        : (layer.bgColor != null
            ? const EdgeInsets.symmetric(horizontal: 10, vertical: 5)
            : const EdgeInsets.symmetric(horizontal: 4, vertical: 2));

    return Positioned(
      left: px,
      top: py,
      child: FractionalTranslation(
        translation: const Offset(-0.5, -0.5),
        child: Transform.rotate(
          angle: layer.rotation,
          child: GestureDetector(
            onTap: () => setState(() => _selectedTextId = layer.id),
            onDoubleTap: () {
              if (_isLayerLocked(_textLayerKey(layer.id))) return;
              _openTextInputDialog(t, existing: layer);
            },
            onPanStart: (_) {
              setState(() => _selectedTextId = layer.id);
              if (_isLayerLocked(_textLayerKey(layer.id))) return;
              _pushHistory();
            },
            onPanUpdate: (d) {
              if (_isLayerLocked(_textLayerKey(layer.id))) return;
              final nextPos = Offset(
                (layer.posNorm.dx + d.delta.dx / math.max(1.0, dw))
                    .clamp(0.03, 0.97),
                (layer.posNorm.dy + d.delta.dy / math.max(1.0, dh))
                    .clamp(0.03, 0.97),
              );
              _updateSelectedText(layer.copyWith(posNorm: nextPos));
            },
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  constraints: BoxConstraints(maxWidth: dw * 0.88),
                  padding: pad,
                  decoration: selected
                      ? BoxDecoration(
                          color: decoration?.color,
                          borderRadius: decoration?.borderRadius ??
                              BorderRadius.circular(6),
                          border: Border.all(
                            color: const Color(0xFF34D399),
                            width: 1.8,
                          ),
                        )
                      : decoration,
                  child: layer.outlineEnabled
                      ? Stack(
                          children: [
                            Text(
                              layer.text,
                              textAlign: layer.align,
                              style: style.copyWith(
                                foreground: Paint()
                                  ..style = PaintingStyle.stroke
                                  ..strokeWidth = (fontPx * 0.08).clamp(1.5, 6.0)
                                  ..color = layer.color.computeLuminance() > 0.5
                                      ? Colors.black
                                      : Colors.white,
                              ),
                            ),
                            Text(
                              layer.text,
                              textAlign: layer.align,
                              style: style,
                            ),
                          ],
                        )
                      : Text(
                          layer.text,
                          textAlign: layer.align,
                          style: style,
                        ),
                ),
                // Delete dot (top-right)
                if (selected)
                  Positioned(
                    top: -12,
                    right: -12,
                    child: GestureDetector(
                      onTap: () {
                        _pushHistory();
                        setState(() {
                          _textLayers.removeWhere((e) => e.id == layer.id);
                          _selectedTextId = null;
                        });
                      },
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: const BoxDecoration(
                          color: Color(0xFFEF4444),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.close_rounded,
                          color: Colors.white,
                          size: 14,
                        ),
                      ),
                    ),
                  ),
                // Resize & Rotate handle (bottom-right)
                if (selected)
                  Positioned(
                    bottom: -12,
                    right: -12,
                    child: GestureDetector(
                      onPanStart: (_) => _pushHistory(),
                      onPanUpdate: (d) {
                        final deltaScale = (d.delta.dx + d.delta.dy) * 0.008;
                        final nextScale =
                            (layer.scale + deltaScale).clamp(0.4, 3.6);
                        final nextRot =
                            layer.rotation + (d.delta.dx - d.delta.dy) * 0.006;
                        _updateSelectedText(
                          layer.copyWith(scale: nextScale, rotation: nextRot),
                        );
                      },
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: const BoxDecoration(
                          color: Color(0xFF047857),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.open_in_full_rounded,
                          color: Colors.white,
                          size: 13,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ----- Inline 2nd Row Contextual Docks -----

  Widget _buildContextualDock(AppStrings t) {
    return Container(
      color: const Color(0xFF101815),
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
      child: switch (_activeTab) {
        _EditorTab.crop => _buildCropDock(t),
        _EditorTab.filters => _buildFiltersDock(t),
        _EditorTab.adjust => _buildAdjustDock(t),
        _EditorTab.text => _buildTextDock(t),
        _EditorTab.draw => _buildDrawDock(t),
        _EditorTab.none => const SizedBox.shrink(),
      },
    );
  }

  Widget _buildCropDock(AppStrings t) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_showStretchSliders)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _CompactDarkSlider(
                  label: t.ieStretchX,
                  value: _stretchX,
                  min: 0.45,
                  max: 2.0,
                  readout: '${(_stretchX * 100).round()}%',
                  onChanged: (v) => setState(() => _stretchX = v),
                ),
                _CompactDarkSlider(
                  label: t.ieStretchY,
                  value: _stretchY,
                  min: 0.45,
                  max: 2.0,
                  readout: '${(_stretchY * 100).round()}%',
                  onChanged: (v) => setState(() => _stretchY = v),
                ),
              ],
            ),
          ),
        // Aspect Ratio Strip
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: _aspectPresets.map((p) {
              final selected = (_cropRatio == null && p.$2 == null) ||
                  (_cropRatio != null &&
                      p.$2 != null &&
                      (_cropRatio! - p.$2!).abs() < 0.01);
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  selected: selected,
                  selectedColor: const Color(0xFF047857),
                  backgroundColor: Colors.white10,
                  side: BorderSide(
                    color: selected ? const Color(0xFF34D399) : Colors.white24,
                  ),
                  labelStyle: TextStyle(
                    color: Colors.white,
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                  label: Text(p.$2 == null ? t.ieRatioFree : p.$1),
                  onSelected: (_) => _applyAspectPreset(p.$2),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 6),
        // Inline Rotate / Flip / Stretch / Reset Row
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _MiniDockAction(
                icon: Icons.rotate_left_rounded,
                label: t.ieRotateLeft,
                onTap: () {
                  _pushHistory();
                  setState(() {
                    _rotationDeg = (_rotationDeg - 90) % 360;
                    if (_rotationDeg < -180) _rotationDeg += 360;
                  });
                },
              ),
              _MiniDockAction(
                icon: Icons.rotate_right_rounded,
                label: t.ieRotateRight,
                onTap: () {
                  _pushHistory();
                  setState(() {
                    _rotationDeg = (_rotationDeg + 90) % 360;
                    if (_rotationDeg > 180) _rotationDeg -= 360;
                  });
                },
              ),
              _MiniDockAction(
                icon: Icons.flip_rounded,
                label: t.ieFlipH,
                active: _flipX,
                onTap: () {
                  _pushHistory();
                  setState(() => _flipX = !_flipX);
                },
              ),
              _MiniDockAction(
                icon: Icons.flip_camera_android_rounded,
                label: t.ieFlipV,
                active: _flipY,
                onTap: () {
                  _pushHistory();
                  setState(() => _flipY = !_flipY);
                },
              ),
              _MiniDockAction(
                icon: Icons.aspect_ratio_rounded,
                label: t.ieStretchLabel,
                active: _showStretchSliders ||
                    (_stretchX - 1.0).abs() > 0.01 ||
                    (_stretchY - 1.0).abs() > 0.01,
                onTap: () =>
                    setState(() => _showStretchSliders = !_showStretchSliders),
              ),
              _MiniDockAction(
                icon: Icons.refresh_rounded,
                label: t.ieCropResetBtn,
                onTap: _resetCropAndTransform,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFiltersDock(AppStrings t) {
    final presets =
        WhiteboardImageFilter.packPresets[_activePack] ?? const ['original'];
    final img = _image!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Category pack chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: ImageFilterPack.values.map((pack) {
              final sel = pack == _activePack;
              return Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  selected: sel,
                  selectedColor: const Color(0xFF047857),
                  backgroundColor: Colors.white10,
                  side: BorderSide(
                    color: sel ? const Color(0xFF34D399) : Colors.white24,
                  ),
                  labelStyle: TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                  ),
                  label: Text(WhiteboardImageFilter.packLabel(pack, t)),
                  onSelected: (_) => setState(() => _activePack = pack),
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 8),
        // Live miniature filter preview strip
        SizedBox(
          height: 76,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: presets.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final pid = presets[i];
              final f = WhiteboardImageFilter.fromPreset(pid);
              final sel = _filter.presetId == pid;
              return GestureDetector(
                onTap: () {
                  _pushHistory();
                  setState(() => _filter = f);
                },
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: sel
                              ? const Color(0xFF34D399)
                              : Colors.white24,
                          width: sel ? 2.4 : 1.0,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: CustomPaint(
                          painter: _MiniFilterThumbPainter(
                            image: img,
                            filter: f,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    SizedBox(
                      width: 60,
                      child: Text(
                        WhiteboardImageFilter.presetLabel(pid, t),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: sel ? FontWeight.w800 : FontWeight.w600,
                          color: sel ? const Color(0xFF6EE7B7) : Colors.white70,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Single-line Adjust icons + ONE long inline slider right above it!
  Widget _buildAdjustDock(AppStrings t) {
    final (minV, maxV) = _adjustRange(_activeAdjust);
    final val = _getAdjustValue(_activeAdjust).clamp(minV, maxV);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            SizedBox(
              width: 72,
              child: Text(
                _adjustLabel(_activeAdjust, t),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF6EE7B7),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3.0,
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 7.5),
                  overlayShape:
                      const RoundSliderOverlayShape(overlayRadius: 14),
                ),
                child: Slider(
                  value: val,
                  min: minV,
                  max: maxV,
                  activeColor: const Color(0xFF34D399),
                  inactiveColor: Colors.white24,
                  onChangeStart: (_) => _pushHistory(),
                  onChanged: (v) => _setAdjustValue(_activeAdjust, v),
                ),
              ),
            ),
            SizedBox(
              width: 34,
              child: Text(
                '${(val * 100).round()}',
                textAlign: TextAlign.end,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: t.ieTuneReset,
              icon: const Icon(Icons.refresh_rounded,
                  color: Colors.white70, size: 18),
              onPressed: _filter.isIdentity
                  ? null
                  : () {
                      _pushHistory();
                      setState(() => _filter = WhiteboardImageFilter.original);
                    },
            ),
          ],
        ),
        const SizedBox(height: 2),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: _AdjustParam.values.map((param) {
              final sel = param == _activeAdjust;
              final modified = _getAdjustValue(param).abs() > 0.01;
              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _activeAdjust = param),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  margin: const EdgeInsets.only(right: 4),
                  decoration: BoxDecoration(
                    color: sel
                        ? const Color(0xFF047857).withValues(alpha: 0.45)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Icon(
                            _adjustIcon(param),
                            size: 20,
                            color: sel
                                ? const Color(0xFF6EE7B7)
                                : Colors.white70,
                          ),
                          if (modified)
                            const Positioned(
                              top: -2,
                              right: -4,
                              child: CircleAvatar(
                                radius: 2.8,
                                backgroundColor: Color(0xFF34D399),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _adjustLabel(param, t),
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                          color: sel ? Colors.white : Colors.white60,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildTextDock(AppStrings t) {
    final sel = _selectedText;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Top action strip: Add / Edit / Delete + Sub-tab selector
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF047857),
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                ),
                onPressed: () => _openTextInputDialog(t),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: Text(
                  t.ieTextAddBtn,
                  style: const TextStyle(fontSize: 11.5),
                ),
              ),
              if (sel != null) ...[
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  ),
                  onPressed: () => _openTextInputDialog(t, existing: sel),
                  icon: const Icon(Icons.edit_rounded, size: 15),
                  label: Text(
                    t.ieTextEditBtn,
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
                const SizedBox(width: 6),
                for (final pair in [
                  (_TextSubTab.design, t.ieTextStyleLabel),
                  (_TextSubTab.font, t.ieTextFontLabel),
                  (_TextSubTab.color, t.ieTextColorLabel),
                  (_TextSubTab.bg, t.ieTextBgLabel),
                  (_TextSubTab.size, t.ieTextSizeLabel),
                  (_TextSubTab.style, t.ieTextAlignLabel),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      selected: _textSubTab == pair.$1,
                      selectedColor: const Color(0xFF047857),
                      backgroundColor: Colors.white10,
                      labelStyle: const TextStyle(
                        color: Colors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                      label: Text(pair.$2),
                      onSelected: (_) =>
                          setState(() => _textSubTab = pair.$1),
                    ),
                  ),
              ],
            ],
          ),
        ),
        if (sel != null) ...[
          const SizedBox(height: 6),
          switch (_textSubTab) {
            _TextSubTab.design => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    (_TextDesignPreset.classic, t.ieTextStyleClassic),
                    (_TextDesignPreset.badge, t.ieTextStyleBadge),
                    (_TextDesignPreset.pill, t.ieTextStylePill),
                    (_TextDesignPreset.outline, t.ieTextStyleOutline),
                    (_TextDesignPreset.glow, t.ieTextStyleGlow),
                    (_TextDesignPreset.quote, t.ieTextStyleQuote),
                  ].map((pair) {
                    final active = sel.design == pair.$1;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: active
                              ? const Color(0xFF047857)
                              : Colors.white10,
                          foregroundColor: Colors.white,
                          side: BorderSide(
                            color: active
                                ? const Color(0xFF34D399)
                                : Colors.white24,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => _applyTextDesign(sel, pair.$1),
                        child: Text(
                          pair.$2,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            _TextSubTab.font => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _bundledFonts.map((f) {
                    final active = sel.fontFamily == f.$2;
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          backgroundColor: active
                              ? const Color(0xFF047857)
                              : Colors.white10,
                          foregroundColor: Colors.white,
                          side: BorderSide(
                            color: active
                                ? const Color(0xFF34D399)
                                : Colors.white24,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => _updateSelectedText(
                          sel.copyWith(fontFamily: f.$2),
                          recordHistory: true,
                        ),
                        child: Text(
                          f.$1,
                          style: TextStyle(
                            fontFamily: f.$2,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            _TextSubTab.color => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _paletteColors.map((c) {
                    final active = sel.color.toARGB32() == c.toARGB32();
                    return GestureDetector(
                      onTap: () => _updateSelectedText(
                        sel.copyWith(color: c),
                        recordHistory: true,
                      ),
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 5),
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: c,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: active
                                ? const Color(0xFF34D399)
                                : Colors.white30,
                            width: active ? 3 : 1,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            _TextSubTab.bg => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          backgroundColor: sel.bgColor == null
                              ? const Color(0xFF047857)
                              : Colors.white10,
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => _updateSelectedText(
                          sel.copyWith(clearBgColor: true),
                          recordHistory: true,
                        ),
                        child: Text(
                          t.ieTextNoneColor,
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ),
                    ..._paletteColors.map((c) {
                      final active = sel.bgColor != null &&
                          sel.bgColor!.toARGB32() ==
                              c.withValues(alpha: 0.82).toARGB32();
                      return GestureDetector(
                        onTap: () => _updateSelectedText(
                          sel.copyWith(bgColor: c.withValues(alpha: 0.82)),
                          recordHistory: true,
                        ),
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 5),
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: active
                                  ? const Color(0xFF34D399)
                                  : Colors.white30,
                              width: active ? 3 : 1,
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            _TextSubTab.size => _CompactDarkSlider(
                label: t.ieTextSizeLabel,
                value: sel.fontSizeNorm,
                min: 0.025,
                max: 0.22,
                readout: '${(sel.fontSizeNorm * 400 * sel.scale).round()}',
                onChanged: (v) =>
                    _updateSelectedText(sel.copyWith(fontSizeNorm: v)),
              ),
            _TextSubTab.style => SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _MiniToggleBtn(
                      label: t.ieTextBold,
                      active: sel.bold,
                      onTap: () => _updateSelectedText(
                        sel.copyWith(bold: !sel.bold),
                        recordHistory: true,
                      ),
                    ),
                    _MiniToggleBtn(
                      label: t.ieTextItalic,
                      active: sel.italic,
                      onTap: () => _updateSelectedText(
                        sel.copyWith(italic: !sel.italic),
                        recordHistory: true,
                      ),
                    ),
                    _MiniToggleBtn(
                      label: t.ieTextUnderline,
                      active: sel.underline,
                      onTap: () => _updateSelectedText(
                        sel.copyWith(underline: !sel.underline),
                        recordHistory: true,
                      ),
                    ),
                    const SizedBox(width: 6),
                    _MiniIconToggle(
                      icon: Icons.format_align_left_rounded,
                      active: sel.align == TextAlign.left,
                      onTap: () => _updateSelectedText(
                        sel.copyWith(align: TextAlign.left),
                        recordHistory: true,
                      ),
                    ),
                    _MiniIconToggle(
                      icon: Icons.format_align_center_rounded,
                      active: sel.align == TextAlign.center,
                      onTap: () => _updateSelectedText(
                        sel.copyWith(align: TextAlign.center),
                        recordHistory: true,
                      ),
                    ),
                    _MiniIconToggle(
                      icon: Icons.format_align_right_rounded,
                      active: sel.align == TextAlign.right,
                      onTap: () => _updateSelectedText(
                        sel.copyWith(align: TextAlign.right),
                        recordHistory: true,
                      ),
                    ),
                    const SizedBox(width: 6),
                    _MiniToggleBtn(
                      label: t.ieTextShadowLabel,
                      active: sel.shadowEnabled,
                      onTap: () => _updateSelectedText(
                        sel.copyWith(shadowEnabled: !sel.shadowEnabled),
                        recordHistory: true,
                      ),
                    ),
                    _MiniToggleBtn(
                      label: t.ieTextOutlineLabel,
                      active: sel.outlineEnabled,
                      onTap: () => _updateSelectedText(
                        sel.copyWith(outlineEnabled: !sel.outlineEnabled),
                        recordHistory: true,
                      ),
                    ),
                  ],
                ),
              ),
          },
        ],
      ],
    );
  }

  Widget _buildDrawDock(AppStrings t) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _MarkupChip(
                icon: Icons.edit_rounded,
                tooltip: t.ieTabDraw,
                selected: _drawTool == _DrawTool.pen,
                onTap: () => setState(() => _drawTool = _DrawTool.pen),
              ),
              _MarkupChip(
                icon: Icons.border_color_rounded,
                tooltip: t.proHighlighter,
                selected: _drawTool == _DrawTool.highlighter,
                onTap: () => setState(() => _drawTool = _DrawTool.highlighter),
              ),
              _MarkupChip(
                icon: Icons.crop_square_rounded,
                tooltip: t.proShapes,
                selected: _drawTool == _DrawTool.rect,
                onTap: () => setState(() => _drawTool = _DrawTool.rect),
              ),
              _MarkupChip(
                icon: Icons.circle_outlined,
                tooltip: t.proShapes,
                selected: _drawTool == _DrawTool.circle,
                onTap: () => setState(() => _drawTool = _DrawTool.circle),
              ),
              _MarkupChip(
                icon: Icons.horizontal_rule_rounded,
                tooltip: t.proShapes,
                selected: _drawTool == _DrawTool.line,
                onTap: () => setState(() => _drawTool = _DrawTool.line),
              ),
              _MarkupChip(
                icon: Icons.auto_fix_normal_rounded,
                tooltip: t.eraserLabel,
                selected: _drawTool == _DrawTool.eraser,
                onTap: () => setState(() => _drawTool = _DrawTool.eraser),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 96,
                child: Slider(
                  value: _widthNorm.clamp(0.003, 0.025),
                  min: 0.003,
                  max: 0.025,
                  activeColor: const Color(0xFF34D399),
                  inactiveColor: Colors.white24,
                  onChanged: (v) => setState(() => _widthNorm = v),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                color: const Color(0xFFFCA5A5),
                tooltip: t.proClearPage,
                icon: const Icon(Icons.delete_outline_rounded, size: 19),
                onPressed: _strokes.isEmpty
                    ? null
                    : () {
                        _pushHistory();
                        setState(_strokes.clear);
                      },
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: _paletteColors.take(10).map((c) {
              final sel = _penColor.toARGB32() == c.toARGB32();
              return GestureDetector(
                onTap: () => setState(() => _penColor = c),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 5),
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: sel ? const Color(0xFF34D399) : Colors.white30,
                      width: sel ? 3 : 1,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}

// ----- Text Styling Helpers (shared between interactive node & PNG export) -----

TextStyle _buildTextStyle(_TextLayerItem layer, double fontPx) {
  List<Shadow>? shadows;
  if (layer.design == _TextDesignPreset.glow) {
    shadows = [
      Shadow(color: layer.color.withValues(alpha: 0.9), blurRadius: 16),
      Shadow(color: Colors.black.withValues(alpha: 0.7), blurRadius: 6),
    ];
  } else if (layer.shadowEnabled) {
    shadows = const [
      Shadow(color: Colors.black87, blurRadius: 6, offset: Offset(1.5, 2)),
    ];
  }
  return TextStyle(
    color: layer.color,
    fontSize: fontPx,
    fontFamily: layer.fontFamily,
    fontWeight: layer.bold ? FontWeight.w800 : FontWeight.w500,
    fontStyle: layer.italic ? FontStyle.italic : FontStyle.normal,
    decoration: layer.underline ? TextDecoration.underline : TextDecoration.none,
    decorationColor: layer.color,
    height: 1.2,
    shadows: shadows,
  );
}

BoxDecoration? _buildTextBoxDecoration(_TextLayerItem layer) {
  if (layer.bgColor == null) return null;
  if (layer.design == _TextDesignPreset.pill) {
    return BoxDecoration(
      color: layer.bgColor,
      borderRadius: BorderRadius.circular(999),
    );
  }
  if (layer.design == _TextDesignPreset.quote) {
    return BoxDecoration(
      color: layer.bgColor,
      borderRadius: BorderRadius.circular(8),
      border: Border(
        left: BorderSide(color: layer.color, width: 3.5),
      ),
    );
  }
  return BoxDecoration(
    color: layer.bgColor,
    borderRadius: BorderRadius.circular(8),
  );
}

void _paintTextLayers(
  Canvas canvas,
  Rect dst,
  List<_TextLayerItem> layers,
) {
  for (final layer in layers) {
    if (layer.text.isEmpty) continue;
    final fontPx = (layer.fontSizeNorm * dst.width * layer.scale).clamp(10.0, 260.0);
    final style = _buildTextStyle(layer, fontPx);
    final tp = TextPainter(
      text: TextSpan(text: layer.text, style: style),
      textAlign: layer.align,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: dst.width * 0.88);

    final cx = dst.left + layer.posNorm.dx * dst.width;
    final cy = dst.top + layer.posNorm.dy * dst.height;

    canvas.save();
    canvas.translate(cx, cy);
    if (layer.rotation.abs() > 0.001) canvas.rotate(layer.rotation);

    if (layer.bgColor != null) {
      final padX = layer.design == _TextDesignPreset.pill ? fontPx * 0.55 : fontPx * 0.35;
      final padY = fontPx * 0.22;
      final boxRect = Rect.fromCenter(
        center: Offset.zero,
        width: tp.width + padX * 2,
        height: tp.height + padY * 2,
      );
      final rad = layer.design == _TextDesignPreset.pill
          ? boxRect.height / 2
          : fontPx * 0.22;
      canvas.drawRRect(
        RRect.fromRectAndRadius(boxRect, Radius.circular(rad)),
        Paint()..color = layer.bgColor!,
      );
      if (layer.design == _TextDesignPreset.quote) {
        canvas.drawRect(
          Rect.fromLTWH(boxRect.left, boxRect.top, 4.5, boxRect.height),
          Paint()..color = layer.color,
        );
      }
    }

    final drawPos = Offset(-tp.width / 2, -tp.height / 2);
    if (layer.outlineEnabled) {
      final strokeTp = TextPainter(
        text: TextSpan(
          text: layer.text,
          style: style.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = (fontPx * 0.08).clamp(1.5, 6.0)
              ..color = layer.color.computeLuminance() > 0.5
                  ? Colors.black
                  : Colors.white,
          ),
        ),
        textAlign: layer.align,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: dst.width * 0.88);
      strokeTp.paint(canvas, drawPos);
    }
    tp.paint(canvas, drawPos);
    canvas.restore();
  }
}

void _paintMarkupList(
  Canvas canvas,
  Rect dst,
  List<_MarkupStroke> strokes, {
  double maxStroke = 26.0,
}) {
  for (final st in strokes) {
    if (st.points.length < 2) continue;
    final bool isHighlighter = st.tool == _DrawTool.highlighter;
    final p = Paint()
      ..color = isHighlighter ? st.color.withValues(alpha: 0.38) : st.color
      ..strokeWidth = (st.widthNorm * dst.width).clamp(1.8, maxStroke)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    Offset mapPt(Offset n) => Offset(
          dst.left + n.dx * dst.width,
          dst.top + n.dy * dst.height,
        );

    if (st.tool == _DrawTool.rect) {
      canvas.drawRect(
        Rect.fromPoints(mapPt(st.points.first), mapPt(st.points.last)),
        p,
      );
    } else if (st.tool == _DrawTool.circle) {
      canvas.drawOval(
        Rect.fromPoints(mapPt(st.points.first), mapPt(st.points.last)),
        p,
      );
    } else if (st.tool == _DrawTool.line) {
      canvas.drawLine(mapPt(st.points.first), mapPt(st.points.last), p);
    } else {
      final path = Path();
      for (int i = 0; i < st.points.length; i++) {
        final pt = mapPt(st.points[i]);
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(path, p);
    }
  }
}

// ----- Painters -----

class _FullImagePainter extends CustomPainter {
  final ui.Image image;
  final double cropL, cropT, cropR, cropB;
  final double rotationDeg;
  final bool flipX;
  final bool flipY;
  final double stretchX, stretchY;
  final WhiteboardImageFilter filter;
  final List<_MarkupStroke> strokes;
  final List<_TextLayerItem> textLayers;

  const _FullImagePainter({
    required this.image,
    required this.cropL,
    required this.cropT,
    required this.cropR,
    required this.cropB,
    required this.rotationDeg,
    required this.flipX,
    required this.flipY,
    required this.stretchX,
    required this.stretchY,
    required this.filter,
    required this.strokes,
    required this.textLayers,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTRB(
      cropL.clamp(0.0, 0.98) * image.width,
      cropT.clamp(0.0, 0.98) * image.height,
      cropR.clamp(cropL + 0.02, 1.0) * image.width,
      cropB.clamp(cropT + 0.02, 1.0) * image.height,
    );
    final double aspect =
        (src.width * stretchX) / math.max(1.0, src.height * stretchY);
    double dw = size.width;
    double dh = dw / aspect;
    if (dh > size.height) {
      dh = size.height;
      dw = dh * aspect;
    }

    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    if (rotationDeg.abs() > 0.01) {
      canvas.rotate(rotationDeg * math.pi / 180.0);
    }
    if (flipX || flipY) {
      canvas.scale(flipX ? -1.0 : 1.0, flipY ? -1.0 : 1.0);
    }

    final dst = Rect.fromCenter(center: Offset.zero, width: dw, height: dh);
    final paint = Paint()
      ..isAntiAlias = true
      ..filterQuality = FilterQuality.medium
      ..colorFilter = filter.toColorFilter();
    canvas.drawImageRect(image, src, dst, paint);
    filter.paintOverlays(canvas, dst);
    _paintMarkupList(canvas, dst, strokes);
    _paintTextLayers(canvas, dst, textLayers);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FullImagePainter old) => true;
}

class _MiniFilterThumbPainter extends CustomPainter {
  final ui.Image image;
  final WhiteboardImageFilter filter;

  const _MiniFilterThumbPainter({required this.image, required this.filter});

  @override
  void paint(Canvas canvas, Size size) {
    final iw = image.width.toDouble();
    final ih = image.height.toDouble();
    final side = math.min(iw, ih);
    final src = Rect.fromCenter(
      center: Offset(iw / 2, ih / 2),
      width: side,
      height: side,
    );
    final dst = Offset.zero & size;
    final paint = Paint()
      ..isAntiAlias = true
      ..filterQuality = FilterQuality.low
      ..colorFilter = filter.toColorFilter();
    canvas.drawImageRect(image, src, dst, paint);
    filter.paintOverlays(canvas, dst);
  }

  @override
  bool shouldRepaint(covariant _MiniFilterThumbPainter old) =>
      old.image != image || !old.filter.equals(filter);
}

class _CropFrameOverlayPainter extends CustomPainter {
  final Rect cropRect;
  final Rect fullRect;

  const _CropFrameOverlayPainter({
    required this.cropRect,
    required this.fullRect,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Dim outside area
    final dimPath = Path()
      ..addRect(fullRect)
      ..addRect(cropRect)
      ..fillType = PathFillType.evenOdd;
    canvas.drawPath(dimPath, Paint()..color = Colors.black.withValues(alpha: 0.56));

    // Rule-of-thirds grid lines
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 0.8;
    for (int i = 1; i <= 2; i++) {
      final gx = cropRect.left + cropRect.width * i / 3;
      final gy = cropRect.top + cropRect.height * i / 3;
      canvas.drawLine(Offset(gx, cropRect.top), Offset(gx, cropRect.bottom), gridPaint);
      canvas.drawLine(Offset(cropRect.left, gy), Offset(cropRect.right, gy), gridPaint);
    }

    // Crisp outer border
    canvas.drawRect(
      cropRect,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // Bold emerald corner L-brackets
    final cornerPaint = Paint()
      ..color = const Color(0xFF34D399)
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    const len = 20.0;
    final r = cropRect;
    // TL
    canvas.drawLine(r.topLeft, r.topLeft + const Offset(len, 0), cornerPaint);
    canvas.drawLine(r.topLeft, r.topLeft + const Offset(0, len), cornerPaint);
    // TR
    canvas.drawLine(r.topRight, r.topRight + const Offset(-len, 0), cornerPaint);
    canvas.drawLine(r.topRight, r.topRight + const Offset(0, len), cornerPaint);
    // BR
    canvas.drawLine(r.bottomRight, r.bottomRight + const Offset(-len, 0), cornerPaint);
    canvas.drawLine(r.bottomRight, r.bottomRight + const Offset(0, -len), cornerPaint);
    // BL
    canvas.drawLine(r.bottomLeft, r.bottomLeft + const Offset(len, 0), cornerPaint);
    canvas.drawLine(r.bottomLeft, r.bottomLeft + const Offset(0, -len), cornerPaint);
  }

  @override
  bool shouldRepaint(covariant _CropFrameOverlayPainter old) =>
      old.cropRect != cropRect || old.fullRect != fullRect;
}

// ----- Compact UI Widgets -----

class _BottomTabBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _BottomTabBtn({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? const Color(0xFF34D399) : Colors.white;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 10.5,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniDockAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _MiniDockAction({
    required this.icon,
    required this.label,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? const Color(0xFF34D399) : Colors.white;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 19),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactDarkSlider extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final String readout;
  final ValueChanged<double> onChanged;

  const _CompactDarkSlider({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.readout,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 30,
      child: Row(
        children: [
          SizedBox(
            width: 58,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2.5,
                thumbShape:
                    const RoundSliderThumbShape(enabledThumbRadius: 6.5),
              ),
              child: Slider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                activeColor: const Color(0xFF34D399),
                inactiveColor: Colors.white24,
                onChanged: onChanged,
              ),
            ),
          ),
          SizedBox(
            width: 40,
            child: Text(
              readout,
              textAlign: TextAlign.end,
              style: const TextStyle(
                color: Color(0xFF6EE7B7),
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MarkupChip extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  const _MarkupChip({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 5),
      child: Material(
        color: selected ? const Color(0xFF047857) : Colors.white12,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Tooltip(
            message: tooltip,
            child: Padding(
              padding: const EdgeInsets.all(7),
              child: Icon(icon, color: Colors.white, size: 18),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniToggleBtn extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _MiniToggleBtn({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 5),
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(36, 30),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          backgroundColor: active ? const Color(0xFF047857) : Colors.white10,
          foregroundColor: Colors.white,
          side: BorderSide(
            color: active ? const Color(0xFF34D399) : Colors.white24,
          ),
          visualDensity: VisualDensity.compact,
        ),
        onPressed: onTap,
        child: Text(
          label,
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
        ),
      ),
    );
  }
}

class _MiniIconToggle extends StatelessWidget {
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  const _MiniIconToggle({
    required this.icon,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: IconButton.outlined(
        style: IconButton.styleFrom(
          backgroundColor: active ? const Color(0xFF047857) : Colors.white10,
          foregroundColor: Colors.white,
          side: BorderSide(
            color: active ? const Color(0xFF34D399) : Colors.white24,
          ),
          visualDensity: VisualDensity.compact,
        ),
        icon: Icon(icon, size: 16),
        onPressed: onTap,
      ),
    );
  }
}
