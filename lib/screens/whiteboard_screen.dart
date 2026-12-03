import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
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

enum _NotebookListKind { none, numbered, bullet }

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

class _NotebookSpan {
  final String text;
  final WhiteboardLanguage language;
  final double fontSize;
  final Color color;

  const _NotebookSpan({
    required this.text,
    required this.language,
    required this.fontSize,
    required this.color,
  });

  _NotebookSpan copyWith({
    String? text,
    WhiteboardLanguage? language,
    double? fontSize,
    Color? color,
  }) {
    return _NotebookSpan(
      text: text ?? this.text,
      language: language ?? this.language,
      fontSize: fontSize ?? this.fontSize,
      color: color ?? this.color,
    );
  }
}

class _NotebookLine {
  final String id;
  final int indentLevel;
  final _NotebookListKind listKind;
  final int listNumber;
  final WhiteboardLanguage primaryLanguage;
  final List<_NotebookSpan> spans;

  const _NotebookLine({
    required this.id,
    this.indentLevel = 0,
    this.listKind = _NotebookListKind.none,
    this.listNumber = 1,
    required this.primaryLanguage,
    this.spans = const [],
  });

  bool get isEmptyText => spans.every((s) => s.text.isEmpty);

  String get plainText => spans.map((s) => s.text).join();

  double get displayFontSize =>
      spans.isNotEmpty ? spans.last.fontSize : 40.0;

  Color displayColor(Color fallback) =>
      spans.isNotEmpty ? spans.last.color : fallback;

  _NotebookLine copyWith({
    int? indentLevel,
    _NotebookListKind? listKind,
    int? listNumber,
    WhiteboardLanguage? primaryLanguage,
    List<_NotebookSpan>? spans,
  }) {
    return _NotebookLine(
      id: id,
      indentLevel: indentLevel ?? this.indentLevel,
      listKind: listKind ?? this.listKind,
      listNumber: listNumber ?? this.listNumber,
      primaryLanguage: primaryLanguage ?? this.primaryLanguage,
      spans: spans ?? this.spans,
    );
  }
}

class _LastConversionTarget {
  final int lineIndex;
  final int spanIndex;
  final int startOffset;
  final int length;

  const _LastConversionTarget({
    required this.lineIndex,
    required this.spanIndex,
    required this.startOffset,
    required this.length,
  });
}

class _BoardSnapshot {
  final List<_BoardStroke> strokes;
  final List<_NotebookLine> lines;
  final int activeLineIndex;

  const _BoardSnapshot({
    required this.strokes,
    required this.lines,
    required this.activeLineIndex,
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

  // Arabic Harakat & Quranic/Arabi-Malayalam vowel marks
  static const List<String> _harakatMarks = [
    '\u064E', // Fatha َ
    '\u0650', // Kasra ِ
    '\u064F', // Damma ُ
    '\u0652', // Sukun ْ
    '\u0651', // Shadda ّ
    '\u064B', // Fathatan ً
    '\u064D', // Kasratan ٍ
    '\u064C', // Dammatan ٌ
    '\u0670', // Superscript Alif ٰ
    '\u0653', // Maddah ٓ
    '\u0654', // Hamza above ٔ
    '\u08E3', // Subscript curved kasra (Arabi-Malayalam vowel)
  ];

  // Distinct Arabi-Malayalam (Ponnani) script characters + punctuation
  static const List<String> _arabiMalayalamLetters = [
    'پ', // pa
    'چ', // cha
    'گ', // ga
    'ڠ', // nga
    'ژ', // zha
    'ڊ', // ta (retroflex)
    'ڔ', // ra (trill)
    'ڹ', // na (retroflex)
    'ࢦ', // la (retroflex)
    'ڿ', // nya
    'ڤ', // va
    '،',
    '؟',
  ];

  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<int> _popoverRevision = ValueNotifier<int>(0);
  late final DigitalInkBridge _inkBridge;

  late _WhiteboardMode _mode;
  WhiteboardLanguage _language = WhiteboardLanguage.arabic;
  double _selectedFontSize = 38.0;
  double _strokeWidth = 3.8;
  Color _inkColor = _lightBoardColors.first;
  bool _darkBoard = false;
  bool _showGrid = true;
  bool _showHarakatPad = false;

  List<_BoardStroke> _strokes = const [];
  _BoardStroke? _activeStroke;

  List<_PendingStroke> _pendingHandwriting = const [];
  _PendingStroke? _activePendingStroke;
  bool _isRecognizing = false;

  List<_NotebookLine> _lines = const [];
  int _activeLineIndex = 0;
  int? _selectedLineIndex;
  List<String> _lastCandidates = const [];
  _LastConversionTarget? _lastConversionTarget;

  final List<_BoardSnapshot> _undoStack = [];
  final Map<WhiteboardLanguage, DigitalInkModelStatus> _modelStatuses = {};
  bool _isDownloadingAll = false;

  Size _viewportSize = const Size(800, 500);
  double _extraBottomSpace = 0.0;
  bool _isSavingPng = false;
  int _lineIdCounter = 0;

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
    _scrollController.dispose();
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
      _lines.isNotEmpty ||
      _pendingHandwriting.isNotEmpty ||
      _activeStroke != null ||
      _activePendingStroke != null;

  _NotebookLine? get _activeLineOrNull =>
      (_activeLineIndex >= 0 && _activeLineIndex < _lines.length)
          ? _lines[_activeLineIndex]
          : null;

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
        lines: _lines
            .map(
              (l) => l.copyWith(spans: List<_NotebookSpan>.from(l.spans)),
            )
            .toList(),
        activeLineIndex: _activeLineIndex,
      ),
    );
    if (_undoStack.length > 60) {
      _undoStack.removeAt(0);
    }
  }

  void _undo() {
    if (_pendingHandwriting.isNotEmpty || _activePendingStroke != null) {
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
      _lines = prev.lines;
      _activeLineIndex = _lines.isEmpty
          ? 0
          : prev.activeLineIndex.clamp(0, _lines.length - 1);
      _selectedLineIndex = null;
      _activeStroke = null;
      _lastCandidates = const [];
      _lastConversionTarget = null;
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
    _pushUndoSnapshot();
    _bumpState(() {
      _strokes = const [];
      _lines = const [];
      _activeLineIndex = 0;
      _selectedLineIndex = null;
      _pendingHandwriting = const [];
      _activeStroke = null;
      _activePendingStroke = null;
      _lastCandidates = const [];
      _lastConversionTarget = null;
      _extraBottomSpace = 0.0;
    });
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0.0);
    }
  }

  void _stepFontSize(double delta) {
    final next = (_selectedFontSize + delta).clamp(18.0, 96.0);
    _setFontSize(next);
  }

  void _setFontSize(double next) {
    final clamped = next.clamp(18.0, 96.0);
    _bumpState(() {
      _selectedFontSize = clamped;
      final selIdx = _selectedLineIndex;
      if (selIdx != null && selIdx >= 0 && selIdx < _lines.length) {
        _pushUndoSnapshot();
        final updatedLines = List<_NotebookLine>.from(_lines);
        final line = updatedLines[selIdx];
        updatedLines[selIdx] = line.copyWith(
          spans: line.spans.map((s) => s.copyWith(fontSize: clamped)).toList(),
        );
        _lines = updatedLines;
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
      final selIdx = _selectedLineIndex;
      if (selIdx != null && selIdx >= 0 && selIdx < _lines.length) {
        _pushUndoSnapshot();
        final updatedLines = List<_NotebookLine>.from(_lines);
        final line = updatedLines[selIdx];
        updatedLines[selIdx] = line.copyWith(
          spans: line.spans.map((s) => s.copyWith(color: color)).toList(),
        );
        _lines = updatedLines;
      }
    });
  }

  void _toggleDarkBoard(bool nextDark) {
    if (_darkBoard == nextDark) return;
    _bumpState(() {
      _darkBoard = nextDark;
      final oldDefault =
          nextDark ? _lightBoardColors.first : _darkBoardColors.first;
      final newDefault =
          nextDark ? _darkBoardColors.first : _lightBoardColors.first;
      if (_inkColor.toARGB32() == oldDefault.toARGB32()) {
        _inkColor = newDefault;
      }
      _lines = _lines.map((line) {
        return line.copyWith(
          spans: line.spans.map((s) {
            if (s.color.toARGB32() == oldDefault.toARGB32()) {
              return s.copyWith(color: newDefault);
            }
            return s;
          }).toList(),
        );
      }).toList();
      _strokes = _strokes.map((st) {
        if (st.color.toARGB32() == oldDefault.toARGB32()) {
          return st.copyWith(color: newDefault);
        }
        return st;
      }).toList();
    });
  }

  void _onLanguageSelected(WhiteboardLanguage lang) {
    _bumpState(() {
      _language = lang;
      _lastCandidates = const [];
      _lastConversionTarget = null;
      if (lang == WhiteboardLanguage.arabiMalayalam) {
        _showHarakatPad = true;
      }
    });
    unawaited(_refreshModelStatus(lang));
  }

  String _nextLineId() => 'nb_line_${++_lineIdCounter}';

  List<_NotebookLine> _renumberContiguousLists(List<_NotebookLine> input) {
    final out = List<_NotebookLine>.from(input);
    int counter = 0;
    int? activeIndent;
    for (int i = 0; i < out.length; i++) {
      final line = out[i];
      if (line.listKind == _NotebookListKind.numbered) {
        if (activeIndent != line.indentLevel) {
          counter = 1;
          activeIndent = line.indentLevel;
        } else {
          counter++;
        }
        if (line.listNumber != counter) {
          out[i] = line.copyWith(listNumber: counter);
        }
      } else {
        counter = 0;
        activeIndent = null;
      }
    }
    return out;
  }

  void _pressEnter() {
    _pushUndoSnapshot();
    final updated = List<_NotebookLine>.from(_lines);
    if (updated.isEmpty) {
      updated.add(
        _NotebookLine(id: _nextLineId(), primaryLanguage: _language),
      );
      updated.add(
        _NotebookLine(id: _nextLineId(), primaryLanguage: _language),
      );
      _bumpState(() {
        _lines = updated;
        _activeLineIndex = 1;
        _selectedLineIndex = null;
        _lastCandidates = const [];
        _lastConversionTarget = null;
      });
      _scrollToActiveBottom();
      return;
    }

    final idx = _activeLineIndex.clamp(0, updated.length - 1);
    final cur = updated[idx];

    // Pressing Enter on an empty list item exits the list cleanly.
    if (cur.listKind != _NotebookListKind.none && cur.isEmptyText) {
      updated[idx] = cur.copyWith(
        listKind: _NotebookListKind.none,
        listNumber: 1,
      );
      _bumpState(() {
        _lines = _renumberContiguousLists(updated);
        _activeLineIndex = idx;
        _selectedLineIndex = null;
        _lastCandidates = const [];
        _lastConversionTarget = null;
      });
      return;
    }

    final _NotebookListKind nextKind = cur.listKind;
    final int nextNum = cur.listKind == _NotebookListKind.numbered
        ? cur.listNumber + 1
        : 1;
    final int nextIndent =
        cur.listKind == _NotebookListKind.none ? 0 : cur.indentLevel;

    final newLine = _NotebookLine(
      id: _nextLineId(),
      indentLevel: nextIndent,
      listKind: nextKind,
      listNumber: nextNum,
      primaryLanguage: _language,
    );
    updated.insert(idx + 1, newLine);

    _bumpState(() {
      _lines = _renumberContiguousLists(updated);
      _activeLineIndex = idx + 1;
      _selectedLineIndex = null;
      _lastCandidates = const [];
      _lastConversionTarget = null;
    });
    _scrollToActiveBottom();
  }

  void _pressTab() {
    _pushUndoSnapshot();
    final updated = List<_NotebookLine>.from(_lines);
    if (updated.isEmpty) {
      updated.add(
        _NotebookLine(
          id: _nextLineId(),
          indentLevel: 1,
          primaryLanguage: _language,
        ),
      );
      _bumpState(() {
        _lines = updated;
        _activeLineIndex = 0;
        _selectedLineIndex = null;
      });
      return;
    }
    final idx = _activeLineIndex.clamp(0, updated.length - 1);
    final cur = updated[idx];
    updated[idx] = cur.copyWith(indentLevel: (cur.indentLevel + 1) % 4);
    _bumpState(() {
      _lines = updated;
    });
  }

  void _toggleListKind(_NotebookListKind targetKind) {
    _pushUndoSnapshot();
    final updated = List<_NotebookLine>.from(_lines);
    if (updated.isEmpty) {
      updated.add(
        _NotebookLine(
          id: _nextLineId(),
          listKind: targetKind,
          listNumber: 1,
          primaryLanguage: _language,
        ),
      );
      _bumpState(() {
        _lines = updated;
        _activeLineIndex = 0;
        _selectedLineIndex = null;
      });
      return;
    }
    final idx = _activeLineIndex.clamp(0, updated.length - 1);
    final cur = updated[idx];
    final nextKind =
        cur.listKind == targetKind ? _NotebookListKind.none : targetKind;
    updated[idx] = cur.copyWith(listKind: nextKind);
    _bumpState(() {
      _lines = _renumberContiguousLists(updated);
    });
  }

  bool _isCombiningArabicMark(String ch) {
    if (ch.isEmpty) return false;
    final code = ch.runes.first;
    return (code >= 0x064B && code <= 0x065F) ||
        code == 0x0670 ||
        (code >= 0x06D6 && code <= 0x06ED) ||
        (code >= 0x08D3 && code <= 0x08FF);
  }

  void _appendTextToNotebook(
    String rawText,
    WhiteboardLanguage lang, {
    bool joinWithSpace = true,
    bool recordAsLastConversion = false,
  }) {
    final normalized = rawText.replaceAll('\r\n', '\n');
    if (normalized.isEmpty) return;

    _pushUndoSnapshot();
    final updated = List<_NotebookLine>.from(_lines);
    if (updated.isEmpty) {
      updated.add(
        _NotebookLine(id: _nextLineId(), primaryLanguage: lang),
      );
      _activeLineIndex = 0;
    }

    int lineIdx = _activeLineIndex.clamp(0, updated.length - 1);
    final segments = normalized.split('\n');
    _LastConversionTarget? convTarget;

    for (int segIdx = 0; segIdx < segments.length; segIdx++) {
      if (segIdx > 0) {
        final prev = updated[lineIdx];
        final _NotebookListKind nextKind = prev.listKind;
        final int nextNum = prev.listKind == _NotebookListKind.numbered
            ? prev.listNumber + 1
            : 1;
        final int nextIndent =
            prev.listKind == _NotebookListKind.none ? 0 : prev.indentLevel;
        updated.insert(
          lineIdx + 1,
          _NotebookLine(
            id: _nextLineId(),
            indentLevel: nextIndent,
            listKind: nextKind,
            listNumber: nextNum,
            primaryLanguage: lang,
          ),
        );
        lineIdx++;
      }

      final segment = segments[segIdx];
      if (segment.isEmpty) continue;

      final line = updated[lineIdx];
      final spans = List<_NotebookSpan>.from(line.spans);
      final existingPlain = line.plainText;

      String toInsert = segment;
      if (joinWithSpace &&
          existingPlain.isNotEmpty &&
          !_isCombiningArabicMark(segment) &&
          segment != ' ' &&
          !existingPlain.endsWith(' ') &&
          !existingPlain.endsWith('\t')) {
        toInsert = ' $segment';
      }

      final bool canMergeLast = spans.isNotEmpty &&
          spans.last.language == lang &&
          (spans.last.fontSize - _selectedFontSize).abs() < 0.2 &&
          spans.last.color.toARGB32() == _inkColor.toARGB32();

      int targetSpanIdx;
      int startOffset;
      if (canMergeLast) {
        final last = spans.last;
        final spaceAdjustedOffset =
            toInsert.startsWith(' ') && toInsert.length > 1 ? 1 : 0;
        startOffset = last.text.length + spaceAdjustedOffset;
        spans[spans.length - 1] = last.copyWith(text: last.text + toInsert);
        targetSpanIdx = spans.length - 1;
      } else {
        final spaceAdjustedOffset =
            toInsert.startsWith(' ') && toInsert.length > 1 ? 1 : 0;
        startOffset = spaceAdjustedOffset;
        spans.add(
          _NotebookSpan(
            text: toInsert,
            language: lang,
            fontSize: _selectedFontSize,
            color: _inkColor,
          ),
        );
        targetSpanIdx = spans.length - 1;
      }

      if (recordAsLastConversion && segIdx == segments.length - 1) {
        convTarget = _LastConversionTarget(
          lineIndex: lineIdx,
          spanIndex: targetSpanIdx,
          startOffset: startOffset,
          length: segment.length,
        );
      }

      final WhiteboardLanguage lineLang =
          line.isEmptyText ? lang : line.primaryLanguage;
      updated[lineIdx] = line.copyWith(
        primaryLanguage: lineLang,
        spans: spans,
      );
    }

    _bumpState(() {
      _lines = _renumberContiguousLists(updated);
      _activeLineIndex = lineIdx;
      _selectedLineIndex = null;
      if (recordAsLastConversion) {
        _lastConversionTarget = convTarget;
      }
    });
    _scrollToActiveBottom();
  }

  void _backspaceActiveLine() {
    if (_lines.isEmpty) return;
    final idx = _activeLineIndex.clamp(0, _lines.length - 1);
    final line = _lines[idx];

    _pushUndoSnapshot();
    final updated = List<_NotebookLine>.from(_lines);

    if (line.isEmptyText) {
      if (line.listKind != _NotebookListKind.none) {
        updated[idx] = line.copyWith(listKind: _NotebookListKind.none);
      } else if (line.indentLevel > 0) {
        updated[idx] = line.copyWith(indentLevel: line.indentLevel - 1);
      } else if (updated.length > 1) {
        updated.removeAt(idx);
      } else {
        updated.clear();
      }
      _bumpState(() {
        _lines = _renumberContiguousLists(updated);
        _activeLineIndex =
            _lines.isEmpty ? 0 : (idx - 1).clamp(0, _lines.length - 1);
        _selectedLineIndex = null;
        _lastCandidates = const [];
        _lastConversionTarget = null;
      });
      return;
    }

    final spans = List<_NotebookSpan>.from(line.spans);
    while (spans.isNotEmpty && spans.last.text.isEmpty) {
      spans.removeLast();
    }
    if (spans.isNotEmpty) {
      final last = spans.last;
      final runes = last.text.runes.toList();
      if (runes.isNotEmpty) {
        runes.removeLast();
        final nextTxt = String.fromCharCodes(runes);
        if (nextTxt.isEmpty) {
          spans.removeLast();
        } else {
          spans[spans.length - 1] = last.copyWith(text: nextTxt);
        }
      }
    }

    updated[idx] = line.copyWith(spans: spans);
    _bumpState(() {
      _lines = updated;
      _lastCandidates = const [];
      _lastConversionTarget = null;
    });
  }

  void _scrollToActiveBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final double textHeight = _measureNotebookLinesHeight(_viewportSize.width);
      final double visibleBottom =
          _scrollController.offset + _viewportSize.height - 64.0;
      if (textHeight > visibleBottom) {
        final double target =
            (textHeight - _viewportSize.height + 140.0).clamp(
          0.0,
          _scrollController.position.maxScrollExtent,
        );
        unawaited(
          _scrollController.animateTo(
            target,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    });
  }

  void _scrollByDelta(double delta, {bool expandIfAtBottom = false}) {
    if (!_scrollController.hasClients) return;
    final current = _scrollController.offset;
    final maxExtent = _scrollController.position.maxScrollExtent;

    if (expandIfAtBottom && current >= maxExtent - 40.0) {
      _bumpState(() {
        _extraBottomSpace += math.max(320.0, _viewportSize.height * 0.55);
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        final nextTarget = (current + delta).clamp(
          0.0,
          _scrollController.position.maxScrollExtent,
        );
        unawaited(
          _scrollController.animateTo(
            nextTarget,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
          ),
        );
      });
      return;
    }

    final nextTarget = (current + delta).clamp(0.0, maxExtent);
    unawaited(
      _scrollController.animateTo(
        nextTarget,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _jumpToTop() {
    if (!_scrollController.hasClients) return;
    unawaited(
      _scrollController.animateTo(
        0.0,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _jumpToBottom() {
    if (!_scrollController.hasClients) return;
    unawaited(
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _maybeExpandCanvasForY(double docY) {
    final double currentHeight = _computeSheetHeight();
    if (docY > currentHeight - 160.0) {
      setState(() {
        _extraBottomSpace += 360.0;
      });
    }
  }

  void _onPanStart(DragStartDetails d) {
    final pos = d.localPosition;
    _maybeExpandCanvasForY(pos.dy);

    if (_mode == _WhiteboardMode.eraser) {
      _eraseNear(pos);
      return;
    }

    if (_mode == _WhiteboardMode.handwriteToText &&
        _inkBridge.isRecognitionSupported) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      setState(() {
        _selectedLineIndex = null;
        _activePendingStroke = _PendingStroke(
          offsets: [pos],
          inkPoints: [InkPoint(pos.dx, pos.dy, nowMs)],
        );
      });
      return;
    }

    setState(() {
      _selectedLineIndex = null;
      _activeStroke = _BoardStroke(
        points: [pos],
        color: _inkColor,
        width: _strokeWidth,
      );
    });
  }

  void _onPanUpdate(DragUpdateDetails d) {
    final pos = d.localPosition;
    _maybeExpandCanvasForY(pos.dy);

    if (_mode == _WhiteboardMode.eraser) {
      _eraseNear(pos);
      return;
    }

    if (_mode == _WhiteboardMode.handwriteToText &&
        _inkBridge.isRecognitionSupported) {
      final active = _activePendingStroke;
      if (active == null) return;
      if (active.offsets.isNotEmpty &&
          (active.offsets.last - pos).distanceSquared < 1.5) {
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
      // Preserve single-tap nuqta dots & short Harakat strokes cleanly.
      final offsets = active.offsets.length == 1
          ? [active.offsets.first, active.offsets.first + const Offset(1.5, 0.5)]
          : active.offsets;
      final points = active.inkPoints.length == 1
          ? [
              active.inkPoints.first,
              InkPoint(
                active.inkPoints.first.x + 1.5,
                active.inkPoints.first.y + 0.5,
                active.inkPoints.first.t + 15,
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
      // Manual-only conversion: never auto-convert on a timer.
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

    final strokesSnapshot = List<_PendingStroke>.from(_pendingHandwriting);
    final lang = _language;
    final t = ref.read(stringsProvider);

    setState(() {
      _isRecognizing = true;
    });

    // Normalize Y offsets relative to stroke bounding box top so writing far down
    // the scrolled notebook still matches recognizer writing-guide bounds cleanly.
    double minX = double.infinity;
    double minY = double.infinity;
    double maxX = 0;
    double maxY = 0;
    for (final stroke in strokesSnapshot) {
      for (final p in stroke.inkPoints) {
        if (p.x < minX) minX = p.x;
        if (p.y < minY) minY = p.y;
        if (p.x > maxX) maxX = p.x;
        if (p.y > maxY) maxY = p.y;
      }
    }
    if (!minX.isFinite) minX = 0;
    if (!minY.isFinite) minY = 0;

    final double offsetX = math.max(0.0, minX - 24.0);
    final double offsetY = math.max(0.0, minY - 24.0);
    final double boxW = math.max(240.0, (maxX - offsetX) + 48.0);
    final double boxH = math.max(180.0, (maxY - offsetY) + 48.0);

    final normalizedStrokes = strokesSnapshot
        .map(
          (s) => InkStrokeData(
            s.inkPoints
                .map((p) => InkPoint(p.x - offsetX, p.y - offsetY, p.t))
                .toList(),
          ),
        )
        .toList();

    final outcome = await _inkBridge.recognize(
      lang: lang,
      strokes: normalizedStrokes,
      writingWidth: boxW,
      writingHeight: boxH,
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
    setState(() {
      _isRecognizing = false;
      _pendingHandwriting = const [];
      _lastCandidates = outcome.candidates;
    });

    _appendTextToNotebook(
      bestMatch,
      lang,
      joinWithSpace: true,
      recordAsLastConversion: true,
    );
  }

  void _applyCandidateReplacement(String replacement) {
    final target = _lastConversionTarget;
    if (target == null) return;
    if (target.lineIndex < 0 || target.lineIndex >= _lines.length) return;
    final line = _lines[target.lineIndex];
    if (target.spanIndex < 0 || target.spanIndex >= line.spans.length) return;
    final span = line.spans[target.spanIndex];
    if (target.startOffset < 0 ||
        target.startOffset + target.length > span.text.length) {
      return;
    }

    _pushUndoSnapshot();
    final replacedText = span.text.replaceRange(
      target.startOffset,
      target.startOffset + target.length,
      replacement,
    );
    final updatedSpans = List<_NotebookSpan>.from(line.spans);
    updatedSpans[target.spanIndex] = span.copyWith(text: replacedText);
    final updatedLines = List<_NotebookLine>.from(_lines);
    updatedLines[target.lineIndex] = line.copyWith(spans: updatedSpans);

    _bumpState(() {
      _lines = updatedLines;
      _lastConversionTarget = _LastConversionTarget(
        lineIndex: target.lineIndex,
        spanIndex: target.spanIndex,
        startOffset: target.startOffset,
        length: replacement.length,
      );
    });
  }

  Future<void> _openTextInputDialog({int? editLineIndex}) async {
    final t = ref.read(stringsProvider);
    final _NotebookLine? existing =
        (editLineIndex != null &&
                editLineIndex >= 0 &&
                editLineIndex < _lines.length)
            ? _lines[editLineIndex]
            : null;
    final lang = existing?.primaryLanguage ?? _language;
    final ctrl = TextEditingController(text: existing?.plainText ?? '');

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.whiteboardAddText),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 5,
          minLines: 1,
          textDirection: lang.isRtl ? TextDirection.rtl : TextDirection.ltr,
          style: _textStyleFor(
            lang,
            20,
            Theme.of(ctx).colorScheme.onSurface,
          ),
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
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: Text(t.done),
          ),
        ],
      ),
    );
    ctrl.dispose();

    if (!mounted || result == null) return;
    final trimmed = result.trimRight();
    if (existing != null && editLineIndex != null) {
      if (trimmed.isEmpty) {
        _deleteLineAt(editLineIndex);
        return;
      }
      _pushUndoSnapshot();
      final parts = trimmed.replaceAll('\r\n', '\n').split('\n');
      final updated = List<_NotebookLine>.from(_lines);
      final double sz = existing.displayFontSize;
      final Color col = existing.displayColor(_inkColor);
      updated[editLineIndex] = existing.copyWith(
        spans: [
          _NotebookSpan(
            text: parts.first,
            language: lang,
            fontSize: sz,
            color: col,
          ),
        ],
      );
      int insertAt = editLineIndex;
      for (int i = 1; i < parts.length; i++) {
        insertAt++;
        updated.insert(
          insertAt,
          _NotebookLine(
            id: _nextLineId(),
            indentLevel: existing.indentLevel,
            listKind: existing.listKind,
            primaryLanguage: lang,
            spans: [
              _NotebookSpan(
                text: parts[i],
                language: lang,
                fontSize: sz,
                color: col,
              ),
            ],
          ),
        );
      }
      _bumpState(() {
        _lines = _renumberContiguousLists(updated);
        _activeLineIndex = insertAt;
        _selectedLineIndex = null;
      });
      return;
    }

    if (trimmed.isEmpty) return;
    _appendTextToNotebook(
      trimmed,
      lang,
      joinWithSpace: true,
      recordAsLastConversion: false,
    );
  }

  void _deleteLineAt(int index) {
    if (index < 0 || index >= _lines.length) return;
    _pushUndoSnapshot();
    final updated = List<_NotebookLine>.from(_lines)..removeAt(index);
    _bumpState(() {
      _lines = _renumberContiguousLists(updated);
      _activeLineIndex =
          _lines.isEmpty ? 0 : index.clamp(0, _lines.length - 1);
      _selectedLineIndex = null;
      _lastCandidates = const [];
      _lastConversionTarget = null;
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
                constraints: const BoxConstraints(maxWidth: 380),
                child: Material(
                  color: cs.surface,
                  elevation: 10,
                  borderRadius: BorderRadius.circular(18),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: SingleChildScrollView(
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
                                  : const Icon(
                                      Icons.download_for_offline_rounded,
                                      size: 18,
                                    ),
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
                          secondary:
                              const Icon(Icons.grid_4x4_rounded, size: 20),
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
          decoration: TextDecoration.none,
        ).copyWith(
          fontFamilyFallback: const ['Noto Sans Arabic', 'Noto Naskh Arabic'],
        );
      case WhiteboardLanguage.arabiMalayalam:
        return GoogleFonts.notoSansArabic(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          height: 1.50,
          color: color,
          decoration: TextDecoration.none,
        ).copyWith(
          fontFamilyFallback: const ['Amiri', 'Noto Naskh Arabic'],
        );
      case WhiteboardLanguage.malayalam:
        return GoogleFonts.notoSansMalayalam(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          height: 1.40,
          color: color,
          decoration: TextDecoration.none,
        );
      case WhiteboardLanguage.english:
        return GoogleFonts.plusJakartaSans(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          height: 1.32,
          color: color,
          decoration: TextDecoration.none,
        );
    }
  }

  String _linePrefixText(_NotebookLine line) {
    switch (line.listKind) {
      case _NotebookListKind.none:
        return '';
      case _NotebookListKind.numbered:
        return '${line.listNumber}. ';
      case _NotebookListKind.bullet:
        return '• ';
    }
  }

  TextSpan _buildLineTextSpan(_NotebookLine line) {
    final prefix = _linePrefixText(line);
    final double baseSize = line.displayFontSize;
    final Color baseColor = line.displayColor(_inkColor);
    final Color markerColor = _darkBoard
        ? AppBranding.accentGold
        : AppBranding.headerEmerald;

    final children = <InlineSpan>[];
    if (prefix.isNotEmpty) {
      children.add(
        TextSpan(
          text: prefix,
          style: _textStyleFor(
            line.primaryLanguage,
            baseSize,
            markerColor,
          ).copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      );
    }

    if (line.spans.isEmpty) {
      children.add(
        TextSpan(
          text: ' ',
          style: _textStyleFor(line.primaryLanguage, baseSize, baseColor),
        ),
      );
    } else {
      for (final s in line.spans) {
        children.add(
          TextSpan(
            text: s.text,
            style: _textStyleFor(s.language, s.fontSize, s.color),
          ),
        );
      }
    }

    return TextSpan(children: children);
  }

  ({double padLeft, double padRight, double maxWidth}) _lineGeometry(
    _NotebookLine line,
    double totalWidth,
  ) {
    const double baseLeft = 20.0;
    const double baseRight = 62.0; // Always clears right-side Up/Down arrows
    final double indentPx = (line.indentLevel * 30.0).clamp(0.0, 120.0);
    final double padLeft =
        line.primaryLanguage.isRtl ? baseLeft : (baseLeft + indentPx);
    final double padRight =
        line.primaryLanguage.isRtl ? (baseRight + indentPx) : baseRight;
    final double maxWidth = math.max(120.0, totalWidth - padLeft - padRight);
    return (padLeft: padLeft, padRight: padRight, maxWidth: maxWidth);
  }

  double _measureNotebookLinesHeight(double totalWidth) {
    if (_lines.isEmpty) return 0.0;
    double y = 18.0;
    for (final line in _lines) {
      final geom = _lineGeometry(line, totalWidth);
      final tp = TextPainter(
        text: _buildLineTextSpan(line),
        textDirection: line.primaryLanguage.isRtl
            ? TextDirection.rtl
            : TextDirection.ltr,
        textAlign:
            line.primaryLanguage.isRtl ? TextAlign.right : TextAlign.left,
        textScaler: TextScaler.noScaling,
      )..layout(minWidth: geom.maxWidth, maxWidth: geom.maxWidth);
      y += tp.height + 10.0;
      tp.dispose();
    }
    return y;
  }

  double _maxStrokeY() {
    double maxY = 0.0;
    for (final s in _strokes) {
      for (final p in s.points) {
        if (p.dy + s.width > maxY) maxY = p.dy + s.width;
      }
    }
    if (_activeStroke != null) {
      for (final p in _activeStroke!.points) {
        if (p.dy + _activeStroke!.width > maxY) {
          maxY = p.dy + _activeStroke!.width;
        }
      }
    }
    for (final s in _pendingHandwriting) {
      for (final p in s.offsets) {
        if (p.dy > maxY) maxY = p.dy;
      }
    }
    return maxY;
  }

  double _computeSheetHeight() {
    final double minViewH = math.max(420.0, _viewportSize.height);
    final double textH = _measureNotebookLinesHeight(_viewportSize.width);
    final double strokeH = _maxStrokeY();
    final double contentH = math.max(textH + 160.0, strokeH + 220.0);
    return math.max(minViewH, contentH) + _extraBottomSpace;
  }

  /// Renders the ENTIRE scrollable notebook cleanly using an isolated offscreen
  /// PictureRecorder canvas (completely immune to GPU RepaintBoundary glyph bugs).
  Future<Uint8List?> _renderBoardPngBytes() async {
    // Ensure Google Fonts used on the notebook are loaded before painting.
    _textStyleFor(WhiteboardLanguage.arabic, 28, Colors.black);
    _textStyleFor(WhiteboardLanguage.arabiMalayalam, 28, Colors.black);
    _textStyleFor(WhiteboardLanguage.malayalam, 28, Colors.black);
    _textStyleFor(WhiteboardLanguage.english, 28, Colors.black);
    await GoogleFonts.pendingFonts();
    if (!mounted) return null;

    final double boardWidth =
        _viewportSize.width > 120 ? _viewportSize.width : 800.0;
    final double textBottomY = _measureNotebookLinesHeight(boardWidth);
    final double strokeBottomY = _maxStrokeY();
    final double contentBottom = math.max(textBottomY, strokeBottomY);
    final double exportHeight = math.max(
      contentBottom > 0 ? contentBottom + 32.0 : _viewportSize.height,
      420.0,
    );

    final Color boardBg =
        _darkBoard ? const Color(0xFF0F1714) : const Color(0xFFFCFDFC);
    final Color gridColor = _darkBoard
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFF047857).withValues(alpha: 0.09);

    double pixelRatio = 2.5;
    final double maxDim = math.max(boardWidth, exportHeight);
    if (maxDim * pixelRatio > 4096.0 && maxDim > 0) {
      pixelRatio = (4096.0 / maxDim).clamp(0.75, 2.5);
    }
    final int pxW = (boardWidth * pixelRatio).round().clamp(1, 4096);
    final int pxH = (exportHeight * pixelRatio).round().clamp(1, 4096);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(pixelRatio, pixelRatio);

    // 1. Solid opaque board background
    canvas.drawRect(
      Rect.fromLTWH(0, 0, boardWidth, exportHeight),
      Paint()..color = boardBg,
    );

    // 2. Optional dot grid across full document height
    if (_showGrid) {
      final gridPaint = Paint()
        ..color = gridColor
        ..strokeWidth = 1.0;
      const double step = 28.0;
      for (double y = step; y < exportHeight; y += step) {
        for (double x = step; x < boardWidth; x += step) {
          canvas.drawCircle(Offset(x, y), 1.15, gridPaint);
        }
      }
    }

    // 3. Paint all sequential notebook lines 1:1 matching screen geometry
    double y = 18.0;
    for (final line in _lines) {
      final geom = _lineGeometry(line, boardWidth);
      final tp = TextPainter(
        text: _buildLineTextSpan(line),
        textDirection: line.primaryLanguage.isRtl
            ? TextDirection.rtl
            : TextDirection.ltr,
        textAlign:
            line.primaryLanguage.isRtl ? TextAlign.right : TextAlign.left,
        textScaler: TextScaler.noScaling,
      )..layout(minWidth: geom.maxWidth, maxWidth: geom.maxWidth);
      tp.paint(canvas, Offset(geom.padLeft, y));
      y += tp.height + 10.0;
      tp.dispose();
    }

    // 4. Paint all freehand strokes at their exact document coordinates
    for (final s in _strokes) {
      _WhiteboardStrokesPainter.drawSmoothPath(
        canvas,
        s.points,
        s.color,
        s.width,
      );
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(pxW, pxH);
    picture.dispose();
    try {
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      return byteData?.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  Future<void> _saveAsPng({required bool share}) async {
    if (_isSavingPng) return;
    final t = ref.read(stringsProvider);
    setState(() => _isSavingPng = true);
    try {
      final bytes = await _renderBoardPngBytes();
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

    final _NotebookLine? curLine = _activeLineOrNull;
    final bool isNumberedActive =
        curLine?.listKind == _NotebookListKind.numbered;
    final bool isBulletActive = curLine?.listKind == _NotebookListKind.bullet;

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
                      fontSize: 16,
                      color: Colors.white,
                    ),
                  ),
                  const _HeaderBarDivider(),

                  // 1. Writing / Drawing / Text / Eraser Modes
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

                  // 2. Sequential Notebook Controls: Enter, Tab, 1., Bullet, Harakat Pad
                  _HeaderActionChip(
                    icon: Icons.keyboard_return_rounded,
                    label: t.whiteboardEnterLabel,
                    selected: false,
                    onTap: _pressEnter,
                  ),
                  const SizedBox(width: 4),
                  _HeaderIconBtn(
                    icon: Icons.keyboard_tab_rounded,
                    tooltip: t.whiteboardTabLabel,
                    enabled: true,
                    onTap: _pressTab,
                  ),
                  const SizedBox(width: 4),
                  _HeaderIconBtn(
                    icon: Icons.format_list_numbered_rounded,
                    tooltip: t.whiteboardNumberListLabel,
                    enabled: true,
                    selected: isNumberedActive,
                    onTap: () => _toggleListKind(_NotebookListKind.numbered),
                  ),
                  const SizedBox(width: 4),
                  _HeaderIconBtn(
                    icon: Icons.format_list_bulleted_rounded,
                    tooltip: t.whiteboardBulletListLabel,
                    enabled: true,
                    selected: isBulletActive,
                    onTap: () => _toggleListKind(_NotebookListKind.bullet),
                  ),
                  const SizedBox(width: 4),
                  _HeaderActionChip(
                    icon: Icons.spellcheck_rounded,
                    label: 'َٰ',
                    tooltip: t.whiteboardHarakatPadLabel,
                    selected: _showHarakatPad,
                    onTap: () => _bumpState(
                      () => _showHarakatPad = !_showHarakatPad,
                    ),
                  ),

                  const _HeaderBarDivider(),

                  // 3. Language + Offline Packs Popover Trigger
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

                  // 4. Font Size Stepper + Presets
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

                  // 5. Color, Thickness, Grid & Dark Board Popover Button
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

                  // 6. Undo & Clear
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

                  // 7. Save / Share PNG Popover Menu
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

                  // 8. TV Mode Controls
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
                _viewportSize =
                    Size(constraints.maxWidth, constraints.maxHeight);
                final double sheetHeight = _computeSheetHeight();
                final double scrollStep =
                    math.max(220.0, _viewportSize.height * 0.65);

                return Stack(
                  children: [
                    // 1. Infinitely Scrollable Downward Notebook Sheet
                    Scrollbar(
                      controller: _scrollController,
                      child: SingleChildScrollView(
                        controller: _scrollController,
                        physics: const ClampingScrollPhysics(),
                        child: Container(
                          width: _viewportSize.width,
                          height: sheetHeight,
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
                              if (!_hasAnyContent)
                                SizedBox(
                                  width: _viewportSize.width,
                                  height: _viewportSize.height,
                                  child: IgnorePointer(
                                    child: Center(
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
                                ),

                              // Full-Screen Drawing & Manual Handwriting Surface
                              Positioned.fill(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTapDown: (d) {
                                    if (_mode == _WhiteboardMode.eraser) {
                                      _eraseNear(d.localPosition);
                                    } else {
                                      setState(() => _selectedLineIndex = null);
                                    }
                                  },
                                  onPanStart: _onPanStart,
                                  onPanUpdate: _onPanUpdate,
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
                                    size: Size(_viewportSize.width, sheetHeight),
                                  ),
                                ),
                              ),

                              // Sequential Notebook Document Lines (1:1 matching PNG export)
                              Positioned(
                                top: 18.0,
                                left: 0,
                                right: 0,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (int i = 0; i < _lines.length; i++)
                                      _buildNotebookLineWidget(
                                        i,
                                        _lines[i],
                                        cs,
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // 2. Right-Side Vertical Scroll Arrows (Up / Down, NEVER at bottom)
                    Positioned(
                      right: 10,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _SideScrollArrowButton(
                              icon: Icons.keyboard_arrow_up_rounded,
                              tooltip: t.whiteboardScrollUpLabel,
                              darkBoard: _darkBoard,
                              onTap: () => _scrollByDelta(-scrollStep),
                              onLongPress: _jumpToTop,
                            ),
                            const SizedBox(height: 10),
                            _SideScrollArrowButton(
                              icon: Icons.keyboard_arrow_down_rounded,
                              tooltip: t.whiteboardScrollDownLabel,
                              darkBoard: _darkBoard,
                              onTap: () => _scrollByDelta(
                                scrollStep,
                                expandIfAtBottom: true,
                              ),
                              onLongPress: _jumpToBottom,
                            ),
                          ],
                        ),
                      ),
                    ),

                    // 3. Toggleable Compact Harakat & Arabi-Malayalam Key Pad
                    if (_showHarakatPad)
                      Positioned(
                        top: 8,
                        left: 10,
                        right: 64,
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 680),
                            child: Material(
                              color: isDarkUi
                                  ? const Color(0xF2141A17)
                                  : Colors.white.withValues(alpha: 0.96),
                              elevation: 6,
                              borderRadius: BorderRadius.circular(14),
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(
                                    10, 6, 8, 8),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: boardBorder),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          Icons.spellcheck_rounded,
                                          size: 15,
                                          color: cs.primary,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            t.whiteboardHarakatPadLabel,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w800,
                                              color: cs.onSurface,
                                            ),
                                          ),
                                        ),
                                        InkWell(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          onTap: _backspaceActiveLine,
                                          child: Tooltip(
                                            message: t.whiteboardBackspaceLabel,
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 4,
                                              ),
                                              child: Icon(
                                                Icons.backspace_outlined,
                                                size: 16,
                                                color: cs.error,
                                              ),
                                            ),
                                          ),
                                        ),
                                        InkWell(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                          onTap: () => setState(
                                            () => _showHarakatPad = false,
                                          ),
                                          child: const Padding(
                                            padding: EdgeInsets.all(4),
                                            child: Icon(
                                              Icons.close_rounded,
                                              size: 17,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 5),
                                    // Harakat Row
                                    SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: Row(
                                        children: [
                                          for (final mark in _harakatMarks)
                                            _KeypadGlyphButton(
                                              glyph: 'ـ$mark',
                                              fontStyle: _textStyleFor(
                                                WhiteboardLanguage.arabic,
                                                20,
                                                cs.onSurface,
                                              ),
                                              onTap: () =>
                                                  _appendTextToNotebook(
                                                mark,
                                                _language.isRtl
                                                    ? _language
                                                    : WhiteboardLanguage.arabic,
                                                joinWithSpace: false,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    // Arabi-Malayalam Letters Row
                                    SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: Row(
                                        children: [
                                          for (final ch
                                              in _arabiMalayalamLetters)
                                            _KeypadGlyphButton(
                                              glyph: ch,
                                              fontStyle: _textStyleFor(
                                                WhiteboardLanguage
                                                    .arabiMalayalam,
                                                19,
                                                cs.primary,
                                              ),
                                              onTap: () =>
                                                  _appendTextToNotebook(
                                                ch,
                                                WhiteboardLanguage
                                                    .arabiMalayalam,
                                                joinWithSpace: false,
                                              ),
                                            ),
                                          _KeypadGlyphButton(
                                            glyph: '␣',
                                            fontStyle: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w800,
                                              color: cs.onSurfaceVariant,
                                            ),
                                            onTap: () => _appendTextToNotebook(
                                              ' ',
                                              _language,
                                              joinWithSpace: false,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),

                    // 4. Manual-Only Handwriting Convert Pill (NEVER auto-converts)
                    if (supportsRecognition &&
                        (_pendingHandwriting.isNotEmpty || _isRecognizing))
                      Positioned(
                        bottom: 14,
                        left: 14,
                        right: 64,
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
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: t.undoLabel,
                                    onPressed: _undo,
                                    icon: const Icon(
                                      Icons.undo_rounded,
                                      color: Colors.white,
                                      size: 18,
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    tooltip: t.clearLabel,
                                    onPressed: () {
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
                    // 5. Ephemeral Alternative Candidates Strip
                    else if (_lastCandidates.length > 1 &&
                        _lastConversionTarget != null)
                      Positioned(
                        bottom: 14,
                        left: 14,
                        right: 64,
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
                                      onPressed: () => setState(() {
                                        _lastCandidates = const [];
                                        _lastConversionTarget = null;
                                      }),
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

  Widget _buildNotebookLineWidget(
    int index,
    _NotebookLine line,
    ColorScheme cs,
  ) {
    final geom = _lineGeometry(line, _viewportSize.width);
    final bool isSelected = _selectedLineIndex == index;
    final bool isActiveTarget = _activeLineIndex == index;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        geom.padLeft,
        0,
        geom.padRight,
        10.0,
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () {
          if (_mode == _WhiteboardMode.eraser) {
            _deleteLineAt(index);
          } else {
            setState(() {
              _activeLineIndex = index;
              _selectedLineIndex =
                  (_selectedLineIndex == index) ? null : index;
              if (_selectedLineIndex != null) {
                _selectedFontSize = line.displayFontSize;
              }
            });
          }
        },
        onDoubleTap: () => _openTextInputDialog(editLineIndex: index),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: geom.maxWidth,
              decoration: isSelected
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: cs.primary.withValues(alpha: 0.65),
                        width: 1.2,
                      ),
                      color: cs.primary.withValues(alpha: 0.05),
                    )
                  : (isActiveTarget && line.isEmptyText
                      ? BoxDecoration(
                          border: Border(
                            bottom: BorderSide(
                              color: cs.primary.withValues(alpha: 0.35),
                              width: 1.2,
                            ),
                          ),
                        )
                      : null),
              child: Text.rich(
                _buildLineTextSpan(line),
                textDirection: line.primaryLanguage.isRtl
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                textAlign: line.primaryLanguage.isRtl
                    ? TextAlign.right
                    : TextAlign.left,
                textScaler: TextScaler.noScaling,
              ),
            ),
            if (isSelected)
              Positioned(
                top: -12,
                left: line.primaryLanguage.isRtl ? 0 : null,
                right: line.primaryLanguage.isRtl ? null : 0,
                child: Material(
                  color: cs.surface,
                  elevation: 3,
                  borderRadius: BorderRadius.circular(8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _openTextInputDialog(editLineIndex: index),
                        child: Padding(
                          padding: const EdgeInsets.all(5),
                          child: Icon(
                            Icons.edit_rounded,
                            size: 15,
                            color: cs.primary,
                          ),
                        ),
                      ),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => _deleteLineAt(index),
                        child: const Padding(
                          padding: EdgeInsets.all(5),
                          child: Icon(
                            Icons.close_rounded,
                            size: 15,
                            color: Color(0xFFDC2626),
                          ),
                        ),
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
}

class _SideScrollArrowButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool darkBoard;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _SideScrollArrowButton({
    required this.icon,
    required this.tooltip,
    required this.darkBoard,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final Color bg = darkBoard
        ? const Color(0xCC1E2924)
        : Colors.white.withValues(alpha: 0.92);
    final Color fg =
        darkBoard ? AppBranding.accentGold : AppBranding.headerEmerald;
    final Color border = darkBoard
        ? Colors.white.withValues(alpha: 0.18)
        : AppBranding.headerEmerald.withValues(alpha: 0.28);

    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        elevation: 4,
        shape: CircleBorder(
          side: BorderSide(color: border, width: 1.2),
        ),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          onLongPress: onLongPress,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, size: 26, color: fg),
          ),
        ),
      ),
    );
  }
}

class _KeypadGlyphButton extends StatelessWidget {
  final String glyph;
  final TextStyle fontStyle;
  final VoidCallback onTap;

  const _KeypadGlyphButton({
    required this.glyph,
    required this.fontStyle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2.5),
      child: Material(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            child: Text(
              glyph,
              style: fontStyle,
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
  final String? tooltip;
  final bool selected;
  final Color? selectedBg;
  final Color? selectedFg;
  final VoidCallback onTap;

  const _HeaderActionChip({
    required this.icon,
    required this.label,
    this.tooltip,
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
      message: tooltip ?? label,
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
  final bool selected;
  final VoidCallback onTap;

  const _HeaderIconBtn({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    this.selected = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final Color bg = selected
        ? AppBranding.accentGold
        : Colors.white.withValues(alpha: enabled ? 0.16 : 0.06);
    final Color fg = selected
        ? const Color(0xFF1A1400)
        : (enabled ? Colors.white : Colors.white38);

    return Tooltip(
      message: tooltip,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, size: 17, color: fg),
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
      drawSmoothPath(canvas, s.points, s.color, s.width);
    }
    if (activeStroke != null) {
      drawSmoothPath(
        canvas,
        activeStroke!.points,
        activeStroke!.color,
        activeStroke!.width,
      );
    }
    for (final p in pendingHandwriting) {
      drawSmoothPath(
        canvas,
        p.offsets,
        pendingColor.withValues(alpha: 0.72),
        math.max(3.2, pendingWidth),
      );
    }
    if (activePendingStroke != null) {
      drawSmoothPath(
        canvas,
        activePendingStroke!.offsets,
        pendingColor.withValues(alpha: 0.82),
        math.max(3.2, pendingWidth),
      );
    }
  }

  static void drawSmoothPath(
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
