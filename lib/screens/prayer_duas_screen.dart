import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../core/theme/app_typography.dart';
import '../data/prayer_duas_data.dart';
import '../models/adhkar_tasbih_model.dart';
import '../providers/islamic_features_providers.dart';
import '../providers/quran_providers.dart';
import '../services/prayer_duas_export_service.dart';
import '../widgets/ornate_marker_widgets.dart';
import '../widgets/tv_mode_widgets.dart';
import '../widgets/web_pwa_widgets.dart';

/// Pure-Arabic Download / Share / PDF / Text bottom sheet triggered exclusively
/// from the top AppBar header. Exports strictly the active screen's content
/// with zero translation or repeated-block toggles.
Future<void> _showPrayerDuasExportSheet({
  required BuildContext context,
  required WidgetRef ref,
  required AppStrings t,
  required bool isExporting,
  required void Function(bool exporting) setExporting,
  required List<PrayerDuaItem> exportItems,
  required String heading,
  required String? subtitle,
  required String baseFileName,
}) async {
  if (isExporting || exportItems.isEmpty) return;

  final isDark = Theme.of(context).brightness == Brightness.dark;
  final isSepia = ref.read(settingsProvider).themeMode == 'sepia';
  final sheetBg = AppBranding.cardColor(isDark: isDark, isSepia: isSepia);
  final effectiveLang = t.lang == 'ar' ? 'ar' : t.explanationLang;

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: sheetBg,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;

      Future<void> runAction({
        required bool isPdf,
        required bool isShare,
      }) async {
        Navigator.of(ctx).pop();

        if (!isPdf) {
          final text = PrayerDuasCatalog.exportPlainText(
            items: exportItems,
            heading: heading,
            lang: effectiveLang,
            includeCommon: false,
            includeMeaning: false,
          );
          if (isShare) {
            await PrayerDuasExportService.sharePlainText(
              items: exportItems,
              heading: heading,
              lang: effectiveLang,
              includeRepeatedCommon: false,
              includeMeanings: false,
            );
          } else {
            await Clipboard.setData(ClipboardData(text: text));
            if (!context.mounted) return;
            showTopForegroundNotice(
              context,
              message: t.prayerDuasCopiedNotice,
              textDirection: t.textDirection,
              icon: Icons.copy_rounded,
            );
          }
          return;
        }

        setExporting(true);
        showTopForegroundNotice(
          context,
          message: t.prayerDuasPreparingPdf,
          textDirection: t.textDirection,
          icon: Icons.picture_as_pdf_rounded,
        );

        try {
          if (isShare) {
            await PrayerDuasExportService.sharePdf(
              items: exportItems,
              bookletTitle: heading,
              bookletSubtitle: subtitle,
              baseFileName: baseFileName,
              lang: effectiveLang,
              includeRepeatedCommon: false,
              includeMeanings: false,
              showCommonReferenceOnceWhenOmitted: false,
            );
          } else {
            final saved = await PrayerDuasExportService.downloadPdf(
              items: exportItems,
              bookletTitle: heading,
              bookletSubtitle: subtitle,
              baseFileName: baseFileName,
              lang: effectiveLang,
              includeRepeatedCommon: false,
              includeMeanings: false,
              showCommonReferenceOnceWhenOmitted: false,
            );
            if (!context.mounted) return;
            if (saved) {
              showTopForegroundNotice(
                context,
                message: t.prayerDuasPdfSavedNotice,
                textDirection: t.textDirection,
                icon: Icons.check_circle_rounded,
              );
            }
          }
        } catch (_) {
          if (!context.mounted) return;
          showTopForegroundNotice(
            context,
            message: t.prayerDuasPdfFailedNotice,
            textDirection: t.textDirection,
            isError: true,
            icon: Icons.error_outline_rounded,
          );
        } finally {
          setExporting(false);
        }
      }

      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: cs.onSurface.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Icon(
                    Icons.file_download_outlined,
                    color: isDark
                        ? AppBranding.accentGold
                        : AppBranding.primaryEmerald,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      t.prayerDuasExportSheetTitle,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        color: cs.onSurface,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                heading,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface.withValues(alpha: 0.65),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppBranding.primaryEmerald,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () =>
                          unawaited(runAction(isPdf: true, isShare: false)),
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: Text(t.prayerDuasDownloadPdf),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () =>
                          unawaited(runAction(isPdf: true, isShare: true)),
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                      label: Text(t.prayerDuasSharePdf),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () =>
                          unawaited(runAction(isPdf: false, isShare: true)),
                      icon: const Icon(Icons.share_rounded, size: 18),
                      label: Text(t.prayerDuasShareText),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () =>
                          unawaited(runAction(isPdf: false, isShare: false)),
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      label: Text(t.prayerDuasCopyText),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Top-level **5 Prayers** hub listing strictly 3 clean sections:
/// **Inside Salah**, **After Salah**, and **5 Daily Prayers**.
class PrayerDuasScreen extends ConsumerStatefulWidget {
  const PrayerDuasScreen({super.key});

  @override
  ConsumerState<PrayerDuasScreen> createState() => _PrayerDuasScreenState();
}

class _PrayerDuasScreenState extends ConsumerState<PrayerDuasScreen> {
  bool _isExporting = false;

  void _openSection(PrayerDuaSection section) {
    if (section == PrayerDuaSection.fivePrayers) {
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => const FivePrayersListScreen(),
        ),
      );
      return;
    }
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PrayerDuasSectionReaderScreen(section: section),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final t = ref.watch(stringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSepia = settings.themeMode == 'sepia';

    final canvasBg = AppBranding.canvasColor(isDark: isDark, isSepia: isSepia);
    final cardBg = AppBranding.cardColor(isDark: isDark, isSepia: isSepia);
    final cardBorder =
        AppBranding.cardBorderColor(isDark: isDark, isSepia: isSepia);
    final headerBg = AppBranding.headerColor(isDark: isDark);

    final double hPad = responsivePageHorizontalPadding(
      context,
      tvModeEnabled: settings.tvModeEnabled,
      normalMaxWidth: 780,
      minPad: 16,
    );

    final rows = [
      (
        section: PrayerDuaSection.insideSalah,
        icon: Icons.self_improvement_rounded,
        accent: const Color(0xFF0F766E),
        subtitle:
            t.adhkarItemsCountLabel(PrayerDuasCatalog.insideSalahItems.length),
      ),
      (
        section: PrayerDuaSection.afterSalah,
        icon: Icons.repeat_rounded,
        accent: const Color(0xFF1D4ED8),
        subtitle:
            '${t.adhkarItemsCountLabel(PrayerDuasCatalog.afterSalahItems.length)} • ${t.prayerDuasCountableHint}',
      ),
      (
        section: PrayerDuaSection.fivePrayers,
        icon: Icons.mosque_rounded,
        accent: const Color(0xFFD97706),
        subtitle: t.prayerDuasSharedSubtitle,
      ),
    ];

    return NoTextScaling(
      child: Directionality(
        textDirection: t.textDirection,
        child: Scaffold(
          backgroundColor: canvasBg,
          appBar: AppBar(
            backgroundColor: headerBg,
            foregroundColor: Colors.white,
            elevation: 0,
            titleSpacing: 4,
            title: Text(
              t.prayerDuasScreenTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            actions: [
              const TvModeActionButton(compact: true),
              IconButton(
                tooltip: t.prayerDuasExportSheetTitle,
                onPressed: _isExporting
                    ? null
                    : () => unawaited(
                          _showPrayerDuasExportSheet(
                            context: context,
                            ref: ref,
                            t: t,
                            isExporting: _isExporting,
                            setExporting: (v) {
                              if (mounted) setState(() => _isExporting = v);
                            },
                            exportItems: PrayerDuasCatalog.allItems,
                            heading: t.prayerDuasScreenTitle,
                            subtitle: t.prayerDuasSubtitle,
                            baseFileName: 'ibadia_5_prayers_booklet',
                          ),
                        ),
                icon: _isExporting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.file_download_outlined),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: ListView.separated(
            padding: EdgeInsets.fromLTRB(hPad, 18, hPad, 28),
            itemCount: rows.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (ctx, idx) {
              final row = rows[idx];
              return _NavigationListCard(
                title: PrayerDuasCatalog.sectionTitle(row.section, t.lang),
                arabicTitle: PrayerDuasCatalog.sectionArabicTitle(row.section),
                subtitle: row.subtitle,
                icon: row.icon,
                accent: row.accent,
                cardBg: cardBg,
                cardBorder: cardBorder,
                isDark: isDark,
                onTap: () => _openSection(row.section),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// **5 Daily Prayers** vertical picker listing strictly 6 clean rows:
/// **Common Opening & Closing** (1 row opening strictly Opening & Closing) +
/// **Subh, Dhuhr, Asr, Maghrib, Isha**.
///
/// Header export bundles **Common Opening & Closing (once) + all 5 daily prayers**.
class FivePrayersListScreen extends ConsumerStatefulWidget {
  const FivePrayersListScreen({super.key});

  @override
  ConsumerState<FivePrayersListScreen> createState() =>
      _FivePrayersListScreenState();
}

class _FivePrayersListScreenState extends ConsumerState<FivePrayersListScreen> {
  bool _isExporting = false;

  static IconData _prayerIcon(DailyPrayerSlot slot) {
    switch (slot) {
      case DailyPrayerSlot.subh:
        return Icons.wb_twilight_rounded;
      case DailyPrayerSlot.dhuhr:
        return Icons.wb_sunny_rounded;
      case DailyPrayerSlot.asr:
        return Icons.light_mode_rounded;
      case DailyPrayerSlot.maghrib:
        return Icons.nights_stay_outlined;
      case DailyPrayerSlot.isha:
        return Icons.dark_mode_rounded;
    }
  }

  static Color _prayerAccent(DailyPrayerSlot slot) {
    switch (slot) {
      case DailyPrayerSlot.subh:
        return const Color(0xFF0284C7);
      case DailyPrayerSlot.dhuhr:
        return const Color(0xFFD97706);
      case DailyPrayerSlot.asr:
        return const Color(0xFFEA580C);
      case DailyPrayerSlot.maghrib:
        return const Color(0xFFB91C1C);
      case DailyPrayerSlot.isha:
        return const Color(0xFF4338CA);
    }
  }

  void _openCommonPair() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => const PrayerDuasSectionReaderScreen(
          section: PrayerDuaSection.commonBookends,
        ),
      ),
    );
  }

  void _openPrayer(DailyPrayerSlot slot) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PrayerDuasSectionReaderScreen(
          section: PrayerDuaSection.fivePrayers,
          prayerSlot: slot,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final t = ref.watch(stringsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSepia = settings.themeMode == 'sepia';

    final canvasBg = AppBranding.canvasColor(isDark: isDark, isSepia: isSepia);
    final cardBg = AppBranding.cardColor(isDark: isDark, isSepia: isSepia);
    final cardBorder =
        AppBranding.cardBorderColor(isDark: isDark, isSepia: isSepia);
    final headerBg = AppBranding.headerColor(isDark: isDark);

    final double hPad = responsivePageHorizontalPadding(
      context,
      tvModeEnabled: settings.tvModeEnabled,
      normalMaxWidth: 780,
      minPad: 16,
    );

    final prayers = PrayerDuasCatalog.fiveDailyPrayerItems;

    return NoTextScaling(
      child: Directionality(
        textDirection: t.textDirection,
        child: Scaffold(
          backgroundColor: canvasBg,
          appBar: AppBar(
            backgroundColor: headerBg,
            foregroundColor: Colors.white,
            elevation: 0,
            titleSpacing: 4,
            title: Text(
              t.prayerDuasFiveListTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
            actions: [
              const TvModeActionButton(compact: true),
              IconButton(
                tooltip: t.prayerDuasExportSheetTitle,
                onPressed: _isExporting
                    ? null
                    : () => unawaited(
                          _showPrayerDuasExportSheet(
                            context: context,
                            ref: ref,
                            t: t,
                            isExporting: _isExporting,
                            setExporting: (v) {
                              if (mounted) setState(() => _isExporting = v);
                            },
                            exportItems:
                                PrayerDuasCatalog.fiveDailyWithCommonItems,
                            heading: t.prayerDuasFiveListTitle,
                            subtitle: t.prayerDuasSharedSubtitle,
                            baseFileName: 'ibadia_five_daily_prayers',
                          ),
                        ),
                icon: _isExporting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.file_download_outlined),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: ListView.separated(
            padding: EdgeInsets.fromLTRB(hPad, 18, hPad, 28),
            itemCount: 1 + prayers.length,
            separatorBuilder: (_, __) => const SizedBox(height: 11),
            itemBuilder: (ctx, idx) {
              if (idx == 0) {
                return _NavigationListCard(
                  title: t.prayerDuasCommonPairTitle,
                  arabicTitle: PrayerDuasCatalog.sectionArabicTitle(
                    PrayerDuaSection.commonBookends,
                  ),
                  subtitle: t.prayerDuasCommonPairSubtitle,
                  icon: Icons.menu_book_rounded,
                  accent: AppBranding.primaryEmerald,
                  cardBg: cardBg,
                  cardBorder: cardBorder,
                  isDark: isDark,
                  onTap: _openCommonPair,
                );
              }
              final item = prayers[idx - 1];
              final slot = item.prayerSlot!;
              return _NavigationListCard(
                title: PrayerDuasCatalog.prayerShortLabel(slot, t.lang),
                arabicTitle: item.titleAr,
                subtitle: item.titleFor(t.lang),
                icon: _prayerIcon(slot),
                accent: _prayerAccent(slot),
                cardBg: cardBg,
                cardBorder: cardBorder,
                isDark: isDark,
                onTap: () => _openPrayer(slot),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Pure, distraction-free Arabic reading screen for **Inside Salah**,
/// **After Salah**, **Common Opening & Closing** (2 cards), or any single
/// daily prayer (**Subh, Dhuhr, Asr, Maghrib, Isha**).
///
/// Zero translations, zero repeated-block switches, zero heart icons, and zero
/// card-footer export rows. All Download/Share/PDF/Text actions live exclusively
/// in the top AppBar header and export strictly this screen's content.
class PrayerDuasSectionReaderScreen extends ConsumerStatefulWidget {
  final PrayerDuaSection section;
  final DailyPrayerSlot? prayerSlot;

  const PrayerDuasSectionReaderScreen({
    super.key,
    required this.section,
    this.prayerSlot,
  });

  @override
  ConsumerState<PrayerDuasSectionReaderScreen> createState() =>
      _PrayerDuasSectionReaderScreenState();
}

class _PrayerDuasSectionReaderScreenState
    extends ConsumerState<PrayerDuasSectionReaderScreen> {
  bool _isExporting = false;

  List<PrayerDuaItem> _visibleItems() {
    final items = PrayerDuasCatalog.itemsForSection(widget.section);
    if (widget.section == PrayerDuaSection.fivePrayers &&
        widget.prayerSlot != null) {
      return items
          .where((e) => e.prayerSlot == widget.prayerSlot)
          .toList(growable: false);
    }
    return items;
  }

  Future<void> _incrementCountable(PrayerDuaItem item) async {
    final notifier = ref.read(adhkarProvider.notifier);
    final wrapper = AdhkarEntry(
      id: item.id,
      kind: item.section == PrayerDuaSection.afterSalah ? 'dhikr' : 'dua',
      category: 'after_five_prayers',
      titleEn: item.titleEn,
      titleMl: item.titleMl,
      arabic: item.arabic,
      translationEn: item.translationEn,
      translationMl: item.translationMl,
      reference: item.reference,
      targetCount: item.targetCount,
    );
    final justCompleted = await notifier.incrementEntry(wrapper);
    HapticFeedback.selectionClick();
    if (justCompleted) {
      HapticFeedback.mediumImpact();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final t = ref.watch(stringsProvider);
    final adhkarState = ref.watch(adhkarProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSepia = settings.themeMode == 'sepia';

    final canvasBg = AppBranding.canvasColor(isDark: isDark, isSepia: isSepia);
    final cardBg = AppBranding.cardColor(isDark: isDark, isSepia: isSepia);
    final cardBorder =
        AppBranding.cardBorderColor(isDark: isDark, isSepia: isSepia);
    final headerBg = AppBranding.headerColor(isDark: isDark);

    final arabicFontSize = AppTypography.readingArabicPx(settings);
    final bodyScale = AppTypography.unifiedScale(settings);
    final visibleItems = _visibleItems();
    final isFiveSection = widget.section == PrayerDuaSection.fivePrayers;
    final isCommonPair = widget.section == PrayerDuaSection.commonBookends;
    final isSinglePrayer = isFiveSection && widget.prayerSlot != null;

    final String appBarTitle = isSinglePrayer
        ? visibleItems.first.titleFor(t.lang)
        : (isCommonPair
            ? t.prayerDuasCommonPairTitle
            : PrayerDuasCatalog.sectionTitle(widget.section, t.lang));

    final String exportFileName = isSinglePrayer
        ? visibleItems.first.id
        : 'ibadia_${widget.section.name}';

    final double hPad = responsivePageHorizontalPadding(
      context,
      tvModeEnabled: settings.tvModeEnabled,
      normalMaxWidth: 860,
      minPad: 14,
    );

    return NoTextScaling(
      child: Directionality(
        textDirection: t.textDirection,
        child: Scaffold(
          backgroundColor: canvasBg,
          appBar: AppBar(
            backgroundColor: headerBg,
            foregroundColor: Colors.white,
            elevation: 0,
            titleSpacing: 4,
            title: Text(
              appBarTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            actions: [
              const AppBarFontSizeControls(),
              const TvModeActionButton(compact: true),
              IconButton(
                tooltip: t.prayerDuasExportSheetTitle,
                onPressed: _isExporting
                    ? null
                    : () => unawaited(
                          _showPrayerDuasExportSheet(
                            context: context,
                            ref: ref,
                            t: t,
                            isExporting: _isExporting,
                            setExporting: (v) {
                              if (mounted) setState(() => _isExporting = v);
                            },
                            exportItems: visibleItems,
                            heading: appBarTitle,
                            subtitle: isSinglePrayer
                                ? t.prayerDuasFiveListTitle
                                : null,
                            baseFileName: exportFileName,
                          ),
                        ),
                icon: _isExporting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.file_download_outlined),
              ),
              const SizedBox(width: 4),
            ],
          ),
          body: ListView.builder(
            padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 28),
            itemCount: visibleItems.length,
            itemBuilder: (ctx, idx) {
              final item = visibleItems[idx];
              final count = adhkarState.countsById[item.id] ?? 0;

              return Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: _PureArabicDuaCard(
                  key: ValueKey(item.id),
                  item: item,
                  t: t,
                  cardBg: cardBg,
                  cardBorder: cardBorder,
                  isDark: isDark,
                  arabicFontSize: arabicFontSize,
                  bodyScale: bodyScale,
                  currentCount: count,
                  centerHeading: isFiveSection || isCommonPair,
                  onIncrementCount: item.targetCount > 1
                      ? () => unawaited(_incrementCountable(item))
                      : null,
                  onResetCount: item.targetCount > 1 && count > 0
                      ? () =>
                          ref.read(adhkarProvider.notifier).resetEntry(item.id)
                      : null,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _NavigationListCard extends StatelessWidget {
  final String title;
  final String arabicTitle;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final Color cardBg;
  final Color cardBorder;
  final bool isDark;
  final VoidCallback onTap;

  const _NavigationListCard({
    required this.title,
    required this.arabicTitle,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.cardBg,
    required this.cardBorder,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tint = isDark ? AppBranding.accentGold : accent;

    return Material(
      color: cardBg,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: cardBorder),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.035),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: isDark ? 0.18 : 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 22, color: tint),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15.2,
                        fontWeight: FontWeight.w800,
                        color: cs.onSurface,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      arabicTitle,
                      textDirection: TextDirection.rtl,
                      style: TextStyle(
                        fontFamily: 'AmiriQuran',
                        fontFamilyFallback: const ['Amiri', 'NotoSansArabic'],
                        fontSize: 15.5,
                        color: isDark
                            ? const Color(0xFFFDE68A)
                            : const Color(0xFF991B1B),
                        height: 1.32,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface.withValues(alpha: 0.62),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                color: cs.onSurface.withValues(alpha: 0.45),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PureArabicDuaCard extends StatelessWidget {
  final PrayerDuaItem item;
  final AppStrings t;
  final Color cardBg;
  final Color cardBorder;
  final bool isDark;
  final double arabicFontSize;
  final double bodyScale;
  final int currentCount;
  final bool centerHeading;
  final VoidCallback? onIncrementCount;
  final VoidCallback? onResetCount;

  const _PureArabicDuaCard({
    super.key,
    required this.item,
    required this.t,
    required this.cardBg,
    required this.cardBorder,
    required this.isDark,
    required this.arabicFontSize,
    required this.bodyScale,
    required this.currentCount,
    required this.centerHeading,
    required this.onIncrementCount,
    required this.onResetCount,
  });

  @override
  Widget build(BuildContext context) {
    final bool isCountable = item.targetCount > 1;
    final bool isDone = isCountable && currentCount >= item.targetCount;
    final Color ornamentColor =
        isDark ? AppBranding.accentGold : const Color(0xFFD97706);

    final arabicStyle = TextStyle(
      fontFamily: 'AmiriQuran',
      fontFamilyFallback: const ['Amiri', 'NotoSansArabic'],
      fontSize: arabicFontSize,
      height: 2.02,
      color: isDone
          ? AppBranding.primaryEmerald
          : (isDark ? const Color(0xFFF3F4F6) : const Color(0xFF111827)),
    );

    final Color headingColor =
        isDark ? const Color(0xFFFDE68A) : const Color(0xFF991B1B);

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isDone
              ? AppBranding.primaryEmerald.withValues(alpha: 0.65)
              : cardBorder,
          width: isDone ? 1.4 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.18 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (centerHeading) ...[
              Text(
                item.titleFor(t.lang),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppTypography.scaled(16.0, bodyScale),
                  fontWeight: FontWeight.w800,
                  color: headingColor,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 12),
            ] else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      item.titleFor(t.lang),
                      style: TextStyle(
                        fontSize: AppTypography.scaled(14.8, bodyScale),
                        fontWeight: FontWeight.w800,
                        color: headingColor,
                        height: 1.32,
                      ),
                    ),
                  ),
                  if (isCountable)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isDone
                            ? AppBranding.primaryEmerald
                            : AppBranding.primaryEmerald.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$currentCount / ${item.targetCount}',
                        style: TextStyle(
                          fontSize: 11.6,
                          fontWeight: FontWeight.w800,
                          color: isDone
                              ? Colors.white
                              : (isDark
                                  ? const Color(0xFF6EE7B7)
                                  : AppBranding.darkEmerald),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.025)
                    : const Color(0xFFFFFDF8),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: ornamentColor.withValues(alpha: isDark ? 0.28 : 0.34),
                ),
              ),
              child: _DuaArabicRichText(
                arabic: item.arabic,
                style: arabicStyle,
                ornamentColor: ornamentColor,
                textAlign: item.arabic.length < 40
                    ? TextAlign.center
                    : TextAlign.justify,
              ),
            ),
            if (isCountable) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: isDone
                            ? AppBranding.darkEmerald
                            : AppBranding.primaryEmerald,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 11),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: isDone ? null : onIncrementCount,
                      icon: Icon(
                        isDone
                            ? Icons.check_circle_rounded
                            : Icons.touch_app_rounded,
                        size: 18,
                      ),
                      label: Text(
                        isDone
                            ? t.prayerDuasCompleted
                            : '${t.prayerDuasTapToCount} ($currentCount/${item.targetCount})',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  if (onResetCount != null) ...[
                    const SizedBox(width: 8),
                    IconButton.outlined(
                      tooltip: t.prayerDuasResetCount,
                      onPressed: onResetCount,
                      icon: const Icon(Icons.refresh_rounded, size: 19),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DuaArabicRichText extends StatelessWidget {
  final String arabic;
  final TextStyle style;
  final Color ornamentColor;
  final TextAlign textAlign;

  const _DuaArabicRichText({
    required this.arabic,
    required this.style,
    required this.ornamentColor,
    required this.textAlign,
  });

  @override
  Widget build(BuildContext context) {
    final parts = arabic.split('۝');
    final double badgeSize = ((style.fontSize ?? 22.0) * 0.72).clamp(14.0, 26.0);
    final spans = <InlineSpan>[];

    for (int i = 0; i < parts.length; i++) {
      final chunk = parts[i];
      if (chunk.isNotEmpty) {
        spans.add(TextSpan(text: chunk, style: style));
      }
      if (i < parts.length - 1) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: OrnateDuaPauseBadge(
              size: badgeSize,
              ringColor: ornamentColor,
            ),
          ),
        );
      }
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: SelectableText.rich(
        TextSpan(children: spans),
        textAlign: textAlign,
      ),
    );
  }
}
