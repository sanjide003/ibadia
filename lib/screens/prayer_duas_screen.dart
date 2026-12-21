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

enum _ExportScope { single, section, fullBooklet }

/// Structured booklet reader for **Inside Salah**, **After Salah Adhkar**,
/// **General Dua**, and the **5 Daily Prayer Duas** (Subh, Dhuhr, Asr, Maghrib,
/// Isha) with collapsible repeated common opening/closing blocks, tap-to-count
/// controls, favorites, and PDF/Text download & share.
class PrayerDuasScreen extends ConsumerStatefulWidget {
  final PrayerDuaSection initialSection;
  final DailyPrayerSlot? initialPrayerSlot;

  const PrayerDuasScreen({
    super.key,
    this.initialSection = PrayerDuaSection.fivePrayers,
    this.initialPrayerSlot,
  });

  @override
  ConsumerState<PrayerDuasScreen> createState() => _PrayerDuasScreenState();
}

class _PrayerDuasScreenState extends ConsumerState<PrayerDuasScreen> {
  late PrayerDuaSection _activeSection;
  DailyPrayerSlot? _selectedPrayerSlot;

  /// Repeated common opening & closing blocks are collapsed by default.
  bool _showRepeatedCommonGlobal = false;
  final Set<String> _expandedOpenings = <String>{};
  final Set<String> _expandedClosings = <String>{};
  final Set<String> _expandedMeanings = <String>{};

  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _activeSection = widget.initialSection;
    _selectedPrayerSlot = widget.initialPrayerSlot;
  }

  List<PrayerDuaItem> _visibleItems() {
    final items = PrayerDuasCatalog.itemsForSection(_activeSection);
    if (_activeSection == PrayerDuaSection.fivePrayers &&
        _selectedPrayerSlot != null) {
      return items
          .where((e) => e.prayerSlot == _selectedPrayerSlot)
          .toList(growable: false);
    }
    return items;
  }

  bool _isOpeningExpanded(String id) =>
      _showRepeatedCommonGlobal || _expandedOpenings.contains(id);

  bool _isClosingExpanded(String id) =>
      _showRepeatedCommonGlobal || _expandedClosings.contains(id);

  void _toggleOpening(String id) {
    setState(() {
      if (_showRepeatedCommonGlobal) {
        _showRepeatedCommonGlobal = false;
        _expandedOpenings.remove(id);
        return;
      }
      if (!_expandedOpenings.add(id)) {
        _expandedOpenings.remove(id);
      }
    });
  }

  void _toggleClosing(String id) {
    setState(() {
      if (_showRepeatedCommonGlobal) {
        _showRepeatedCommonGlobal = false;
        _expandedClosings.remove(id);
        return;
      }
      if (!_expandedClosings.add(id)) {
        _expandedClosings.remove(id);
      }
    });
  }

  void _toggleMeaning(String id) {
    setState(() {
      if (!_expandedMeanings.add(id)) {
        _expandedMeanings.remove(id);
      }
    });
  }

  Future<void> _copyItemText(
    PrayerDuaItem item,
    AppStrings t,
    String expLang,
  ) async {
    final includeCommon = item.supportsSharedParts &&
        (_isOpeningExpanded(item.id) || _isClosingExpanded(item.id));
    final includeMeaning = _expandedMeanings.contains(item.id) &&
        t.lang != 'ar';
    final text = item.toPlainText(
      lang: t.lang == 'ar' ? 'ar' : expLang,
      includeCommon: includeCommon,
      includeMeaning: includeMeaning,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    showTopForegroundNotice(
      context,
      message: t.prayerDuasCopiedNotice,
      textDirection: t.textDirection,
      icon: Icons.copy_rounded,
    );
  }

  Future<void> _handleExportAction({
    required _ExportScope scope,
    PrayerDuaItem? singleItem,
    required bool includeCommon,
    required bool includeMeanings,
    required bool isPdf,
    required bool isShare,
    required AppStrings t,
    required String expLang,
  }) async {
    if (_isExporting) return;

    final List<PrayerDuaItem> exportItems;
    final String heading;
    final String baseFileName;

    switch (scope) {
      case _ExportScope.single:
        final item = singleItem ?? _visibleItems().first;
        exportItems = [item];
        heading = item.titleFor(t.lang == 'ar' ? 'ar' : expLang);
        baseFileName = item.id;
      case _ExportScope.section:
        exportItems = _visibleItems();
        heading = _activeSection == PrayerDuaSection.fivePrayers &&
                _selectedPrayerSlot != null
            ? PrayerDuasCatalog.prayerShortLabel(_selectedPrayerSlot!, t.lang)
            : PrayerDuasCatalog.sectionTitle(_activeSection, t.lang);
        baseFileName = 'ibadia_${_activeSection.name}';
      case _ExportScope.fullBooklet:
        exportItems = PrayerDuasCatalog.allItems;
        heading = t.prayerDuasScreenTitle;
        baseFileName = 'ibadia_prayer_duas_booklet';
    }

    if (exportItems.isEmpty) return;

    final effectiveLang = t.lang == 'ar' ? 'ar' : expLang;

    if (!isPdf) {
      final text = PrayerDuasCatalog.exportPlainText(
        items: exportItems,
        heading: heading,
        lang: effectiveLang,
        includeCommon: includeCommon,
        includeMeaning: includeMeanings,
      );
      if (isShare) {
        await PrayerDuasExportService.sharePlainText(
          items: exportItems,
          heading: heading,
          lang: effectiveLang,
          includeRepeatedCommon: includeCommon,
          includeMeanings: includeMeanings,
        );
      } else {
        await Clipboard.setData(ClipboardData(text: text));
        if (!mounted) return;
        showTopForegroundNotice(
          context,
          message: t.prayerDuasCopiedNotice,
          textDirection: t.textDirection,
          icon: Icons.copy_rounded,
        );
      }
      return;
    }

    setState(() => _isExporting = true);
    showTopForegroundNotice(
      context,
      message: t.prayerDuasPreparingPdf,
      textDirection: t.textDirection,
      icon: Icons.picture_as_pdf_rounded,
    );

    try {
      final subtitle = scope == _ExportScope.fullBooklet
          ? t.prayerDuasSubtitle
          : PrayerDuasCatalog.sectionTitle(_activeSection, effectiveLang);
      if (isShare) {
        await PrayerDuasExportService.sharePdf(
          items: exportItems,
          bookletTitle: heading,
          bookletSubtitle: subtitle,
          baseFileName: baseFileName,
          lang: effectiveLang,
          includeRepeatedCommon: includeCommon,
          includeMeanings: includeMeanings,
          showCommonReferenceOnceWhenOmitted: scope != _ExportScope.single,
        );
      } else {
        final saved = await PrayerDuasExportService.downloadPdf(
          items: exportItems,
          bookletTitle: heading,
          bookletSubtitle: subtitle,
          baseFileName: baseFileName,
          lang: effectiveLang,
          includeRepeatedCommon: includeCommon,
          includeMeanings: includeMeanings,
          showCommonReferenceOnceWhenOmitted: scope != _ExportScope.single,
        );
        if (!mounted) return;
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
      if (!mounted) return;
      showTopForegroundNotice(
        context,
        message: t.prayerDuasPdfFailedNotice,
        textDirection: t.textDirection,
        isError: true,
        icon: Icons.error_outline_rounded,
      );
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  void _openExportSheet({
    PrayerDuaItem? singleItem,
    required AppStrings t,
    required String expLang,
  }) {
    _ExportScope selectedScope =
        singleItem != null ? _ExportScope.single : _ExportScope.section;
    bool includeCommon = _showRepeatedCommonGlobal;
    bool includeMeanings = t.lang != 'ar';

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSepia = ref.read(settingsProvider).themeMode == 'sepia';
    final sheetBg = AppBranding.cardColor(isDark: isDark, isSepia: isSepia);
    final borderCol =
        AppBranding.cardBorderColor(isDark: isDark, isSepia: isSepia);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final bool showCommonToggle = selectedScope == _ExportScope.fullBooklet ||
                (selectedScope == _ExportScope.section &&
                    _activeSection == PrayerDuaSection.fivePrayers) ||
                (selectedScope == _ExportScope.single &&
                    (singleItem?.supportsSharedParts ?? false));

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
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
                          onPressed: () => Navigator.of(sheetCtx).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (singleItem != null)
                          _ScopeChip(
                            label: t.prayerDuasScopeSingle,
                            selected: selectedScope == _ExportScope.single,
                            onTap: () => setSheetState(
                              () => selectedScope = _ExportScope.single,
                            ),
                          ),
                        _ScopeChip(
                          label: t.prayerDuasScopeSection,
                          selected: selectedScope == _ExportScope.section,
                          onTap: () => setSheetState(
                            () => selectedScope = _ExportScope.section,
                          ),
                        ),
                        _ScopeChip(
                          label: t.prayerDuasScopeFullBooklet,
                          selected: selectedScope == _ExportScope.fullBooklet,
                          onTap: () => setSheetState(
                            () => selectedScope = _ExportScope.fullBooklet,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: borderCol),
                      ),
                      child: Column(
                        children: [
                          if (showCommonToggle)
                            SwitchListTile.adaptive(
                              dense: true,
                              value: includeCommon,
                              activeTrackColor: AppBranding.primaryEmerald,
                              title: Text(
                                t.prayerDuasIncludeCommonOpt,
                                style: const TextStyle(
                                  fontSize: 13.2,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              onChanged: (v) =>
                                  setSheetState(() => includeCommon = v),
                            ),
                          if (showCommonToggle && t.lang != 'ar')
                            Divider(height: 1, color: borderCol),
                          if (t.lang != 'ar')
                            SwitchListTile.adaptive(
                              dense: true,
                              value: includeMeanings,
                              activeTrackColor: AppBranding.primaryEmerald,
                              title: Text(
                                t.prayerDuasIncludeMeaningOpt,
                                style: const TextStyle(
                                  fontSize: 13.2,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              onChanged: (v) =>
                                  setSheetState(() => includeMeanings = v),
                            ),
                        ],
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
                            onPressed: () {
                              Navigator.of(sheetCtx).pop();
                              unawaited(_handleExportAction(
                                scope: selectedScope,
                                singleItem: singleItem,
                                includeCommon: includeCommon,
                                includeMeanings: includeMeanings,
                                isPdf: true,
                                isShare: false,
                                t: t,
                                expLang: expLang,
                              ));
                            },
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
                            onPressed: () {
                              Navigator.of(sheetCtx).pop();
                              unawaited(_handleExportAction(
                                scope: selectedScope,
                                singleItem: singleItem,
                                includeCommon: includeCommon,
                                includeMeanings: includeMeanings,
                                isPdf: true,
                                isShare: true,
                                t: t,
                                expLang: expLang,
                              ));
                            },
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
                            onPressed: () {
                              Navigator.of(sheetCtx).pop();
                              unawaited(_handleExportAction(
                                scope: selectedScope,
                                singleItem: singleItem,
                                includeCommon: includeCommon,
                                includeMeanings: includeMeanings,
                                isPdf: false,
                                isShare: true,
                                t: t,
                                expLang: expLang,
                              ));
                            },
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
                            onPressed: () {
                              Navigator.of(sheetCtx).pop();
                              unawaited(_handleExportAction(
                                scope: selectedScope,
                                singleItem: singleItem,
                                includeCommon: includeCommon,
                                includeMeanings: includeMeanings,
                                isPdf: false,
                                isShare: false,
                                t: t,
                                expLang: expLang,
                              ));
                            },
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
      },
    );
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
    final expLang = t.explanationLang;
    final cs = Theme.of(context).colorScheme;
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

    final double hPad = responsivePageHorizontalPadding(
      context,
      tvModeEnabled: settings.tvModeEnabled,
      normalMaxWidth: 880,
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
              t.prayerDuasScreenTitle,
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
                    : () => _openExportSheet(t: t, expLang: expLang),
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
          body: Column(
            children: [
              // Top 4-Section Switcher Bar
              Container(
                width: double.infinity,
                color: cardBg,
                padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final section in PrayerDuaSection.values) ...[
                            _SectionTabButton(
                              label: PrayerDuasCatalog.sectionTitle(
                                section,
                                t.lang,
                              ),
                              icon: _sectionIcon(section),
                              selected: _activeSection == section,
                              isDark: isDark,
                              onTap: () {
                                setState(() {
                                  _activeSection = section;
                                  if (section != PrayerDuaSection.fivePrayers) {
                                    _selectedPrayerSlot = null;
                                  }
                                });
                              },
                            ),
                            if (section != PrayerDuaSection.values.last)
                              const SizedBox(width: 8),
                          ],
                        ],
                      ),
                    ),
                    if (_activeSection == PrayerDuaSection.fivePrayers) ...[
                      const SizedBox(height: 10),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _PrayerSlotChip(
                              label: t.prayerDuasAllLabel,
                              selected: _selectedPrayerSlot == null,
                              onTap: () =>
                                  setState(() => _selectedPrayerSlot = null),
                            ),
                            const SizedBox(width: 6),
                            for (final slot in DailyPrayerSlot.values) ...[
                              _PrayerSlotChip(
                                label: PrayerDuasCatalog.prayerShortLabel(
                                  slot,
                                  t.lang,
                                ),
                                selected: _selectedPrayerSlot == slot,
                                onTap: () =>
                                    setState(() => _selectedPrayerSlot = slot),
                              ),
                              if (slot != DailyPrayerSlot.values.last)
                                const SizedBox(width: 6),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.04)
                              : AppBranding.primaryEmerald.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: cardBorder),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.unfold_more_rounded,
                              size: 18,
                              color: isDark
                                  ? AppBranding.accentGold
                                  : AppBranding.primaryEmerald,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                t.prayerDuasShowRepeatedCommon,
                                style: TextStyle(
                                  fontSize: 12.6,
                                  fontWeight: FontWeight.w600,
                                  color: cs.onSurface,
                                ),
                              ),
                            ),
                            Switch.adaptive(
                              value: _showRepeatedCommonGlobal,
                              activeTrackColor: AppBranding.primaryEmerald,
                              onChanged: (val) {
                                setState(() {
                                  _showRepeatedCommonGlobal = val;
                                  if (!val) {
                                    _expandedOpenings.clear();
                                    _expandedClosings.clear();
                                  }
                                });
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Divider(height: 1, color: cardBorder),
              Expanded(
                child: ListView.builder(
                  padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 28),
                  itemCount: visibleItems.length,
                  itemBuilder: (ctx, idx) {
                    final item = visibleItems[idx];
                    final isFav = adhkarState.favoriteIds.contains(item.id);
                    final count = adhkarState.countsById[item.id] ?? 0;
                    final showMeaning = _expandedMeanings.contains(item.id);

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: _PrayerDuaCard(
                        key: ValueKey(item.id),
                        item: item,
                        t: t,
                        expLang: expLang,
                        cardBg: cardBg,
                        cardBorder: cardBorder,
                        isDark: isDark,
                        arabicFontSize: arabicFontSize,
                        bodyScale: bodyScale,
                        isFavorite: isFav,
                        currentCount: count,
                        openingExpanded: _isOpeningExpanded(item.id),
                        closingExpanded: _isClosingExpanded(item.id),
                        meaningExpanded: showMeaning,
                        onToggleOpening: () => _toggleOpening(item.id),
                        onToggleClosing: () => _toggleClosing(item.id),
                        onToggleMeaning: () => _toggleMeaning(item.id),
                        onToggleFavorite: () => ref
                            .read(adhkarProvider.notifier)
                            .toggleFavorite(item.id),
                        onIncrementCount: item.targetCount > 1
                            ? () => unawaited(_incrementCountable(item))
                            : null,
                        onResetCount: item.targetCount > 1 && count > 0
                            ? () => ref
                                .read(adhkarProvider.notifier)
                                .resetEntry(item.id)
                            : null,
                        onCopy: () => unawaited(_copyItemText(item, t, expLang)),
                        onShareExport: () => _openExportSheet(
                          singleItem: item,
                          t: t,
                          expLang: expLang,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _sectionIcon(PrayerDuaSection section) {
    switch (section) {
      case PrayerDuaSection.insideSalah:
        return Icons.self_improvement_rounded;
      case PrayerDuaSection.afterSalah:
        return Icons.repeat_rounded;
      case PrayerDuaSection.generalDua:
        return Icons.menu_book_rounded;
      case PrayerDuaSection.fivePrayers:
        return Icons.mosque_rounded;
    }
  }
}

class _SectionTabButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  const _SectionTabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? AppBranding.primaryEmerald
        : (isDark
            ? Colors.white.withValues(alpha: 0.06)
            : const Color(0xFFEAF2EE));
    final fg = selected
        ? Colors.white
        : (isDark ? Colors.white.withValues(alpha: 0.85) : AppBranding.darkEmerald);

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.8,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PrayerSlotChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PrayerSlotChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected
              ? AppBranding.accentGold.withValues(alpha: isDark ? 0.28 : 0.16)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? AppBranding.accentGold
                : cs.onSurface.withValues(alpha: 0.18),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.2,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            color: selected
                ? (isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E))
                : cs.onSurface.withValues(alpha: 0.8),
          ),
        ),
      ),
    );
  }
}

class _ScopeChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ScopeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? AppBranding.primaryEmerald
              : cs.onSurface.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? AppBranding.primaryEmerald
                : cs.onSurface.withValues(alpha: 0.14),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.6,
            fontWeight: FontWeight.w700,
            color: selected ? Colors.white : cs.onSurface,
          ),
        ),
      ),
    );
  }
}

class _PrayerDuaCard extends StatelessWidget {
  final PrayerDuaItem item;
  final AppStrings t;
  final String expLang;
  final Color cardBg;
  final Color cardBorder;
  final bool isDark;
  final double arabicFontSize;
  final double bodyScale;
  final bool isFavorite;
  final int currentCount;
  final bool openingExpanded;
  final bool closingExpanded;
  final bool meaningExpanded;
  final VoidCallback onToggleOpening;
  final VoidCallback onToggleClosing;
  final VoidCallback onToggleMeaning;
  final VoidCallback onToggleFavorite;
  final VoidCallback? onIncrementCount;
  final VoidCallback? onResetCount;
  final VoidCallback onCopy;
  final VoidCallback onShareExport;

  const _PrayerDuaCard({
    super.key,
    required this.item,
    required this.t,
    required this.expLang,
    required this.cardBg,
    required this.cardBorder,
    required this.isDark,
    required this.arabicFontSize,
    required this.bodyScale,
    required this.isFavorite,
    required this.currentCount,
    required this.openingExpanded,
    required this.closingExpanded,
    required this.meaningExpanded,
    required this.onToggleOpening,
    required this.onToggleClosing,
    required this.onToggleMeaning,
    required this.onToggleFavorite,
    required this.onIncrementCount,
    required this.onResetCount,
    required this.onCopy,
    required this.onShareExport,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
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

    final meaningText = item.meaningFor(t.lang == 'ar' ? 'ml' : expLang);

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
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Card Header
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.titleFor(t.lang),
                        style: TextStyle(
                          fontSize: AppTypography.scaled(14.5, bodyScale),
                          fontWeight: FontWeight.w800,
                          color: isDark
                              ? const Color(0xFFFDE68A)
                              : const Color(0xFF991B1B),
                          height: 1.32,
                        ),
                      ),
                      if (item.reference.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          item.reference,
                          style: TextStyle(
                            fontSize: 11.4,
                            fontWeight: FontWeight.w600,
                            color: cs.onSurface.withValues(alpha: 0.58),
                          ),
                        ),
                      ],
                    ],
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
                        fontSize: 11.8,
                        fontWeight: FontWeight.w800,
                        color: isDone
                            ? Colors.white
                            : (isDark
                                ? const Color(0xFF6EE7B7)
                                : AppBranding.darkEmerald),
                      ),
                    ),
                  ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: onToggleFavorite,
                  icon: Icon(
                    isFavorite
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    color: isFavorite
                        ? const Color(0xFFDC2626)
                        : cs.onSurface.withValues(alpha: 0.48),
                    size: 20,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Optional Collapsible Common Opening
            if (item.hasSharedOpening) ...[
              _CollapsibleCommonBlock(
                label: t.prayerDuasCommonOpeningLabel,
                expanded: openingExpanded,
                arabic: PrayerDuasCatalog.commonOpeningArabic,
                meaning: t.lang == 'ar'
                    ? null
                    : (expLang == 'ml'
                        ? PrayerDuasCatalog.commonOpeningMl
                        : PrayerDuasCatalog.commonOpeningEn),
                showMeaning: meaningExpanded,
                arabicStyle: arabicStyle.copyWith(
                  fontSize: (arabicFontSize * 0.90).clamp(16.0, 56.0),
                  color: cs.onSurface.withValues(alpha: 0.78),
                ),
                ornamentColor: ornamentColor,
                cardBorder: cardBorder,
                isDark: isDark,
                onToggle: onToggleOpening,
              ),
              const SizedBox(height: 10),
            ],

            // Main Unique Arabic Content
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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

            // Optional Collapsible Common Closing
            if (item.hasSharedClosing) ...[
              const SizedBox(height: 10),
              _CollapsibleCommonBlock(
                label: t.prayerDuasCommonClosingLabel,
                expanded: closingExpanded,
                arabic: PrayerDuasCatalog.commonClosingArabic,
                meaning: t.lang == 'ar'
                    ? null
                    : (expLang == 'ml'
                        ? PrayerDuasCatalog.commonClosingMl
                        : PrayerDuasCatalog.commonClosingEn),
                showMeaning: meaningExpanded,
                arabicStyle: arabicStyle.copyWith(
                  fontSize: (arabicFontSize * 0.90).clamp(16.0, 56.0),
                  color: cs.onSurface.withValues(alpha: 0.78),
                ),
                ornamentColor: ornamentColor,
                cardBorder: cardBorder,
                isDark: isDark,
                onToggle: onToggleClosing,
              ),
            ],

            // Optional Meaning Block
            if (meaningExpanded && t.lang != 'ar' && meaningText.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark
                      ? Colors.white.withValues(alpha: 0.04)
                      : AppBranding.primaryEmerald.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  meaningText,
                  style: TextStyle(
                    fontSize: AppTypography.scaled(13.2, bodyScale),
                    height: 1.56,
                    color: cs.onSurface.withValues(alpha: 0.86),
                  ),
                ),
              ),
            ],

            // Interactive Tap-to-Count Bar for After Salah countable Adhkar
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

            const SizedBox(height: 10),
            Divider(height: 1, color: cardBorder),
            const SizedBox(height: 4),

            // Footer Actions
            Wrap(
              spacing: 4,
              runSpacing: 2,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (t.lang != 'ar')
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    onPressed: onToggleMeaning,
                    icon: Icon(
                      meaningExpanded
                          ? Icons.visibility_off_outlined
                          : Icons.translate_rounded,
                      size: 16,
                    ),
                    label: Text(
                      meaningExpanded
                          ? t.prayerDuasHideMeaning
                          : t.prayerDuasShowMeaning,
                      style: const TextStyle(
                        fontSize: 12.2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: onCopy,
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: Text(
                        t.prayerDuasCopyText,
                        style: const TextStyle(
                          fontSize: 12.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      onPressed: onShareExport,
                      icon: const Icon(Icons.ios_share_rounded, size: 16),
                      label: Text(
                        t.prayerDuasExportSheetTitle,
                        style: const TextStyle(
                          fontSize: 12.2,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CollapsibleCommonBlock extends StatelessWidget {
  final String label;
  final bool expanded;
  final String arabic;
  final String? meaning;
  final bool showMeaning;
  final TextStyle arabicStyle;
  final Color ornamentColor;
  final Color cardBorder;
  final bool isDark;
  final VoidCallback onToggle;

  const _CollapsibleCommonBlock({
    required this.label,
    required this.expanded,
    required this.arabic,
    required this.meaning,
    required this.showMeaning,
    required this.arabicStyle,
    required this.ornamentColor,
    required this.cardBorder,
    required this.isDark,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.03)
            : const Color(0xFFF3F6F4),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    expanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 18,
                    color: cs.onSurface.withValues(alpha: 0.65),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 12.2,
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface.withValues(alpha: 0.72),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 220),
            crossFadeState: expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: const SizedBox.shrink(),
            secondChild: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Divider(height: 1, color: cardBorder),
                  const SizedBox(height: 8),
                  _DuaArabicRichText(
                    arabic: arabic,
                    style: arabicStyle,
                    ornamentColor: ornamentColor,
                    textAlign: TextAlign.justify,
                  ),
                  if (showMeaning && meaning != null && meaning!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      meaning!,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.5,
                        color: cs.onSurface.withValues(alpha: 0.72),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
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
