import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';

/// Photo filter configuration shared between Whiteboard image layers and AnyFile Image Editor.
class WhiteboardImageFilter {
  final String presetId;
  final double brightness; // -1.0 .. 1.0
  final double contrast; // -1.0 .. 1.0
  final double saturation; // -1.0 .. 1.0
  final double warmth; // -1.0 .. 1.0
  final bool grayscale;

  const WhiteboardImageFilter({
    this.presetId = 'original',
    this.brightness = 0.0,
    this.contrast = 0.0,
    this.saturation = 0.0,
    this.warmth = 0.0,
    this.grayscale = false,
  });

  static const WhiteboardImageFilter original = WhiteboardImageFilter();

  static const List<String> presetIds = [
    'original',
    'bw',
    'docScan',
    'vivid',
    'warm',
    'cool',
    'sepia',
    'soft',
  ];

  static WhiteboardImageFilter fromPreset(String id) {
    switch (id) {
      case 'bw':
        return const WhiteboardImageFilter(
          presetId: 'bw',
          contrast: 0.14,
          grayscale: true,
        );
      case 'docScan':
        return const WhiteboardImageFilter(
          presetId: 'docScan',
          brightness: 0.10,
          contrast: 0.42,
          grayscale: true,
        );
      case 'vivid':
        return const WhiteboardImageFilter(
          presetId: 'vivid',
          contrast: 0.14,
          saturation: 0.42,
        );
      case 'warm':
        return const WhiteboardImageFilter(
          presetId: 'warm',
          brightness: 0.04,
          saturation: 0.12,
          warmth: 0.45,
        );
      case 'cool':
        return const WhiteboardImageFilter(
          presetId: 'cool',
          contrast: 0.06,
          warmth: -0.45,
        );
      case 'sepia':
        return const WhiteboardImageFilter(
          presetId: 'sepia',
          brightness: 0.02,
          contrast: 0.05,
          saturation: -0.55,
          warmth: 0.55,
        );
      case 'soft':
        return const WhiteboardImageFilter(
          presetId: 'soft',
          brightness: 0.08,
          contrast: -0.16,
          saturation: -0.15,
        );
      case 'original':
      default:
        return original;
    }
  }

  static String presetLabel(String id, AppStrings t) {
    switch (id) {
      case 'bw':
        return t.wbFilterBW;
      case 'docScan':
        return t.wbFilterDocScan;
      case 'vivid':
        return t.wbFilterVivid;
      case 'warm':
        return t.wbFilterWarm;
      case 'cool':
        return t.wbFilterCool;
      case 'sepia':
        return t.wbFilterSepia;
      case 'soft':
        return t.wbFilterSoft;
      case 'original':
      default:
        return t.wbFilterOriginal;
    }
  }

  bool get isIdentity =>
      !grayscale &&
      brightness.abs() < 0.001 &&
      contrast.abs() < 0.001 &&
      saturation.abs() < 0.001 &&
      warmth.abs() < 0.001;

  WhiteboardImageFilter copyWith({
    String? presetId,
    double? brightness,
    double? contrast,
    double? saturation,
    double? warmth,
    bool? grayscale,
  }) {
    return WhiteboardImageFilter(
      presetId: presetId ?? this.presetId,
      brightness: brightness ?? this.brightness,
      contrast: contrast ?? this.contrast,
      saturation: saturation ?? this.saturation,
      warmth: warmth ?? this.warmth,
      grayscale: grayscale ?? this.grayscale,
    );
  }

  bool equals(WhiteboardImageFilter other) =>
      presetId == other.presetId &&
      brightness == other.brightness &&
      contrast == other.contrast &&
      saturation == other.saturation &&
      warmth == other.warmth &&
      grayscale == other.grayscale;

  Map<String, dynamic> toJson() => {
        'filterPreset': presetId,
        'brightness': brightness,
        'contrast': contrast,
        'saturation': saturation,
        'warmth': warmth,
        'grayscale': grayscale,
      };

  factory WhiteboardImageFilter.fromJson(Map<String, dynamic> json) {
    return WhiteboardImageFilter(
      presetId: (json['filterPreset'] as String?) ?? 'original',
      brightness:
          ((json['brightness'] as num?) ?? 0.0).toDouble().clamp(-1.0, 1.0),
      contrast: ((json['contrast'] as num?) ?? 0.0).toDouble().clamp(-1.0, 1.0),
      saturation:
          ((json['saturation'] as num?) ?? 0.0).toDouble().clamp(-1.0, 1.0),
      warmth: ((json['warmth'] as num?) ?? 0.0).toDouble().clamp(-1.0, 1.0),
      grayscale: (json['grayscale'] as bool?) ?? false,
    );
  }

  /// Computes a 20-element 4x5 color matrix for [ui.ColorFilter.matrix].
  List<double> computeColorMatrix() {
    if (isIdentity) return _identityMatrix();

    List<double> mat = _identityMatrix();

    // 1. Saturation / Grayscale
    final double sat = grayscale ? 0.0 : (1.0 + saturation).clamp(0.0, 2.5);
    const double lumR = 0.2126;
    const double lumG = 0.7152;
    const double lumB = 0.0722;
    final double sr = (1 - sat) * lumR;
    final double sg = (1 - sat) * lumG;
    final double sb = (1 - sat) * lumB;
    mat = _mulColorMatrices(mat, [
      sr + sat, sg, sb, 0, 0,
      sr, sg + sat, sb, 0, 0,
      sr, sg, sb + sat, 0, 0,
      0, 0, 0, 1, 0,
    ]);

    // 2. Sepia tint for presetId == 'sepia'
    if (presetId == 'sepia') {
      mat = _mulColorMatrices(mat, [
        0.92, 0.24, 0.08, 0, 0,
        0.18, 0.84, 0.08, 0, 0,
        0.08, 0.16, 0.62, 0, 0,
        0, 0, 0, 1, 0,
      ]);
    }

    // 3. Warmth (red/blue channel shift)
    if (warmth.abs() > 0.001) {
      final double w = warmth * 26.0;
      mat = _mulColorMatrices(mat, [
        1, 0, 0, 0, w,
        0, 1, 0, 0, w * 0.2,
        0, 0, 1, 0, -w,
        0, 0, 0, 1, 0,
      ]);
    }

    // 4. Contrast
    if (contrast.abs() > 0.001) {
      final double c = (1.0 + contrast).clamp(0.2, 2.4);
      final double t = 128.0 * (1.0 - c);
      mat = _mulColorMatrices(mat, [
        c, 0, 0, 0, t,
        0, c, 0, 0, t,
        0, 0, c, 0, t,
        0, 0, 0, 1, 0,
      ]);
    }

    // 5. Brightness
    if (brightness.abs() > 0.001) {
      final double b = brightness * 95.0;
      mat = _mulColorMatrices(mat, [
        1, 0, 0, 0, b,
        0, 1, 0, 0, b,
        0, 0, 1, 0, b,
        0, 0, 0, 1, 0,
      ]);
    }

    return mat;
  }

  ui.ColorFilter? toColorFilter() {
    if (isIdentity) return null;
    return ui.ColorFilter.matrix(computeColorMatrix());
  }

  static List<double> _identityMatrix() => const [
        1, 0, 0, 0, 0,
        0, 1, 0, 0, 0,
        0, 0, 1, 0, 0,
        0, 0, 0, 1, 0,
      ];

  static List<double> _mulColorMatrices(List<double> b, List<double> a) {
    // Applies b first, then a.
    final out = List<double>.filled(20, 0.0);
    for (int row = 0; row < 4; row++) {
      for (int col = 0; col < 5; col++) {
        double sum = 0.0;
        for (int k = 0; k < 4; k++) {
          sum += a[row * 5 + k] * b[k * 5 + col];
        }
        if (col == 4) {
          sum += a[row * 5 + 4];
        }
        out[row * 5 + col] = sum;
      }
    }
    return out;
  }
}

/// Interactive dialog showing a live preview, preset filter strip (incl. B&W),
/// and manual adjustment sliders (Brightness, Contrast, Saturation, Warmth, Grayscale).
Future<WhiteboardImageFilter?> showImageFilterDialog(
  BuildContext context, {
  required AppStrings strings,
  required ui.Image image,
  required WhiteboardImageFilter initialFilter,
  double cropLeft = 0.0,
  double cropTop = 0.0,
  double cropRight = 1.0,
  double cropBottom = 1.0,
}) {
  return showDialog<WhiteboardImageFilter>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _ImageFilterDialog(
      strings: strings,
      image: image,
      initialFilter: initialFilter,
      cropLeft: cropLeft,
      cropTop: cropTop,
      cropRight: cropRight,
      cropBottom: cropBottom,
    ),
  );
}

class _ImageFilterDialog extends StatefulWidget {
  final AppStrings strings;
  final ui.Image image;
  final WhiteboardImageFilter initialFilter;
  final double cropLeft;
  final double cropTop;
  final double cropRight;
  final double cropBottom;

  const _ImageFilterDialog({
    required this.strings,
    required this.image,
    required this.initialFilter,
    required this.cropLeft,
    required this.cropTop,
    required this.cropRight,
    required this.cropBottom,
  });

  @override
  State<_ImageFilterDialog> createState() => _ImageFilterDialogState();
}

class _ImageFilterDialogState extends State<_ImageFilterDialog> {
  int _tab = 0; // 0 = Presets, 1 = Manual
  late WhiteboardImageFilter _filter;

  @override
  void initState() {
    super.initState();
    _filter = widget.initialFilter;
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final primary = AppBranding.headerColor(isDark: isDark);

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
                    Icon(Icons.auto_fix_high_rounded,
                        color: cs.primary, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        t.wbFiltersLabel,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: cs.onSurface,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () =>
                          setState(() => _filter = WhiteboardImageFilter.original),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(t.wbResetFilters),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),

              // Live filtered preview
              Expanded(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF0A0D0C)
                        : const Color(0xFFF1F5F3),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: cs.outlineVariant.withValues(alpha: 0.45),
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: CustomPaint(
                        painter: _FilteredCropPreviewPainter(
                          image: widget.image,
                          filter: _filter,
                          cropL: widget.cropLeft,
                          cropT: widget.cropTop,
                          cropR: widget.cropRight,
                          cropB: widget.cropBottom,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),

              // Mode toggle: Presets / Manual
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<int>(
                  segments: [
                    ButtonSegment<int>(
                      value: 0,
                      icon: const Icon(Icons.filter_vintage_rounded, size: 17),
                      label: Text(t.wbFilterPresetsTab),
                    ),
                    ButtonSegment<int>(
                      value: 1,
                      icon: const Icon(Icons.tune_rounded, size: 17),
                      label: Text(t.wbFilterManualTab),
                    ),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (s) => setState(() => _tab = s.first),
                ),
              ),
              const SizedBox(height: 10),

              if (_tab == 0)
                SizedBox(
                  height: 98,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    itemCount: WhiteboardImageFilter.presetIds.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (_, i) {
                      final pid = WhiteboardImageFilter.presetIds[i];
                      final preset = WhiteboardImageFilter.fromPreset(pid);
                      final selected = _filter.presetId == pid;
                      return GestureDetector(
                        onTap: () => setState(() => _filter = preset),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 68,
                              height: 68,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: selected
                                      ? cs.primary
                                      : cs.outlineVariant.withValues(alpha: 0.5),
                                  width: selected ? 2.5 : 1.0,
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: CustomPaint(
                                  painter: _FilteredCropPreviewPainter(
                                    image: widget.image,
                                    filter: preset,
                                    cropL: widget.cropLeft,
                                    cropT: widget.cropTop,
                                    cropR: widget.cropRight,
                                    cropB: widget.cropBottom,
                                    cover: true,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            SizedBox(
                              width: 72,
                              child: Text(
                                WhiteboardImageFilter.presetLabel(pid, t),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: selected
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: selected
                                      ? cs.primary
                                      : cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _FilterSlider(
                        label: t.wbBrightnessLabel,
                        value: _filter.brightness,
                        onChanged: (v) => setState(
                          () => _filter = _filter.copyWith(
                            presetId: 'custom',
                            brightness: v,
                          ),
                        ),
                      ),
                      _FilterSlider(
                        label: t.wbContrastLabel,
                        value: _filter.contrast,
                        onChanged: (v) => setState(
                          () => _filter = _filter.copyWith(
                            presetId: 'custom',
                            contrast: v,
                          ),
                        ),
                      ),
                      _FilterSlider(
                        label: t.wbSaturationLabel,
                        value: _filter.saturation,
                        onChanged: (v) => setState(
                          () => _filter = _filter.copyWith(
                            presetId: 'custom',
                            saturation: v,
                            grayscale: false,
                          ),
                        ),
                      ),
                      _FilterSlider(
                        label: t.wbWarmthLabel,
                        value: _filter.warmth,
                        onChanged: (v) => setState(
                          () => _filter = _filter.copyWith(
                            presetId: 'custom',
                            warmth: v,
                          ),
                        ),
                      ),
                      SwitchListTile.adaptive(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          t.wbGrayscaleToggle,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        value: _filter.grayscale,
                        onChanged: (val) => setState(
                          () => _filter = _filter.copyWith(
                            presetId: 'custom',
                            grayscale: val,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // Footer
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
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
                      onPressed: () => Navigator.pop(context, _filter),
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

class _FilterSlider extends StatelessWidget {
  final String label;
  final double value;
  final ValueChanged<double> onChanged;

  const _FilterSlider({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 36,
      child: Row(
        children: [
          SizedBox(
            width: 96,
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
              value: value.clamp(-1.0, 1.0),
              min: -1.0,
              max: 1.0,
              onChanged: onChanged,
            ),
          ),
          SizedBox(
            width: 40,
            child: Text(
              '${(value * 100).round()}',
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: cs.primary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FilteredCropPreviewPainter extends CustomPainter {
  final ui.Image image;
  final WhiteboardImageFilter filter;
  final double cropL;
  final double cropT;
  final double cropR;
  final double cropB;
  final bool cover;

  const _FilteredCropPreviewPainter({
    required this.image,
    required this.filter,
    required this.cropL,
    required this.cropT,
    required this.cropR,
    required this.cropB,
    this.cover = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final double iw = image.width.toDouble();
    final double ih = image.height.toDouble();
    final src = Rect.fromLTRB(
      cropL.clamp(0.0, 0.98) * iw,
      cropT.clamp(0.0, 0.98) * ih,
      cropR.clamp(cropL + 0.02, 1.0) * iw,
      cropB.clamp(cropT + 0.02, 1.0) * ih,
    );
    final srcAspect = src.width / (src.height > 0 ? src.height : 1.0);
    final dstAspect = size.width / (size.height > 0 ? size.height : 1.0);

    Rect dst;
    if (cover) {
      double dw = size.width;
      double dh = size.height;
      if (srcAspect > dstAspect) {
        dw = dh * srcAspect;
      } else {
        dh = dw / srcAspect;
      }
      dst = Rect.fromCenter(
        center: Offset(size.width / 2, size.height / 2),
        width: dw,
        height: dh,
      );
    } else {
      double dw = size.width;
      double dh = dw / srcAspect;
      if (dh > size.height) {
        dh = size.height;
        dw = dh * srcAspect;
      }
      dst = Rect.fromCenter(
        center: Offset(size.width / 2, size.height / 2),
        width: dw,
        height: dh,
      );
    }

    final paint = Paint()
      ..isAntiAlias = true
      ..filterQuality = FilterQuality.medium
      ..colorFilter = filter.toColorFilter();
    canvas.drawImageRect(image, src, dst, paint);
  }

  @override
  bool shouldRepaint(covariant _FilteredCropPreviewPainter old) =>
      old.image != image ||
      !old.filter.equals(filter) ||
      old.cropL != cropL ||
      old.cropT != cropT ||
      old.cropR != cropR ||
      old.cropB != cropB;
}
