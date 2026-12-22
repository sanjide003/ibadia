import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';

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
    );
  }
}

/// Decodes raw image bytes into a Flutter [ui.Image] safely.
Future<ui.Image?> decodeUiImageBytes(Uint8List bytes) async {
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    return frame.image;
  } catch (_) {
    return null;
  }
}

/// Draws a single [WhiteboardImageItem] with non-destructive crop & independent
/// width/height stretch onto [canvas]. Used identically on live canvas and PNG export.
void drawWhiteboardImageItem(Canvas canvas, WhiteboardImageItem item) {
  final double iw = item.uiImage.width.toDouble();
  final double ih = item.uiImage.height.toDouble();
  final double cl = item.cropLeft.clamp(0.0, 0.98);
  final double ct = item.cropTop.clamp(0.0, 0.98);
  final double cr = item.cropRight.clamp(cl + 0.02, 1.0);
  final double cb = item.cropBottom.clamp(ct + 0.02, 1.0);
  final Rect src = Rect.fromLTRB(cl * iw, ct * ih, cr * iw, cb * ih);
  final Rect dst = Rect.fromLTWH(item.x, item.y, item.width, item.height);
  final Paint paint = Paint()
    ..isAntiAlias = true
    ..filterQuality = FilterQuality.high;
  canvas.drawImageRect(item.uiImage, src, dst, paint);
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

  const WhiteboardImageTransformResult({
    required this.cropLeft,
    required this.cropTop,
    required this.cropRight,
    required this.cropBottom,
    required this.width,
    required this.height,
  });
}

/// Interactive Crop + Stretch (X/Y) + Uniform Size editor modal.
/// Used both immediately after picking an image and when re-editing an existing layer.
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

  const _WhiteboardImageEditorDialog({
    required this.strings,
    required this.image,
    required this.initialWidth,
    required this.initialHeight,
    required this.initialCropLeft,
    required this.initialCropTop,
    required this.initialCropRight,
    required this.initialCropBottom,
  });

  @override
  State<_WhiteboardImageEditorDialog> createState() =>
      _WhiteboardImageEditorDialogState();
}

class _WhiteboardImageEditorDialogState
    extends State<_WhiteboardImageEditorDialog> {
  int _tab = 0; // 0 = Crop, 1 = Stretch & Size
  late double _cropL;
  late double _cropT;
  late double _cropR;
  late double _cropB;
  late double _scale;
  late double _stretchX;
  late double _stretchY;
  late double _baseSizeRef;

  @override
  void initState() {
    super.initState();
    _cropL = widget.initialCropLeft.clamp(0.0, 0.92);
    _cropT = widget.initialCropTop.clamp(0.0, 0.92);
    _cropR = widget.initialCropRight.clamp(_cropL + 0.08, 1.0);
    _cropB = widget.initialCropBottom.clamp(_cropT + 0.08, 1.0);

    final double natAspect = _croppedAspect;
    _baseSizeRef = math.max(120.0, math.min(widget.initialWidth, 420.0));
    final double expectedH =
        natAspect > 0 ? widget.initialWidth / natAspect : widget.initialHeight;
    final double ratioY =
        expectedH > 1 ? (widget.initialHeight / expectedH).clamp(0.35, 2.5) : 1.0;
    _scale = 1.0;
    _stretchX = 1.0;
    _stretchY = ratioY;
  }

  double get _croppedAspect {
    final cw = (_cropR - _cropL).clamp(0.05, 1.0) * widget.image.width;
    final ch = (_cropB - _cropT).clamp(0.05, 1.0) * widget.image.height;
    return ch > 0 ? cw / ch : 1.0;
  }

  Size get _computedBoardSize {
    final double aspect = _croppedAspect;
    final double baseW = _baseSizeRef * _scale;
    final double baseH = baseW / (aspect > 0.05 ? aspect : 1.0);
    return Size(
      (baseW * _stretchX).clamp(48.0, 1400.0),
      (baseH * _stretchY).clamp(48.0, 1400.0),
    );
  }

  void _resetCrop() {
    setState(() {
      _cropL = 0.0;
      _cropT = 0.0;
      _cropR = 1.0;
      _cropB = 1.0;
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

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: isDark ? const Color(0xFF141A17) : Colors.white,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
        child: Directionality(
          textDirection: t.textDirection,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 10, 8),
                child: Row(
                  children: [
                    Icon(Icons.crop_rounded, color: cs.primary, size: 22),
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

              // Tabs: Crop / Stretch & Size
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<int>(
                  segments: [
                    ButtonSegment<int>(
                      value: 0,
                      icon: const Icon(Icons.crop_rounded, size: 18),
                      label: Text(t.whiteboardCropTab),
                    ),
                    ButtonSegment<int>(
                      value: 1,
                      icon: const Icon(Icons.aspect_ratio_rounded, size: 18),
                      label: Text(t.whiteboardStretchTab),
                    ),
                  ],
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
                            onChanged: (l, tp, r, b) => setState(() {
                              _cropL = l;
                              _cropT = tp;
                              _cropR = r;
                              _cropB = b;
                            }),
                          )
                        : Center(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: LayoutBuilder(
                                builder: (ctx, box) {
                                  final double fit = math.min(
                                    box.maxWidth / math.max(1.0, computed.width),
                                    box.maxHeight / math.max(1.0, computed.height),
                                  ).clamp(0.05, 1.35);
                                  final double pw = computed.width * fit;
                                  final double ph = computed.height * fit;
                                  return Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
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
                                      const SizedBox(height: 6),
                                      Text(
                                        '${computed.width.round()} × ${computed.height.round()} px',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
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
                              icon: const Icon(Icons.refresh_rounded, size: 16),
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
                        final outSize = _computedBoardSize;
                        Navigator.pop(
                          context,
                          WhiteboardImageTransformResult(
                            cropLeft: _cropL,
                            cropTop: _cropT,
                            cropRight: _cropR,
                            cropBottom: _cropB,
                            width: outSize.width,
                            height: outSize.height,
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
  final void Function(double l, double t, double r, double b) onChanged;

  const _InteractiveCropCanvas({
    required this.image,
    required this.cropL,
    required this.cropT,
    required this.cropR,
    required this.cropB,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (ctx, box) {
        const double pad = 18.0;
        final double maxW = math.max(40.0, box.maxWidth - pad * 2);
        final double maxH = math.max(40.0, box.maxHeight - pad * 2);
        final double aspect = image.width / math.max(1.0, image.height.toDouble());
        double drawW = maxW;
        double drawH = drawW / aspect;
        if (drawH > maxH) {
          drawH = maxH;
          drawW = drawH * aspect;
        }
        final double leftOff = (box.maxWidth - drawW) / 2;
        final double topOff = (box.maxHeight - drawH) / 2;
        final double rectL = leftOff + cropL * drawW;
        final double rectT = topOff + cropT * drawH;
        final double rectR = leftOff + cropR * drawW;
        final double rectB = topOff + cropB * drawH;

        void updateCorner(String id, Offset delta) {
          final double dx = delta.dx / drawW;
          final double dy = delta.dy / drawH;
          double nl = cropL, nt = cropT, nr = cropR, nb = cropB;
          const double minSpan = 0.08;
          if (id.contains('L')) nl = (nl + dx).clamp(0.0, nr - minSpan);
          if (id.contains('R')) nr = (nr + dx).clamp(nl + minSpan, 1.0);
          if (id.contains('T')) nt = (nt + dy).clamp(0.0, nb - minSpan);
          if (id.contains('B')) nb = (nb + dy).clamp(nt + minSpan, 1.0);
          onChanged(nl, nt, nr, nb);
        }

        Widget handle(String id, double hx, double hy) {
          return Positioned(
            left: hx - 16,
            top: hy - 16,
            width: 32,
            height: 32,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanUpdate: (d) => updateCorner(id, d.delta),
              child: Center(
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFF047857),
                      width: 2.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.3),
                        blurRadius: 4,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        return Stack(
          children: [
            Positioned(
              left: leftOff,
              top: topOff,
              width: drawW,
              height: drawH,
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
            // Dimmed overlay outside crop rect
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _CropDimOverlayPainter(
                    cropRect: Rect.fromLTRB(rectL, rectT, rectR, rectB),
                  ),
                ),
              ),
            ),
            // Drag whole crop window
            Positioned(
              left: rectL,
              top: rectT,
              width: math.max(1.0, rectR - rectL),
              height: math.max(1.0, rectB - rectT),
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onPanUpdate: (d) {
                  final double dx = d.delta.dx / drawW;
                  final double dy = d.delta.dy / drawH;
                  final double spanX = cropR - cropL;
                  final double spanY = cropB - cropT;
                  final double nl = (cropL + dx).clamp(0.0, 1.0 - spanX);
                  final double nt = (cropT + dy).clamp(0.0, 1.0 - spanY);
                  onChanged(nl, nt, nl + spanX, nt + spanY);
                },
              ),
            ),
            // 4 corner handles + 4 edge handles
            handle('TL', rectL, rectT),
            handle('TR', rectR, rectT),
            handle('BL', rectL, rectB),
            handle('BR', rectR, rectB),
            handle('T', (rectL + rectR) / 2, rectT),
            handle('B', (rectL + rectR) / 2, rectB),
            handle('L', rectL, (rectT + rectB) / 2),
            handle('R', rectR, (rectT + rectB) / 2),
          ],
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

/// Interactive on-canvas selection frame for an existing Whiteboard image.
/// Supports dragging to move, corner handle for uniform resize, side/bottom
/// edge handles for independent X/Y stretch, and quick action pills.
class WhiteboardImageSelectionOverlay extends StatelessWidget {
  final WhiteboardImageItem item;
  final AppStrings strings;
  final double boardWidth;
  final double boardHeight;
  final VoidCallback onInteractionStart;
  final ValueChanged<WhiteboardImageItem> onUpdate;
  final VoidCallback onEditCrop;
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
    required this.onDuplicate,
    required this.onDelete,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    final bool toolbarAbove = item.y > 54.0;
    final double toolbarTop = toolbarAbove
        ? math.max(4.0, item.y - 46.0)
        : math.min(boardHeight - 48.0, item.y + item.height + 8.0);
    final double toolbarLeft =
        item.x.clamp(4.0, math.max(4.0, boardWidth - 260.0));

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Draggable selection rectangle
        Positioned(
          left: item.x,
          top: item.y,
          width: item.width,
          height: item.height,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => onInteractionStart(),
            onPanUpdate: (d) {
              final double nx = (item.x + d.delta.dx)
                  .clamp(-item.width * 0.4, math.max(20.0, boardWidth - 40.0));
              final double ny = (item.y + d.delta.dy)
                  .clamp(0.0, math.max(40.0, boardHeight - 40.0));
              onUpdate(item.copyWith(x: nx, y: ny));
            },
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

        // Right edge stretch handle (Width X)
        Positioned(
          left: item.x + item.width - 14,
          top: item.y + item.height / 2 - 18,
          width: 28,
          height: 36,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => onInteractionStart(),
            onPanUpdate: (d) {
              final double nw = (item.width + d.delta.dx).clamp(40.0, 1800.0);
              onUpdate(item.copyWith(width: nw));
            },
            child: Center(
              child: Container(
                width: 8,
                height: 24,
                decoration: BoxDecoration(
                  color: const Color(0xFF047857),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
              ),
            ),
          ),
        ),

        // Bottom edge stretch handle (Height Y)
        Positioned(
          left: item.x + item.width / 2 - 18,
          top: item.y + item.height - 14,
          width: 36,
          height: 28,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => onInteractionStart(),
            onPanUpdate: (d) {
              final double nh = (item.height + d.delta.dy).clamp(40.0, 1800.0);
              onUpdate(item.copyWith(height: nh));
            },
            child: Center(
              child: Container(
                width: 24,
                height: 8,
                decoration: BoxDecoration(
                  color: const Color(0xFF047857),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
              ),
            ),
          ),
        ),

        // Bottom-right corner uniform resize handle
        Positioned(
          left: item.x + item.width - 16,
          top: item.y + item.height - 16,
          width: 32,
          height: 32,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => onInteractionStart(),
            onPanUpdate: (d) {
              final double ratio =
                  item.height > 0 ? item.width / item.height : 1.0;
              final double delta = math.max(d.delta.dx, d.delta.dy * ratio);
              final double nw = (item.width + delta).clamp(48.0, 1800.0);
              final double nh = (nw / math.max(0.1, ratio)).clamp(48.0, 1800.0);
              onUpdate(item.copyWith(width: nw, height: nh));
            },
            child: Center(
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: const Color(0xFF047857),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.25),
                      blurRadius: 4,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.open_in_full_rounded,
                  size: 12,
                  color: Colors.white,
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
                    icon: Icons.crop_rounded,
                    tooltip: strings.whiteboardEditImage,
                    onTap: onEditCrop,
                  ),
                  _OverlayMiniBtn(
                    icon: Icons.copy_rounded,
                    tooltip: strings.whiteboardDuplicateImage,
                    onTap: onDuplicate,
                  ),
                  _OverlayMiniBtn(
                    icon: Icons.delete_rounded,
                    color: const Color(0xFFF87171),
                    tooltip: strings.whiteboardDeleteLabel,
                    onTap: onDelete,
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
                    onPressed: onDone,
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
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      padding: EdgeInsets.zero,
      tooltip: tooltip,
      icon: Icon(icon, size: 17, color: color),
      onPressed: onTap,
    );
  }
}
