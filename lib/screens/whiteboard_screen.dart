import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../providers/quran_providers.dart';
import '../providers/tv_annotation_provider.dart';
import '../services/digital_ink_service.dart';
import '../services/export_service.dart';
import '../widgets/tv_mode_widgets.dart';
import '../widgets/web_pwa_widgets.dart';

enum _WhiteboardMode { handwriteToText, freehandDraw, eraser }

enum _BoardExportAction { savePng, sharePng }

class _BoardStroke {
  final List<Offset> points;
  final Color color;
  final double width;

  const _BoardStroke({
    required this.points,
    required this.color,
    required this.width,
  });

  _BoardStroke copyWith({
    List<Offset>? points,
    Color? color,
    double? width,
  }) {
    return _BoardStroke(
      points: points ?? this.points,
      color: color ?? this.color,
      width: width ?? this.width,
    );
  }
}

class _BoardTextItem {
  final String id;
  final String text;
  final WhiteboardLanguage language;
  final double fontSize;
  final Color color;
  final Offset position;

  const _BoardTextItem({
    required this.id,
    required this.text,
    required this.language,
    required this.fontSize,
    required this.color,
    required this.position,
  });

  _BoardTextItem copyWith({
    String? text,
    WhiteboardLanguage? language,
    double? fontSize,
    Color? color,
    Offset? position,
  }) {
    return _BoardTextItem(
      id: id,
      text: text ?? this.text,
      language: language ?? this.language,
      fontSize: fontSize ?? this.fontSize,
      color: color ?? this.color,
      position: position ?? this.position,
    );
  }
}

class _BoardSnapshot {
  final List<_BoardStroke> strokes;
  final List<_BoardTextItem> texts;

  const _BoardSnapshot({
    required this.strokes,
    required this.texts,
  });
}

class _PendingStroke {
  final List<Offset> offsets;
  final List<InkPoint> inkPoints;

  const _PendingStroke({
    required this.offsets,
    required this.inkPoints,
  });

  _PendingStroke copyWith({
    List<Offset>? offsets,
    List<InkPoint>? inkPoints,
  }) {
    return _PendingStroke(
      offsets: offsets ?? this.offsets,
      inkPoints: inkPoints ?? this.inkPoints,
    );
  }
}

class WhiteboardScreen extends ConsumerStatefulWidget {
  const WhiteboardScreen({super.key});

  @override
  ConsumerState<WhiteboardScreen> createState() => _WhiteboardScreenState();
}

class _WhiteboardScreenState extends ConsumerState<WhiteboardScreen> {
  static const List<Color> _lightBoardColors = [
    Color(0xFF111827), // Deep Ink
    Color(0xFF047857), // Emerald
    Color(0xFFDC2626), // Crimson
    Color(0xFF1D4ED8), // Royal Blue
    Color(0xFFB45309), // Warm Amber
  ];

  static const List<Color> _darkBoardColors = [
    Color(0xFFF8FAFC), // Chalk White
    Color(0xFF34D399), // Mint Emerald
    Color(0xFFFACC15), // Gold Yellow
    Color(0xFFFB7185), // Coral Pink
    Color(0xFF38BDF8), // Sky Blue
  ];

  static const List<double> _fontSizePresets = [20, 26, 34, 42, 54, 68, 84];
  static const List<double> _strokeWidths = [2.2, 3.8, 6.8];

  final GlobalKey _boardBoundaryKey = GlobalKey();
  final ValueNotifier<int> _popoverRevision = ValueNotifier<int>(0);
  late final DigitalInkBridge _inkBridge;

  late _WhiteboardMode _mode;
  WhiteboardLanguage _language = WhiteboardLanguage.arabic;
  double _selectedFontSize = 40.0;
  double _strokeWidth = 3.8;
  Color _inkColor = _lightBoardColors.first;
  bool _darkBoard = false;
  bool _showGrid = true;

  List<_BoardStroke> _strokes = const [];
  _BoardStroke? _activeStroke;

  List<_PendingStroke> _pendingHandwriting = const [];
  _PendingStroke? _activePendingStroke;
  Timer? _autoConvertTimer;
  bool _isRecognizing = false;

  List<_BoardTextItem> _textItems = const [];
  String? _selectedTextId;
  List<String> _lastCandidates = const [];
  String? _lastConvertedItemId;

  final List<_BoardSnapshot> _undoStack = [];
  final Map<WhiteboardLanguage, DigitalInkModelStatus> _modelStatuses = {};
  bool _isDownloadingAll = false;

  Size _boardSize = const Size(800, 500);
  bool _isExportingPng = false;
  bool _isSavingPng = false;
  int _itemIdCounter = 0;

  @override
  void initState() {
    super.initState();
    _inkBridge = createDigitalInkBridge();
    _mode = _inkBridge.isRecognitionSupported
        ? _WhiteboardMode.handwriteToText
        : _WhiteboardMode.freehandDraw;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final appLang = ref.read(settingsProvider).appLanguage;
      final initialBoardLang = appLang == 'ml'
          ? WhiteboardLanguage.malayalam
          : (appLang == 'en'
              ? WhiteboardLanguage.english
              : WhiteboardLanguage.arabic);
      _bumpState(() => _language = initialBoardLang);
      unawaited(_refreshAllModelStatuses());
    });
  }

  @override
  void dispose() {
    _autoConvertTimer?.cancel();
    _popoverRevision.dispose();
    unawaited(_inkBridge.dispose());
    super.dispose();
  }

  void _bumpState(VoidCallback fn) {
    setState(fn);
    _popoverRevision.value++;
  }

  List<Color> get _activePalette =>
      _darkBoard ? _darkBoardColors : _lightBoardColors;

  bool get _hasAnyContent =>
      _strokes.isNotEmpty ||
      _textItems.isNotEmpty ||
      _pendingHandwriting.isNotEmpty ||
      _activeStroke != null ||
      _activePendingStroke != null;

  Future<void> _refreshModelStatus(WhiteboardLanguage lang) async {
    if (!_inkBridge.isRecognitionSupported) {
      if (!mounted) return;
      _bumpState(() {
        _modelStatuses[lang] = DigitalInkModelStatus.unsupportedOnWeb;
      });
      return;
    }
    final status = await _inkBridge.checkModelStatus(lang);
    if (!mounted) return;
    _bumpState(() {
      _modelStatuses[lang] = status;
    });
  }

  Future<void> _refreshAllModelStatuses() async {
    await Future.wait(
      WhiteboardLanguage.values.map(_refreshModelStatus),
    );
  }

  Future<void> _downloadLanguagePack(
    WhiteboardLanguage lang, {
    bool showNotice = true,
  }) async {
    if (!_inkBridge.isRecognitionSupported) return;
    if (_modelStatuses[lang] == DigitalInkModelStatus.downloading) return;

    _bumpState(() {
      _modelStatuses[lang] = DigitalInkModelStatus.downloading;
    });

    final outcome = await _inkBridge.downloadModel(lang);
    if (!mounted) return;

    _bumpState(() {
      _modelStatuses[lang] = outcome.status;
    });

    if (!showNotice) return;
    final t = ref.read(stringsProvider);
    if (outcome.status == DigitalInkModelStatus.ready) {
      showTopForegroundNotice(
        context,
        message: '${lang.nativeLabel}: ${t.whiteboardPackReadyNotice}',
        textDirection: t.textDirection,
        icon: Icons.check_circle_rounded,
      );
    } else if (outcome.status == DigitalInkModelStatus.error) {
      showTopForegroundNotice(
        context,
        message: '${lang.nativeLabel}: ${t.whiteboardPackFallbackNotice}',
        textDirection: t.textDirection,
        icon: Icons.info_outline_rounded,
      );
    }
  }

  Future<void> _downloadAllLanguagePacks() async {
    if (!_inkBridge.isRecognitionSupported || _isDownloadingAll) return;
    _bumpState(() => _isDownloadingAll = true);
    try {
      for (final lang in WhiteboardLanguage.values) {
        if (!mounted) return;
        if (_modelStatuses[lang] != DigitalInkModelStatus.ready) {
          await _downloadLanguagePack(lang, showNotice: false);
        }
      }
      if (!mounted) return;
      final t = ref.read(stringsProvider);
      final readyCount = WhiteboardLanguage.values
          .where((l) => _modelStatuses[l] == DigitalInkModelStatus.ready)
          .length;
      showTopForegroundNotice(
        context,
        message: readyCount == WhiteboardLanguage.values.length
            ? t.whiteboardPackReadyNotice
            : t.whiteboardPackFallbackNotice,
        textDirection: t.textDirection,
        icon: readyCount == WhiteboardLanguage.values.length
            ? Icons.check_circle_rounded
            : Icons.info_outline_rounded,
      );
    } finally {
      if (mounted) {
        _bumpState(() => _isDownloadingAll = false);
      }
    }
  }

  void _pushUndoSnapshot() {
    _undoStack.add(
      _BoardSnapshot(
        strokes: List<_BoardStroke>.from(_strokes),
        texts: List<_BoardTextItem>.from(_textItems),
      ),
    );
    if (_undoStack.length > 60) {
      _undoStack.removeAt(0);
    }
  }

  void _undo() {
    if (_pendingHandwriting.isNotEmpty || _activePendingStroke != null) {
      _autoConvertTimer?.cancel();
      _bumpState(() {
        if (_pendingHandwriting.isNotEmpty) {
          _pendingHandwriting =
              _pendingHandwriting.sublist(0, _pendingHandwriting.length - 1);
        }
        _activePendingStroke = null;
      });
      return;
    }
    if (_undoStack.isEmpty) return;
    final prev = _undoStack.removeLast();
    _bumpState(() {
      _strokes = prev.strokes;
      _textItems = prev.texts;
      _activeStroke = null;
      _lastCandidates = const [];
      _lastConvertedItemId = null;
      if (_selectedTextId != null &&
          !_textItems.any((e) => e.id == _selectedTextId)) {
        _selectedTextId = null;
      }
    });
  }

  Future<void> _confirmClearBoard(AppStrings t) async {
    if (!_hasAnyContent) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.clearLabel),
        content: Text(t.whiteboardClearConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(t.closeLabel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFB91C1C),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(t.clearLabel),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _autoConvertTimer?.cancel();
    _pushUndoSnapshot();
    _bumpState(() {
      _strokes = const [];
      _textItems = const [];
      _pendingHandwriting = const [];
      _activeStroke = null;
      _activePendingStroke = null;
      _selectedTextId = null;
      _lastCandidates = const [];
      _lastConvertedItemId = null;
    });
  }

  void _stepFontSize(double delta) {
    final next = (_selectedFontSize + delta).clamp(18.0, 96.0);
    _setFontSize(next);
  }

  void _setFontSize(double next) {
    final clamped = next.clamp(18.0, 96.0);
    _bumpState(() {
      _selectedFontSize = clamped;
      if (_selectedTextId != null) {
        final idx = _textItems.indexWhere((e) => e.id == _selectedTextId);
        if (idx >= 0) {
          _pushUndoSnapshot();
          final updated = List<_BoardTextItem>.from(_textItems);
          updated[idx] = updated[idx].copyWith(fontSize: clamped);
          _textItems = updated;
        }
      }
    });
  }

  void _selectInkColor(Color color) {
    _bumpState(() {
      _inkColor = color;
      if (_mode == _WhiteboardMode.eraser) {
        _mode = _inkBridge.isRecognitionSupported
            ? _WhiteboardMode.handwriteToText
            : _WhiteboardMode.freehandDraw;
      }
      if (_selectedTextId != null) {
        final idx = _textItems.indexWhere((e) => e.id == _selectedTextId);
        if (idx >= 0) {
          _pushUndoSnapshot();
          final updated = List<_BoardTextItem>.from(_textItems);
          updated[idx] = updated[idx].copyWith(color: color);
          _textItems = updated;
        }
      }
    });
  }

  void _toggleDarkBoard(bool nextDark) {
    if (_darkBoard == nextDark) return;
    _bumpState(() {
      _darkBoard = nextDark;
      if (_darkBoard &&
          _inkColor.toARGB32() == _lightBoardColors.first.toARGB32()) {
        _inkColor = _darkBoardColors.first;
      } else if (!_darkBoard &&
          _inkColor.toARGB32() == _darkBoardColors.first.toARGB32()) {
        _inkColor = _lightBoardColors.first;
      }
    });
  }

  void _onLanguageSelected(WhiteboardLanguage lang) {
    if (_pendingHandwriting.isNotEmpty) {
      unawaited(_convertPendingStrokes());
    }
    _bumpState(() {
      _language = lang;
      _lastCandidates = const [];
    });
    unawaited(_refreshModelStatus(lang));
  }

  void _onPanStart(DragStartDetails d) {
    final pos = d.localPosition;
    if (_mode == _WhiteboardMode.eraser) {
      _eraseNear(pos);
      return;
    }

    if (_mode == _WhiteboardMode.handwriteToText &&
        _inkBridge.isRecognitionSupported) {
      _autoConvertTimer?.cancel();
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      setState(() {
        _selectedTextId = null;
        _activePendingStroke = _PendingStroke(
          offsets: [pos],
          inkPoints: [InkPoint(pos.dx, pos.dy, nowMs)],
        );
      });
      return;
    }

    setState(() {
      _selectedTextId = null;
      _activeStroke = _BoardStroke(
        points: [pos],
        color: _inkColor,
        width: _strokeWidth,
      );
    });
  }

  void _onPanUpdate(DragUpdateDetails d) {
    final pos = d.localPosition;
    if (_mode == _WhiteboardMode.eraser) {
      _eraseNear(pos);
      return;
    }

    if (_mode == _WhiteboardMode.handwriteToText &&
        _inkBridge.isRecognitionSupported) {
      final active = _activePendingStroke;
      if (active == null) return;
      if (active.offsets.isNotEmpty &&
          (active.offsets.last - pos).distanceSquared < 2.25) {
        return;
      }
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      setState(() {
        _activePendingStroke = active.copyWith(
          offsets: [...active.offsets, pos],
          inkPoints: [...active.inkPoints, InkPoint(pos.dx, pos.dy, nowMs)],
        );
      });
      return;
    }

    final active = _activeStroke;
    if (active == null) return;
    if (active.points.isNotEmpty &&
        (active.points.last - pos).distanceSquared < 2.25) {
      return;
    }
    setState(() {
      _activeStroke = active.copyWith(points: [...active.points, pos]);
    });
  }

  void _onPanEnd() {
    if (_mode == _WhiteboardMode.handwriteToText &&
        _inkBridge.isRecognitionSupported) {
      final active = _activePendingStroke;
      if (active == null) return;
      final offsets = active.offsets.length == 1
          ? [active.offsets.first, active.offsets.first + const Offset(0.5, 0.5)]
          : active.offsets;
      final points = active.inkPoints.length == 1
          ? [
              active.inkPoints.first,
              InkPoint(
                active.inkPoints.first.x + 0.5,
                active.inkPoints.first.y + 0.5,
                active.inkPoints.first.t + 10,
              ),
            ]
          : active.inkPoints;
      setState(() {
        _pendingHandwriting = [
          ..._pendingHandwriting,
          _PendingStroke(offsets: offsets, inkPoints: points),
        ];
        _activePendingStroke = null;
      });
      _autoConvertTimer?.cancel();
      _autoConvertTimer = Timer(const Duration(milliseconds: 950), () {
        if (mounted && _pendingHandwriting.isNotEmpty && !_isRecognizing) {
          unawaited(_convertPendingStrokes());
        }
      });
      return;
    }

    final active = _activeStroke;
    if (active == null) return;
    _pushUndoSnapshot();
    final finalPoints = active.points.length == 1
        ? [active.points.first, active.points.first + const Offset(0.5, 0.5)]
        : active.points;
    setState(() {
      _strokes = [..._strokes, active.copyWith(points: finalPoints)];
      _activeStroke = null;
    });
  }

  void _eraseNear(Offset point) {
    bool erasedStroke = false;
    final remainingStrokes = <_BoardStroke>[];
    for (final s in _strokes) {
      final radius = (s.width * 0.8 + 14.0).clamp(16.0, 28.0);
      final radiusSq = radius * radius;
      bool hit = false;
      for (final p in s.points) {
        if ((p - point).distanceSquared <= radiusSq) {
          hit = true;
          break;
        }
      }
      if (hit) {
        erasedStroke = true;
      } else {
        remainingStrokes.add(s);
      }
    }

    if (erasedStroke) {
      _pushUndoSnapshot();
      setState(() {
        _strokes = remainingStrokes;
      });
    }
  }

  Future<void> _convertPendingStrokes() async {
    if (_pendingHandwriting.isEmpty || _isRecognizing) return;
    _autoConvertTimer?.cancel();

    final strokesSnapshot = List<_PendingStroke>.from(_pendingHandwriting);
    final lang = _language;
    final t = ref.read(stringsProvider);

    setState(() {
      _isRecognizing = true;
    });

    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = 0;
    for (final stroke in strokesSnapshot) {
      for (final o in stroke.offsets) {
        if (o.dx < minX) minX = o.dx;
        if (o.dy < minY) minY = o.dy;
        if (o.dx > maxX) maxX = o.dx;
      }
    }
    if (!minX.isFinite) minX = 32;
    if (!minY.isFinite) minY = 32;

    final outcome = await _inkBridge.recognize(
      lang: lang,
      strokes: strokesSnapshot.map((s) => InkStrokeData(s.inkPoints)).toList(),
      writingWidth: _boardSize.width,
      writingHeight: _boardSize.height,
    );

    if (!mounted) return;

    if (outcome.candidates.isEmpty) {
      setState(() {
        _isRecognizing = false;
        _pendingHandwriting = const [];
      });
      showTopForegroundNotice(
        context,
        message: t.whiteboardNoRecognitionMatch,
        textDirection: t.textDirection,
        icon: Icons.info_outline_rounded,
      );
      return;
    }

    final bestMatch = outcome.candidates.first;
    final double targetX = lang.isRtl
        ? (maxX - math.min(220.0, bestMatch.length * _selectedFontSize * 0.55))
            .clamp(16.0, math.max(16.0, _boardSize.width - 140.0))
        : minX.clamp(16.0, math.max(16.0, _boardSize.width - 140.0));
    final double targetY = minY.clamp(
      16.0,
      math.max(16.0, _boardSize.height - _selectedFontSize * 1.6),
    );

    final newId = 'wb_txt_${++_itemIdCounter}';
    final newItem = _BoardTextItem(
      id: newId,
      text: bestMatch,
      language: lang,
      fontSize: _selectedFontSize,
      color: _inkColor,
      position: Offset(targetX, targetY),
    );

    _pushUndoSnapshot();
    setState(() {
      _isRecognizing = false;
      _pendingHandwriting = const [];
      _textItems = [..._textItems, newItem];
      _selectedTextId = newId;
      _lastCandidates = outcome.candidates;
      _lastConvertedItemId = newId;
    });
  }

  void _applyCandidateReplacement(String replacement) {
    final targetId = _lastConvertedItemId;
    if (targetId == null) return;
    final idx = _textItems.indexWhere((e) => e.id == targetId);
    if (idx < 0) return;
    _pushUndoSnapshot();
    final updated = List<_BoardTextItem>.from(_textItems);
    updated[idx] = updated[idx].copyWith(text: replacement);
    setState(() {
      _textItems = updated;
    });
  }

  Future<void> _openTextInputDialog({
    _BoardTextItem? existing,
    Offset? initialPosition,
  }) async {
    final t = ref.read(stringsProvider);
    final lang = existing?.language ?? _language;
    final ctrl = TextEditingController(text: existing?.text ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.whiteboardAddText),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          minLines: 1,
          textDirection: lang.isRtl ? TextDirection.rtl : TextDirection.ltr,
          style: _textStyleFor(lang, 20, Theme.of(ctx).colorScheme.onSurface),
          decoration: InputDecoration(
            hintText: t.whiteboardTextHint,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(t.closeLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: Text(t.done),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (!mounted || result == null || result.isEmpty) return;

    _pushUndoSnapshot();
    if (existing != null) {
      final idx = _textItems.indexWhere((e) => e.id == existing.id);
      if (idx >= 0) {
        final updated = List<_BoardTextItem>.from(_textItems);
        updated[idx] = updated[idx].copyWith(text: result);
        setState(() {
          _textItems = updated;
          _selectedTextId = existing.id;
        });
      }
      return;
    }

    final newId = 'wb_txt_${++_itemIdCounter}';
    final Offset pos = initialPosition ??
        Offset(
          (_boardSize.width * 0.25)
              .clamp(18.0, math.max(18.0, _boardSize.width - 140.0)),
          (_boardSize.height * 0.28)
              .clamp(18.0, math.max(18.0, _boardSize.height - 90.0)),
        );
    final newItem = _BoardTextItem(
      id: newId,
      text: result,
      language: lang,
      fontSize: _selectedFontSize,
      color: _inkColor,
      position: pos,
    );
    setState(() {
      _textItems = [..._textItems, newItem];
      _selectedTextId = newId;
      _lastCandidates = const [];
      _lastConvertedItemId = null;
    });
  }

  void _deleteTextItem(String id) {
    _pushUndoSnapshot();
    setState(() {
      _textItems = _textItems.where((e) => e.id != id).toList();
      if (_selectedTextId == id) _selectedTextId = null;
      if (_lastConvertedItemId == id) {
        _lastConvertedItemId = null;
        _lastCandidates = const [];
      }
    });
  }

  Future<void> _openLanguagePopover() async {
    unawaited(_refreshAllModelStatuses());
    final t = ref.read(stringsProvider);
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black26,
      builder: (dialogCtx) => ValueListenableBuilder<int>(
        valueListenable: _popoverRevision,
        builder: (ctx, _, __) {
          final cs = Theme.of(ctx).colorScheme;
          final bool supportsRecognition = _inkBridge.isRecognitionSupported;
          final bool allReady = WhiteboardLanguage.values.every(
            (l) => _modelStatuses[l] == DigitalInkModelStatus.ready,
          );

          return Align(
            alignment: AlignmentDirectional.topCenter,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 60, 12, 16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 370),
                child: Material(
                  color: cs.surface,
                  elevation: 10,
                  borderRadius: BorderRadius.circular(18),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.translate_rounded,
                              size: 18,
                              color: cs.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                t.whiteboardModeHandwrite,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14.5,
                                ),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () => Navigator.of(dialogCtx).pop(),
                              icon: const Icon(Icons.close_rounded, size: 19),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        for (final lang in WhiteboardLanguage.values) ...[
                          _LanguagePackTile(
                            lang: lang,
                            selected: _language == lang,
                            supportsRecognition: supportsRecognition,
                            status: _modelStatuses[lang] ??
                                (supportsRecognition
                                    ? DigitalInkModelStatus.unknown
                                    : DigitalInkModelStatus.unsupportedOnWeb),
                            readyLabel: t.whiteboardModelReady,
                            onlineReadyLabel: t.whiteboardOnlineReady,
                            downloadLabel: t.whiteboardDownloadPackBtn,
                            onSelect: () {
                              _onLanguageSelected(lang);
                              Navigator.of(dialogCtx).pop();
                            },
                            onDownload: () =>
                                unawaited(_downloadLanguagePack(lang)),
                          ),
                          const SizedBox(height: 6),
                        ],
                        if (supportsRecognition && !allReady) ...[
                          const SizedBox(height: 4),
                          FilledButton.tonalIcon(
                            onPressed: _isDownloadingAll
                                ? null
                                : _downloadAllLanguagePacks,
                            icon: _isDownloadingAll
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.download_for_offline_rounded,
                                    size: 18),
                            label: Text(
                              t.whiteboardDownloadAllPacks,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ] else if (!supportsRecognition) ...[
                          const SizedBox(height: 4),
                          Text(
                            t.whiteboardWebFallbackNote,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: cs.onSurfaceVariant,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openStylePopover() async {
    final t = ref.read(stringsProvider);
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black26,
      builder: (dialogCtx) => ValueListenableBuilder<int>(
        valueListenable: _popoverRevision,
        builder: (ctx, _, __) {
          final cs = Theme.of(ctx).colorScheme;
          return Align(
            alignment: AlignmentDirectional.topEnd,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 60, 12, 16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Material(
                  color: cs.surface,
                  elevation: 10,
                  borderRadius: BorderRadius.circular(18),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.palette_rounded,
                              size: 18,
                              color: cs.primary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                t.whiteboardStyleLabel,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14.5,
                                ),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () => Navigator.of(dialogCtx).pop(),
                              icon: const Icon(Icons.close_rounded, size: 19),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          t.whiteboardPenColorLabel,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            for (final color in _activePalette)
                              InkWell(
                                borderRadius: BorderRadius.circular(20),
                                onTap: () => _selectInkColor(color),
                                child: Container(
                                  width: 38,
                                  height: 38,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: _darkBoard
                                        ? const Color(0xFF1E2924)
                                        : cs.surfaceContainerHighest
                                            .withValues(alpha: 0.45),
                                    border: Border.all(
                                      color: _inkColor.toARGB32() ==
                                              color.toARGB32()
                                          ? AppBranding.accentGold
                                          : cs.outlineVariant,
                                      width: _inkColor.toARGB32() ==
                                              color.toARGB32()
                                          ? 2.6
                                          : 1.0,
                                    ),
                                  ),
                                  child: Container(
                                    width: 24,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      color: color,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Text(
                          t.whiteboardThicknessLabel,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            for (int i = 0; i < _strokeWidths.length; i++) ...[
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => _bumpState(
                                    () => _strokeWidth = _strokeWidths[i],
                                  ),
                                  child: Container(
                                    height: 38,
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: (_strokeWidth - _strokeWidths[i])
                                                  .abs() <
                                              0.2
                                          ? cs.primaryContainer
                                          : cs.surfaceContainerHighest
                                              .withValues(alpha: 0.45),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: (_strokeWidth - _strokeWidths[i])
                                                    .abs() <
                                                0.2
                                            ? cs.primary
                                            : cs.outlineVariant
                                                .withValues(alpha: 0.5),
                                      ),
                                    ),
                                    child: Container(
                                      width: 24,
                                      height: _strokeWidths[i] * 1.4,
                                      decoration: BoxDecoration(
                                        color: _inkColor == Colors.white ||
                                                _inkColor ==
                                                    const Color(0xFFF8FAFC)
                                            ? cs.onSurface
                                            : _inkColor,
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (i < _strokeWidths.length - 1)
                                const SizedBox(width: 8),
                            ],
                          ],
                        ),
                        const SizedBox(height: 10),
                        const Divider(height: 1),
                        SwitchListTile.adaptive(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          secondary: const Icon(Icons.grid_4x4_rounded, size: 20),
                          title: Text(
                            t.whiteboardGridLabel,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                          value: _showGrid,
                          onChanged: (v) => _bumpState(() => _showGrid = v),
                        ),
                        SwitchListTile.adaptive(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          secondary: Icon(
                            _darkBoard
                                ? Icons.dark_mode_rounded
                                : Icons.light_mode_rounded,
                            size: 20,
                          ),
                          title: Text(
                            t.whiteboardDarkBoardLabel,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                          value: _darkBoard,
                          onChanged: _toggleDarkBoard,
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
    );
  }

  Future<Uint8List?> _captureBoardPngBytes() async {
    setState(() {
      _isExportingPng = true;
      _selectedTextId = null;
    });
    try {
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return null;
      final boundary = _boardBoundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return null;
      final image = await boundary.toImage(pixelRatio: 2.5);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return byteData?.buffer.asUint8List();
    } finally {
      if (mounted) {
        setState(() => _isExportingPng = false);
      }
    }
  }

  Future<void> _saveAsPng({required bool share}) async {
    if (_isSavingPng) return;
    final t = ref.read(stringsProvider);
    setState(() => _isSavingPng = true);
    try {
      final bytes = await _captureBoardPngBytes();
      if (bytes == null || !mounted) return;
      final baseName =
          'ibadia_whiteboard_${DateTime.now().millisecondsSinceEpoch}';
      if (share) {
        await ExportService.sharePngPages(
          pages: [bytes],
          baseName: baseName,
          title: t.whiteboardTitle,
        );
      } else {
        await ExportService.savePngPages(
          pages: [bytes],
          baseName: baseName,
        );
        if (mounted) {
          showTopForegroundNotice(
            context,
            message: t.whiteboardSavedNotice,
            textDirection: t.textDirection,
            icon: Icons.check_circle_rounded,
          );
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isSavingPng = false);
      }
    }
  }

  TextStyle _textStyleFor(
    WhiteboardLanguage lang,
    double fontSize,
    Color color,
  ) {
    switch (lang) {
      case WhiteboardLanguage.arabic:
        return GoogleFonts.amiri(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          height: 1.45,
          color: color,
        );
      case WhiteboardLanguage.malayalam:
        return GoogleFonts.notoSansMalayalam(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          height: 1.38,
          color: color,
        );
      case WhiteboardLanguage.english:
        return GoogleFonts.plusJakartaSans(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          height: 1.3,
          color: color,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    final tvModeEnabled = ref.watch(
      settingsProvider.select((s) => s.tvModeEnabled),
    );
    final penToolbarOpen = ref.watch(
      tvAnnotationProvider.select((s) => s.isToolbarOpen),
    );
    final cs = Theme.of(context).colorScheme;
    final bool isDarkUi = Theme.of(context).brightness == Brightness.dark;
    final bool supportsRecognition = _inkBridge.isRecognitionSupported;
    final DigitalInkModelStatus activeModelStatus = _modelStatuses[_language] ??
        (supportsRecognition
            ? DigitalInkModelStatus.unknown
            : DigitalInkModelStatus.unsupportedOnWeb);

    final Color headerBg =
        isDarkUi ? AppBranding.darkEmerald : AppBranding.headerEmerald;
    final Color boardBg =
        _darkBoard ? const Color(0xFF0F1714) : const Color(0xFFFCFDFC);
    final Color boardBorder =
        _darkBoard ? const Color(0xFF23332C) : const Color(0xFFD7E2DC);
    final Color gridColor = _darkBoard
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFF047857).withValues(alpha: 0.09);

    return Directionality(
      textDirection: t.textDirection,
      child: NoTextScaling(
        child: Scaffold(
          backgroundColor: boardBg,
          appBar: AppBar(
            centerTitle: false,
            automaticallyImplyLeading: false,
            titleSpacing: 0,
            toolbarHeight: kToolbarHeight,
            backgroundColor: headerBg,
            foregroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            shadowColor: Colors.transparent,
            scrolledUnderElevation: 0,
            elevation: 0,
            leading: IconButton(
              tooltip: t.backToHome,
              icon: const Icon(Icons.arrow_back_rounded),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsetsDirectional.only(end: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    t.actionWhiteboard,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 16.5,
                      color: Colors.white,
                    ),
                  ),
                  const _HeaderBarDivider(),

                  // Writing / Drawing / Text / Eraser Modes
                  if (supportsRecognition) ...[
                    _HeaderActionChip(
                      icon: Icons.draw_rounded,
                      label: t.whiteboardModeHandwrite,
                      selected: _mode == _WhiteboardMode.handwriteToText,
                      onTap: () => _bumpState(
                        () => _mode = _WhiteboardMode.handwriteToText,
                      ),
                    ),
                    const SizedBox(width: 5),
                  ],
                  _HeaderActionChip(
                    icon: Icons.gesture_rounded,
                    label: t.drawModeLabel,
                    selected: _mode == _WhiteboardMode.freehandDraw,
                    onTap: () => _bumpState(
                      () => _mode = _WhiteboardMode.freehandDraw,
                    ),
                  ),
                  const SizedBox(width: 5),
                  _HeaderActionChip(
                    icon: Icons.keyboard_rounded,
                    label: t.whiteboardAddText,
                    selected: false,
                    onTap: () => _openTextInputDialog(),
                  ),
                  const SizedBox(width: 5),
                  _HeaderActionChip(
                    icon: Icons.cleaning_services_rounded,
                    label: t.eraserLabel,
                    selected: _mode == _WhiteboardMode.eraser,
                    selectedBg: const Color(0xFFFEE2E2),
                    selectedFg: const Color(0xFF991B1B),
                    onTap: () => _bumpState(
                      () => _mode = _WhiteboardMode.eraser,
                    ),
                  ),

                  const _HeaderBarDivider(),

                  // Language + Offline Packs Popover Trigger
                  Tooltip(
                    message: t.whiteboardModeHandwrite,
                    child: Material(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(9),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(9),
                        onTap: _openLanguagePopover,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (activeModelStatus ==
                                  DigitalInkModelStatus.downloading)
                                const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.8,
                                    color: Colors.white,
                                  ),
                                )
                              else if (supportsRecognition)
                                Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: activeModelStatus ==
                                            DigitalInkModelStatus.ready
                                        ? const Color(0xFF4ADE80)
                                        : AppBranding.accentGold,
                                  ),
                                )
                              else
                                const Icon(
                                  Icons.translate_rounded,
                                  size: 14,
                                  color: Colors.white,
                                ),
                              const SizedBox(width: 5),
                              Text(
                                _language.nativeLabel,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(width: 2),
                              const Icon(
                                Icons.arrow_drop_down_rounded,
                                size: 17,
                                color: Colors.white,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(width: 5),

                  // Font Size Inline Stepper + Preset Dropdown
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          borderRadius: const BorderRadius.horizontal(
                            left: Radius.circular(9),
                          ),
                          onTap: _selectedFontSize > 18
                              ? () => _stepFontSize(-4)
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 5,
                            ),
                            child: Icon(
                              Icons.remove_rounded,
                              size: 15,
                              color: _selectedFontSize > 18
                                  ? Colors.white
                                  : Colors.white38,
                            ),
                          ),
                        ),
                        PopupMenuButton<double>(
                          tooltip: t.fontSize,
                          initialValue: _selectedFontSize,
                          onSelected: _setFontSize,
                          itemBuilder: (_) => _fontSizePresets
                              .map(
                                (sz) => PopupMenuItem<double>(
                                  value: sz,
                                  child: Text(
                                    '${sz.round()} px',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 4,
                            ),
                            child: Text(
                              '${_selectedFontSize.round()}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ),
                        InkWell(
                          borderRadius: const BorderRadius.horizontal(
                            right: Radius.circular(9),
                          ),
                          onTap: _selectedFontSize < 96
                              ? () => _stepFontSize(4)
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 5,
                            ),
                            child: Icon(
                              Icons.add_rounded,
                              size: 15,
                              color: _selectedFontSize < 96
                                  ? Colors.white
                                  : Colors.white38,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(width: 5),

                  // Color, Thickness, Grid & Dark Board Popover Button
                  Tooltip(
                    message: t.whiteboardStyleLabel,
                    child: Material(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(9),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(9),
                        onTap: _openStylePopover,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 5,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 16,
                                height: 16,
                                decoration: BoxDecoration(
                                  color: _inkColor,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 1.6,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.tune_rounded,
                                size: 15,
                                color: Colors.white,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  const _HeaderBarDivider(),

                  // Undo & Clear
                  _HeaderIconBtn(
                    icon: Icons.undo_rounded,
                    tooltip: t.undoLabel,
                    enabled:
                        _undoStack.isNotEmpty || _pendingHandwriting.isNotEmpty,
                    onTap: _undo,
                  ),
                  const SizedBox(width: 4),
                  _HeaderIconBtn(
                    icon: Icons.delete_sweep_rounded,
                    tooltip: t.clearLabel,
                    enabled: _hasAnyContent,
                    onTap: () => _confirmClearBoard(t),
                  ),

                  const SizedBox(width: 4),

                  // Save / Share PNG Popover Menu
                  PopupMenuButton<_BoardExportAction>(
                    tooltip: t.whiteboardSavePng,
                    enabled: !_isSavingPng,
                    onSelected: (action) => unawaited(
                      _saveAsPng(share: action == _BoardExportAction.sharePng),
                    ),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: _BoardExportAction.savePng,
                        child: Row(
                          children: [
                            const Icon(Icons.download_rounded, size: 18),
                            const SizedBox(width: 10),
                            Text(
                              t.whiteboardSavePng,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      PopupMenuItem(
                        value: _BoardExportAction.sharePng,
                        child: Row(
                          children: [
                            const Icon(Icons.share_rounded, size: 18),
                            const SizedBox(width: 10),
                            Text(
                              t.whiteboardSharePng,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: AppBranding.accentGold,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_isSavingPng)
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Color(0xFF1A1400),
                              ),
                            )
                          else
                            const Icon(
                              Icons.download_rounded,
                              size: 15,
                              color: Color(0xFF1A1400),
                            ),
                          const SizedBox(width: 3),
                          const Text(
                            'PNG',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF1A1400),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(width: 5),

                  // TV Mode Controls
                  if (tvModeEnabled) ...[
                    _HeaderActionChip(
                      icon: Icons.edit_rounded,
                      label: t.penLabel,
                      selected: penToolbarOpen,
                      onTap: () => ref
                          .read(tvAnnotationProvider.notifier)
                          .toggleToolbar(),
                    ),
                    const SizedBox(width: 4),
                    _HeaderActionChip(
                      icon: Icons.close_fullscreen_rounded,
                      label: t.tvModeExitLabel,
                      selected: true,
                      selectedBg: const Color(0xFFB91C1C),
                      selectedFg: Colors.white,
                      onTap: () => unawaited(
                        toggleTvMode(context, ref, forceValue: false),
                      ),
                    ),
                  ] else
                    const TvModeActionButton(compact: true),
                ],
              ),
            ),
          ),
          body: SafeArea(
            top: false,
            child: LayoutBuilder(
              builder: (ctx, constraints) {
                _boardSize = Size(constraints.maxWidth, constraints.maxHeight);
                return Stack(
                  children: [
                    RepaintBoundary(
                      key: _boardBoundaryKey,
                      child: Container(
                        width: double.infinity,
                        height: double.infinity,
                        color: boardBg,
                        child: Stack(
                          children: [
                            if (_showGrid)
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _BoardGridPainter(
                                    color: gridColor,
                                  ),
                                ),
                              ),

                            // Empty Hint
                            if (!_hasAnyContent && !_isExportingPng)
                              Center(
                                child: IgnorePointer(
                                  child: Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.draw_outlined,
                                          size: 42,
                                          color: (_darkBoard
                                                  ? Colors.white
                                                  : cs.primary)
                                              .withValues(alpha: 0.24),
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          t.whiteboardEmptyHint,
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                            color: (_darkBoard
                                                    ? Colors.white
                                                    : cs.onSurfaceVariant)
                                                .withValues(alpha: 0.48),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),

                            // Full-Screen Drawing + Handwriting Surface
                            Positioned.fill(
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTapDown: (d) {
                                  if (_mode == _WhiteboardMode.eraser) {
                                    _eraseNear(d.localPosition);
                                  } else {
                                    setState(() => _selectedTextId = null);
                                  }
                                },
                                onPanStart: _onPanStart,
                                onPanUpdate: (d) => _onPanUpdate(d),
                                onPanEnd: (_) => _onPanEnd(),
                                onPanCancel: _onPanEnd,
                                child: CustomPaint(
                                  painter: _WhiteboardStrokesPainter(
                                    strokes: _strokes,
                                    activeStroke: _activeStroke,
                                    pendingHandwriting: _pendingHandwriting,
                                    activePendingStroke: _activePendingStroke,
                                    pendingColor: _inkColor,
                                    pendingWidth: _strokeWidth,
                                  ),
                                  size: Size.infinite,
                                ),
                              ),
                            ),

                            // Converted & Typed Text Items (Movable, Editable, Erasable)
                            for (final item in _textItems)
                              Positioned(
                                left: item.position.dx,
                                top: item.position.dy,
                                child: GestureDetector(
                                  onTap: () {
                                    if (_mode == _WhiteboardMode.eraser) {
                                      _deleteTextItem(item.id);
                                    } else {
                                      setState(() {
                                        _selectedTextId = item.id;
                                        _selectedFontSize = item.fontSize;
                                      });
                                    }
                                  },
                                  onDoubleTap: () =>
                                      _openTextInputDialog(existing: item),
                                  onPanStart: (_) {
                                    if (_mode != _WhiteboardMode.eraser) {
                                      _pushUndoSnapshot();
                                    }
                                  },
                                  onPanUpdate: (d) {
                                    if (_mode == _WhiteboardMode.eraser) {
                                      return;
                                    }
                                    final idx = _textItems
                                        .indexWhere((e) => e.id == item.id);
                                    if (idx < 0) return;
                                    final updated =
                                        List<_BoardTextItem>.from(_textItems);
                                    final nextOffset = Offset(
                                      (item.position.dx + d.delta.dx).clamp(
                                        6.0,
                                        math.max(6.0, _boardSize.width - 80),
                                      ),
                                      (item.position.dy + d.delta.dy).clamp(
                                        6.0,
                                        math.max(6.0, _boardSize.height - 48),
                                      ),
                                    );
                                    updated[idx] =
                                        item.copyWith(position: nextOffset);
                                    setState(() {
                                      _textItems = updated;
                                      _selectedTextId = item.id;
                                    });
                                  },
                                  child: Container(
                                    constraints: BoxConstraints(
                                      maxWidth: math.max(
                                        120.0,
                                        _boardSize.width - 32,
                                      ),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: (!_isExportingPng &&
                                            _selectedTextId == item.id)
                                        ? BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border: Border.all(
                                              color: cs.primary
                                                  .withValues(alpha: 0.7),
                                              width: 1.4,
                                            ),
                                            color: cs.primary
                                                .withValues(alpha: 0.06),
                                          )
                                        : null,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            item.text,
                                            textDirection: item.language.isRtl
                                                ? TextDirection.rtl
                                                : TextDirection.ltr,
                                            style: _textStyleFor(
                                              item.language,
                                              item.fontSize,
                                              item.color,
                                            ),
                                          ),
                                        ),
                                        if (!_isExportingPng &&
                                            _selectedTextId == item.id) ...[
                                          const SizedBox(width: 6),
                                          InkWell(
                                            onTap: () => _openTextInputDialog(
                                                existing: item),
                                            child: Padding(
                                              padding: const EdgeInsets.all(3),
                                              child: Icon(
                                                Icons.edit_rounded,
                                                size: 16,
                                                color: cs.primary,
                                              ),
                                            ),
                                          ),
                                          InkWell(
                                            onTap: () =>
                                                _deleteTextItem(item.id),
                                            child: const Padding(
                                              padding: EdgeInsets.all(3),
                                              child: Icon(
                                                Icons.close_rounded,
                                                size: 16,
                                                color: Color(0xFFDC2626),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),

                    // Ephemeral Handwriting Convert Pill (appears only while pending strokes exist)
                    if (supportsRecognition &&
                        (_pendingHandwriting.isNotEmpty || _isRecognizing))
                      Positioned(
                        bottom: 14,
                        left: 14,
                        right: 14,
                        child: Center(
                          child: Material(
                            color: AppBranding.darkEmerald,
                            elevation: 6,
                            borderRadius: BorderRadius.circular(14),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 7,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_isRecognizing) ...[
                                    const SizedBox(
                                      width: 15,
                                      height: 15,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],
                                  FilledButton.tonalIcon(
                                    style: FilledButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      backgroundColor: AppBranding.accentGold,
                                      foregroundColor: const Color(0xFF1A1400),
                                    ),
                                    onPressed: _isRecognizing
                                        ? null
                                        : _convertPendingStrokes,
                                    icon: const Icon(
                                      Icons.auto_fix_high_rounded,
                                      size: 16,
                                    ),
                                    label: Text(
                                      t.whiteboardConvertNow,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: t.clearLabel,
                                    onPressed: () {
                                      _autoConvertTimer?.cancel();
                                      setState(() {
                                        _pendingHandwriting = const [];
                                        _activePendingStroke = null;
                                      });
                                    },
                                    icon: const Icon(
                                      Icons.close_rounded,
                                      color: Colors.white,
                                      size: 18,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      )
                    // Ephemeral Alternative Candidates Strip
                    else if (_lastCandidates.length > 1 &&
                        _lastConvertedItemId != null)
                      Positioned(
                        bottom: 14,
                        left: 14,
                        right: 14,
                        child: Center(
                          child: Material(
                            color: isDarkUi
                                ? const Color(0xE6141A17)
                                : Colors.white.withValues(alpha: 0.95),
                            elevation: 5,
                            borderRadius: BorderRadius.circular(14),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: boardBorder),
                              ),
                              child: SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    for (final cand in _lastCandidates)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 3,
                                        ),
                                        child: ActionChip(
                                          visualDensity: VisualDensity.compact,
                                          label: Text(
                                            cand,
                                            textDirection: _language.isRtl
                                                ? TextDirection.rtl
                                                : TextDirection.ltr,
                                            style: _textStyleFor(
                                              _language,
                                              16,
                                              cs.onSurface,
                                            ),
                                          ),
                                          onPressed: () =>
                                              _applyCandidateReplacement(cand),
                                        ),
                                      ),
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      onPressed: () => setState(
                                        () => _lastCandidates = const [],
                                      ),
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 17,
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
        ),
      ),
    );
  }
}

class _HeaderBarDivider extends StatelessWidget {
  const _HeaderBarDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 20,
      margin: const EdgeInsets.symmetric(horizontal: 7),
      color: Colors.white.withValues(alpha: 0.24),
    );
  }
}

class _HeaderActionChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final Color? selectedBg;
  final Color? selectedFg;
  final VoidCallback onTap;

  const _HeaderActionChip({
    required this.icon,
    required this.label,
    required this.selected,
    this.selectedBg,
    this.selectedFg,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color bg = selected
        ? (selectedBg ?? AppBranding.accentGold)
        : Colors.white.withValues(alpha: 0.14);
    final Color fg =
        selected ? (selectedFg ?? const Color(0xFF1A1400)) : Colors.white;

    return Tooltip(
      message: label,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: fg),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: fg,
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

class _HeaderIconBtn extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  const _HeaderIconBtn({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: enabled ? 0.16 : 0.06),
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(
              icon,
              size: 17,
              color: enabled ? Colors.white : Colors.white38,
            ),
          ),
        ),
      ),
    );
  }
}

class _LanguagePackTile extends StatelessWidget {
  final WhiteboardLanguage lang;
  final bool selected;
  final bool supportsRecognition;
  final DigitalInkModelStatus status;
  final String readyLabel;
  final String onlineReadyLabel;
  final String downloadLabel;
  final VoidCallback onSelect;
  final VoidCallback onDownload;

  const _LanguagePackTile({
    required this.lang,
    required this.selected,
    required this.supportsRecognition,
    required this.status,
    required this.readyLabel,
    required this.onlineReadyLabel,
    required this.downloadLabel,
    required this.onSelect,
    required this.onDownload,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bool isReady = status == DigitalInkModelStatus.ready;
    final bool isDownloading = status == DigitalInkModelStatus.downloading;

    return Material(
      color: selected
          ? cs.primaryContainer.withValues(alpha: 0.5)
          : cs.surfaceContainerHighest.withValues(alpha: 0.4),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onSelect,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? cs.primary
                  : cs.outlineVariant.withValues(alpha: 0.5),
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 18,
                color: selected ? cs.primary : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      lang.nativeLabel,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: cs.onSurface,
                      ),
                    ),
                    if (supportsRecognition)
                      Text(
                        isReady ? readyLabel : onlineReadyLabel,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isReady
                              ? const Color(0xFF059669)
                              : cs.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (supportsRecognition) ...[
                if (isReady)
                  const Icon(
                    Icons.offline_pin_rounded,
                    color: Color(0xFF059669),
                    size: 20,
                  )
                else if (isDownloading)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                    ),
                    onPressed: onDownload,
                    icon: const Icon(Icons.download_rounded, size: 16),
                    label: Text(
                      downloadLabel,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BoardGridPainter extends CustomPainter {
  final Color color;

  const _BoardGridPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0;

    const double step = 28.0;
    for (double y = step; y < size.height; y += step) {
      for (double x = step; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), 1.15, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BoardGridPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _WhiteboardStrokesPainter extends CustomPainter {
  final List<_BoardStroke> strokes;
  final _BoardStroke? activeStroke;
  final List<_PendingStroke> pendingHandwriting;
  final _PendingStroke? activePendingStroke;
  final Color pendingColor;
  final double pendingWidth;

  const _WhiteboardStrokesPainter({
    required this.strokes,
    required this.activeStroke,
    required this.pendingHandwriting,
    required this.activePendingStroke,
    required this.pendingColor,
    required this.pendingWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      _drawSmoothPath(canvas, s.points, s.color, s.width);
    }
    if (activeStroke != null) {
      _drawSmoothPath(
        canvas,
        activeStroke!.points,
        activeStroke!.color,
        activeStroke!.width,
      );
    }
    for (final p in pendingHandwriting) {
      _drawSmoothPath(
        canvas,
        p.offsets,
        pendingColor.withValues(alpha: 0.72),
        math.max(3.2, pendingWidth),
      );
    }
    if (activePendingStroke != null) {
      _drawSmoothPath(
        canvas,
        activePendingStroke!.offsets,
        pendingColor.withValues(alpha: 0.82),
        math.max(3.2, pendingWidth),
      );
    }
  }

  void _drawSmoothPath(
    Canvas canvas,
    List<Offset> points,
    Color color,
    double width,
  ) {
    if (points.isEmpty) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke
      ..isAntiAlias = true;

    final path = Path()..moveTo(points.first.dx, points.first.dy);
    if (points.length == 1) {
      path.lineTo(points.first.dx + 0.5, points.first.dy + 0.5);
    } else {
      for (int i = 1; i < points.length - 1; i++) {
        final midX = (points[i].dx + points[i + 1].dx) / 2;
        final midY = (points[i].dy + points[i + 1].dy) / 2;
        path.quadraticBezierTo(points[i].dx, points[i].dy, midX, midY);
      }
      path.lineTo(points.last.dx, points.last.dy);
    }
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _WhiteboardStrokesPainter oldDelegate) {
    return oldDelegate.strokes != strokes ||
        oldDelegate.activeStroke != activeStroke ||
        oldDelegate.pendingHandwriting != pendingHandwriting ||
        oldDelegate.activePendingStroke != activePendingStroke ||
        oldDelegate.pendingColor != pendingColor ||
        oldDelegate.pendingWidth != pendingWidth;
  }
}
