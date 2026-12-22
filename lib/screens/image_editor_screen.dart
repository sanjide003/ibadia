import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../providers/quran_providers.dart';
import '../services/media_library_models.dart';
import '../services/media_library_service.dart';
import '../widgets/image_filter_utils.dart';
import '../widgets/media_library_dialogs.dart';
import '../widgets/whiteboard_image_editor.dart';

enum _MarkupTool { pen, highlighter, rect, circle, line, text }

class _MarkupStroke {
  final _MarkupTool tool;
  final Color color;
  final double widthNorm;
  final List<Offset> points; // normalized 0..1 relative to cropped image
  final String? text;

  const _MarkupStroke({
    this.tool = _MarkupTool.pen,
    required this.color,
    required this.widthNorm,
    required this.points,
    this.text,
  });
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
  });
}

/// Full-screen Snapseed-style Image Viewer & Editor for AnyFile:
/// Undo/Redo history, Hold-to-Compare Original, Crop Aspect Presets,
/// Rotate (-90°/+90°/Fine Angle), Flip H/V, Stretch X/Y, Default & Manual Filters,
/// Pen / Highlighter / Rect / Circle / Line / Text Stamp markup,
/// and mandatory Original vs Duplicate save into `Download/Ibadia`.
class ImageEditorScreen extends ConsumerStatefulWidget {
  final MediaLibraryItem item;
  final MediaItemMeta initialMeta;

  const ImageEditorScreen({
    super.key,
    required this.item,
    this.initialMeta = const MediaItemMeta(),
  });

  @override
  ConsumerState<ImageEditorScreen> createState() => _ImageEditorScreenState();
}

class _ImageEditorScreenState extends ConsumerState<ImageEditorScreen> {
  late MediaItemMeta _meta;
  ui.Image? _image;
  bool _loading = true;
  bool _saving = false;
  bool _error = false;
  bool _drawMode = false;
  bool _aspectBarOpen = false;
  bool _compareOriginal = false;

  double _cropL = 0.0;
  double _cropT = 0.0;
  double _cropR = 1.0;
  double _cropB = 1.0;
  double _rotationDeg = 0.0;
  bool _flipX = false;
  bool _flipY = false;
  double _stretchX = 1.0;
  double _stretchY = 1.0;
  WhiteboardImageFilter _filter = WhiteboardImageFilter.original;

  final List<_MarkupStroke> _strokes = [];
  _MarkupStroke? _activeStroke;
  _MarkupTool _tool = _MarkupTool.pen;
  Color _penColor = const Color(0xFFEF4444);
  double _widthNorm = 0.008;

  final List<_ImageEditSnapshot> _undoStack = [];
  final List<_ImageEditSnapshot> _redoStack = [];

  static const List<Color> _penColors = [
    Color(0xFFEF4444),
    Color(0xFFFACC15),
    Color(0xFF10B981),
    Color(0xFF3B82F6),
    Color(0xFF111827),
    Color(0xFFFFFFFF),
  ];

  static const List<(String, double?)> _aspectPresets = [
    ('Free', null),
    ('1:1', 1.0),
    ('4:3', 4.0 / 3.0),
    ('16:9', 16.0 / 9.0),
    ('3:4', 3.0 / 4.0),
    ('A4', 1.0 / 1.414),
  ];

  @override
  void initState() {
    super.initState();
    _meta = widget.initialMeta;
    _loadImage();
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
      );

  void _pushHistory() {
    _undoStack.add(_captureSnapshot());
    if (_undoStack.length > 30) {
      _undoStack.removeAt(0);
    }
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
      _activeStroke = null;
    });
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_captureSnapshot());
    final prev = _undoStack.removeLast();
    _restoreSnapshot(prev);
  }

  void _redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_captureSnapshot());
    final next = _redoStack.removeLast();
    _restoreSnapshot(next);
  }

  Future<void> _loadImage() async {
    try {
      final bytes = await readMediaItemBytes(widget.item);
      if (bytes == null || bytes.isEmpty) {
        if (mounted) {
          setState(() {
            _loading = false;
            _error = true;
          });
        }
        return;
      }
      final decoded = await decodeUiImageBytes(bytes);
      if (!mounted) return;
      if (decoded == null) {
        setState(() {
          _loading = false;
          _error = true;
        });
        return;
      }
      setState(() {
        _image = decoded;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = true;
        });
      }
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
      _strokes.isNotEmpty;

  String get _displayTitle =>
      _meta.customTitle?.trim().isNotEmpty == true
          ? _meta.customTitle!.trim()
          : widget.item.name;

  void _applyAspectPreset(double? targetRatio) {
    final img = _image;
    if (img == null) return;
    _pushHistory();
    if (targetRatio == null) {
      setState(() {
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
      final fracH = (imgRatio / targetRatio).clamp(0.1, 1.0);
      final pad = (1.0 - fracH) / 2.0;
      t = pad;
      b = 1.0 - pad;
    } else {
      final fracW = (targetRatio / imgRatio).clamp(0.1, 1.0);
      final pad = (1.0 - fracW) / 2.0;
      l = pad;
      r = 1.0 - pad;
    }
    setState(() {
      _cropL = l;
      _cropT = t;
      _cropR = r;
      _cropB = b;
    });
  }

  Future<void> _openCropRotateStretch(AppStrings t) async {
    final img = _image;
    if (img == null) return;
    final natAspect = img.width / math.max(1.0, img.height.toDouble());
    final baseW = 360.0 * _stretchX;
    final baseH = (360.0 / math.max(0.15, natAspect)) * _stretchY;
    final result = await showWhiteboardImageEditorDialog(
      context,
      strings: t,
      image: img,
      initialWidth: baseW,
      initialHeight: baseH,
      initialCropLeft: _cropL,
      initialCropTop: _cropT,
      initialCropRight: _cropR,
      initialCropBottom: _cropB,
      initialRotationDeg: _rotationDeg,
      initialFlipX: _flipX,
      cropAndRotateOnly: false,
    );
    if (!mounted || result == null) return;
    _pushHistory();
    final cw = (result.cropRight - result.cropLeft).clamp(0.05, 1.0) * img.width;
    final ch =
        (result.cropBottom - result.cropTop).clamp(0.05, 1.0) * img.height;
    final cropAspect = ch > 0 ? cw / ch : 1.0;
    final actualAspect =
        result.height > 0 ? result.width / result.height : cropAspect;
    final ratio = (actualAspect / math.max(0.05, cropAspect)).clamp(0.35, 2.5);
    setState(() {
      _cropL = result.cropLeft;
      _cropT = result.cropTop;
      _cropR = result.cropRight;
      _cropB = result.cropBottom;
      _rotationDeg = result.rotationDeg;
      _flipX = result.flipX;
      _stretchX = 1.0;
      _stretchY = (1.0 / ratio).clamp(0.35, 2.5);
    });
  }

  Future<void> _openFilters(AppStrings t) async {
    final img = _image;
    if (img == null) return;
    final next = await showImageFilterDialog(
      context,
      strings: t,
      image: img,
      initialFilter: _filter,
      cropLeft: _cropL,
      cropTop: _cropT,
      cropRight: _cropR,
      cropBottom: _cropB,
    );
    if (next != null && mounted) {
      _pushHistory();
      setState(() => _filter = next);
    }
  }

  Future<void> _promptTextStamp(AppStrings t, Offset normPt) async {
    final ctrl = TextEditingController();
    final entered = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: t.textDirection,
        child: AlertDialog(
          title: Text(t.proTextStamp),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            decoration: InputDecoration(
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
              child: Text(t.proTextStamp),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (entered == null || entered.isEmpty || !mounted) return;
    _pushHistory();
    setState(() {
      _strokes.add(
        _MarkupStroke(
          tool: _MarkupTool.text,
          color: _penColor,
          widthNorm: _widthNorm,
          points: [normPt],
          text: entered,
        ),
      );
    });
  }

  void _cycleStrokeWidth() {
    setState(() {
      _widthNorm =
          _widthNorm < 0.006 ? 0.008 : (_widthNorm < 0.012 ? 0.015 : 0.004);
    });
  }

  Future<void> _saveImage(AppStrings t) async {
    final img = _image;
    if (img == null || _saving) return;

    final mode = await showSaveOriginalOrDuplicateDialog(
      context,
      strings: t,
    );
    if (mode == SaveTargetMode.cancel || !mounted) return;

    setState(() => _saving = true);
    try {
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

      _paintMarkupList(canvas, dst, _strokes, maxStroke: 48.0);
      canvas.restore();

      final picture = recorder.endRecording();
      final outImg = await picture.toImage(outW.round(), outH.round());
      final byteData = await outImg.toByteData(format: ui.ImageByteFormat.png);
      outImg.dispose();
      picture.dispose();
      if (byteData == null || !mounted) return;
      final pngBytes = byteData.buffer.asUint8List();

      final stem = widget.item.name.contains('.')
          ? widget.item.name.substring(0, widget.item.name.lastIndexOf('.'))
          : widget.item.name;
      final targetName =
          mode == SaveTargetMode.overwriteOriginal ? widget.item.name : '$stem.png';

      await saveEditedMediaBytes(
        context,
        strings: t,
        item: widget.item,
        bytes: pngBytes,
        mode: mode,
        suggestedFileName: targetName,
      );
    } finally {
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
            title: Text(
              _displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            actions: [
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
              GestureDetector(
                onTapDown: (_) => setState(() => _compareOriginal = true),
                onTapUp: (_) => setState(() => _compareOriginal = false),
                onTapCancel: () => setState(() => _compareOriginal = false),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Tooltip(
                    message: t.proCompareOriginal,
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
                    final updated = await MediaLibraryService.instance
                        .toggleStar(widget.item.stableKey);
                    if (mounted) setState(() => _meta = updated);
                  } else if (act == 'share') {
                    await shareMediaItem(
                      widget.item,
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
              ? const Center(child: CircularProgressIndicator())
              : _error || _image == null
                  ? Center(
                      child: Text(
                        t.mediaOpenError,
                        style: const TextStyle(color: Colors.white70),
                      ),
                    )
                  : Column(
                      children: [
                        Expanded(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              _drawMode && !_compareOriginal
                                  ? _ImageMarkupCanvas(
                                      image: _image!,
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
                                      strokes: _strokes,
                                      activeStroke: _activeStroke,
                                      isTextTool: _tool == _MarkupTool.text,
                                      onTextTap: (pt) => _promptTextStamp(t, pt),
                                      onStart: (pt) => setState(() {
                                        _activeStroke = _MarkupStroke(
                                          tool: _tool,
                                          color: _penColor,
                                          widthNorm: _tool ==
                                                  _MarkupTool.highlighter
                                              ? _widthNorm * 3.0
                                              : _widthNorm,
                                          points: [pt],
                                        );
                                      }),
                                      onUpdate: (pt) => setState(() {
                                        final a = _activeStroke;
                                        if (a == null) return;
                                        if (a.tool == _MarkupTool.rect ||
                                            a.tool == _MarkupTool.circle ||
                                            a.tool == _MarkupTool.line) {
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
                                      }),
                                      onEnd: () {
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
                                    )
                                  : InteractiveViewer(
                                      minScale: 0.7,
                                      maxScale: 5.0,
                                      child: Center(
                                        child: Padding(
                                          padding: const EdgeInsets.all(10),
                                          child: _ImagePreviewWidget(
                                            image: _image!,
                                            cropL: _compareOriginal ? 0.0 : _cropL,
                                            cropT: _compareOriginal ? 0.0 : _cropT,
                                            cropR: _compareOriginal ? 1.0 : _cropR,
                                            cropB: _compareOriginal ? 1.0 : _cropB,
                                            rotationDeg: _compareOriginal
                                                ? 0.0
                                                : _rotationDeg,
                                            flipX: _compareOriginal
                                                ? false
                                                : _flipX,
                                            flipY: _compareOriginal
                                                ? false
                                                : _flipY,
                                            stretchX: _compareOriginal
                                                ? 1.0
                                                : _stretchX,
                                            stretchY: _compareOriginal
                                                ? 1.0
                                                : _stretchY,
                                            filter: _compareOriginal
                                                ? WhiteboardImageFilter.original
                                                : _filter,
                                            strokes: _compareOriginal
                                                ? const []
                                                : _strokes,
                                          ),
                                        ),
                                      ),
                                    ),
                              if (_compareOriginal)
                                Positioned(
                                  top: 12,
                                  left: 0,
                                  right: 0,
                                  child: Center(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color:
                                            Colors.black.withValues(alpha: 0.72),
                                        borderRadius: BorderRadius.circular(14),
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
                            ],
                          ),
                        ),
                        if (_aspectBarOpen)
                          Container(
                            color: const Color(0xFF101915),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: _aspectPresets.map((preset) {
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: OutlinedButton(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: Colors.white,
                                        side: const BorderSide(
                                          color: Colors.white30,
                                        ),
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 6,
                                        ),
                                      ),
                                      onPressed: () =>
                                          _applyAspectPreset(preset.$2),
                                      child: Text(
                                        preset.$1,
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                          ),
                        if (_drawMode) _buildMarkupToolbar(t),
                        Container(
                          color: const Color(0xFF0A0F0D),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                          child: SafeArea(
                            top: false,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  _BottomAction(
                                    icon: Icons.crop_rotate_rounded,
                                    label: t.anyFileCropMode,
                                    onTap: () => _openCropRotateStretch(t),
                                  ),
                                  _BottomAction(
                                    icon: Icons.aspect_ratio_rounded,
                                    label: t.proAspectRatio,
                                    active: _aspectBarOpen,
                                    onTap: () => setState(
                                      () => _aspectBarOpen = !_aspectBarOpen,
                                    ),
                                  ),
                                  _BottomAction(
                                    icon: Icons.rotate_right_rounded,
                                    label: t.wbRotateRight90,
                                    onTap: () {
                                      _pushHistory();
                                      setState(() {
                                        _rotationDeg =
                                            (_rotationDeg + 90) % 360;
                                        if (_rotationDeg > 180) {
                                          _rotationDeg -= 360;
                                        }
                                      });
                                    },
                                  ),
                                  _BottomAction(
                                    icon: Icons.flip_rounded,
                                    label: t.proFlipH,
                                    active: _flipX,
                                    onTap: () {
                                      _pushHistory();
                                      setState(() => _flipX = !_flipX);
                                    },
                                  ),
                                  _BottomAction(
                                    icon: Icons.flip_camera_android_rounded,
                                    label: t.proFlipV,
                                    active: _flipY,
                                    onTap: () {
                                      _pushHistory();
                                      setState(() => _flipY = !_flipY);
                                    },
                                  ),
                                  _BottomAction(
                                    icon: Icons.auto_fix_high_rounded,
                                    label: t.wbFiltersLabel,
                                    onTap: () => _openFilters(t),
                                  ),
                                  _BottomAction(
                                    icon: _drawMode
                                        ? Icons.zoom_in_rounded
                                        : Icons.draw_rounded,
                                    label: _drawMode
                                        ? t.anyFileViewMode
                                        : t.anyFileDrawMode,
                                    active: _drawMode,
                                    onTap: () =>
                                        setState(() => _drawMode = !_drawMode),
                                  ),
                                ],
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

  Widget _buildMarkupToolbar(AppStrings t) {
    return Container(
      color: const Color(0xFF111815),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _MarkupChip(
                  icon: Icons.edit_rounded,
                  tooltip: t.anyFileDrawMode,
                  selected: _tool == _MarkupTool.pen,
                  onTap: () => setState(() => _tool = _MarkupTool.pen),
                ),
                _MarkupChip(
                  icon: Icons.border_color_rounded,
                  tooltip: t.proHighlighter,
                  selected: _tool == _MarkupTool.highlighter,
                  onTap: () => setState(() => _tool = _MarkupTool.highlighter),
                ),
                _MarkupChip(
                  icon: Icons.crop_square_rounded,
                  tooltip: t.proShapes,
                  selected: _tool == _MarkupTool.rect,
                  onTap: () => setState(() => _tool = _MarkupTool.rect),
                ),
                _MarkupChip(
                  icon: Icons.circle_outlined,
                  tooltip: t.proShapes,
                  selected: _tool == _MarkupTool.circle,
                  onTap: () => setState(() => _tool = _MarkupTool.circle),
                ),
                _MarkupChip(
                  icon: Icons.horizontal_rule_rounded,
                  tooltip: t.proShapes,
                  selected: _tool == _MarkupTool.line,
                  onTap: () => setState(() => _tool = _MarkupTool.line),
                ),
                _MarkupChip(
                  icon: Icons.text_fields_rounded,
                  tooltip: t.proTextStamp,
                  selected: _tool == _MarkupTool.text,
                  onTap: () => setState(() => _tool = _MarkupTool.text),
                ),
                const SizedBox(width: 6),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  color: Colors.white,
                  tooltip: t.wbMobileSizeSlider,
                  icon: const Icon(Icons.line_weight_rounded, size: 19),
                  onPressed: _cycleStrokeWidth,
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
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: _penColors
                .map(
                  (c) => GestureDetector(
                    onTap: () => setState(() => _penColor = c),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 6),
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _penColor == c
                              ? const Color(0xFF34D399)
                              : Colors.white30,
                          width: _penColor == c ? 3 : 1,
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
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

class _BottomAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _BottomAction({
    required this.icon,
    required this.label,
    this.active = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = active ? const Color(0xFF34D399) : Colors.white;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 21),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImagePreviewWidget extends StatelessWidget {
  final ui.Image image;
  final double cropL, cropT, cropR, cropB;
  final double rotationDeg;
  final bool flipX;
  final bool flipY;
  final double stretchX, stretchY;
  final WhiteboardImageFilter filter;
  final List<_MarkupStroke> strokes;

  const _ImagePreviewWidget({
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
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(image.width.toDouble(), image.height.toDouble()),
      painter: _FullImagePainter(
        image: image,
        cropL: cropL,
        cropT: cropT,
        cropR: cropR,
        cropB: cropB,
        rotationDeg: rotationDeg,
        flipX: flipX,
        flipY: flipY,
        stretchX: stretchX,
        stretchY: stretchY,
        filter: filter,
        strokes: strokes,
      ),
    );
  }
}

class _ImageMarkupCanvas extends StatelessWidget {
  final ui.Image image;
  final double cropL, cropT, cropR, cropB;
  final double rotationDeg;
  final bool flipX;
  final bool flipY;
  final double stretchX, stretchY;
  final WhiteboardImageFilter filter;
  final List<_MarkupStroke> strokes;
  final _MarkupStroke? activeStroke;
  final bool isTextTool;
  final ValueChanged<Offset> onTextTap;
  final ValueChanged<Offset> onStart;
  final ValueChanged<Offset> onUpdate;
  final VoidCallback onEnd;

  const _ImageMarkupCanvas({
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
    required this.activeStroke,
    required this.isTextTool,
    required this.onTextTap,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, box) {
        final double sw =
            (cropR - cropL).clamp(0.05, 1.0) * image.width * stretchX;
        final double sh =
            (cropB - cropT).clamp(0.05, 1.0) * image.height * stretchY;
        final double fit = math
            .min(
              box.maxWidth / math.max(1.0, sw),
              box.maxHeight / math.max(1.0, sh),
            )
            .clamp(0.05, 10.0);
        final double dw = sw * fit;
        final double dh = sh * fit;

        Offset normalize(Offset local) {
          return Offset(
            (local.dx / math.max(1.0, dw)).clamp(0.0, 1.0),
            (local.dy / math.max(1.0, dh)).clamp(0.0, 1.0),
          );
        }

        return Center(
          child: SizedBox(
            width: dw,
            height: dh,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown:
                  isTextTool ? (d) => onTextTap(normalize(d.localPosition)) : null,
              onPanStart:
                  isTextTool ? null : (d) => onStart(normalize(d.localPosition)),
              onPanUpdate: isTextTool
                  ? null
                  : (d) => onUpdate(normalize(d.localPosition)),
              onPanEnd: isTextTool ? null : (_) => onEnd(),
              child: CustomPaint(
                painter: _FullImagePainter(
                  image: image,
                  cropL: cropL,
                  cropT: cropT,
                  cropR: cropR,
                  cropB: cropB,
                  rotationDeg: rotationDeg,
                  flipX: flipX,
                  flipY: flipY,
                  stretchX: stretchX,
                  stretchY: stretchY,
                  filter: filter,
                  strokes: [
                    ...strokes,
                    if (activeStroke != null) activeStroke!,
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

void _paintMarkupList(
  Canvas canvas,
  Rect dst,
  List<_MarkupStroke> strokes, {
  double maxStroke = 26.0,
}) {
  for (final st in strokes) {
    if (st.tool == _MarkupTool.text) {
      if (st.points.isEmpty || (st.text ?? '').isEmpty) continue;
      final tp = TextPainter(
        text: TextSpan(
          text: st.text!,
          style: TextStyle(
            color: st.color,
            fontSize: (dst.width * 0.065).clamp(16.0, 120.0),
            fontWeight: FontWeight.w800,
            shadows: const [
              Shadow(color: Colors.black54, blurRadius: 4, offset: Offset(1, 1)),
            ],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: dst.width * 0.9);
      final pos = Offset(
        dst.left + st.points.first.dx * dst.width,
        dst.top + st.points.first.dy * dst.height,
      );
      tp.paint(canvas, pos);
      continue;
    }

    if (st.points.length < 2) continue;
    final bool isHighlighter = st.tool == _MarkupTool.highlighter;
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

    if (st.tool == _MarkupTool.rect) {
      canvas.drawRect(Rect.fromPoints(mapPt(st.points.first), mapPt(st.points.last)), p);
    } else if (st.tool == _MarkupTool.circle) {
      canvas.drawOval(Rect.fromPoints(mapPt(st.points.first), mapPt(st.points.last)), p);
    } else if (st.tool == _MarkupTool.line) {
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

class _FullImagePainter extends CustomPainter {
  final ui.Image image;
  final double cropL, cropT, cropR, cropB;
  final double rotationDeg;
  final bool flipX;
  final bool flipY;
  final double stretchX, stretchY;
  final WhiteboardImageFilter filter;
  final List<_MarkupStroke> strokes;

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
    canvas.drawImageRect(
      image,
      src,
      dst,
      Paint()
        ..isAntiAlias = true
        ..filterQuality = FilterQuality.high
        ..colorFilter = filter.toColorFilter(),
    );

    _paintMarkupList(canvas, dst, strokes);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FullImagePainter old) => true;
}
