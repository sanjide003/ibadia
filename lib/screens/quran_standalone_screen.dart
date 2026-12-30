import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/api_config.dart';
import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../core/theme/app_typography.dart';
import '../models/surah_model.dart';
import '../providers/quran_providers.dart';
import '../providers/update_provider.dart';
import '../services/storage_service.dart';
import '../widgets/standalone_apps_sheet.dart';
import '../widgets/tv_mode_widgets.dart';
import '../widgets/web_pwa_widgets.dart';
import 'export_screen.dart';
import 'settings_screen.dart';
import 'surah_reader_screen.dart';

/// Lightweight standalone root screen for the Ibadia Quran app.
/// Intentionally avoids importing home_screen.dart, AnyFile, Tajweed,
/// Whiteboard, or Ibadah modules so Flutter tree-shakes them completely.
class QuranStandaloneScreen extends ConsumerStatefulWidget {
  const QuranStandaloneScreen({super.key});

  @override
  ConsumerState<QuranStandaloneScreen> createState() =>
      _QuranStandaloneScreenState();
}

class _QuranStandaloneScreenState extends ConsumerState<QuranStandaloneScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  int _bottomIndex = 0; // 0: Surahs, 1: Juz, 2: Bookmarks, 3: Export, 4: Settings
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openSurah(
    int surahNumber, {
    int? ayahNumber,
    double? anchorOffsetPx,
    String? savedReadingMode,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SurahReaderScreen(
          initialSurahNumber: surahNumber,
          initialAyahNumber: ayahNumber,
          initialAnchorOffsetPx: anchorOffsetPx,
          initialSavedReadingMode: savedReadingMode,
        ),
      ),
    );
  }

  SurahSummary? _findSurah(List<SurahSummary> list, int surahNo) {
    for (final s in list) {
      if (s.number == surahNo) return s;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    final settings = ref.watch(settingsProvider);
    final surahsAsync = ref.watch(surahListProvider);
    final lastRead = ref.watch(lastReadProvider);
    final bookmarks = ref.watch(bookmarksProvider);
    final updateState = ref.watch(updateProvider);
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSepia = settings.themeMode == 'sepia';
    final headerBg = AppBranding.headerColor(isDark: isDark);
    final canvasBg = AppBranding.canvasColor(isDark: isDark, isSepia: isSepia);
    final cardBg = AppBranding.cardColor(isDark: isDark, isSepia: isSepia);
    final cardBorder =
        AppBranding.cardBorderColor(isDark: isDark, isSepia: isSepia);
    final double scale = AppTypography.unifiedScale(settings);
    final hPad = responsivePageHorizontalPadding(
      context,
      tvModeEnabled: settings.tvModeEnabled,
      normalMaxWidth: 860,
    );

    final String appBarTitle;
    switch (_bottomIndex) {
      case 1:
        appBarTitle = t.juzTabLabel;
        break;
      case 2:
        appBarTitle = t.bookmarksTab;
        break;
      case 3:
        appBarTitle = t.exportTab;
        break;
      case 4:
        appBarTitle = t.settingsTab;
        break;
      default:
        appBarTitle = 'Ibadia Quran';
        break;
    }

    return Directionality(
      textDirection: t.textDirection,
      child: Scaffold(
        backgroundColor: canvasBg,
        appBar: AppBar(
          centerTitle: false,
          titleSpacing: settings.tvModeEnabled ? 10 : 12,
          backgroundColor: headerBg,
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shadowColor: Colors.transparent,
          scrolledUnderElevation: 0,
          elevation: 0,
          title: settings.tvModeEnabled
              ? Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.28),
                          width: 1,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Image.asset(
                        AppBranding.logoAsset,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 9),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 185),
                      child: Text(
                        appBarTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 18.5,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Builder(
                          builder: (drawerCtx) => TvHeaderControlsInline(
                            onOpenSettings: _bottomIndex == 4
                                ? null
                                : () => Scaffold.of(drawerCtx).openEndDrawer(),
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.28),
                          width: 1,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Image.asset(
                        AppBranding.logoAsset,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 9),
                    Flexible(
                      child: Text(
                        appBarTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: MediaQuery.sizeOf(context).width < 380
                              ? 16.5
                              : 19,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
          actions: settings.tvModeEnabled
              ? const [SizedBox.shrink()]
              : [
                  const AppBarFontSizeControls(),
                  const TvModeActionButton(),
                  const AppSuiteHeaderButton(),
                  if (_bottomIndex != 4)
                    Builder(
                      builder: (drawerCtx) => IconButton(
                        tooltip: t.settings,
                        icon: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            const Icon(
                              Icons.settings_rounded,
                              color: Colors.white,
                            ),
                            if (updateState.updateAvailable)
                              Positioned(
                                right: -2,
                                top: -2,
                                child: Container(
                                  width: 9,
                                  height: 9,
                                  decoration: BoxDecoration(
                                    color: AppBranding.accentGold,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: headerBg,
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        onPressed: () =>
                            Scaffold.of(drawerCtx).openEndDrawer(),
                      ),
                    )
                  else
                    const SizedBox(width: 4),
                ],
        ),
        endDrawer: _bottomIndex == 4
            ? null
            : const CompactSettingsDrawer(scope: SettingsScope.quran),
        body: Column(
          children: [
            OfflineStatusBanner(strings: t),
            Expanded(
              child: IndexedStack(
          index: _bottomIndex,
          children: [
            _buildSurahTab(
              surahsAsync: surahsAsync,
              lastRead: lastRead,
              t: t,
              cs: cs,
              cardBg: cardBg,
              cardBorder: cardBorder,
              hPad: hPad,
              scale: scale,
            ),
            _buildJuzTab(
              t: t,
              cs: cs,
              cardBg: cardBg,
              cardBorder: cardBorder,
              hPad: hPad,
              scale: scale,
            ),
            _buildBookmarksTab(
              bookmarks: bookmarks,
              surahs: surahsAsync.valueOrNull ?? const [],
              t: t,
              cs: cs,
              cardBg: cardBg,
              cardBorder: cardBorder,
              hPad: hPad,
              scale: scale,
            ),
            const ExportScreen(showHeader: false),
            _buildSettingsTab(
              t: t,
              cs: cs,
              cardBg: cardBg,
              cardBorder: cardBorder,
              hPad: hPad,
            ),
              ],
            ),
            ),
          ],
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _bottomIndex,
          onDestinationSelected: (i) => setState(() => _bottomIndex = i),
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.menu_book_outlined),
              selectedIcon: const Icon(Icons.menu_book_rounded),
              label: t.surahTabLabel,
            ),
            NavigationDestination(
              icon: const Icon(Icons.grid_view_outlined),
              selectedIcon: const Icon(Icons.grid_view_rounded),
              label: t.juzTabLabel,
            ),
            NavigationDestination(
              icon: const Icon(Icons.bookmark_border_rounded),
              selectedIcon: const Icon(Icons.bookmark_rounded),
              label: t.bookmarksTab,
            ),
            NavigationDestination(
              icon: const Icon(Icons.picture_as_pdf_outlined),
              selectedIcon: const Icon(Icons.picture_as_pdf_rounded),
              label: t.exportTab,
            ),
            NavigationDestination(
              icon: const Icon(Icons.settings_outlined),
              selectedIcon: const Icon(Icons.settings_rounded),
              label: t.settingsTab,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSurahTab({
    required AsyncValue<List<SurahSummary>> surahsAsync,
    required LastReadPosition? lastRead,
    required AppStrings t,
    required ColorScheme cs,
    required Color cardBg,
    required Color cardBorder,
    required double hPad,
    required double scale,
  }) {
    return surahsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(err.toString(), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => ref.invalidate(surahListProvider),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
      data: (surahs) {
        final q = _query.trim().toLowerCase();
        final filtered = q.isEmpty
            ? surahs
            : surahs.where((s) {
                return s.number.toString() == q ||
                    s.englishName.toLowerCase().contains(q) ||
                    s.englishNameTranslation.toLowerCase().contains(q) ||
                    s.nameArabic.contains(q);
              }).toList();

        return ListView(
          padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 24),
          children: [
            if (lastRead != null && q.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Material(
                  color: cs.primary,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => _openSurah(
                      lastRead.surahNumber,
                      ayahNumber: lastRead.ayahNumber,
                      anchorOffsetPx: lastRead.anchorOffsetPx,
                      savedReadingMode: lastRead.readingMode,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(
                              Icons.history_edu_rounded,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  t.continueReading,
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${lastRead.surahName} · Ayah ${lastRead.ayahNumber}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.arrow_forward_ios_rounded,
                            color: Colors.white,
                            size: 16,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: t.searchSurah,
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() => _query = '');
                        },
                      ),
                filled: true,
                fillColor: cardBg,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: cardBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: cardBorder),
                ),
              ),
            ),
            const SizedBox(height: 12),
            ...filtered.map((s) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _openSurah(s.number),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: cardBorder),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: cs.primary.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '${s.number}',
                              style: TextStyle(
                                color: cs.primary,
                                fontWeight: FontWeight.w800,
                                fontSize: AppTypography.scaled(13, scale),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  s.englishName,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: AppTypography.scaled(14.5, scale),
                                  ),
                                ),
                                Text(
                                  '${s.revelationType} · ${s.numberOfAyahs} ayahs',
                                  style: TextStyle(
                                    fontSize: AppTypography.scaled(11.5, scale),
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            s.nameArabic,
                            textDirection: TextDirection.rtl,
                            style: TextStyle(
                              fontFamily: 'Amiri',
                              fontSize: AppTypography.scaled(20, scale),
                              fontWeight: FontWeight.w700,
                              color: cs.primary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
          ],
        );
      },
    );
  }

  Widget _buildJuzTab({
    required AppStrings t,
    required ColorScheme cs,
    required Color cardBg,
    required Color cardBorder,
    required double hPad,
    required double scale,
  }) {
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 24),
      itemCount: ApiConfig.juzCatalog.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final juz = ApiConfig.juzCatalog[index];
        return Material(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _openSurah(
              juz.startSurah,
              ayahNumber: juz.startAyah,
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: cardBorder),
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${juz.number}',
                      style: TextStyle(
                        color: cs.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${t.juzTabLabel} ${juz.number}',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: AppTypography.scaled(14.5, scale),
                          ),
                        ),
                        Text(
                          'Surah ${juz.startSurah}:${juz.startAyah} · Page ${juz.startPage}',
                          style: TextStyle(
                            fontSize: AppTypography.scaled(11.5, scale),
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    juz.arabicName,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(
                      fontFamily: 'Amiri',
                      fontSize: AppTypography.scaled(19, scale),
                      fontWeight: FontWeight.w700,
                      color: cs.primary,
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

  Widget _buildBookmarksTab({
    required List<String> bookmarks,
    required List<SurahSummary> surahs,
    required AppStrings t,
    required ColorScheme cs,
    required Color cardBg,
    required Color cardBorder,
    required double hPad,
    required double scale,
  }) {
    if (bookmarks.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            t.noBookmarks,
            textAlign: TextAlign.center,
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 24),
      itemCount: bookmarks.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final key = bookmarks[index];
        final isFullSurah = key.startsWith('surah:');
        int surahNo = 1;
        int? ayahNo;
        if (isFullSurah) {
          surahNo = int.tryParse(key.substring(6)) ?? 1;
        } else {
          final parts = key.split(':');
          surahNo = int.tryParse(parts.isNotEmpty ? parts[0] : '1') ?? 1;
          if (parts.length > 1) {
            ayahNo = int.tryParse(parts[1]);
          }
        }
        final summary = _findSurah(surahs, surahNo);
        final title = summary?.englishName ?? '${t.surahLabel} $surahNo';

        return Material(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _openSurah(surahNo, ayahNumber: ayahNo),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: cardBorder),
              ),
              child: Row(
                children: [
                  Icon(
                    isFullSurah
                        ? Icons.menu_book_rounded
                        : Icons.bookmark_rounded,
                    color: cs.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: AppTypography.scaled(14.5, scale),
                          ),
                        ),
                        Text(
                          ayahNo != null ? 'Ayah $ayahNo' : 'Full Surah',
                          style: TextStyle(
                            fontSize: AppTypography.scaled(11.5, scale),
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove bookmark',
                    icon: const Icon(Icons.delete_outline_rounded, size: 20),
                    onPressed: () =>
                        ref.read(bookmarksProvider.notifier).toggle(key),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildSettingsTab({
    required AppStrings t,
    required ColorScheme cs,
    required Color cardBg,
    required Color cardBorder,
    required double hPad,
  }) {
    return ListView(
      padding: EdgeInsets.fromLTRB(hPad, 14, hPad, 28),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                t.tvModeTitle,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: cs.primary,
                ),
              ),
              const Divider(height: 20),
              const TvDisplaySettingsSection(),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                t.quranSettingsTitle,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  color: cs.primary,
                ),
              ),
              const Divider(height: 20),
              const QuranSettingsSection(),
            ],
          ),
        ),
        const SizedBox(height: 14),
        HomeAppUpdatesCard(
          strings: t,
          cardBg: cardBg,
          cardBorder: cardBorder,
        ),
        const SizedBox(height: 14),
        StandaloneAppsCard(cardBg: cardBg, cardBorder: cardBorder),
      ],
    );
  }
}
