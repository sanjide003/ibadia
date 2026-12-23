import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';

/// Opens the Color Studio dialog containing:
/// - Default preset swatches
/// - User-saved custom colors (persisted across sessions via caller callback)
/// - Interactive Hue / Saturation / Value spectrum sliders
/// - Hex code input (`#RRGGBB`) to add & reuse custom colors
Future<Color?> showPdfColorStudioDialog(
  BuildContext context, {
  required AppStrings strings,
  required Color currentColor,
  required List<int> savedColors,
  required ValueChanged<List<int>> onSavedColorsChanged,
}) async {
  const defaultPalette = <Color>[
    Color(0xFF111827), // Black
    Color(0xFFFFFFFF), // White
    Color(0xFFEF4444), // Red
    Color(0xFFDC2626), // Deep Red
    Color(0xFF047857), // Emerald
    Color(0xFF059669), // Green
    Color(0xFF2563EB), // Blue
    Color(0xFF0284C7), // Sky Blue
    Color(0xFF7C3AED), // Violet
    Color(0xFFDB2777), // Pink
    Color(0xFFF59E0B), // Amber
    Color(0xFFFACC15), // Yellow
    Color(0xFFEA580C), // Orange
    Color(0xFF6B7280), // Slate
  ];

  HSVColor hsv = HSVColor.fromColor(currentColor);
  final localSaved = List<int>.from(savedColors);
  String toHex(Color c) {
    final rgb = c.toARGB32() & 0xFFFFFF;
    return '#${rgb.toRadixString(16).toUpperCase().padLeft(6, '0')}';
  }

  final hexCtrl = TextEditingController(text: toHex(currentColor));
  String? hexError;

  final chosen = await showDialog<Color>(
    context: context,
    builder: (ctx) {
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final primary = AppBranding.headerColor(isDark: isDark);
      return StatefulBuilder(
        builder: (ctx, setLocal) {
          final active = hsv.toColor();

          void setColor(Color c, {bool updateHex = true}) {
            setLocal(() {
              hsv = HSVColor.fromColor(c);
              hexError = null;
              if (updateHex) hexCtrl.text = toHex(c);
            });
          }

          Color? parseHex(String raw) {
            final clean = raw.trim().replaceFirst('#', '');
            if (clean.length != 6) return null;
            final val = int.tryParse(clean, radix: 16);
            if (val == null) return null;
            return Color(0xFF000000 | val);
          }

          void addCurrentToSaved() {
            final argb = active.toARGB32();
            if (!localSaved.contains(argb)) {
              setLocal(() {
                localSaved.insert(0, argb);
                if (localSaved.length > 24) localSaved.removeLast();
              });
              onSavedColorsChanged(List<int>.from(localSaved));
            }
          }

          return Directionality(
            textDirection: strings.textDirection,
            child: AlertDialog(
              titlePadding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
              contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              title: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: active,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.grey.withValues(alpha: 0.6),
                        width: 1.4,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      strings.pdfColorStudioTitle,
                      style: const TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.pdfDefaultColorsLabel,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final c in defaultPalette)
                          _ColorSwatchCircle(
                            color: c,
                            selected:
                                (active.toARGB32() & 0xFFFFFF) ==
                                    (c.toARGB32() & 0xFFFFFF),
                            onTap: () => setColor(c),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      strings.pdfSavedColorsLabel,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (localSaved.isEmpty)
                      Text(
                        '—',
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final argb in localSaved)
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                _ColorSwatchCircle(
                                  color: Color(argb),
                                  selected:
                                      (active.toARGB32() & 0xFFFFFF) ==
                                          (argb & 0xFFFFFF),
                                  onTap: () => setColor(Color(argb)),
                                ),
                                Positioned(
                                  top: -5,
                                  right: -5,
                                  child: InkWell(
                                    onTap: () {
                                      setLocal(() => localSaved.remove(argb));
                                      onSavedColorsChanged(
                                        List<int>.from(localSaved),
                                      );
                                    },
                                    child: Container(
                                      width: 16,
                                      height: 16,
                                      decoration: const BoxDecoration(
                                        color: Color(0xFFDC2626),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(
                                        Icons.close_rounded,
                                        size: 11,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    const SizedBox(height: 16),
                    // Hue Spectrum Slider
                    _GradientSliderBar(
                      label: 'H',
                      value: hsv.hue / 360.0,
                      colors: const [
                        Color(0xFFFF0000),
                        Color(0xFFFFFF00),
                        Color(0xFF00FF00),
                        Color(0xFF00FFFF),
                        Color(0xFF0000FF),
                        Color(0xFFFF00FF),
                        Color(0xFFFF0000),
                      ],
                      onChanged: (v) {
                        final next = hsv.withHue((v * 360.0).clamp(0.0, 360.0));
                        setLocal(() {
                          hsv = next;
                          hexError = null;
                          hexCtrl.text = toHex(next.toColor());
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    // Saturation Slider
                    _GradientSliderBar(
                      label: 'S',
                      value: hsv.saturation,
                      colors: [
                        hsv.withSaturation(0.0).toColor(),
                        hsv.withSaturation(1.0).toColor(),
                      ],
                      onChanged: (v) {
                        final next = hsv.withSaturation(v.clamp(0.0, 1.0));
                        setLocal(() {
                          hsv = next;
                          hexError = null;
                          hexCtrl.text = toHex(next.toColor());
                        });
                      },
                    ),
                    const SizedBox(height: 10),
                    // Value / Brightness Slider
                    _GradientSliderBar(
                      label: 'V',
                      value: hsv.value,
                      colors: [
                        Colors.black,
                        hsv.withValue(1.0).toColor(),
                      ],
                      onChanged: (v) {
                        final next = hsv.withValue(v.clamp(0.0, 1.0));
                        setLocal(() {
                          hsv = next;
                          hexError = null;
                          hexCtrl.text = toHex(next.toColor());
                        });
                      },
                    ),
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: hexCtrl,
                            maxLength: 7,
                            textCapitalization: TextCapitalization.characters,
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'[#0-9a-fA-F]'),
                              ),
                            ],
                            decoration: InputDecoration(
                              isDense: true,
                              counterText: '',
                              labelText: strings.pdfHexColorLabel,
                              hintText: '#RRGGBB',
                              errorText: hexError,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            onChanged: (v) {
                              final parsed = parseHex(v);
                              if (parsed != null) {
                                setColor(parsed, updateHex: false);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 12,
                            ),
                          ),
                          onPressed: () {
                            final parsed = parseHex(hexCtrl.text);
                            if (parsed == null) {
                              setLocal(() => hexError = '#RRGGBB');
                              return;
                            }
                            setColor(parsed);
                            addCurrentToSaved();
                          },
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: Text(
                            strings.pdfAddCustomColor,
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(strings.anyFileCancel),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () {
                    final parsed = parseHex(hexCtrl.text);
                    Navigator.pop(ctx, parsed ?? active);
                  },
                  child: Text(strings.pdfApplyLabel),
                ),
              ],
            ),
          );
        },
      );
    },
  );
  hexCtrl.dispose();
  return chosen;
}

class _ColorSwatchCircle extends StatelessWidget {
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _ColorSwatchCircle({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isLight = color.computeLuminance() > 0.72;
    return InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected
                ? const Color(0xFF047857)
                : Colors.grey.withValues(alpha: isLight ? 0.55 : 0.25),
            width: selected ? 2.8 : 1.1,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: const Color(0xFF047857).withValues(alpha: 0.35),
                    blurRadius: 6,
                  ),
                ]
              : null,
        ),
        child: selected
            ? Icon(
                Icons.check_rounded,
                size: 16,
                color: isLight ? const Color(0xFF111827) : Colors.white,
              )
            : null,
      ),
    );
  }
}

class _GradientSliderBar extends StatelessWidget {
  final String label;
  final double value;
  final List<Color> colors;
  final ValueChanged<double> onChanged;

  const _GradientSliderBar({
    required this.label,
    required this.value,
    required this.colors,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 18,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
          ),
        ),
        Expanded(
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                height: 12,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  gradient: LinearGradient(colors: colors),
                  border: Border.all(
                    color: Colors.grey.withValues(alpha: 0.35),
                    width: 0.8,
                  ),
                ),
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 12,
                  activeTrackColor: Colors.transparent,
                  inactiveTrackColor: Colors.transparent,
                  thumbColor: Colors.white,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 9,
                    elevation: 2,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 15,
                  ),
                ),
                child: Slider(
                  value: value.clamp(0.0, 1.0),
                  min: 0.0,
                  max: 1.0,
                  onChanged: onChanged,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Visual multi-stage stroke thickness control with exact numeric readout.
/// - Tapping the preview dot cycles through the stage presets.
/// - Tapping the numeric badge opens a direct numeric input + slider dialog.
class PdfStrokeSizeButton extends StatelessWidget {
  final AppStrings strings;
  final double sizePx;
  final bool isHighlighter;
  final Color activeColor;
  final ValueChanged<double> onChanged;

  static const List<double> penStages = [2, 4, 7, 11, 16, 22];
  static const List<double> highlighterStages = [10, 16, 22, 28, 36];

  const PdfStrokeSizeButton({
    super.key,
    required this.strings,
    required this.sizePx,
    required this.isHighlighter,
    required this.activeColor,
    required this.onChanged,
  });

  List<double> get _stages => isHighlighter ? highlighterStages : penStages;

  void _cycleStage() {
    final stages = _stages;
    int nextIdx = 0;
    for (int i = 0; i < stages.length; i++) {
      if (sizePx < stages[i] - 0.5) {
        nextIdx = i;
        break;
      }
      if (i == stages.length - 1) {
        nextIdx = 0;
      }
    }
    onChanged(stages[nextIdx]);
  }

  Future<void> _openExactDialog(BuildContext context) async {
    double draft = sizePx.clamp(1.0, 40.0);
    final ctrl = TextEditingController(text: draft.round().toString());
    final res = await showDialog<double>(
      context: context,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final primary = AppBranding.headerColor(isDark: isDark);
        return StatefulBuilder(
          builder: (ctx, setLocal) => Directionality(
            textDirection: strings.textDirection,
            child: AlertDialog(
              title: Text(strings.pdfStrokeSizeLabel),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 52,
                    child: Center(
                      child: Container(
                        width: draft.clamp(2.0, 40.0),
                        height: draft.clamp(2.0, 40.0),
                        decoration: BoxDecoration(
                          color: activeColor.withValues(
                            alpha: isHighlighter ? 0.45 : 1.0,
                          ),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.grey.withValues(alpha: 0.45),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: ctrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: strings.pdfStrokeSizeHint,
                      suffixText: 'px',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    onChanged: (v) {
                      final parsed = double.tryParse(v.trim());
                      if (parsed != null) {
                        setLocal(() => draft = parsed.clamp(1.0, 40.0));
                      }
                    },
                    onSubmitted: (_) {
                      final parsed = double.tryParse(ctrl.text.trim());
                      Navigator.pop(
                        ctx,
                        (parsed ?? draft).clamp(1.0, 40.0),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  Slider(
                    value: draft.clamp(1.0, 40.0),
                    min: 1.0,
                    max: 40.0,
                    divisions: 39,
                    label: '${draft.round()}',
                    activeColor: primary,
                    onChanged: (v) {
                      setLocal(() {
                        draft = v.roundToDouble();
                        ctrl.text = draft.round().toString();
                      });
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text(strings.anyFileCancel),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () {
                    final parsed = double.tryParse(ctrl.text.trim());
                    Navigator.pop(
                      ctx,
                      (parsed ?? draft).clamp(1.0, 40.0),
                    );
                  },
                  child: Text(strings.pdfApplyLabel),
                ),
              ],
            ),
          ),
        );
      },
    );
    ctrl.dispose();
    if (res != null) onChanged(res);
  }

  @override
  Widget build(BuildContext context) {
    final stages = _stages;
    final visualDot = (sizePx * (isHighlighter ? 0.52 : 0.95)).clamp(4.0, 18.0);
    final nearestStage = _nearestStageIndex(stages, sizePx);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white10,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: _cycleStage,
            child: Tooltip(
              message: strings.pdfStrokeSizeLabel,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 20,
                      height: 18,
                      child: Center(
                        child: Container(
                          width: visualDot,
                          height: visualDot,
                          decoration: BoxDecoration(
                            color: activeColor.computeLuminance() < 0.08
                                ? Colors.white
                                : activeColor.withValues(
                                    alpha: isHighlighter ? 0.72 : 1.0,
                                  ),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white70,
                              width: 0.9,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (int i = 0; i < stages.length; i++)
                          Container(
                            width: 3.2,
                            height: 3.2,
                            margin: const EdgeInsets.symmetric(horizontal: 0.9),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i == nearestStage
                                  ? const Color(0xFF6EE7B7)
                                  : Colors.white30,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 2),
          InkWell(
            borderRadius: BorderRadius.circular(7),
            onTap: () => _openExactDialog(context),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.white12,
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                '${sizePx.round()}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  int _nearestStageIndex(List<double> stages, double val) {
    int bestIdx = 0;
    double bestDiff = (val - stages[0]).abs();
    for (int i = 1; i < stages.length; i++) {
      final d = (val - stages[i]).abs();
      if (d < bestDiff) {
        bestDiff = d;
        bestIdx = i;
      }
    }
    return bestIdx;
  }
}
