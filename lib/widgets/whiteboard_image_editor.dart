import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import 'image_filter_utils.dart';

/// Runtime image placed on the Whiteboard canvas underneath text and ink strokes.
class WhiteboardImageItem {
  final String id;
  final String sourceRef; // persisted file:<path> or data:<mime>;base64,...
  final ui.Image uiImage;
  final Uint8List rawBytes;
  final String extension;
  final double x;
  final double y;
  final double width;
  final double height;
  final double cropLeft;
  final double cropTop;
  final double cropRight;
  final double cropBottom;
  final double rotationDeg;
  final bool flipX;
  final WhiteboardImageFilter filter;

  const WhiteboardImageItem({
    required this.id,
    required this.sourceRef,
    required this.uiImage,
    required this.rawBytes,
    this.extension = 'png',
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.cropLeft = 0.0,
    this.cropTop = 0.0,
    this.cropRight = 1.0,
    this.cropBottom = 1.0,
    this.rotationDeg = 0.0,
    this.flipX = false,
    this.filter = WhiteboardImageFilter.original,
  });

  Rect get rect => Rect.fromLTWH(x, y, width, height);

  double get naturalCroppedAspect {
    final cw = (cropRight - cropLeft).clamp(0.02, 1.0) * uiImage.width;
    final ch = (cropBottom - cropTop).clamp(0.02, 1.0) * uiImage.height;
    return ch > 0 ? cw / ch : 1.0;
  }

  WhiteboardImageItem copyWith({
    String? id,
    String? sourceRef,
    ui.Image? uiImage,
    Uint8List? rawBytes,
    String? extension,
    double? x,
    double? y,
    double? width,
    double? height,
    double? cropLeft,
    double? cropTop,
    double? cropRight,
    double? cropBottom,
    double? rotationDeg,
    bool? flipX,
    WhiteboardImageFilter? filter,
  }) {
    return WhiteboardImageItem(
      id: id ?? this.id,
      sourceRef: sourceRef ?? this.sourceRef,
      uiImage: uiImage ?? this.uiImage,
      rawBytes: rawBytes ?? this.rawBytes,
      extension: extension ?? this.extension,
      x: x ?? this.x,
      y: y ?? this.y,
      width: width ?? this.width,
      height: height ?? this.height,
      cropLeft: cropLeft ?? this.cropLeft,
      cropTop: cropTop ?? this.cropTop,
      cropRight: cropRight ?? this.cropRight,
      cropBottom: cropBottom ?? this.cropBottom,
      rotationDeg: rotationDeg ?? this.rotationDeg,
      flipX: flipX ?? this.flipX,
      filter: filter ?? this.filter,
    );
  }
}

/// Decodes raw image bytes into a Flutter [ui.Image] safely.
/// When [targetWidth] or [targetHeight] is provided, the engine downscales
/// during decode for dramatically faster previews and lower memory usage.
Future<ui.Image?> decodeUiImageBytes(
  Uint8List bytes, {
  int? targetWidth,
  int? targetHeight,
}) async {
  try {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: targetWidth,
      targetHeight: targetHeight,
    );
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  } catch (_) {
    return null;
  }
}

/// Draws a single [WhiteboardImageItem] with non-destructive crop, rotation,
/// horizontal flip, photo filter matrix, and independent width/height stretch.
/// Used identically on the live canvas and PNG export.
void drawWhiteboardImageItem(Canvas canvas, WhiteboardImageItem item) {
  final double iw = item.uiImage.width.toDouble();
  final double ih = item.uiImage.height.toDouble();
  final double cl = item.cropLeft.clamp(0.0, 0.98);
  final double ct = item.cropTop.clamp(0.0, 0.98);
  final double cr = item.cropRight.clamp(cl + 0.02, 1.0);
  final double cb = item.cropBottom.clamp(ct + 0.02, 1.0);
  final Rect src = Rect.fromLTRB(cl * iw, ct * ih, cr * iw, cb * ih);
  final Paint paint = Paint()
    ..isAntiAlias = true
    ..filterQuality = FilterQuality.high
    ..colorFilter = item.filter.toColorFilter();

  final double cx = item.x + item.width / 2;
  final double cy = item.y + item.height / 2;
  final bool hasTransform = item.rotationDeg.abs() > 0.01 || item.flipX;
  if (hasTransform) {
    canvas.save();
    canvas.translate(cx, cy);
    if (item.rotationDeg.abs() > 0.01) {
      canvas.rotate(item.rotationDeg * math.pi / 180.0);
    }
    if (item.flipX) {
      canvas.scale(-1.0, 1.0);
    }
    final Rect centeredDst = Rect.fromCenter(
      center: Offset.zero,
      width: item.width,
      height: item.height,
    );
    canvas.drawImageRect(item.uiImage, src, centeredDst, paint);
    canvas.restore();
  } else {
    final Rect dst = Rect.fromLTWH(item.x, item.y, item.width, item.height);
    canvas.drawImageRect(item.uiImage, src, dst, paint);
  }
}

class WhiteboardImagesPainter extends CustomPainter {
  final List<WhiteboardImageItem> images;

  const WhiteboardImagesPainter({required this.images});

  @override
  void paint(Canvas canvas, Size size) {
    for (final item in images) {
      drawWhiteboardImageItem(canvas, item);
    }
  }

  @override
  bool shouldRepaint(covariant WhiteboardImagesPainter oldDelegate) {
    if (oldDelegate.images.length != images.length) return true;
    for (int i = 0; i < images.length; i++) {
      final a = oldDelegate.images[i];
      final b = images[i];
      if (a.id != b.id ||
          a.x != b.x ||
          a.y != b.y ||
          a.width != b.width ||
          a.height != b.height ||
          a.cropLeft != b.cropLeft ||
          a.cropTop != b.cropTop ||
          a.cropRight != b.cropRight ||
          a.cropBottom != b.cropBottom ||
          a.rotationDeg != b.rotationDeg ||
          a.flipX != b.flipX ||
          !a.filter.equals(b.filter) ||
          a.uiImage != b.uiImage) {
        return true;
      }
    }
    return false;
  }
}

/// Result returned when the user picks an image from Camera, Gallery, or File Browser.
class PickedWhiteboardImage {
  final Uint8List bytes;
  final String extension;
  final String name;

  const PickedWhiteboardImage({
    required this.bytes,
    required this.extension,
    required this.name,
  });
}

/// Supported image picker sources.
enum _ImagePickSource { camera, gallery, browseAll }

/// Shows the Camera / Gallery / Browse Any Image File sheet and returns bytes.
Future<PickedWhiteboardImage?> showWhiteboardImageSourceSheet(
  BuildContext context, {
  required AppStrings strings,
}) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final cs = Theme.of(context).colorScheme;
  final source = await showModalBottomSheet<_ImagePickSource>(
    context: context,
    showDragHandle: true,
    backgroundColor: isDark ? const Color(0xFF141A17) : Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (ctx) => SafeArea(
      child: Directionality(
        textDirection: strings.textDirection,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                strings.whiteboardAddImageLabel,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  color: cs.onSurface,
                ),
              ),
              const SizedBox(height: 12),
              _SourceOptionTile(
                icon: Icons.photo_camera_rounded,
                title: strings.whiteboardTakePhoto,
                accent: const Color(0xFF047857),
                onTap: () => Navigator.pop(ctx, _ImagePickSource.camera),
              ),
              const SizedBox(height: 8),
              _SourceOptionTile(
                icon: Icons.photo_library_rounded,
                title: strings.whiteboardChooseGallery,
                accent: const Color(0xFF1565C0),
                onTap: () => Navigator.pop(ctx, _ImagePickSource.gallery),
              ),
              const SizedBox(height: 8),
              _SourceOptionTile(
                icon: Icons.folder_open_rounded,
                title: strings.whiteboardBrowseAnyImage,
                subtitle: 'PNG, JPG, WebP, GIF, BMP, HEIC, TIFF…',
                accent: const Color(0xFF6D28D9),
                onTap: () => Navigator.pop(ctx, _ImagePickSource.browseAll),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  if (source == null) return null;

  try {
    if (source == _ImagePickSource.camera ||
        source == _ImagePickSource.gallery) {
      final picker = ImagePicker();
      final XFile? file = await picker.pickImage(
        source: source == _ImagePickSource.camera
            ? ImageSource.camera
            : ImageSource.gallery,
        imageQuality: 92,
      );
      if (file == null) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      final name = file.name.isNotEmpty ? file.name : 'image.png';
      final ext = _extractExtension(name, fallback: 'jpg');
      return PickedWhiteboardImage(bytes: bytes, extension: ext, name: name);
    }

    // Browse any image format via FilePicker.
    final result = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: kIsWeb,
      allowMultiple: false,
    );
    if (result == null || result.files.isEmpty) return null;
    final pf = result.files.first;
    Uint8List? bytes = pf.bytes;
    if (bytes == null && pf.path != null && !kIsWeb) {
      bytes = await XFile(pf.path!).readAsBytes();
    }
    if (bytes == null || bytes.isEmpty) return null;
    final ext = _extractExtension(pf.name, fallback: pf.extension ?? 'png');
    return PickedWhiteboardImage(bytes: bytes, extension: ext, name: pf.name);
  } catch (_) {
    // Fallback on devices where FileType.image filter rejects unusual extensions.
    if (source == _ImagePickSource.browseAll) {
      try {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.any,
          withData: kIsWeb,
          allowMultiple: false,
        );
        if (result == null || result.files.isEmpty) return null;
        final pf = result.files.first;
        Uint8List? bytes = pf.bytes;
        if (bytes == null && pf.path != null && !kIsWeb) {
          bytes = await XFile(pf.path!).readAsBytes();
        }
        if (bytes == null || bytes.isEmpty) return null;
        final ext = _extractExtension(pf.name, fallback: pf.extension ?? 'png');
        return PickedWhiteboardImage(
          bytes: bytes,
          extension: ext,
          name: pf.name,
        );
      } catch (_) {
        return null;
      }
    }
    return null;
  }
}

String _extractExtension(String name, {String fallback = 'png'}) {
  final dot = name.lastIndexOf('.');
  if (dot >= 0 && dot + 1 < name.length) {
    final ext = name.substring(dot + 1).toLowerCase().replaceAll(
          RegExp(r'[^a-z0-9]'),
          '',
        );
    if (ext.isNotEmpty) return ext;
  }
  return fallback;
}

class _SourceOptionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final Color accent;
  final VoidCallback onTap;

  const _SourceOptionTile({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: accent.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accent, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: cs.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Returned adjustment values from [WhiteboardImageEditorDialog].
class WhiteboardImageTransformResult {
  final double cropLeft;
  final double cropTop;
  final double cropRight;
  final double cropBottom;
  final double width;
  final double height;
  final double rotationDeg;
  final bool flipX;

  const WhiteboardImageTransformResult({
    required this.cropLeft,
    required this.cropTop,
    required this.cropRight,
    required this.cropBottom,
    required this.width,
    required this.height,
    this.rotationDeg = 0.0,
    this.flipX = false,
  });
}

/// Interactive Crop + Rotate (+ Stretch/Size when editing an existing board image).
/// Set [cropAndRotateOnly] to `true` on initial upload so only Crop & Rotate are shown.
Future<WhiteboardImageTransformResult?> showWhiteboardImageEditorDialog(
  BuildContext context, {
  required AppStrings strings,
  required ui.Image image,
  required double initialWidth,
  required double initialHeight,
  double initialCropLeft = 0.0,
  double initialCropTop = 0.0,
  double initialCropRight = 1.0,
  double initialCropBottom = 1.0,
  double initialRotationDeg = 0.0,
  bool initialFlipX = false,
  bool cropAndRotateOnly = false,
}) {
  return showDialog<WhiteboardImageTransformResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _WhiteboardImageEditorDialog(
      strings: strings,
      image: image,
      initialWidth: initialWidth,
      initialHeight: initialHeight,
      initialCropLeft: initialCropLeft,
      initialCropTop: initialCropTop,
      initialCropRight: initialCropRight,
      initialCropBottom: initialCropBottom,
      initialRotationDeg: initialRotationDeg,
      initialFlipX: initialFlipX,
      cropAndRotateOnly: cropAndRotateOnly,
    ),
  );
}

class _WhiteboardImageEditorDialog extends StatefulWidget {
  final AppStrings strings;
  final ui.Image image;
  final double initialWidth;
  final double initialHeight;
  final double initialCropLeft;
  final double initialCropTop;
  final double initialCropRight;
  final double initialCropBottom;
  final double initialRotationDeg;
  final bool initialFlipX;
  final bool cropAndRotateOnly;

  const _WhiteboardImageEditorDialog({
    required this.strings,
    required this.image,
    required this.initialWidth,
    required this.initialHeight,
    required this.initialCropLeft,
    required this.initialCropTop,
    required this.initialCropRight,
    required this.initialCropBottom,
    required this.initialRotationDeg,
    required this.initialFlipX,
    required this.cropAndRotateOnly,
  });

  @override
  State<_WhiteboardImageEditorDialog> createState() =>
      _WhiteboardImageEditorDialogState();
}

class _WhiteboardImageEditorDialogState
    extends State<_WhiteboardImageEditorDialog> {
  int _tab = 0; // 0 = Crop, 1 = Rotate, 2 = Stretch & Size (board edit only)
  late double _cropL;
  late double _cropT;
  late double _cropR;
  late double _cropB;
  late double _rotationDeg;
  late bool _flipX;
  late double _scale;
  late double _stretchX;
  late double _stretchY;
  late double _baseSizeRef;

  late double _anchorWidth;
  late double _anchorHeight;

  @override
  void initState() {
    super.initState();
    _cropL = widget.initialCropLeft.clamp(0.0, 0.92);
    _cropT = widget.initialCropTop.clamp(0.0, 0.92);
    _cropR = widget.initialCropRight.clamp(_cropL + 0.08, 1.0);
    _cropB = widget.initialCropBottom.clamp(_cropT + 0.08, 1.0);
    _rotationDeg = _normalizeDeg(widget.initialRotationDeg);
    _flipX = widget.initialFlipX;

    final double natAspect = _croppedAspect;
    _anchorWidth = math.max(48.0, widget.initialWidth);
    _anchorHeight = math.max(48.0, widget.initialHeight);
    _baseSizeRef = _anchorWidth;
    final double expectedH =
        natAspect > 0 ? _anchorWidth / natAspect : _anchorHeight;
    final double ratioY =
        expectedH > 1 ? (_anchorHeight / expectedH).clamp(0.2, 4.0) : 1.0;
    _scale = 1.0;
    _stretchX = 1.0;
    _stretchY = ratioY;
  }

  static double _normalizeDeg(double deg) {
    double d = deg % 360.0;
    if (d > 180.0) d -= 360.0;
    if (d < -180.0) d += 360.0;
    return d;
  }

  double get _croppedAspect {
    final cw = (_cropR - _cropL).clamp(0.05, 1.0) * widget.image.width;
    final ch = (_cropB - _cropT).clamp(0.05, 1.0) * widget.image.height;
    return ch > 0 ? cw / ch : 1.0;
  }

  Size get _computedBoardSize {
    final double aspect = math.max(0.08, _croppedAspect);
    double w = _baseSizeRef * _scale * _stretchX;
    double h = (_baseSizeRef * _scale / aspect) * _stretchY;
    // Scale uniformly if exceeding max bounds so the aspect ratio stays exact!
    final double maxDim = math.max(w, h);
    if (maxDim > 1600.0) {
      final f = 1600.0 / maxDim;
      w *= f;
      h *= f;
    }
    final double minDim = math.min(w, h);
    if (minDim < 36.0 && minDim > 0.01) {
      final f = 36.0 / minDim;
      w = (w * f).clamp(36.0, 1600.0);
      h = (h * f).clamp(36.0, 1600.0);
    }
    return Size(w, h);
  }

  void _resetCrop() {
    setState(() {
      _cropL = 0.0;
      _cropT = 0.0;
      _cropR = 1.0;
      _cropB = 1.0;
    });
  }

  void _resetRotate() {
    setState(() {
      _rotationDeg = 0.0;
      _flipX = false;
    });
  }

  void _resetProportions() {
    setState(() {
      _scale = 1.0;
      _stretchX = 1.0;
      _stretchY = 1.0;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final Color primary = AppBranding.headerColor(isDark: isDark);
    final Size computed = _computedBoardSize;

    final segments = <ButtonSegment<int>>[
      ButtonSegment<int>(
        value: 0,
        icon: const Icon(Icons.crop_rounded, size: 17),
        label: Text(t.whiteboardCropTab),
      ),
      ButtonSegment<int>(
        value: 1,
        icon: const Icon(Icons.rotate_right_rounded, size: 17),
        label: Text(t.wbRotateTab),
      ),
      if (!widget.cropAndRotateOnly)
        ButtonSegment<int>(
          value: 2,
          icon: const Icon(Icons.aspect_ratio_rounded, size: 17),
          label: Text(t.whiteboardStretchTab),
        ),
    ];

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: isDark ? const Color(0xFF141A17) : Colors.white,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 740),
        child: Directionality(
          textDirection: t.textDirection,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 10, 6),
                child: Row(
                  children: [
                    Icon(Icons.crop_rotate_rounded, color: cs.primary, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t.whiteboardImageEditorTitle,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),

              if (widget.cropAndRotateOnly)
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                  child: Text(
                    t.wbUploadCropRotateHint,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),

              // Tabs: Crop / Rotate [/ Stretch & Size]
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<int>(
                  segments: segments,
                  selected: {_tab},
                  onSelectionChanged: (s) => setState(() => _tab = s.first),
                ),
              ),
              const SizedBox(height: 12),

              // Live interactive preview
              Expanded(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF0A0D0C)
                        : const Color(0xFFF1F5F3),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: _tab == 0
                        ? _InteractiveCropCanvas(
                            image: widget.image,
                            cropL: _cropL,
                            cropT: _cropT,
                            cropR: _cropR,
                            cropB: _cropB,
                            rotationDeg: _rotationDeg,
                            flipX: _flipX,
                            onChanged: (l, tp, r, b) => setState(() {
                              _cropL = l;
                              _cropT = tp;
                              _cropR = r;
                              _cropB = b;
                            }),
                          )
                        : Center(
                            child: Padding(
                              padding: const EdgeInsets.all(18),
                              child: LayoutBuilder(
                                builder: (ctx, box) {
                                  final double targetW = _tab == 2
                                      ? computed.width
                                      : math.max(1.0, _croppedAspect * 300.0);
                                  final double targetH =
                                      _tab == 2 ? computed.height : 300.0;
                                  final double fit = math.min(
                                    box.maxWidth / math.max(1.0, targetW),
                                    box.maxHeight / math.max(1.0, targetH),
                                  ).clamp(0.05, 1.35);
                                  final double pw = targetW * fit;
                                  final double ph = targetH * fit;
                                  return Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Transform(
                                        alignment: Alignment.center,
                                        transform: Matrix4.identity()
                                          ..rotateZ(
                                            _rotationDeg * math.pi / 180.0,
                                          )
                                          ..scaleByDouble(
                                            _flipX ? -1.0 : 1.0,
                                            1.0,
                                            1.0,
                                            1.0,
                                          ),
                                        child: Container(
                                          width: pw,
                                          height: ph,
                                          decoration: BoxDecoration(
                                            border: Border.all(
                                              color: cs.primary,
                                              width: 1.5,
                                            ),
                                          ),
                                          child: CustomPaint(
                                            painter: _CroppedPreviewPainter(
                                              image: widget.image,
                                              cropL: _cropL,
                                              cropT: _cropT,
                                              cropR: _cropR,
                                              cropB: _cropB,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        _tab == 1
                                            ? '${_rotationDeg.round()}°${_flipX ? ' • Flip' : ''}'
                                            : '${computed.width.round()} × ${computed.height.round()} px',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ),
                          ),
                  ),
                ),
              ),

              // Controls below preview
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: _tab == 0
                    ? Row(
                        children: [
                          Text(
                            '${((_cropR - _cropL) * 100).round()}% × ${((_cropB - _cropT) * 100).round()}%',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: _resetCrop,
                            icon: const Icon(Icons.refresh_rounded, size: 18),
                            label: Text(t.whiteboardResetCrop),
                          ),
                        ],
                      )
                    : _tab == 1
                        ? Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: () => setState(() =>
                                        _rotationDeg =
                                            _normalizeDeg(_rotationDeg - 90)),
                                    icon: const Icon(
                                      Icons.rotate_left_rounded,
                                      size: 18,
                                    ),
                                    label: Text(t.wbRotateLeft90),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => setState(() =>
                                        _rotationDeg =
                                            _normalizeDeg(_rotationDeg + 90)),
                                    icon: const Icon(
                                      Icons.rotate_right_rounded,
                                      size: 18,
                                    ),
                                    label: Text(t.wbRotateRight90),
                                  ),
                                  FilterChip(
                                    selected: _flipX,
                                    avatar: const Icon(
                                      Icons.flip_rounded,
                                      size: 16,
                                    ),
                                    label: Text(t.wbFlipHorizontal),
                                    onSelected: (v) =>
                                        setState(() => _flipX = v),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              _SliderRow(
                                label: t.wbFineAngleLabel,
                                valueText: '${_rotationDeg.round()}°',
                                value: _rotationDeg,
                                min: -180.0,
                                max: 180.0,
                                onChanged: (v) =>
                                    setState(() => _rotationDeg = v),
                              ),
                              Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: TextButton.icon(
                                  onPressed: _resetRotate,
                                  icon: const Icon(
                                    Icons.refresh_rounded,
                                    size: 16,
                                  ),
                                  label: Text(t.wbResetRotate),
                                ),
                              ),
                            ],
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _SliderRow(
                                label: t.whiteboardScaleLabel,
                                valueText: '${(_scale * 100).round()}%',
                                value: _scale,
                                min: 0.25,
                                max: 2.5,
                                onChanged: (v) => setState(() => _scale = v),
                              ),
                              _SliderRow(
                                label: t.whiteboardWidthStretchLabel,
                                valueText: '${(_stretchX * 100).round()}%',
                                value: _stretchX,
                                min: 0.35,
                                max: 2.5,
                                onChanged: (v) => setState(() => _stretchX = v),
                              ),
                              _SliderRow(
                                label: t.whiteboardHeightStretchLabel,
                                valueText: '${(_stretchY * 100).round()}%',
                                value: _stretchY,
                                min: 0.35,
                                max: 2.5,
                                onChanged: (v) => setState(() => _stretchY = v),
                              ),
                              Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: TextButton.icon(
                                  onPressed: _resetProportions,
                                  icon: const Icon(
                                    Icons.refresh_rounded,
                                    size: 16,
                                  ),
                                  label: Text(t.whiteboardResetProportions),
                                ),
                              ),
                            ],
                          ),
              ),

              // Footer buttons
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(t.closeLabel),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        final Size outSize;
                        if (widget.cropAndRotateOnly) {
                          final double aspect = math.max(0.08, _croppedAspect);
                          double w = _anchorWidth;
                          double h = w / aspect;
                          final double maxSide = math.max(w, h);
                          if (maxSide > 520.0) {
                            final f = 520.0 / maxSide;
                            w *= f;
                            h *= f;
                          }
                          outSize = Size(w.clamp(48.0, 1600.0), h.clamp(48.0, 1600.0));
                        } else {
                          outSize = _computedBoardSize;
                        }
                        Navigator.pop(
                          context,
                          WhiteboardImageTransformResult(
                            cropLeft: _cropL,
                            cropTop: _cropT,
                            cropRight: _cropR,
                            cropBottom: _cropB,
                            width: outSize.width,
                            height: outSize.height,
                            rotationDeg: _rotationDeg,
                            flipX: _flipX,
                          ),
                        );
                      },
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: Text(t.whiteboardApplyImage),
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
}

class _SliderRow extends StatelessWidget {
  final String label;
  final String valueText;
  final double value;
  final double min;
  final double max;
  final ValueChanged<double> onChanged;

  const _SliderRow({
    required this.label,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        SizedBox(
          width: 112,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: cs.onSurface,
            ),
          ),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(
            valueText,
            textAlign: TextAlign.end,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: cs.primary,
            ),
          ),
        ),
      ],
    );
  }
}

class _CroppedPreviewPainter extends CustomPainter {
  final ui.Image image;
  final double cropL;
  final double cropT;
  final double cropR;
  final double cropB;

  const _CroppedPreviewPainter({
    required this.image,
    required this.cropL,
    required this.cropT,
    required this.cropR,
    required this.cropB,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTRB(
      cropL * image.width,
      cropT * image.height,
      cropR * image.width,
      cropB * image.height,
    );
    final dst = Offset.zero & size;
    canvas.drawImageRect(
      image,
      src,
      dst,
      Paint()..filterQuality = FilterQuality.high,
    );
  }

  @override
  bool shouldRepaint(covariant _CroppedPreviewPainter old) =>
      old.image != image ||
      old.cropL != cropL ||
      old.cropT != cropT ||
      old.cropR != cropR ||
      old.cropB != cropB;
}

class _InteractiveCropCanvas extends StatelessWidget {
  final ui.Image image;
  final double cropL;
  final double cropT;
  final double cropR;
  final double cropB;
  final double rotationDeg;
  final bool flipX;
  final void Function(double l, double t, double r, double b) onChanged;

  const _InteractiveCropCanvas({
    required this.image,
    required this.cropL,
    required this.cropT,
    required this.cropR,
    required this.cropB,
    this.rotationDeg = 0.0,
    this.flipX = false,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, box) {
        const double pad = 26.0;
        final double maxW = math.max(60.0, box.maxWidth - pad * 2);
        final double maxH = math.max(60.0, box.maxHeight - pad * 2);
        final double rad = rotationDeg * math.pi / 180.0;
        final double cosA = math.cos(rad).abs();
        final double sinA = math.sin(rad).abs();
        final double aspect =
            image.width / math.max(1.0, image.height.toDouble());
        // Fit rotated bounding box cleanly inside available space.
        double drawW = maxW;
        double drawH = drawW / aspect;
        double rotW = drawW * cosA + drawH * sinA;
        double rotH = drawW * sinA + drawH * cosA;
        final double fitScale = math.min(
          maxW / math.max(1.0, rotW),
          maxH / math.max(1.0, rotH),
        ).clamp(0.05, 1.0);
        drawW *= fitScale;
        drawH *= fitScale;

        final double rectL = cropL * drawW;
        final double rectT = cropT * drawH;
        final double rectR = cropR * drawW;
        final double rectB = cropB * drawH;

        Offset toLocalDelta(Offset screenDelta) {
          final double c = math.cos(-rad);
          final double s = math.sin(-rad);
          double lx = screenDelta.dx * c - screenDelta.dy * s;
          final double ly = screenDelta.dx * s + screenDelta.dy * c;
          if (flipX) lx = -lx;
          return Offset(lx, ly);
        }

        void updateCorner(String id, Offset screenDelta) {
          final local = toLocalDelta(screenDelta);
          final double dx = local.dx / math.max(1.0, drawW);
          final double dy = local.dy / math.max(1.0, drawH);
          double nl = cropL, nt = cropT, nr = cropR, nb = cropB;
          const double minSpan = 0.08;
          if (id.contains('L')) nl = (nl + dx).clamp(0.0, nr - minSpan);
          if (id.contains('R')) nr = (nr + dx).clamp(nl + minSpan, 1.0);
          if (id.contains('T')) nt = (nt + dy).clamp(0.0, nb - minSpan);
          if (id.contains('B')) nb = (nb + dy).clamp(nt + minSpan, 1.0);
          onChanged(nl, nt, nr, nb);
        }

        Widget handle(String id, double hx, double hy) {
          final bool isCorner = id.length == 2;
          return Positioned(
            left: hx - 24,
            top: hy - 24,
            width: 48,
            height: 48,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (d) => updateCorner(id, d.delta),
              child: Center(
                child: Container(
                  width: isCorner ? 20 : 16,
                  height: isCorner ? 20 : 16,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFF047857),
                      width: 2.8,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.32),
                        blurRadius: 5,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return Center(
          child: Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..rotateZ(rad)
              ..scaleByDouble(flipX ? -1.0 : 1.0, 1.0, 1.0, 1.0),
            child: SizedBox(
              width: drawW,
              height: drawH,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _CroppedPreviewPainter(
                        image: image,
                        cropL: 0,
                        cropT: 0,
                        cropR: 1,
                        cropB: 1,
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _CropDimOverlayPainter(
                          cropRect: Rect.fromLTRB(rectL, rectT, rectR, rectB),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: rectL,
                    top: rectT,
                    width: math.max(1.0, rectR - rectL),
                    height: math.max(1.0, rectB - rectT),
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onPanUpdate: (d) {
                        final local = toLocalDelta(d.delta);
                        final double dx = local.dx / math.max(1.0, drawW);
                        final double dy = local.dy / math.max(1.0, drawH);
                        final double spanX = cropR - cropL;
                        final double spanY = cropB - cropT;
                        final double nl = (cropL + dx).clamp(0.0, 1.0 - spanX);
                        final double nt = (cropT + dy).clamp(0.0, 1.0 - spanY);
                        onChanged(nl, nt, nl + spanX, nt + spanY);
                      },
                    ),
                  ),
                  handle('TL', rectL, rectT),
                  handle('TR', rectR, rectT),
                  handle('BL', rectL, rectB),
                  handle('BR', rectR, rectB),
                  handle('T', (rectL + rectR) / 2, rectT),
                  handle('B', (rectL + rectR) / 2, rectB),
                  handle('L', rectL, (rectT + rectB) / 2),
                  handle('R', rectR, (rectT + rectB) / 2),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CropDimOverlayPainter extends CustomPainter {
  final Rect cropRect;

  const _CropDimOverlayPainter({required this.cropRect});

  @override
  void paint(Canvas canvas, Size size) {
    final full = Path()..addRect(Offset.zero & size);
    final hole = Path()..addRect(cropRect);
    final dim = Path.combine(PathOperation.difference, full, hole);
    canvas.drawPath(dim, Paint()..color = Colors.black.withValues(alpha: 0.52));

    // Crop border & rule-of-thirds guides
    final borderPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawRect(cropRect, borderPaint);

    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.42)
      ..strokeWidth = 0.8;
    for (int i = 1; i <= 2; i++) {
      final gx = cropRect.left + cropRect.width * (i / 3);
      final gy = cropRect.top + cropRect.height * (i / 3);
      canvas.drawLine(
        Offset(gx, cropRect.top),
        Offset(gx, cropRect.bottom),
        gridPaint,
      );
      canvas.drawLine(
        Offset(cropRect.left, gy),
        Offset(cropRect.right, gy),
        gridPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CropDimOverlayPainter old) =>
      old.cropRect != cropRect;
}

/// Interactive rotated on-canvas selection frame with 8 large 48×48dp touch
/// handles (4 corners uniform resize, 4 edges independent X/Y stretch),
/// two-finger pinch-to-resize & twist-to-rotate, and floating quick actions.
class WhiteboardImageSelectionOverlay extends StatefulWidget {
  final WhiteboardImageItem item;
  final AppStrings strings;
  final double boardWidth;
  final double boardHeight;
  final VoidCallback onInteractionStart;
  final ValueChanged<WhiteboardImageItem> onUpdate;
  final VoidCallback onEditCrop;
  final VoidCallback? onRotate90;
  final VoidCallback? onFilters;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;
  final VoidCallback onDone;

  const WhiteboardImageSelectionOverlay({
    super.key,
    required this.item,
    required this.strings,
    required this.boardWidth,
    required this.boardHeight,
    required this.onInteractionStart,
    required this.onUpdate,
    required this.onEditCrop,
    this.onRotate90,
    this.onFilters,
    required this.onDuplicate,
    required this.onDelete,
    required this.onDone,
  });

  @override
  State<WhiteboardImageSelectionOverlay> createState() =>
      _WhiteboardImageSelectionOverlayState();
}

class _WhiteboardImageSelectionOverlayState
    extends State<WhiteboardImageSelectionOverlay> {
  double _startW = 0;
  double _startH = 0;
  double _startCx = 0;
  double _startCy = 0;
  double _startRotDeg = 0;
  bool _isDragging = false;

  Offset _rotateVec(Offset v, double rad) {
    final c = math.cos(rad);
    final s = math.sin(rad);
    return Offset(v.dx * c - v.dy * s, v.dx * s + v.dy * c);
  }

  void _resizeFromHandle(String id, Offset screenDelta) {
    final item = widget.item;
    final double rad = item.rotationDeg * math.pi / 180.0;
    final Offset local = _rotateVec(screenDelta, -rad);
    final double w = item.width;
    final double h = item.height;
    final double cx = item.x + w / 2;
    final double cy = item.y + h / 2;
    final double ratio = h > 0.01 ? w / h : 1.0;

    double nw = w;
    double nh = h;
    double shiftLocalX = 0;
    double shiftLocalY = 0;

    if (id.length == 2) {
      // Corner handle: proportional uniform resize, opposite corner pinned
      final double signX = id.contains('R') ? 1.0 : -1.0;
      final double signY = id.contains('B') ? 1.0 : -1.0;
      final double proj = (local.dx * signX + local.dy * signY * ratio) * 0.5;
      nw = (w + proj).clamp(44.0, 1600.0);
      nh = (nw / math.max(0.08, ratio)).clamp(44.0, 1600.0);
      if (nh == 44.0) nw = (nh * ratio).clamp(44.0, 1600.0);
      shiftLocalX = signX * (nw - w) / 2;
      shiftLocalY = signY * (nh - h) / 2;
    } else {
      // Edge handle: independent stretch X or Y, opposite edge pinned
      if (id == 'R') {
        nw = (w + local.dx).clamp(36.0, 1600.0);
        shiftLocalX = (nw - w) / 2;
      } else if (id == 'L') {
        nw = (w - local.dx).clamp(36.0, 1600.0);
        shiftLocalX = -(nw - w) / 2;
      } else if (id == 'B') {
        nh = (h + local.dy).clamp(36.0, 1600.0);
        shiftLocalY = (nh - h) / 2;
      } else if (id == 'T') {
        nh = (h - local.dy).clamp(36.0, 1600.0);
        shiftLocalY = -(nh - h) / 2;
      }
    }

    final Offset shiftWorld = _rotateVec(Offset(shiftLocalX, shiftLocalY), rad);
    final double ncx = cx + shiftWorld.dx;
    final double ncy = cy + shiftWorld.dy;
    widget.onUpdate(
      item.copyWith(
        x: ncx - nw / 2,
        y: ncy - nh / 2,
        width: nw,
        height: nh,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final strings = widget.strings;
    final double rad = item.rotationDeg * math.pi / 180.0;
    final double cx = item.x + item.width / 2;
    final double cy = item.y + item.height / 2;
    final double halfRotH =
        (item.width * math.sin(rad).abs() + item.height * math.cos(rad).abs()) /
            2;
    final double visualTop = cy - halfRotH;
    final double visualBottom = cy + halfRotH;

    final bool toolbarAbove = visualTop > 58.0;
    final double toolbarTop = toolbarAbove
        ? math.max(4.0, visualTop - 48.0)
        : math.min(widget.boardHeight - 52.0, visualBottom + 10.0);
    final double toolbarLeft = (cx - 140.0)
        .clamp(6.0, math.max(6.0, widget.boardWidth - 290.0));

    Widget handle(String id, double lx, double ly) {
      final bool isCorner = id.length == 2;
      final bool isHoriz = id == 'T' || id == 'B';
      return Positioned(
        left: lx - 24,
        top: ly - 24,
        width: 48,
        height: 48,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (_) {
            setState(() => _isDragging = true);
            widget.onInteractionStart();
          },
          onPanUpdate: (d) => _resizeFromHandle(id, d.delta),
          onPanEnd: (_) => setState(() => _isDragging = false),
          onPanCancel: () => setState(() => _isDragging = false),
          child: Center(
            child: Container(
              width: isCorner ? 22 : (isHoriz ? 26 : 10),
              height: isCorner ? 22 : (isHoriz ? 10 : 26),
              decoration: BoxDecoration(
                color: isCorner ? const Color(0xFF047857) : Colors.white,
                shape: isCorner ? BoxShape.circle : BoxShape.rectangle,
                borderRadius: isCorner ? null : BorderRadius.circular(5),
                border: Border.all(
                  color: isCorner ? Colors.white : const Color(0xFF047857),
                  width: 2.4,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.28),
                    blurRadius: 4,
                  ),
                ],
              ),
              child: isCorner && id == 'BR'
                  ? const Icon(
                      Icons.open_in_full_rounded,
                      size: 11,
                      color: Colors.white,
                    )
                  : null,
            ),
          ),
        ),
      );
    }

    const double pad = 24.0;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Rotated selection box + 8 handles (exact same center & angle as drawn image)
        Positioned(
          left: item.x - pad,
          top: item.y - pad,
          width: item.width + pad * 2,
          height: item.height + pad * 2,
          child: Transform.rotate(
            angle: rad,
            alignment: Alignment.center,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // Body: drag to move, 2-finger pinch to resize & twist to rotate
                Positioned(
                  left: pad,
                  top: pad,
                  width: item.width,
                  height: item.height,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onScaleStart: (_) {
                      _startW = item.width;
                      _startH = item.height;
                      _startCx = item.x + item.width / 2;
                      _startCy = item.y + item.height / 2;
                      _startRotDeg = item.rotationDeg;
                      setState(() => _isDragging = true);
                      widget.onInteractionStart();
                    },
                    onScaleUpdate: (d) {
                      if (d.pointerCount >= 2) {
                        final double scale = d.scale.clamp(0.25, 4.0);
                        double nw = _startW * scale;
                        double nh = _startH * scale;
                        final double maxSide = math.max(nw, nh);
                        if (maxSide > 1600.0) {
                          final f = 1600.0 / maxSide;
                          nw *= f;
                          nh *= f;
                        }
                        if (math.min(nw, nh) < 40.0) {
                          final f = 40.0 / math.max(1.0, math.min(nw, nh));
                          nw = (nw * f).clamp(40.0, 1600.0);
                          nh = (nh * f).clamp(40.0, 1600.0);
                        }
                        double rot =
                            (_startRotDeg + d.rotation * 180.0 / math.pi) %
                                360.0;
                        if (rot > 180.0) rot -= 360.0;
                        if (rot < -180.0) rot += 360.0;
                        widget.onUpdate(
                          item.copyWith(
                            x: _startCx - nw / 2,
                            y: _startCy - nh / 2,
                            width: nw,
                            height: nh,
                            rotationDeg: rot,
                          ),
                        );
                      } else {
                        final double nx = (item.x + d.focalPointDelta.dx).clamp(
                          -item.width * 0.45,
                          math.max(20.0, widget.boardWidth - 40.0),
                        );
                        final double ny = (item.y + d.focalPointDelta.dy).clamp(
                          0.0,
                          math.max(40.0, widget.boardHeight - 40.0),
                        );
                        widget.onUpdate(item.copyWith(x: nx, y: ny));
                      }
                    },
                    onScaleEnd: (_) => setState(() => _isDragging = false),
                    child: Container(
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: const Color(0xFF047857),
                          width: 2.2,
                        ),
                        color: const Color(0xFF047857).withValues(alpha: 0.04),
                      ),
                    ),
                  ),
                ),

                // 4 Corner uniform resize handles (48dp hit target)
                handle('TL', pad, pad),
                handle('TR', pad + item.width, pad),
                handle('BL', pad, pad + item.height),
                handle('BR', pad + item.width, pad + item.height),
                // 4 Edge stretch handles (48dp hit target)
                handle('T', pad + item.width / 2, pad),
                handle('B', pad + item.width / 2, pad + item.height),
                handle('L', pad, pad + item.height / 2),
                handle('R', pad + item.width, pad + item.height / 2),
              ],
            ),
          ),
        ),

        // Live size & angle badge while dragging
        if (_isDragging)
          Positioned(
            left: (cx - 64).clamp(6.0, math.max(6.0, widget.boardWidth - 134)),
            top: (visualTop - 30).clamp(4.0, widget.boardHeight - 34),
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xEE0F172A),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${item.width.round()}×${item.height.round()} • ${item.rotationDeg.round()}°',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),

        // Floating quick action toolbar
        Positioned(
          left: toolbarLeft,
          top: toolbarTop,
          child: Material(
            color: const Color(0xEE101915),
            elevation: 6,
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _OverlayMiniBtn(
                    icon: Icons.crop_rotate_rounded,
                    tooltip: strings.whiteboardEditImage,
                    onTap: widget.onEditCrop,
                  ),
                  if (widget.onRotate90 != null)
                    _OverlayMiniBtn(
                      icon: Icons.rotate_right_rounded,
                      tooltip: strings.wbRotateRight90,
                      onTap: widget.onRotate90!,
                    ),
                  if (widget.onFilters != null)
                    _OverlayMiniBtn(
                      icon: Icons.auto_fix_high_rounded,
                      tooltip: strings.wbFiltersLabel,
                      onTap: widget.onFilters!,
                    ),
                  _OverlayMiniBtn(
                    icon: Icons.copy_rounded,
                    tooltip: strings.whiteboardDuplicateImage,
                    onTap: widget.onDuplicate,
                  ),
                  _OverlayMiniBtn(
                    icon: Icons.delete_rounded,
                    color: const Color(0xFFF87171),
                    tooltip: strings.whiteboardDeleteLabel,
                    onTap: widget.onDelete,
                  ),
                  Container(
                    width: 1,
                    height: 18,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    color: Colors.white24,
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF34D399),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 30),
                    ),
                    onPressed: widget.onDone,
                    child: Text(
                      strings.whiteboardDoneLabel,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Mobile-friendly bottom precision slider dock shown when a Whiteboard image
/// is selected. Lets teachers adjust exact size, width/height stretch, or
/// angle with one thumb instead of fighting tiny corner handles.
class WhiteboardImageMobileDock extends StatefulWidget {
  final WhiteboardImageItem item;
  final AppStrings strings;
  final VoidCallback onInteractionStart;
  final ValueChanged<WhiteboardImageItem> onUpdate;
  final VoidCallback onResetRatio;
  final VoidCallback onDone;

  const WhiteboardImageMobileDock({
    super.key,
    required this.item,
    required this.strings,
    required this.onInteractionStart,
    required this.onUpdate,
    required this.onResetRatio,
    required this.onDone,
  });

  @override
  State<WhiteboardImageMobileDock> createState() =>
      _WhiteboardImageMobileDockState();
}

class _WhiteboardImageMobileDockState extends State<WhiteboardImageMobileDock> {
  int _tab = 0; // 0=Size, 1=Width, 2=Height, 3=Angle

  @override
  Widget build(BuildContext context) {
    final t = widget.strings;
    final item = widget.item;
    final double cx = item.x + item.width / 2;
    final double cy = item.y + item.height / 2;
    final double ratio = item.height > 0.01 ? item.width / item.height : 1.0;

    final (double val, double min, double max, String label, ValueChanged<double> onChanged) =
        switch (_tab) {
      1 => (
          item.width.clamp(44.0, 1200.0),
          44.0,
          1200.0,
          '${item.width.round()} px',
          (v) => widget.onUpdate(item.copyWith(x: cx - v / 2, width: v)),
        ),
      2 => (
          item.height.clamp(44.0, 1200.0),
          44.0,
          1200.0,
          '${item.height.round()} px',
          (v) => widget.onUpdate(item.copyWith(y: cy - v / 2, height: v)),
        ),
      3 => (
          item.rotationDeg.clamp(-180.0, 180.0),
          -180.0,
          180.0,
          '${item.rotationDeg.round()}°',
          (v) => widget.onUpdate(item.copyWith(rotationDeg: v)),
        ),
      _ => (
          item.width.clamp(44.0, 1200.0),
          44.0,
          1200.0,
          '${item.width.round()}×${item.height.round()}',
          (v) {
            final nh = (v / math.max(0.08, ratio)).clamp(44.0, 1400.0);
            widget.onUpdate(
              item.copyWith(
                x: cx - v / 2,
                y: cy - nh / 2,
                width: v,
                height: nh,
              ),
            );
          },
        ),
    };

    Widget chip(int idx, IconData icon, String text) {
      final active = _tab == idx;
      return InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _tab = idx),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFF059669)
                : Colors.white.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 14, color: Colors.white),
              const SizedBox(width: 4),
              Text(
                text,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Material(
      color: const Color(0xF0101915),
      elevation: 10,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  chip(0, Icons.open_in_full_rounded, t.wbMobileSizeSlider),
                  const SizedBox(width: 6),
                  chip(1, Icons.swap_horiz_rounded, t.wbMobileStretchX),
                  const SizedBox(width: 6),
                  chip(2, Icons.swap_vert_rounded, t.wbMobileStretchY),
                  const SizedBox(width: 6),
                  chip(3, Icons.rotate_right_rounded, t.wbMobileAngle),
                  const SizedBox(width: 8),
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFFCD34D),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 28),
                    ),
                    onPressed: widget.onResetRatio,
                    child: Text(
                      t.wbResetRatio,
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: const Color(0xFF34D399),
                      thumbColor: Colors.white,
                      inactiveTrackColor: Colors.white24,
                      trackHeight: 3,
                    ),
                    child: Slider(
                      value: val,
                      min: min,
                      max: max,
                      onChangeStart: (_) => widget.onInteractionStart(),
                      onChanged: onChanged,
                    ),
                  ),
                ),
                SizedBox(
                  width: 66,
                  child: Text(
                    label,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OverlayMiniBtn extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;

  const _OverlayMiniBtn({
    required this.icon,
    this.color = Colors.white,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
      padding: EdgeInsets.zero,
      tooltip: tooltip,
      icon: Icon(icon, size: 17, color: color),
      onPressed: onTap,
    );
  }
}
