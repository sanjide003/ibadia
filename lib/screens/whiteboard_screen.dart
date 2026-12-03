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
import '../services/digital_ink_service.dart';
import '../services/export_service.dart';
import '../widgets/tv_mode_widgets.dart';
import '../widgets/web_pwa_widgets.dart';

enum _WhiteboardMode { handwriteToText, freehandDraw, eraser }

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

  static const List<double> _fontSizePresets = [24, 34, 44, 58, 74];

  final GlobalKey _boardBoundaryKey = GlobalKey();
  late final DigitalInkBridge _inkBridge;

  late _WhiteboardMode _mode;
  WhiteboardLanguage _language = WhiteboardLanguage.arabic;
  double _selectedFontSize = 40.0;
  double _strokeWidth = 3.6;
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
      setState(() => _language = initialBoardLang);
      _refreshModelStatus(initialBoardLang);
    });
  }

  @override
  void dispose() {
    _autoConvertTimer?.cancel();
    unawaited(_inkBridge.dispose());
    super.dispose();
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
      setState(() {
        _modelStatuses[lang] = DigitalInkModelStatus.unsupportedOnWeb;
      });
      return;
    }
    final status = await _inkBridge.checkModelStatus(lang);
    if (!mounted) return;
    setState(() {
      _modelStatuses[lang] = status;
    });
  }

  Future<void> _downloadLanguagePack(WhiteboardLanguage lang) async {
    if (!_inkBridge.isRecognitionSupported) return;
    setState(() {
      _modelStatuses[lang] = DigitalInkModelStatus.downloading;
    });
    final status = await _inkBridge.downloadModel(lang);
    if (!mounted) return;
    setState(() {
      _modelStatuses[lang] = status;
    });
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
      setState(() {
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
    setState(() {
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
    setState(() {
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
    setState(() {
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

  void _toggleDarkBoard() {
    setState(() {
      _darkBoard = !_darkBoard;
      if (_darkBoard && _inkColor.toARGB32() == _lightBoardColors.first.toARGB32()) {
        _inkColor = _darkBoardColors.first;
      } else if (!_darkBoard &&
          _inkColor.toARGB32() == _darkBoardColors.first.toARGB32()) {
        _inkColor = _lightBoardColors.first;
      }
    });
  }

  void _cycleStrokeWidth() {
    setState(() {
      if (_strokeWidth < 3.0) {
        _strokeWidth = 3.8;
      } else if (_strokeWidth < 5.2) {
        _strokeWidth = 6.8;
      } else {
        _strokeWidth = 2.2;
      }
    });
  }

  void _onLanguageSelected(WhiteboardLanguage lang) {
    if (_pendingHandwriting.isNotEmpty) {
      unawaited(_convertPendingStrokes());
    }
    setState(() {
      _language = lang;
      _lastCandidates = const [];
    });
    _refreshModelStatus(lang);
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
      if (_modelStatuses[lang] == DigitalInkModelStatus.notDownloaded) {
        _modelStatuses[lang] = DigitalInkModelStatus.downloading;
      }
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
    await _refreshModelStatus(lang);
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
    final double targetY =
        minY.clamp(16.0, math.max(16.0, _boardSize.height - _selectedFontSize * 1.6));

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
    final cs = Theme.of(context).colorScheme;
    final bool isDarkUi = Theme.of(context).brightness == Brightness.dark;
    final bool supportsMlKit = _inkBridge.isRecognitionSupported;
    final DigitalInkModelStatus activeModelStatus = _modelStatuses[_language] ??
        (supportsMlKit
            ? DigitalInkModelStatus.unknown
            : DigitalInkModelStatus.unsupportedOnWeb);

    final Color boardBg =
        _darkBoard ? const Color(0xFF0F1714) : const Color(0xFFFCFDFC);
    final Color boardBorder =
        _darkBoard ? const Color(0xFF23332C) : const Color(0xFFD7E2DC);
    final Color gridColor = _darkBoard
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFF047857).withValues(alpha: 0.09);

    return NoTextScaling(
      child: Column(
        children: [
          // Top Studio Controls: Mode, Language, Font Size & PNG Export
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: BoxDecoration(
              color: isDarkUi ? const Color(0xFF141A17) : Colors.white,
              border: Border(
                bottom: BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  // Mode Switcher
                  if (supportsMlKit) ...[
                    _StudioChoiceChip(
                      icon: Icons.draw_rounded,
                      label: t.whiteboardModeHandwrite,
                      selected: _mode == _WhiteboardMode.handwriteToText,
                      accent: cs.primary,
                      onTap: () => setState(
                        () => _mode = _WhiteboardMode.handwriteToText,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  _StudioChoiceChip(
                    icon: Icons.gesture_rounded,
                    label: t.whiteboardModeDraw,
                    selected: _mode == _WhiteboardMode.freehandDraw,
                    accent: cs.primary,
                    onTap: () => setState(
                      () => _mode = _WhiteboardMode.freehandDraw,
                    ),
                  ),
                  const SizedBox(width: 6),
                  _StudioChoiceChip(
                    icon: Icons.keyboard_rounded,
                    label: t.whiteboardAddText,
                    selected: false,
                    accent: cs.primary,
                    onTap: () => _openTextInputDialog(),
                  ),
                  const SizedBox(width: 6),
                  _StudioChoiceChip(
                    icon: Icons.cleaning_services_rounded,
                    label: t.eraserLabel,
                    selected: _mode == _WhiteboardMode.eraser,
                    accent: const Color(0xFFDC2626),
                    onTap: () => setState(
                      () => _mode = _WhiteboardMode.eraser,
                    ),
                  ),

                  const _StripDivider(),

                  // 3 Language Selector (Arabic / Malayalam / English)
                  for (final lang in WhiteboardLanguage.values) ...[
                    _StudioChoiceChip(
                      label: lang.nativeLabel,
                      selected: _language == lang,
                      accent: AppBranding.headerEmerald,
                      onTap: () => _onLanguageSelected(lang),
                    ),
                    const SizedBox(width: 5),
                  ],

                  const _StripDivider(),

                  // Selectable Font Size Stepper + Presets
                  IconButton.filledTonal(
                    visualDensity: VisualDensity.compact,
                    tooltip: '${t.fontSize} -',
                    onPressed:
                        _selectedFontSize > 18 ? () => _stepFontSize(-4) : null,
                    icon: const Icon(Icons.remove_rounded, size: 17),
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
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        )
                        .toList(),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: cs.primaryContainer.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.format_size_rounded,
                            size: 15,
                            color: cs.onPrimaryContainer,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '${_selectedFontSize.round()}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: cs.onPrimaryContainer,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton.filledTonal(
                    visualDensity: VisualDensity.compact,
                    tooltip: '${t.fontSize} +',
                    onPressed:
                        _selectedFontSize < 96 ? () => _stepFontSize(4) : null,
                    icon: const Icon(Icons.add_rounded, size: 17),
                  ),

                  const _StripDivider(),

                  // Save PNG & Share PNG
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                    onPressed: _isSavingPng
                        ? null
                        : () => _saveAsPng(share: false),
                    icon: _isSavingPng
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.download_rounded, size: 16),
                    label: Text(
                      t.whiteboardSavePng,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                    ),
                    onPressed:
                        _isSavingPng ? null : () => _saveAsPng(share: true),
                    icon: const Icon(Icons.share_rounded, size: 16),
                    label: Text(
                      t.whiteboardSharePng,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Contextual Status Strip (Offline ML Kit pack status on Android / Helpful Web note)
          if (!supportsMlKit ||
              activeModelStatus == DigitalInkModelStatus.notDownloaded ||
              activeModelStatus == DigitalInkModelStatus.downloading ||
              activeModelStatus == DigitalInkModelStatus.error)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              color: cs.primaryContainer.withValues(alpha: 0.35),
              child: Row(
                children: [
                  Icon(
                    supportsMlKit
                        ? (activeModelStatus ==
                                DigitalInkModelStatus.downloading
                            ? Icons.downloading_rounded
                            : Icons.cloud_download_outlined)
                        : Icons.info_outline_rounded,
                    size: 16,
                    color: cs.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      !supportsMlKit
                          ? t.whiteboardWebFallbackNote
                          : (activeModelStatus ==
                                  DigitalInkModelStatus.downloading
                              ? t.whiteboardDownloadingModel
                              : '${_language.nativeLabel}: ${t.whiteboardModelNeedDownload}'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  if (supportsMlKit &&
                      activeModelStatus != DigitalInkModelStatus.downloading)
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => _downloadLanguagePack(_language),
                      child: Text(t.whiteboardDownloadPackBtn),
                    ),
                ],
              ),
            ),

          // Main Whiteboard Canvas
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
              child: LayoutBuilder(
                builder: (ctx, constraints) {
                  _boardSize = Size(constraints.maxWidth, constraints.maxHeight);
                  return Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: RepaintBoundary(
                          key: _boardBoundaryKey,
                          child: Container(
                            width: double.infinity,
                            height: double.infinity,
                            decoration: BoxDecoration(
                              color: boardBg,
                              borderRadius: BorderRadius.circular(18),
                              border: _isExportingPng
                                  ? null
                                  : Border.all(color: boardBorder, width: 1.2),
                            ),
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
                                              size: 40,
                                              color: (_darkBoard
                                                      ? Colors.white
                                                      : cs.primary)
                                                  .withValues(alpha: 0.25),
                                            ),
                                            const SizedBox(height: 8),
                                            Text(
                                              t.whiteboardEmptyHint,
                                              textAlign: TextAlign.center,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                                color: (_darkBoard
                                                        ? Colors.white
                                                        : cs.onSurfaceVariant)
                                                    .withValues(alpha: 0.5),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),

                                // Drawing + Handwriting Capture Surface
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
                                        activePendingStroke:
                                            _activePendingStroke,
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
                                        final idx = _textItems.indexWhere(
                                            (e) => e.id == item.id);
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
                                        updated[idx] = item.copyWith(
                                          position: nextOffset,
                                        );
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
                                                textDirection:
                                                    item.language.isRtl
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
                                                onTap: () =>
                                                    _openTextInputDialog(
                                                        existing: item),
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.all(3),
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
                      ),

                      // Live Handwriting Convert Pill (for multi-stroke words on Android)
                      if (supportsMlKit &&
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
                                        foregroundColor:
                                            const Color(0xFF1A1400),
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
                      // ML Kit Alternative Candidates Strip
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
                                              horizontal: 3),
                                          child: ActionChip(
                                            visualDensity:
                                                VisualDensity.compact,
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
                                                _applyCandidateReplacement(
                                                    cand),
                                          ),
                                        ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => setState(
                                            () => _lastCandidates = const []),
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

          // Bottom Compact Pen Colors, Width, Grid, Board Theme, Undo & Clear Dock
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            decoration: BoxDecoration(
              color: isDarkUi ? const Color(0xFF141A17) : Colors.white,
              border: Border(
                top: BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  // Pen Colors
                  for (final color in _activePalette)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () {
                          setState(() {
                            _inkColor = color;
                            if (_mode == _WhiteboardMode.eraser) {
                              _mode = _inkBridge.isRecognitionSupported
                                  ? _WhiteboardMode.handwriteToText
                                  : _WhiteboardMode.freehandDraw;
                            }
                            if (_selectedTextId != null) {
                              final idx = _textItems
                                  .indexWhere((e) => e.id == _selectedTextId);
                              if (idx >= 0) {
                                _pushUndoSnapshot();
                                final updated =
                                    List<_BoardTextItem>.from(_textItems);
                                updated[idx] =
                                    updated[idx].copyWith(color: color);
                                _textItems = updated;
                              }
                            }
                          });
                        },
                        child: Container(
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _inkColor.toARGB32() == color.toARGB32()
                                  ? AppBranding.accentGold
                                  : cs.outlineVariant,
                              width: _inkColor.toARGB32() == color.toARGB32()
                                  ? 2.4
                                  : 1.0,
                            ),
                          ),
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ),
                    ),

                  const _StripDivider(),

                  // Stroke Thickness Toggle
                  Tooltip(
                    message: 'Pen Thickness',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: _cycleStrokeWidth,
                      child: Container(
                        width: 38,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest
                              .withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Container(
                          width: _strokeWidth < 3.0
                              ? 6.0
                              : (_strokeWidth < 5.2 ? 10.0 : 14.0),
                          height: _strokeWidth < 3.0
                              ? 6.0
                              : (_strokeWidth < 5.2 ? 10.0 : 14.0),
                          decoration: BoxDecoration(
                            color: _inkColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(width: 8),

                  // Grid Toggle
                  _StudioChoiceChip(
                    icon: Icons.grid_4x4_rounded,
                    label: t.whiteboardGridLabel,
                    selected: _showGrid,
                    accent: cs.primary,
                    onTap: () => setState(() => _showGrid = !_showGrid),
                  ),

                  const SizedBox(width: 6),

                  // Dark Board Toggle
                  _StudioChoiceChip(
                    icon: _darkBoard
                        ? Icons.dark_mode_rounded
                        : Icons.light_mode_rounded,
                    label: t.whiteboardDarkBoardLabel,
                    selected: _darkBoard,
                    accent: AppBranding.accentGold,
                    onTap: _toggleDarkBoard,
                  ),

                  const _StripDivider(),

                  // Undo
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed:
                        (_undoStack.isNotEmpty || _pendingHandwriting.isNotEmpty)
                            ? _undo
                            : null,
                    icon: const Icon(Icons.undo_rounded, size: 17),
                    label: Text(
                      t.undoLabel,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),

                  const SizedBox(width: 6),

                  // Clear All
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: const Color(0xFFDC2626),
                    ),
                    onPressed:
                        _hasAnyContent ? () => _confirmClearBoard(t) : null,
                    icon: const Icon(Icons.delete_sweep_rounded, size: 17),
                    label: Text(
                      t.clearLabel,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StripDivider extends StatelessWidget {
  const _StripDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 24,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.6),
    );
  }
}

class _StudioChoiceChip extends StatelessWidget {
  final IconData? icon;
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _StudioChoiceChip({
    this.icon,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: selected
          ? accent.withValues(alpha: 0.16)
          : cs.surfaceContainerHighest.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? accent.withValues(alpha: 0.85)
                  : cs.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 15,
                  color: selected ? accent : cs.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: selected ? accent : cs.onSurface,
                ),
              ),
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
