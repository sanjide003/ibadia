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

class _MarkupStroke {
  final Color color;
  final double widthNorm;
  final List<Offset> points; // normalized 0..1 relative to image

  const _MarkupStroke({
    required this.color,
    required this.widthNorm,
    required this.points,
  });
}

/// Full-screen Image Viewer & Editor for AnyFile:
/// Pinch-Zoom, Crop, Rotate (-90°/+90°/Flip/Fine Angle), Stretch X/Y,
/// Default & Manual Filters (incl. Black & White), Pen Markup,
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

  double _cropL = 0.0;
  double _cropT = 0.0;
  double _cropR = 1.0;
  double _cropB = 1.0;
  double _rotationDeg = 0.0;
  bool _flipX = false;
  double _stretchX = 1.0;
  double _stretchY = 1.0;
  WhiteboardImageFilter _filter = WhiteboardImageFilter.original;

  final List<_MarkupStroke> _strokes = [];
  _MarkupStroke? _activeStroke;
  Color _penColor = const Color(0xFFEF4444);

  static const List<Color> _penColors = [
    Color(0xFFEF4444),
    Color(0xFFFACC15),
    Color(0xFF10B981),
    Color(0xFF3B82F6),
    Color(0xFF111827),
    Color(0xFFFFFFFF),
  ];

  @override
  void initState() {
    super.initState();
    _meta = widget.initialMeta;
    _loadImage();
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
      (_stretchX - 1.0).abs() > 0.01 ||
      (_stretchY - 1.0).abs() > 0.01 ||
      !_filter.isIdentity ||
      _strokes.isNotEmpty;

  String get _displayTitle =>
      _meta.customTitle?.trim().isNotEmpty == true
          ? _meta.customTitle!.trim()
          : widget.item.name;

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
    final cw = (result.cropRight - result.cropLeft).clamp(0.05, 1.0) * img.width;
    final ch = (result.cropBottom - result.cropTop).clamp(0.05, 1.0) * img.height;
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
      setState(() => _filter = next);
    }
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
      if (_flipX) canvas.scale(-1.0, 1.0);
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

      // Draw markup strokes inside the image coordinate space
      for (final st in _strokes) {
        if (st.points.length < 2) continue;
        final p = Paint()
          ..color = st.color
          ..strokeWidth = (st.widthNorm * drawW).clamp(1.5, 42.0)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke;
        final path = Path();
        for (int i = 0; i < st.points.length; i++) {
          final px = dst.left + st.points[i].dx * dst.width;
          final py = dst.top + st.points[i].dy * dst.height;
          if (i == 0) {
            path.moveTo(px, py);
          } else {
            path.lineTo(px, py);
          }
        }
        canvas.drawPath(path, p);
      }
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
    final t = AppStrings(ref.watch(languageProvider));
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
            title: Text(
              _displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
            ),
            actions: [
              IconButton(
                icon: Icon(
                  _meta.isStarred
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  color: _meta.isStarred ? const Color(0xFFFACC15) : Colors.white,
                ),
                onPressed: () async {
                  final updated = await MediaLibraryService.instance
                      .toggleStar(widget.item.stableKey);
                  if (mounted) setState(() => _meta = updated);
                },
              ),
              IconButton(
                icon: const Icon(Icons.share_rounded),
                tooltip: t.share,
                onPressed: () =>
                    shareMediaItem(widget.item, displayTitle: _displayTitle),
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
                          child: _drawMode
                              ? _ImageMarkupCanvas(
                                  image: _image!,
                                  cropL: _cropL,
                                  cropT: _cropT,
                                  cropR: _cropR,
                                  cropB: _cropB,
                                  rotationDeg: _rotationDeg,
                                  flipX: _flipX,
                                  stretchX: _stretchX,
                                  stretchY: _stretchY,
                                  filter: _filter,
                                  strokes: _strokes,
                                  activeStroke: _activeStroke,
                                  onStart: (pt) => setState(() {
                                    _activeStroke = _MarkupStroke(
                                      color: _penColor,
                                      widthNorm: 0.008,
                                      points: [pt],
                                    );
                                  }),
                                  onUpdate: (pt) => setState(() {
                                    final a = _activeStroke;
                                    if (a != null) {
                                      _activeStroke = _MarkupStroke(
                                        color: a.color,
                                        widthNorm: a.widthNorm,
                                        points: [...a.points, pt],
                                      );
                                    }
                                  }),
                                  onEnd: () => setState(() {
                                    final a = _activeStroke;
                                    if (a != null && a.points.length >= 2) {
                                      _strokes.add(a);
                                    }
                                    _activeStroke = null;
                                  }),
                                )
                              : InteractiveViewer(
                                  minScale: 0.7,
                                  maxScale: 5.0,
                                  child: Center(
                                    child: Padding(
                                      padding: const EdgeInsets.all(10),
                                      child: _ImagePreviewWidget(
                                        image: _image!,
                                        cropL: _cropL,
                                        cropT: _cropT,
                                        cropR: _cropR,
                                        cropB: _cropB,
                                        rotationDeg: _rotationDeg,
                                        flipX: _flipX,
                                        stretchX: _stretchX,
                                        stretchY: _stretchY,
                                        filter: _filter,
                                        strokes: _strokes,
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                        if (_drawMode)
                          Container(
                            color: const Color(0xFF111815),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                ..._penColors.map(
                                  (c) => GestureDetector(
                                    onTap: () => setState(() => _penColor = c),
                                    child: Container(
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                      ),
                                      width: 26,
                                      height: 26,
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
                                ),
                                const Spacer(),
                                IconButton(
                                  color: Colors.white,
                                  tooltip: t.undoLabel,
                                  icon: const Icon(Icons.undo_rounded),
                                  onPressed: _strokes.isEmpty
                                      ? null
                                      : () => setState(
                                            () => _strokes.removeLast(),
                                          ),
                                ),
                              ],
                            ),
                          ),
                        Container(
                          color: const Color(0xFF0A0F0D),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 8,
                          ),
                          child: SafeArea(
                            top: false,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                _BottomAction(
                                  icon: Icons.crop_rotate_rounded,
                                  label: '${t.anyFileCropMode} / ${t.anyFileStretchMode}',
                                  onTap: () => _openCropRotateStretch(t),
                                ),
                                _BottomAction(
                                  icon: Icons.rotate_right_rounded,
                                  label: t.wbRotateRight90,
                                  onTap: () => setState(() {
                                    _rotationDeg = (_rotationDeg + 90) % 360;
                                    if (_rotationDeg > 180) {
                                      _rotationDeg -= 360;
                                    }
                                  }),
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
                      ],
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
  final double stretchX, stretchY;
  final WhiteboardImageFilter filter;
  final List<_MarkupStroke> strokes;
  final _MarkupStroke? activeStroke;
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
    required this.stretchX,
    required this.stretchY,
    required this.filter,
    required this.strokes,
    required this.activeStroke,
    required this.onStart,
    required this.onUpdate,
    required this.onEnd,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, box) {
        final double sw = (cropR - cropL).clamp(0.05, 1.0) * image.width * stretchX;
        final double sh = (cropB - cropT).clamp(0.05, 1.0) * image.height * stretchY;
        final double fit = math
            .min(box.maxWidth / math.max(1.0, sw), box.maxHeight / math.max(1.0, sh))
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
              onPanStart: (d) => onStart(normalize(d.localPosition)),
              onPanUpdate: (d) => onUpdate(normalize(d.localPosition)),
              onPanEnd: (_) => onEnd(),
              child: CustomPaint(
                painter: _FullImagePainter(
                  image: image,
                  cropL: cropL,
                  cropT: cropT,
                  cropR: cropR,
                  cropB: cropB,
                  rotationDeg: rotationDeg,
                  flipX: flipX,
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

class _FullImagePainter extends CustomPainter {
  final ui.Image image;
  final double cropL, cropT, cropR, cropB;
  final double rotationDeg;
  final bool flipX;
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
    if (flipX) canvas.scale(-1.0, 1.0);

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

    for (final st in strokes) {
      if (st.points.length < 2) continue;
      final p = Paint()
        ..color = st.color
        ..strokeWidth = (st.widthNorm * dw).clamp(1.8, 22.0)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path();
      for (int i = 0; i < st.points.length; i++) {
        final px = dst.left + st.points[i].dx * dst.width;
        final py = dst.top + st.points[i].dy * dst.height;
        if (i == 0) {
          path.moveTo(px, py);
        } else {
          path.lineTo(px, py);
        }
      }
      canvas.drawPath(path, p);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _FullImagePainter old) => true;
}
