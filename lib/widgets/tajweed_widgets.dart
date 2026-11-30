import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/config/api_config.dart';
import '../core/l10n/app_strings.dart';
import '../data/tajweed_primer_data.dart';
import '../models/surah_model.dart';
import '../services/tajweed_engine.dart';

export '../services/tajweed_engine.dart';

List<InlineSpan> buildStaticTajweedSpans({
  required String arabicText,
  bool? isTaggedSource,
  required TextStyle baseStyle,
  required bool isDark,
  Color? backgroundColor,
}) {
  final tokens = TajweedEngine.tokenize(
    arabicText,
    isTaggedSource: isTaggedSource,
  );
  if (tokens.isEmpty) {
    return [
      TextSpan(
        text: arabicText,
        style: backgroundColor != null
            ? baseStyle.copyWith(backgroundColor: backgroundColor)
            : baseStyle,
      ),
    ];
  }

  final spans = <InlineSpan>[];
  for (final tok in tokens) {
    if (tok.rule == TajweedRule.none) {
      spans.add(
        TextSpan(
          text: tok.text,
          style: backgroundColor != null
              ? baseStyle.copyWith(backgroundColor: backgroundColor)
              : baseStyle,
        ),
      );
      continue;
    }

    final meta = TajweedEngine.metaForRule(tok.rule);
    if (meta == null) {
      spans.add(
        TextSpan(
          text: tok.text,
          style: backgroundColor != null
              ? baseStyle.copyWith(backgroundColor: backgroundColor)
              : baseStyle,
        ),
      );
      continue;
    }

    spans.add(
      TextSpan(
        text: tok.text,
        style: baseStyle.copyWith(
          color: meta.colorFor(isDark),
          backgroundColor: backgroundColor,
        ),
      ),
    );
  }
  return spans;
}

mixin TajweedRecognizerPool<T extends StatefulWidget> on State<T> {
  final List<TapGestureRecognizer> _recognizers = [];

  void resetRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  List<InlineSpan> buildTajweedSpans({
    required String arabicText,
    bool? isTaggedSource,
    required TextStyle baseStyle,
    required bool isDark,
    Color? backgroundColor,
    required void Function(TajweedRuleMeta meta, String sample) onRuleTap,
  }) {
    final tokens = TajweedEngine.tokenize(
      arabicText,
      isTaggedSource: isTaggedSource,
    );
    if (tokens.isEmpty) {
      return [
        TextSpan(
          text: arabicText,
          style: backgroundColor != null
              ? baseStyle.copyWith(backgroundColor: backgroundColor)
              : baseStyle,
        ),
      ];
    }

    final spans = <InlineSpan>[];
    for (final tok in tokens) {
      if (tok.rule == TajweedRule.none) {
        spans.add(
          TextSpan(
            text: tok.text,
            style: backgroundColor != null
                ? baseStyle.copyWith(backgroundColor: backgroundColor)
                : baseStyle,
          ),
        );
        continue;
      }

      final meta = TajweedEngine.metaForRule(tok.rule);
      if (meta == null) {
        spans.add(
          TextSpan(
            text: tok.text,
            style: backgroundColor != null
                ? baseStyle.copyWith(backgroundColor: backgroundColor)
                : baseStyle,
          ),
        );
        continue;
      }

      final rec = TapGestureRecognizer()
        ..onTap = () => onRuleTap(meta, tok.text);
      _recognizers.add(rec);

      spans.add(
        TextSpan(
          text: tok.text,
          recognizer: rec,
          style: baseStyle.copyWith(
            color: meta.colorFor(isDark),
            backgroundColor: backgroundColor,
          ),
        ),
      );
    }
    return spans;
  }

  @override
  void dispose() {
    resetRecognizers();
    super.dispose();
  }
}

class TajweedAyahRichText extends StatefulWidget {
  final String arabicText;
  final bool? isTaggedSource;
  final String endMarker;
  final TextStyle baseStyle;
  final TextStyle markerStyle;
  final AppStrings strings;
  final Color? backgroundColor;
  final SurahDetail? surahContext;

  const TajweedAyahRichText({
    super.key,
    required this.arabicText,
    this.isTaggedSource,
    required this.endMarker,
    required this.baseStyle,
    required this.markerStyle,
    required this.strings,
    this.backgroundColor,
    this.surahContext,
  });

  @override
  State<TajweedAyahRichText> createState() => _TajweedAyahRichTextState();
}

class _TajweedAyahRichTextState extends State<TajweedAyahRichText>
    with TajweedRecognizerPool<TajweedAyahRichText> {
  @override
  Widget build(BuildContext context) {
    resetRecognizers();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final t = widget.strings;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Text.rich(
        TextSpan(
          style: widget.baseStyle,
          children: [
            ...buildTajweedSpans(
              arabicText: widget.arabicText,
              isTaggedSource: widget.isTaggedSource,
              baseStyle: widget.baseStyle,
              isDark: isDark,
              backgroundColor: widget.backgroundColor,
              onRuleTap: (meta, sample) => showTajweedRuleInspectorSheet(
                context,
                meta: meta,
                tappedArabic: sample,
                surahContext: widget.surahContext,
                strings: t,
                onOpenFullGuide: () => showTajweedLegendSheet(
                  context,
                  strings: t,
                ),
              ),
            ),
            TextSpan(
              text: widget.endMarker,
              style: widget.backgroundColor != null
                  ? widget.markerStyle.copyWith(
                      backgroundColor: widget.backgroundColor,
                    )
                  : widget.markerStyle,
            ),
          ],
        ),
        textAlign: TextAlign.right,
      ),
    );
  }
}

/// Compact floating corner badge showing only Tajweed color dots + palette mark.
/// Tapping opens the full Tajweed Rules & Explanations sheet.
class TajweedCornerColorButton extends StatelessWidget {
  final AppStrings strings;

  const TajweedCornerColorButton({
    super.key,
    required this.strings,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final previewRules = TajweedEngine.legend.take(5).toList();

    return Tooltip(
      message: strings.tajweedGuideTitle,
      child: Material(
        color: (isDark ? const Color(0xFF161F1B) : Colors.white)
            .withValues(alpha: 0.92),
        elevation: 3,
        shadowColor: Colors.black.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () => showTajweedLegendSheet(context, strings: strings),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.palette_outlined, size: 14, color: cs.primary),
                const SizedBox(width: 5),
                for (int i = 0; i < previewRules.length; i++) ...[
                  if (i > 0) const SizedBox(width: 3),
                  Container(
                    width: 7.5,
                    height: 7.5,
                    decoration: BoxDecoration(
                      color: previewRules[i].colorFor(isDark),
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class TajweedLegendMiniBar extends StatelessWidget {
  final AppStrings strings;
  final ColorScheme cs;
  final Color cardBg;
  final Color cardBorder;
  final SurahDetail? surahContext;

  const TajweedLegendMiniBar({
    super.key,
    required this.strings,
    required this.cs,
    required this.cardBg,
    required this.cardBorder,
    this.surahContext,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final expLang = strings.explanationLang;

    return Material(
      color: cardBg,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: cardBorder),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            Icon(Icons.palette_outlined, size: 15, color: cs.primary),
            const SizedBox(width: 6),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: TajweedEngine.legend.map((meta) {
                    final color = meta.colorFor(isDark);
                    return Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => showTajweedRuleInspectorSheet(
                          context,
                          meta: meta,
                          surahContext: surahContext,
                          strings: strings,
                          onOpenFullGuide: () =>
                              showTajweedLegendSheet(context, strings: strings),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.11),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: color.withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: color,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                meta.titleFor(expLang).split('(').first.trim(),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: color,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ),
            const SizedBox(width: 6),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => showTajweedLegendSheet(context, strings: strings),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Text(
                  strings.tajweedLegendShort,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: cs.primary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showTajweedRuleInspectorSheet(
  BuildContext context, {
  required TajweedRuleMeta meta,
  String? tappedArabic,
  SurahDetail? surahContext,
  required AppStrings strings,
  VoidCallback? onOpenFullGuide,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: false,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _TajweedRuleInspectorSheet(
      meta: meta,
      tappedArabic: tappedArabic,
      surahContext: surahContext,
      strings: strings,
      onOpenFullGuide: onOpenFullGuide,
      onCloseSheet: () => Navigator.of(ctx).pop(),
    ),
  );
}

class _TajweedRuleInspectorSheet extends StatefulWidget {
  final TajweedRuleMeta meta;
  final String? tappedArabic;
  final SurahDetail? surahContext;
  final AppStrings strings;
  final VoidCallback? onOpenFullGuide;
  final VoidCallback onCloseSheet;

  const _TajweedRuleInspectorSheet({
    required this.meta,
    this.tappedArabic,
    this.surahContext,
    required this.strings,
    this.onOpenFullGuide,
    required this.onCloseSheet,
  });

  @override
  State<_TajweedRuleInspectorSheet> createState() =>
      _TajweedRuleInspectorSheetState();
}

class _TajweedRuleInspectorSheetState
    extends State<_TajweedRuleInspectorSheet> {
  static const double _collapsedSize = 0.48;
  static const double _expandedSize = 0.94;

  final DraggableScrollableController _sheetController =
      DraggableScrollableController();
  bool _isExpanded = false;

  late final List<AyahItem> _surahMatches;
  late final List<TajweedReferenceAyah> _curatedExamples;

  @override
  void initState() {
    super.initState();
    _sheetController.addListener(_onSheetMetricsChanged);

    final surah = widget.surahContext;
    if (surah != null) {
      _surahMatches = surah.ayahs
          .where(
            (a) => TajweedEngine.containsRule(
              a.tajweedSourceText,
              widget.meta.rule,
              isTaggedSource: a.tajweedTaggedText != null,
            ),
          )
          .toList();
    } else {
      _surahMatches = const [];
    }

    final matchedNums = _surahMatches.map((a) => a.numberInSurah).toSet();
    _curatedExamples = TajweedEngine.curatedExamplesFor(widget.meta.rule)
        .where(
          (ex) =>
              surah == null ||
              ex.surahNumber != surah.summary.number ||
              !matchedNums.contains(ex.ayahNumber),
        )
        .toList();
  }

  void _onSheetMetricsChanged() {
    if (!_sheetController.isAttached) return;
    final expandedNow = _sheetController.size >= 0.72;
    if (expandedNow != _isExpanded && mounted) {
      setState(() => _isExpanded = expandedNow);
    }
  }

  void _toggleExpand() {
    if (!_sheetController.isAttached) return;
    final target = _isExpanded ? _collapsedSize : _expandedSize;
    _sheetController.animateTo(
      target,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _sheetController.removeListener(_onSheetMetricsChanged);
    _sheetController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final meta = widget.meta;
    final t = widget.strings;
    final color = meta.colorFor(isDark);
    final cleanTapped =
        (widget.tappedArabic ?? '').replaceAll('\u200D', '').trim();
    final surah = widget.surahContext;
    final surahDisplayName = surah == null
        ? ''
        : (t.lang == 'ar'
            ? surah.summary.nameArabic
            : surah.summary.englishName);

    final arabicRefStyle = GoogleFonts.amiri(
      fontSize: 23,
      height: 1.95,
      color: cs.onSurface,
    );
    final arabicMarkerStyle = GoogleFonts.amiri(
      fontSize: 20,
      height: 1.95,
      fontWeight: FontWeight.w700,
      color: cs.primary,
    );

    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Directionality(
      textDirection: t.textDirection,
      child: DraggableScrollableSheet(
        controller: _sheetController,
        expand: false,
        initialChildSize: _collapsedSize,
        minChildSize: 0.34,
        maxChildSize: _expandedSize,
        snap: true,
        snapSizes: const [_collapsedSize, _expandedSize],
        builder: (_, scrollCtrl) {
          return ListView(
            controller: scrollCtrl,
            padding: EdgeInsets.fromLTRB(18, 10, 18, 28 + bottomInset),
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: cs.onSurfaceVariant.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      meta.titleFor(t.explanationLang),
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
              if (cleanTapped.isNotEmpty) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: color.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Text(
                      cleanTapped,
                      textDirection: TextDirection.rtl,
                      style: GoogleFonts.amiri(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: cs.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      meta.descriptionFor(t.explanationLang),
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.55,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          t.tajweedExamplesLabel,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            meta.sampleAr,
                            textDirection: TextDirection.rtl,
                            style: GoogleFonts.amiri(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              color: color,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (widget.onOpenFullGuide != null) ...[
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  onPressed: () {
                    widget.onCloseSheet();
                    widget.onOpenFullGuide!();
                  },
                  icon: const Icon(Icons.palette_outlined, size: 18),
                  label: Text(t.tajweedFullGuideBtn),
                ),
              ],
              const SizedBox(height: 10),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _toggleExpand,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: color.withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _isExpanded
                            ? Icons.keyboard_arrow_down_rounded
                            : Icons.keyboard_arrow_up_rounded,
                        size: 20,
                        color: color,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          t.tajweedPullUpHint,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: color,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.menu_book_rounded,
                        size: 16,
                        color: color.withValues(alpha: 0.85),
                      ),
                    ],
                  ),
                ),
              ),
              if (surah != null) ...[
                const SizedBox(height: 18),
                const Divider(height: 1),
                const SizedBox(height: 16),
                _ReferenceSectionHeader(
                  icon: Icons.auto_stories_rounded,
                  title: t.tajweedCurrentSurahMatchesTitle(
                    surahDisplayName,
                    _surahMatches.length,
                  ),
                  accent: color,
                ),
                const SizedBox(height: 10),
                if (_surahMatches.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: cs.outlineVariant.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      t.tajweedNoSurahMatches,
                      style: TextStyle(
                        fontSize: 13,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  )
                else
                  for (final ayah in _surahMatches)
                    _ReferenceAyahCard(
                      badgeLabel: '${surah.summary.number}:${ayah.numberInSurah}',
                      surahLabel: surahDisplayName,
                      arabicText: ayah.tajweedSourceText,
                      isTaggedSource: ayah.tajweedTaggedText != null,
                      endMarker: ApiConfig.ayahEndMarker(ayah.numberInSurah),
                      accent: color,
                      isDark: isDark,
                      arabicStyle: arabicRefStyle,
                      markerStyle: arabicMarkerStyle,
                    ),
              ],
              if (_curatedExamples.isNotEmpty) ...[
                const SizedBox(height: 18),
                if (surah == null) ...[
                  const Divider(height: 1),
                  const SizedBox(height: 16),
                ],
                _ReferenceSectionHeader(
                  icon: Icons.library_books_rounded,
                  title: t.tajweedMoreQuranExamplesTitle,
                  accent: color,
                ),
                const SizedBox(height: 10),
                for (final ex in _curatedExamples)
                  _ReferenceAyahCard(
                    badgeLabel: '${ex.surahNumber}:${ex.ayahNumber}',
                    surahLabel: t.lang == 'ar'
                        ? ex.surahNameAr
                        : '${ex.surahNameEn} · ${ex.surahNameAr}',
                    arabicText: ex.taggedText,
                    isTaggedSource: ex.isTaggedSource,
                    endMarker: ApiConfig.ayahEndMarker(ex.ayahNumber),
                    accent: color,
                    isDark: isDark,
                    arabicStyle: arabicRefStyle,
                    markerStyle: arabicMarkerStyle,
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _ReferenceSectionHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final Color accent;

  const _ReferenceSectionHeader({
    required this.icon,
    required this.title,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 17, color: accent),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
        ),
      ],
    );
  }
}

class _ReferenceAyahCard extends StatelessWidget {
  final String badgeLabel;
  final String surahLabel;
  final String arabicText;
  final bool? isTaggedSource;
  final String endMarker;
  final Color accent;
  final bool isDark;
  final TextStyle arabicStyle;
  final TextStyle markerStyle;

  const _ReferenceAyahCard({
    required this.badgeLabel,
    required this.surahLabel,
    required this.arabicText,
    required this.isTaggedSource,
    required this.endMarker,
    required this.accent,
    required this.isDark,
    required this.arabicStyle,
    required this.markerStyle,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: accent.withValues(alpha: 0.25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  badgeLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: accent,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  surahLabel,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Directionality(
            textDirection: TextDirection.rtl,
            child: Text.rich(
              TextSpan(
                style: arabicStyle,
                children: [
                  ...buildStaticTajweedSpans(
                    arabicText: arabicText,
                    isTaggedSource: isTaggedSource,
                    baseStyle: arabicStyle,
                    isDark: isDark,
                  ),
                  TextSpan(
                    text: endMarker,
                    style: markerStyle,
                  ),
                ],
              ),
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> showTajweedLegendSheet(
  BuildContext context, {
  required AppStrings strings,
  int initialTab = 0,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: false,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _TajweedGuideSheet(
      strings: strings,
      initialTab: initialTab,
    ),
  );
}

class _TajweedGuideSheet extends StatefulWidget {
  final AppStrings strings;
  final int initialTab;

  const _TajweedGuideSheet({
    required this.strings,
    this.initialTab = 0,
  });

  @override
  State<_TajweedGuideSheet> createState() => _TajweedGuideSheetState();
}

class _TajweedGuideSheetState extends State<_TajweedGuideSheet> {
  late int _activeTab;
  late Set<String> _expandedChapterIds;
  final Map<String, GlobalKey> _chapterKeys = {
    for (final c in TajweedPrimerData.chapters) c.id: GlobalKey(),
  };

  @override
  void initState() {
    super.initState();
    _activeTab = widget.initialTab.clamp(0, 1);
    _expandedChapterIds = {TajweedPrimerData.chapters.first.id};
  }

  bool get _allExpanded =>
      _expandedChapterIds.length == TajweedPrimerData.chapters.length;

  void _toggleExpandAll() {
    setState(() {
      if (_allExpanded) {
        _expandedChapterIds.clear();
      } else {
        _expandedChapterIds =
            TajweedPrimerData.chapters.map((c) => c.id).toSet();
      }
    });
  }

  void _toggleChapter(String id) {
    setState(() {
      if (_expandedChapterIds.contains(id)) {
        _expandedChapterIds.remove(id);
      } else {
        _expandedChapterIds.add(id);
      }
    });
  }

  void _jumpToChapter(String id) {
    setState(() {
      _expandedChapterIds.add(id);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _chapterKeys[id]?.currentContext;
      if (ctx != null && ctx.mounted) {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          alignment: 0.04,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cs = Theme.of(context).colorScheme;
    final t = widget.strings;
    final expLang = t.explanationLang;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Directionality(
      textDirection: t.textDirection,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.88,
        minChildSize: 0.50,
        maxChildSize: 0.96,
        snap: true,
        snapSizes: const [0.68, 0.88, 0.96],
        builder: (_, scrollCtrl) {
          return Column(
            children: [
              // Drag handle + Title + Dual Section Switcher
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: cs.onSurfaceVariant.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Icon(
                          Icons.auto_stories_rounded,
                          size: 20,
                          color: cs.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            t.tajweedGuideTitle,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: MaterialLocalizations.of(context)
                              .closeButtonTooltip,
                          onPressed: () => Navigator.of(context).pop(),
                          icon: const Icon(Icons.close_rounded),
                          visualDensity: VisualDensity.compact,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _GuideSectionTabCard(
                            selected: _activeTab == 0,
                            indexLabel: '1',
                            title: t.tajweedColorPaletteTab,
                            icon: Icons.palette_outlined,
                            accent: cs.primary,
                            isDark: isDark,
                            trailingDots: TajweedEngine.legend
                                .take(5)
                                .map((m) => m.colorFor(isDark))
                                .toList(),
                            onTap: () => setState(() => _activeTab = 0),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _GuideSectionTabCard(
                            selected: _activeTab == 1,
                            indexLabel: '2',
                            title: t.tajweedBriefGuideTab,
                            icon: Icons.menu_book_rounded,
                            accent: cs.primary,
                            isDark: isDark,
                            subtitle: expLang == 'ml'
                                ? 'ആമുഖം + 8 പാഠങ്ങൾ'
                                : 'Intro + 8 Lessons',
                            onTap: () => setState(() => _activeTab = 1),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: _activeTab == 0
                    ? _buildColorPaletteList(scrollCtrl, t, expLang, isDark, cs, bottomInset)
                    : _buildBriefGuideList(scrollCtrl, t, expLang, isDark, cs, bottomInset),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildColorPaletteList(
    ScrollController scrollCtrl,
    AppStrings t,
    String expLang,
    bool isDark,
    ColorScheme cs,
    double bottomInset,
  ) {
    return ListView.separated(
      controller: scrollCtrl,
      padding: EdgeInsets.fromLTRB(16, 12, 16, 28 + bottomInset),
      itemCount: TajweedEngine.legend.length + 1,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (ctx, idx) {
        if (idx == 0) {
          return Text(
            t.tajweedTapHint,
            style: TextStyle(
              fontSize: 12.5,
              color: cs.onSurfaceVariant,
            ),
          );
        }

        final meta = TajweedEngine.legend[idx - 1];
        final color = meta.colorFor(isDark);
        return Material(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => showTajweedRuleInspectorSheet(
              ctx,
              meta: meta,
              strings: t,
            ),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: color.withValues(alpha: 0.32),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          meta.titleFor(expLang),
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: color,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: color.withValues(alpha: 0.75),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      meta.sampleAr,
                      textDirection: TextDirection.rtl,
                      style: GoogleFonts.amiri(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    meta.descriptionFor(expLang),
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: cs.onSurface,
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

  Widget _buildBriefGuideList(
    ScrollController scrollCtrl,
    AppStrings t,
    String expLang,
    bool isDark,
    ColorScheme cs,
    double bottomInset,
  ) {
    final chapters = TajweedPrimerData.chapters;
    return ListView(
      controller: scrollCtrl,
      padding: EdgeInsets.fromLTRB(16, 12, 16, 32 + bottomInset),
      children: [
        // Top description + Expand/Collapse All button
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                t.tajweedBriefGuideSubtitle,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: cs.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 8),
            TextButton.icon(
              onPressed: _toggleExpandAll,
              icon: Icon(
                _allExpanded
                    ? Icons.unfold_less_rounded
                    : Icons.unfold_more_rounded,
                size: 17,
              ),
              label: Text(
                _allExpanded ? t.tajweedCollapseAll : t.tajweedExpandAll,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: TextButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        // Quick chapter jump strip
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: chapters.length,
            separatorBuilder: (_, __) => const SizedBox(width: 6),
            itemBuilder: (_, idx) {
              final ch = chapters[idx];
              final accent = ch.accentFor(isDark);
              final isOpen = _expandedChapterIds.contains(ch.id);
              return InkWell(
                borderRadius: BorderRadius.circular(9),
                onTap: () => _jumpToChapter(ch.id),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: isOpen
                        ? accent.withValues(alpha: 0.14)
                        : cs.surfaceContainerHighest.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(
                      color: isOpen
                          ? accent.withValues(alpha: 0.55)
                          : cs.outlineVariant.withValues(alpha: 0.5),
                    ),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    ch.badge.forLang(expLang),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isOpen ? accent : cs.onSurfaceVariant,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        for (final chapter in chapters) ...[
          _PrimerChapterCard(
            key: _chapterKeys[chapter.id],
            chapter: chapter,
            expanded: _expandedChapterIds.contains(chapter.id),
            expLang: expLang,
            strings: t,
            isDark: isDark,
            onToggle: () => _toggleChapter(chapter.id),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _GuideSectionTabCard extends StatelessWidget {
  final bool selected;
  final String indexLabel;
  final String title;
  final String? subtitle;
  final IconData icon;
  final Color accent;
  final bool isDark;
  final List<Color>? trailingDots;
  final VoidCallback onTap;

  const _GuideSectionTabCard({
    required this.selected,
    required this.indexLabel,
    required this.title,
    this.subtitle,
    required this.icon,
    required this.accent,
    required this.isDark,
    this.trailingDots,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = selected
        ? accent.withValues(alpha: isDark ? 0.22 : 0.12)
        : cs.surfaceContainerHighest.withValues(alpha: 0.35);
    final border = selected
        ? accent.withValues(alpha: 0.72)
        : cs.outlineVariant.withValues(alpha: 0.55);

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: border, width: selected ? 1.4 : 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 20,
                    height: 20,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selected
                          ? accent
                          : cs.onSurfaceVariant.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      indexLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: selected ? cs.onPrimary : cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: selected ? accent : cs.onSurface,
                      ),
                    ),
                  ),
                  Icon(
                    icon,
                    size: 16,
                    color: selected ? accent : cs.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: 5),
              if (trailingDots != null && trailingDots!.isNotEmpty)
                Row(
                  children: [
                    for (int i = 0; i < trailingDots!.length; i++) ...[
                      if (i > 0) const SizedBox(width: 4),
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: trailingDots![i],
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ],
                )
              else if (subtitle != null)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrimerChapterCard extends StatelessWidget {
  final TajweedPrimerChapter chapter;
  final bool expanded;
  final String expLang;
  final AppStrings strings;
  final bool isDark;
  final VoidCallback onToggle;

  const _PrimerChapterCard({
    super.key,
    required this.chapter,
    required this.expanded,
    required this.expLang,
    required this.strings,
    required this.isDark,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = chapter.accentFor(isDark);

    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: expanded
              ? accent.withValues(alpha: 0.55)
              : cs.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.vertical(
              top: const Radius.circular(15),
              bottom: Radius.circular(expanded ? 0 : 15),
            ),
            onTap: onToggle,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
              decoration: BoxDecoration(
                color: expanded
                    ? accent.withValues(alpha: isDark ? 0.14 : 0.08)
                    : Colors.transparent,
                borderRadius: BorderRadius.vertical(
                  top: const Radius.circular(14),
                  bottom: Radius.circular(expanded ? 0 : 14),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      chapter.badge.forLang(expLang),
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          chapter.title.forLang(expLang),
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: cs.onSurface,
                            height: 1.3,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          chapter.subtitle.forLang(expLang),
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: accent,
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (int i = 0; i < chapter.blocks.length; i++) ...[
                    if (i > 0) const SizedBox(height: 14),
                    _buildBlock(
                      context,
                      chapter.blocks[i],
                      accent,
                      expLang,
                      strings,
                      isDark,
                      cs,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBlock(
    BuildContext context,
    TajweedPrimerBlock block,
    Color accent,
    String expLang,
    AppStrings strings,
    bool isDark,
    ColorScheme cs,
  ) {
    if (block is TajweedParagraphBlock) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (block.heading != null) ...[
            Text(
              block.heading!.forLang(expLang),
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
            const SizedBox(height: 4),
          ],
          Text(
            block.body.forLang(expLang),
            style: TextStyle(
              fontSize: 13.5,
              height: 1.62,
              color: cs.onSurface,
            ),
          ),
        ],
      );
    }

    if (block is TajweedCalloutBlock) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: isDark ? 0.14 : 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: accent.withValues(alpha: 0.32)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.lightbulb_outline_rounded, size: 17, color: accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    block.title.forLang(expLang),
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (int i = 0; i < block.points.length; i++) ...[
              if (i > 0) const SizedBox(height: 5),
              Text(
                block.points[i].forLang(expLang),
                style: TextStyle(
                  fontSize: 13,
                  height: 1.52,
                  color: cs.onSurface,
                ),
              ),
            ],
          ],
        ),
      );
    }

    if (block is TajweedRuleGroupBlock) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            block.title.forLang(expLang),
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
              color: accent,
            ),
          ),
          const SizedBox(height: 8),
          for (int i = 0; i < block.items.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _PrimerRuleItemCard(
              item: block.items[i],
              accent: accent,
              expLang: expLang,
              isDark: isDark,
            ),
          ],
        ],
      );
    }

    if (block is TajweedMakharijTableBlock) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (block.caption != null) ...[
            Text(
              block.caption!.forLang(expLang),
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
            const SizedBox(height: 8),
          ],
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.65),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Container(
                  color: accent.withValues(alpha: isDark ? 0.22 : 0.12),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 52,
                        child: Text(
                          strings.tajweedLetterCol,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${strings.tajweedArticulationCol} · ${strings.tajweedExampleCol}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                for (int i = 0; i < block.rows.length; i++)
                  _buildMakharijRow(
                    block.rows[i],
                    i.isOdd,
                    accent,
                    expLang,
                    cs,
                  ),
              ],
            ),
          ),
        ],
      );
    }

    if (block is TajweedWaqfTableBlock) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (block.caption != null) ...[
            Text(
              block.caption!.forLang(expLang),
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
            const SizedBox(height: 8),
          ],
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.65),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Container(
                  color: accent.withValues(alpha: isDark ? 0.22 : 0.12),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 62,
                        child: Text(
                          strings.tajweedSignCol,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          strings.tajweedMeaningCol,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                for (int i = 0; i < block.rows.length; i++)
                  _buildWaqfRow(
                    block.rows[i],
                    i.isOdd,
                    accent,
                    expLang,
                    cs,
                  ),
              ],
            ),
          ),
        ],
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildMakharijRow(
    TajweedMakharijRow row,
    bool striped,
    Color accent,
    String expLang,
    ColorScheme cs,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: striped
            ? cs.surfaceContainerHighest.withValues(alpha: 0.28)
            : Colors.transparent,
        border: Border(
          top: BorderSide(
            color: cs.outlineVariant.withValues(alpha: 0.4),
            width: 0.6,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 52,
            padding: const EdgeInsets.symmetric(vertical: 4),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              row.letterAr,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.center,
              style: GoogleFonts.amiri(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  row.articulation.forLang(expLang),
                  style: TextStyle(
                    fontSize: 12.8,
                    height: 1.45,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    row.exampleAr,
                    textDirection: TextDirection.rtl,
                    style: GoogleFonts.amiri(
                      fontSize: 17.5,
                      fontWeight: FontWeight.w700,
                      color: cs.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWaqfRow(
    TajweedWaqfRow row,
    bool striped,
    Color accent,
    String expLang,
    ColorScheme cs,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: striped
            ? cs.surfaceContainerHighest.withValues(alpha: 0.28)
            : Colors.transparent,
        border: Border(
          top: BorderSide(
            color: cs.outlineVariant.withValues(alpha: 0.4),
            width: 0.6,
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 62,
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              row.symbolAr,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.center,
              style: GoogleFonts.amiri(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: accent,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  row.label.forLang(expLang),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  row.meaning.forLang(expLang),
                  style: TextStyle(
                    fontSize: 12.6,
                    height: 1.48,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PrimerRuleItemCard extends StatelessWidget {
  final TajweedRulePoint item;
  final Color accent;
  final String expLang;
  final bool isDark;

  const _PrimerRuleItemCard({
    required this.item,
    required this.accent,
    required this.expLang,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: cs.outlineVariant.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (item.label != null || item.badgeAr != null) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (item.label != null)
                  Expanded(
                    child: Text(
                      item.label!.forLang(expLang),
                      style: TextStyle(
                        fontSize: 13.2,
                        fontWeight: FontWeight.w800,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                if (item.badgeAr != null) ...[
                  if (item.label != null) const SizedBox(width: 8),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: isDark ? 0.18 : 0.11),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        item.badgeAr!,
                        textDirection: TextDirection.rtl,
                        style: GoogleFonts.amiri(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
          ],
          Text(
            item.description.forLang(expLang),
            style: TextStyle(
              fontSize: 13,
              height: 1.54,
              color: cs.onSurface,
            ),
          ),
          if (item.examplesAr.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final ex in item.examplesAr)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: accent.withValues(alpha: 0.28),
                      ),
                    ),
                    child: Text(
                      ex,
                      textDirection: TextDirection.rtl,
                      style: GoogleFonts.amiri(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
