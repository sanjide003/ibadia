import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../models/deep_search_models.dart';
import '../models/islamic_features_model.dart';
import '../models/recent_activity_model.dart';
import '../models/surah_model.dart';
import '../providers/islamic_features_providers.dart';
import '../providers/quran_providers.dart';
import '../services/deep_search_service.dart';
import '../services/quran_api_service.dart';
import '../services/storage_service.dart';
import '../widgets/tajweed_widgets.dart';
import '../widgets/tv_mode_widgets.dart';
import '../widgets/web_pwa_widgets.dart';
import 'adhkar_tasbih_views.dart';
import 'features_views.dart';
import 'haddad_screen.dart';
import 'home_screen.dart';
import 'ibadah_guide_screen.dart';
import 'majlisunnoor_screen.dart';
import 'makharij_atlas_screen.dart';
import 'tajweed_screens.dart';

class _DashboardQuickAction {
  final String id;
  final IconData icon;
  final Color accent;
  final String titleEn;
  final String titleMl;
  final String titleAr;
  final String subtitleEn;
  final String subtitleMl;
  final String subtitleAr;
  final List<String> keywords;
  final VoidCallback onTap;

  const _DashboardQuickAction({
    required this.id,
    required this.icon,
    required this.accent,
    required this.titleEn,
    required this.titleMl,
    required this.titleAr,
    required this.subtitleEn,
    required this.subtitleMl,
    required this.subtitleAr,
    required this.keywords,
    required this.onTap,
  });

  String titleFor(String lang) {
    if (lang == 'ml') return titleMl;
    if (lang == 'ar') return titleAr;
    return titleEn;
  }

  String subtitleFor(String lang) {
    if (lang == 'ml') return subtitleMl;
    if (lang == 'ar') return subtitleAr;
    return subtitleEn;
  }
}

class DashboardView extends ConsumerStatefulWidget {
  final void Function(int tabIndex, {int? subTab}) onNavigateTab;
  final Future<void> Function(String featureId) onOpenFeature;
  final void Function(
    int surahNo, {
    int? ayahNo,
    double? anchorOffsetPx,
    String? savedReadingMode,
  }) onOpenSurah;

  const DashboardView({
    super.key,
    required this.onNavigateTab,
    required this.onOpenFeature,
    required this.onOpenSurah,
  });

  @override
  ConsumerState<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends ConsumerState<DashboardView> {
  ({Color cardBg, Color cardBorder, Color headerBg}) _palette(
    BuildContext context,
    AppSettings settings,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSepia = settings.themeMode == 'sepia';
    return (
      headerBg: isDark ? AppBranding.darkEmerald : AppBranding.headerEmerald,
      cardBg: isDark
          ? const Color(0xFF141A17)
          : (isSepia ? const Color(0xFFFFFDF7) : Colors.white),
      cardBorder: isDark
          ? const Color(0xFF23302A)
          : (isSepia ? const Color(0xFFE7DEC9) : const Color(0xFFE2EBE6)),
    );
  }

  void _openTajweedGuide(AppStrings t) {
    showTajweedLegendSheet(context, strings: t);
  }

  void _openAutoSilent(AppStrings t) {
    showAutoSilentSheet(context, t);
  }

  void _handleRecentTap(RecentActivityEntry entry) {
    if (entry.surahNumber != null && entry.surahNumber! > 0) {
      widget.onOpenSurah(
        entry.surahNumber!,
        ayahNo: entry.ayahNumber,
        anchorOffsetPx: entry.anchorOffsetPx,
        savedReadingMode: entry.readingMode,
      );
    }
  }

  DeepSearchCategory _categoryForToolId(String id) {
    switch (id) {
      case 'read_quran':
        return DeepSearchCategory.quran;
      case 'tajweed_guide':
        return DeepSearchCategory.tajweed;
      case 'ibadah_hub':
      case 'ibadah_niyyah':
      case 'ibadah_salah':
      case 'ibadah_rawatib':
      case 'ibadah_mayyith':
        return DeepSearchCategory.ibadah;
      case 'dhikr_dua':
      case 'dhikrs':
      case 'duas':
      case 'majlisunnoor':
      case 'haddad':
        return DeepSearchCategory.adhkar;
      default:
        return DeepSearchCategory.namesAndTools;
    }
  }

  void _showUniversalSearchSheet({
    required BuildContext context,
    required AppStrings strings,
    required AppSettings settings,
    required List<_DashboardQuickAction> readingActions,
    required List<_DashboardQuickAction> salahSubActions,
    required List<_DashboardQuickAction> toolActions,
    required List<SurahSummary> surahs,
    required ({Color cardBg, Color cardBorder, Color headerBg}) palette,
  }) {
    final allActionLists = [
      ...readingActions,
      ...salahSubActions,
      ...toolActions,
    ];
    final tools = [
      for (final a in allActionLists)
        DeepSearchToolItem(
          featureId: a.id,
          icon: a.icon,
          accent: a.accent,
          title: a.titleFor(settings.appLanguage),
          subtitle: a.subtitleFor(settings.appLanguage),
          keywords: a.keywords,
          category: _categoryForToolId(a.id),
        ),
    ];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _UniversalSearchSheet(
        parentContext: context,
        strings: strings,
        settings: settings,
        surahs: surahs,
        tools: tools,
        palette: palette,
        onNavigateTab: widget.onNavigateTab,
        onOpenFeature: widget.onOpenFeature,
        onOpenSurah: widget.onOpenSurah,
        onOpenTajweedGuide: () => _openTajweedGuide(strings),
        onOpenAutoSilent: () => _openAutoSilent(strings),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final t = ref.watch(stringsProvider);
    final surahs = ref.watch(surahListProvider).valueOrNull ?? const [];
    final recent = ref
        .watch(recentActivityProvider)
        .where((e) => e.isValidSurahEntry)
        .toList();
    final lastRead = ref.watch(lastReadProvider);
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = _palette(context, settings);
    final hPad = responsivePageHorizontalPadding(
      context,
      tvModeEnabled: settings.tvModeEnabled,
      normalMaxWidth: 1040,
    );

    // Section 1: Reading & Learning (Fixed English titles + Arabic subtitles)
    final readingActions = <_DashboardQuickAction>[
      _DashboardQuickAction(
        id: 'read_quran',
        icon: Icons.menu_book_rounded,
        accent: cs.primary,
        titleEn: 'Read Quran',
        titleMl: 'Read Quran',
        titleAr: 'Read Quran',
        subtitleEn: '١١٤ سورة بالتجويد',
        subtitleMl: '١١٤ سورة بالتجويد',
        subtitleAr: '١١٤ سورة بالتجويد',
        keywords: const ['quran', 'surah', 'read', 'ഖുർആൻ', 'സൂറത്ത്'],
        onTap: () => widget.onNavigateTab(1, subTab: 0),
      ),
      _DashboardQuickAction(
        id: 'tajweed_guide',
        icon: Icons.palette_rounded,
        accent: const Color(0xFF558B2F),
        titleEn: 'Tajweed Guide',
        titleMl: 'Tajweed Guide',
        titleAr: 'Tajweed Guide',
        subtitleEn: 'أحكام التجويد والدروس',
        subtitleMl: 'أحكام التجويد والدروس',
        subtitleAr: 'أحكام التجويد والدروس',
        keywords: const [
          'tajweed',
          'ghunnah',
          'qalqalah',
          'makharij',
          'തജ്‌വീദ്',
          'നിയമം',
        ],
        onTap: () => _openTajweedGuide(t),
      ),
      _DashboardQuickAction(
        id: 'ibadah_hub',
        icon: Icons.menu_book_outlined,
        accent: const Color(0xFF0F766E),
        titleEn: 'Salah Guide',
        titleMl: 'Salah Guide',
        titleAr: 'Salah Guide',
        subtitleEn: 'النية والصفة والجنازة',
        subtitleMl: 'النية والصفة والجنازة',
        subtitleAr: 'النية والصفة والجنازة',
        keywords: const [
          'salah',
          'namaz',
          'niyyah',
          'shart',
          'arkan',
          'rawatib',
          'mayyith',
          'janazah',
          'നിസ്കാരം',
          'സ്വലാത്ത്',
          'നിയ്യത്ത്',
          'മയ്യിത്ത്',
        ],
        onTap: () => widget.onOpenFeature('ibadah_hub'),
      ),
      _DashboardQuickAction(
        id: 'dhikr_dua',
        icon: Icons.volunteer_activism_rounded,
        accent: const Color(0xFF0B7A43),
        titleEn: 'Dhikr & Dua',
        titleMl: 'Dhikr & Dua',
        titleAr: 'Dhikr & Dua',
        subtitleEn: 'الأذكار والأدعية',
        subtitleMl: 'الأذكار والأدعية',
        subtitleAr: 'الأذكار والأدعية',
        keywords: const [
          'dhikr',
          'adhkar',
          'dua',
          'duas',
          'hisnul',
          'wudu',
          'adhan',
          'morning',
          'evening',
          'zikr',
          'ദിക്ർ',
          'ദിക്റുകൾ',
          'ദുആ',
          'ദുആകൾ',
          'الأذكار',
          'الأدعية',
        ],
        onTap: () => widget.onOpenFeature('dhikr_dua'),
      ),
      _DashboardQuickAction(
        id: 'names_99',
        icon: Icons.auto_awesome_rounded,
        accent: const Color(0xFF8E24AA),
        titleEn: '99 Names',
        titleMl: '99 Names',
        titleAr: '99 Names',
        subtitleEn: 'أسماء الله الحسنى',
        subtitleMl: 'أسماء الله الحسنى',
        subtitleAr: 'أسماء الله الحسنى',
        keywords: const ['99', 'names', 'allah', 'asma', 'നാമങ്ങൾ', 'അല്ലാഹു'],
        onTap: () => widget.onOpenFeature('names_99'),
      ),
      _DashboardQuickAction(
        id: 'majlisunnoor',
        icon: Icons.menu_book_rounded,
        accent: const Color(0xFF047857),
        titleEn: 'Majlisunnoor',
        titleMl: 'Majlisunnoor',
        titleAr: 'Majlisunnoor',
        subtitleEn: 'مَجْلِسُ النُّورْ',
        subtitleMl: 'مَجْلِسُ النُّورْ',
        subtitleAr: 'مَجْلِسُ النُّورْ',
        keywords: const [
          'majlisunnoor',
          'majlisul noor',
          'majlis',
          'badriyyeen',
          'badriyyath',
          'yaseen',
          'മജ്‌ലിസുനൂർ',
          'മജ്ലിസുനൂർ',
          'ബദ്‌രിയ്യീൻ',
          'ബദ്‌രീങ്ങൾ',
          'യാസീൻ',
          'مجلس النور',
        ],
        onTap: () => widget.onOpenFeature('majlisunnoor'),
      ),
      _DashboardQuickAction(
        id: 'haddad',
        icon: Icons.auto_stories_outlined,
        accent: const Color(0xFFB45309),
        titleEn: 'Ratib al-Haddad',
        titleMl: 'Ratib al-Haddad',
        titleAr: 'Ratib al-Haddad',
        subtitleEn: 'رَاتِبُ الْحَدَّادْ',
        subtitleMl: 'رَاتِبُ الْحَدَّادْ',
        subtitleAr: 'رَاتِبُ الْحَدَّادْ',
        keywords: const [
          'haddad',
          'ratib',
          'ratib al haddad',
          'rathib',
          'ഹദ്ദാദ്',
          'റാതിബ്',
          'റാതിബുൽ ഹദ്ദാദ്',
          'راتب الحداد',
          'الحداد',
        ],
        onTap: () => widget.onOpenFeature('haddad'),
      ),
    ];

    // Sub-topics inside Salah Guide (exposed in Universal Search for direct jump)
    final salahSubActions = <_DashboardQuickAction>[
      _DashboardQuickAction(
        id: 'ibadah_niyyah',
        icon: Icons.record_voice_over_rounded,
        accent: const Color(0xFF047857),
        titleEn: t.actionNiyyah,
        titleMl: t.actionNiyyah,
        titleAr: t.actionNiyyah,
        subtitleEn: t.salahNiyyahDesc,
        subtitleMl: t.salahNiyyahDesc,
        subtitleAr: t.salahNiyyahDesc,
        keywords: const [
          'niyyah',
          'intention',
          'fajr',
          'dhuhr',
          'asr',
          'maghrib',
          'isha',
          'witr',
          'taraweeh',
          'നിയ്യത്ത്',
        ],
        onTap: () => widget.onOpenFeature('ibadah_niyyah'),
      ),
      _DashboardQuickAction(
        id: 'ibadah_salah',
        icon: Icons.menu_book_outlined,
        accent: const Color(0xFF0F766E),
        titleEn: t.salahHubCardTitle,
        titleMl: t.salahHubCardTitle,
        titleAr: t.salahHubCardTitle,
        subtitleEn: t.salahStepsDesc,
        subtitleMl: t.salahStepsDesc,
        subtitleAr: t.salahStepsDesc,
        keywords: const [
          'salah',
          'namaz',
          'shart',
          'arkan',
          'qunoot',
          'tashahhud',
          'fatihah',
          'നിസ്കാരം',
          'സ്വലാത്ത്',
          'അർക്കാൻ',
          'ശർത്ത്',
          'ഖുനൂത്ത്',
        ],
        onTap: () => widget.onOpenFeature('ibadah_salah'),
      ),
      _DashboardQuickAction(
        id: 'ibadah_rawatib',
        icon: Icons.schedule_rounded,
        accent: const Color(0xFFB45309),
        titleEn: t.actionRawatibSurahs,
        titleMl: t.actionRawatibSurahs,
        titleAr: t.actionRawatibSurahs,
        subtitleEn: t.salahRawatibDesc,
        subtitleMl: t.salahRawatibDesc,
        subtitleAr: t.salahRawatibDesc,
        keywords: const [
          'rawatib',
          'sunnah',
          'surah',
          'muakkadah',
          'റവാതിബ്',
          'സുന്നത്ത്',
          'സൂറത്ത്',
        ],
        onTap: () => widget.onOpenFeature('ibadah_rawatib'),
      ),
      _DashboardQuickAction(
        id: 'ibadah_mayyith',
        icon: Icons.volunteer_activism_rounded,
        accent: const Color(0xFF475569),
        titleEn: t.actionMayyithGuide,
        titleMl: t.actionMayyithGuide,
        titleAr: t.actionMayyithGuide,
        subtitleEn: t.salahMayyithDesc,
        subtitleMl: t.salahMayyithDesc,
        subtitleAr: t.salahMayyithDesc,
        keywords: const [
          'mayyith',
          'janazah',
          'funeral',
          'talqeen',
          'ghusl',
          'kafan',
          'മയ്യിത്ത്',
          'ജനാസ',
          'തൽഖീൻ',
        ],
        onTap: () => widget.onOpenFeature('ibadah_mayyith'),
      ),
    ];

    // Section 2: Time, Calendar & Tools (balanced 3x2 grid)
    final toolActions = <_DashboardQuickAction>[
      _DashboardQuickAction(
        id: 'prayer_times',
        icon: Icons.mosque_rounded,
        accent: const Color(0xFF0B7A43),
        titleEn: t.actionPrayer,
        titleMl: t.actionPrayer,
        titleAr: t.actionPrayer,
        subtitleEn: 'Adhan, Iqamah & Alarms',
        subtitleMl: 'ബാങ്ക്, ഇഖാമത്ത്, അലാറം',
        subtitleAr: 'الأذان والإقامة',
        keywords: const ['prayer', 'salah', 'adhan', 'നിസ്കാരം', 'ബാങ്ക്'],
        onTap: () => widget.onOpenFeature('prayer_times'),
      ),
      _DashboardQuickAction(
        id: 'hijri_calendar',
        icon: Icons.calendar_month_rounded,
        accent: const Color(0xFF1565C0),
        titleEn: t.actionHijri,
        titleMl: t.actionHijri,
        titleAr: t.actionHijri,
        subtitleEn: 'Islamic Calendar',
        subtitleMl: 'ഹിജ്‌രി കലണ്ടർ',
        subtitleAr: 'التقويم الهجري',
        keywords: const ['hijri', 'calendar', 'date', 'ഹിജ്‌രി', 'കലണ്ടർ'],
        onTap: () => widget.onOpenFeature('hijri_calendar'),
      ),
      _DashboardQuickAction(
        id: 'counter',
        icon: Icons.touch_app_rounded,
        accent: const Color(0xFF0277BD),
        titleEn: t.actionCounter,
        titleMl: t.actionCounter,
        titleAr: t.actionCounter,
        subtitleEn: 'Digital Tasbih',
        subtitleMl: 'ഡിജിറ്റൽ തസ്ബീഹ്',
        subtitleAr: 'مسبحة رقمية',
        keywords: const ['counter', 'tasbih', 'dhikr', 'കൗണ്ടർ', 'തസ്ബീഹ്'],
        onTap: () => widget.onOpenFeature('tasbih'),
      ),
      _DashboardQuickAction(
        id: 'auto_silent',
        icon: settings.autoSilentMode == 'mute'
            ? Icons.volume_off_rounded
            : (settings.autoSilentMode == 'vibrate'
                ? Icons.vibration_rounded
                : (settings.autoSilentMode == 'dnd'
                    ? Icons.do_not_disturb_on_rounded
                    : Icons.notifications_off_rounded)),
        accent: const Color(0xFFC62828),
        titleEn: t.actionAutoSilent,
        titleMl: t.actionAutoSilent,
        titleAr: t.actionAutoSilent,
        subtitleEn: settings.autoSilentMode == 'mute'
            ? '${settings.autoSilentDurationMinutes}m Mute'
            : (settings.autoSilentMode == 'vibrate'
                ? '${settings.autoSilentDurationMinutes}m Vibrate'
                : (settings.autoSilentMode == 'dnd'
                    ? '${settings.autoSilentDurationMinutes}m DND'
                    : '${settings.autoSilentDurationMinutes}m Silent')),
        subtitleMl: settings.autoSilentMode == 'mute'
            ? '${settings.autoSilentDurationMinutes}മി. മ്യൂട്ട്'
            : (settings.autoSilentMode == 'vibrate'
                ? '${settings.autoSilentDurationMinutes}മി. വൈബ്രേഷൻ'
                : (settings.autoSilentMode == 'dnd'
                    ? '${settings.autoSilentDurationMinutes}മി. DND'
                    : '${settings.autoSilentDurationMinutes}മി. സൈലന്റ്')),
        subtitleAr: settings.autoSilentMode == 'mute'
            ? '${settings.autoSilentDurationMinutes} د كتم كامل'
            : (settings.autoSilentMode == 'vibrate'
                ? '${settings.autoSilentDurationMinutes} د اهتزاز'
                : (settings.autoSilentMode == 'dnd'
                    ? '${settings.autoSilentDurationMinutes} د DND'
                    : '${settings.autoSilentDurationMinutes} د صامت')),
        keywords: const [
          'silent',
          'dnd',
          'mute',
          'vibrate',
          'സൈലന്റ്',
          'നിശബ്ദം',
          'മ്യൂട്ട്',
          'വൈബ്രേഷൻ',
        ],
        onTap: () => _openAutoSilent(t),
      ),
      _DashboardQuickAction(
        id: 'export_pdf',
        icon: Icons.ios_share_rounded,
        accent: const Color(0xFF3949AB),
        titleEn: t.actionExport,
        titleMl: t.actionExport,
        titleAr: t.actionExport,
        subtitleEn: 'Print & Share PDF',
        subtitleMl: 'PDF & ടെക്സ്റ്റ്',
        subtitleAr: 'تصدير وطباعة',
        keywords: const ['export', 'pdf', 'share', 'print', 'എക്സ്പോർട്ട്'],
        onTap: () => widget.onOpenFeature('export'),
      ),
      _DashboardQuickAction(
        id: 'whiteboard',
        icon: Icons.draw_rounded,
        accent: const Color(0xFF0F766E),
        titleEn: t.actionWhiteboard,
        titleMl: t.actionWhiteboard,
        titleAr: t.actionWhiteboard,
        subtitleEn: t.whiteboardSubtitle,
        subtitleMl: t.whiteboardSubtitle,
        subtitleAr: t.whiteboardSubtitle,
        keywords: const [
          'whiteboard',
          'board',
          'draw',
          'handwriting',
          'write',
          'classroom',
          'വൈറ്റ്ബോർഡ്',
          'ബോർഡ്',
          'എഴുത്ത്',
          'سبورة',
        ],
        onTap: () => widget.onOpenFeature('whiteboard'),
      ),
      _DashboardQuickAction(
        id: 'arabi_malayalam',
        icon: Icons.translate_rounded,
        accent: const Color(0xFF047857),
        titleEn: t.actionArabiMalayalam,
        titleMl: t.actionArabiMalayalam,
        titleAr: t.actionArabiMalayalam,
        subtitleEn: t.arabiMalayalamSubtitle,
        subtitleMl: t.arabiMalayalamSubtitle,
        subtitleAr: t.arabiMalayalamSubtitle,
        keywords: const [
          'arabi malayalam',
          'arabimalayalam',
          'arabi-malayalam',
          'malayalam',
          'transliterate',
          'converter',
          'keyboard',
          'അറബി മലയാളം',
          'അറബിമലയാളം',
          'കീബോർഡ്',
          'കൺവെർട്ടർ',
          'عربي مليالم',
        ],
        onTap: () => widget.onOpenFeature('arabi_malayalam'),
      ),
      _DashboardQuickAction(
        id: 'media_library',
        icon: Icons.folder_special_rounded,
        accent: const Color(0xFFDC2626),
        titleEn: t.anyFileTitle,
        titleMl: t.anyFileTitle,
        titleAr: t.anyFileTitle,
        subtitleEn: t.anyFileFormatStrip,
        subtitleMl: t.anyFileFormatStrip,
        subtitleAr: t.anyFileFormatStrip,
        keywords: const [
          'anyfile',
          'pdf',
          'video',
          'audio',
          'image',
          'excel',
          'xlsx',
          'csv',
          'word',
          'docx',
          'ppt',
          'pptx',
          'reader',
          'player',
          'library',
          'folder',
          'downloads',
          'ibadia',
          'പിഡിഎഫ്',
          'വീഡിയോ',
          'ഓഡിയോ',
          'എക്സൽ',
          'വേഡ്',
          'فيديو',
          'ملفات',
        ],
        onTap: () => widget.onOpenFeature('media_library'),
      ),
      _DashboardQuickAction(
        id: 'settings',
        icon: Icons.settings_rounded,
        accent: const Color(0xFF546E7A),
        titleEn: t.actionSettings,
        titleMl: t.actionSettings,
        titleAr: t.actionSettings,
        subtitleEn: 'Theme, Audio & More',
        subtitleMl: 'തീം, ശബ്ദം, ഭാഷ',
        subtitleAr: 'التخصيص واللغة',
        keywords: const ['settings', 'theme', 'language', 'സെറ്റിംഗ്സ്'],
        onTap: () => widget.onNavigateTab(2),
      ),
    ];

    return Stack(
      children: [
        ListView(
          padding: const EdgeInsets.only(bottom: 92),
          children: [
            // 1. Curved Emerald Header Backdrop + Floating White Prayer Card
            Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 82,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          palette.headerBg,
                          AppBranding.darkEmerald,
                        ],
                      ),
                      borderRadius: const BorderRadius.vertical(
                        bottom: Radius.circular(28),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 0),
                  child: _DashboardFloatingPrayerCard(
                    cardBg: palette.cardBg,
                    cardBorder: palette.cardBorder,
                    onOpenPrayerTab: () => widget.onOpenFeature('prayer_times'),
                    onOpenAutoSilent: () => _openAutoSilent(t),
                  ),
                ),
              ],
            ),

            // Optional Continue Reading Shortcut
            if (lastRead != null) ...[
              const SizedBox(height: 12),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: hPad),
                child: Material(
                  color: cs.primaryContainer.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => widget.onOpenSurah(
                      lastRead.surahNumber,
                      ayahNo: lastRead.ayahNumber,
                      anchorOffsetPx: lastRead.anchorOffsetPx,
                      savedReadingMode: lastRead.readingMode,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.play_circle_fill_rounded,
                              color: cs.primary, size: 22),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${t.lastRead}: ${settings.appLanguage == 'ar' && lastRead.surahArabicName.isNotEmpty ? lastRead.surahArabicName : lastRead.surahName} · ${t.ayahLabel} ${lastRead.ayahNumber}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: cs.onPrimaryContainer,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 14,
                            color: cs.onPrimaryContainer,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],

            const SizedBox(height: 18),

            // 2. Section 1 — Reading & Learning
            Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: _HomeSectionHeader(
                icon: Icons.auto_stories_rounded,
                title: t.homeReadingSectionTitle,
                accent: isDark ? AppBranding.accentGold : cs.primary,
                cs: cs,
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: _DashboardActionGrid(
                actions: readingActions,
                appLanguage: settings.appLanguage,
                cardBg: palette.cardBg,
                cardBorder: palette.cardBorder,
                cs: cs,
                isDark: isDark,
                crossAxisCount: 3,
                mainAxisExtent: 116,
                showSubtitle: true,
                arabicSubtitles: true,
              ),
            ),

            const SizedBox(height: 22),

            // 3. Recent Activity (Strictly Last 7 Unique Quran Surahs, above Time, Calendar & Tools)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: Row(
                children: [
                  Expanded(
                    child: _HomeSectionHeader(
                      icon: Icons.history_rounded,
                      title: t.recentActivityTitle,
                      accent: isDark ? AppBranding.accentGold : cs.primary,
                      cs: cs,
                    ),
                  ),
                  if (recent.isNotEmpty)
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(44, 44),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      onPressed: () =>
                          ref.read(recentActivityProvider.notifier).clearAll(),
                      child: Text(
                        t.clearHistoryLabel,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (recent.isEmpty)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: hPad),
                child: Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                  decoration: BoxDecoration(
                    color: palette.cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: palette.cardBorder),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.menu_book_rounded,
                          size: 18, color: cs.onSurfaceVariant),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          t.recentActivityEmpty,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              Builder(
                builder: (ctx) {
                  final textScale = MediaQuery.textScalerOf(ctx)
                      .scale(1.0)
                      .clamp(0.85, 2.2);
                  final stripHeight =
                      (94.0 + math.max(0.0, textScale - 1.0) * 44.0)
                          .clamp(94.0, 156.0);
                  final cardWidth =
                      (176.0 * math.max(1.0, textScale * 0.72))
                          .clamp(176.0, 280.0);
                  return SizedBox(
                    height: stripHeight,
                    child: ListView.separated(
                      padding: EdgeInsets.symmetric(horizontal: hPad),
                      scrollDirection: Axis.horizontal,
                      itemCount: recent.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (_, idx) {
                        final item = recent[idx];
                        final iconColor =
                            isDark ? AppBranding.accentGold : cs.primary;
                        return Material(
                          color: palette.cardBg,
                          borderRadius: BorderRadius.circular(15),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(15),
                            onTap: () => _handleRecentTap(item),
                            child: Container(
                              width: cardWidth,
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(15),
                                border: Border.all(color: palette.cardBorder),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.03),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        width: 28,
                                        height: 28,
                                        decoration: BoxDecoration(
                                          color:
                                              iconColor.withValues(alpha: 0.13),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        alignment: Alignment.center,
                                        child: Icon(
                                          Icons.menu_book_rounded,
                                          size: 16,
                                          color: iconColor,
                                        ),
                                      ),
                                      const Spacer(),
                                      Text(
                                        item.timeAgoLabel(settings.appLanguage),
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: cs.onSurfaceVariant,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        item.titleFor(settings.appLanguage),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      Text(
                                        item.subtitleFor(settings.appLanguage),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: cs.onSurfaceVariant,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),

            const SizedBox(height: 22),

            // 4. Section 2 — Time, Calendar & Tools
            Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: _HomeSectionHeader(
                icon: Icons.widgets_rounded,
                title: t.homeToolsSectionTitle,
                accent: isDark
                    ? const Color(0xFF64B5F6)
                    : const Color(0xFF0277BD),
                cs: cs,
              ),
            ),
            const SizedBox(height: 10),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: _DashboardActionGrid(
                actions: toolActions,
                appLanguage: settings.appLanguage,
                cardBg: palette.cardBg,
                cardBorder: palette.cardBorder,
                cs: cs,
                isDark: isDark,
                crossAxisCount: 3,
                mainAxisExtent: 112,
                showSubtitle: true,
              ),
            ),

            const SizedBox(height: 18),

            // 5. Dedicated App & Updates Card (Check Updates, Install PWA, Download Android APK, Share)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad),
              child: HomeAppUpdatesCard(
                strings: t,
                cardBg: palette.cardBg,
                cardBorder: palette.cardBorder,
              ),
            ),
          ],
        ),

        // Floating Search Button (Screenshot-inspired pinned bottom-end action)
        PositionedDirectional(
          end: hPad,
          bottom: 16,
          child: FloatingActionButton(
            heroTag: 'dashboard_search_fab',
            backgroundColor: palette.headerBg,
            foregroundColor: Colors.white,
            elevation: 5,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            tooltip: t.dashboardSearchHint,
            onPressed: () => _showUniversalSearchSheet(
              context: context,
              strings: t,
              settings: settings,
              readingActions: readingActions,
              salahSubActions: salahSubActions,
              toolActions: toolActions,
              surahs: surahs,
              palette: palette,
            ),
            child: const Icon(Icons.search_rounded, size: 26),
          ),
        ),
      ],
    );
  }
}

class _DashboardFloatingPrayerCard extends ConsumerStatefulWidget {
  final Color cardBg;
  final Color cardBorder;
  final VoidCallback onOpenPrayerTab;
  final VoidCallback onOpenAutoSilent;

  const _DashboardFloatingPrayerCard({
    required this.cardBg,
    required this.cardBorder,
    required this.onOpenPrayerTab,
    required this.onOpenAutoSilent,
  });

  @override
  ConsumerState<_DashboardFloatingPrayerCard> createState() =>
      _DashboardFloatingPrayerCardState();
}

class _DashboardFloatingPrayerCardState
    extends ConsumerState<_DashboardFloatingPrayerCard> {
  Timer? _timer;
  DateTime _now = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _prayerName(String key, AppStrings t) {
    switch (key) {
      case 'fajr':
        return t.fajrName;
      case 'dhuhr':
        return t.dhuhrName;
      case 'asr':
        return t.asrName;
      case 'maghrib':
        return t.maghribName;
      case 'isha':
        return t.ishaName;
      default:
        return key;
    }
  }

  String _formatCountdown(Duration diff) {
    final safe = diff.isNegative ? Duration.zero : diff;
    final h = safe.inHours.toString().padLeft(2, '0');
    final m = (safe.inMinutes % 60).toString().padLeft(2, '0');
    final s = (safe.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final prayerState = ref.watch(prayerTimesProvider);
    final alarmState = ref.watch(prayerAlarmProvider);
    final settings = ref.watch(settingsProvider);
    final t = ref.watch(stringsProvider);
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accentColor = isDark ? AppBranding.accentGold : cs.primary;
    final data = prayerState.data;

    ({String name, DateTime time, double progress})? nextInfo;
    if (data != null) {
      final todayTimes = <({String key, DateTime time})>[
        for (final key in AlAdhanCatalog.fivePrayerKeys)
          (
            key: key,
            time: data.tunedTimeFor(key, settings.tuneFor(key), _now),
          ),
      ];
      int nextIdx = -1;
      for (int i = 0; i < todayTimes.length; i++) {
        if (todayTimes[i].time.isAfter(_now)) {
          nextIdx = i;
          break;
        }
      }

      DateTime prevTime;
      DateTime nextTime;
      String nextName;
      if (nextIdx >= 0) {
        nextName = _prayerName(todayTimes[nextIdx].key, t);
        nextTime = todayTimes[nextIdx].time;
        if (nextIdx > 0) {
          prevTime = todayTimes[nextIdx - 1].time;
        } else {
          final yesterday = _now.subtract(const Duration(days: 1));
          prevTime = data.tunedTimeFor(
            'isha',
            settings.prayerTuneIsha,
            yesterday,
          );
        }
      } else {
        final tomorrow = _now.add(const Duration(days: 1));
        nextName = t.fajrName;
        nextTime = data.tunedTimeFor('fajr', settings.prayerTuneFajr, tomorrow);
        prevTime = todayTimes.last.time;
      }

      final totalSecs = nextTime.difference(prevTime).inSeconds.clamp(1, 86400);
      final elapsedSecs = _now.difference(prevTime).inSeconds.clamp(0, totalSecs);
      nextInfo = (
        name: nextName,
        time: nextTime,
        progress: (elapsedSecs / totalSecs).clamp(0.04, 1.0),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: widget.cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: widget.cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onOpenPrayerTab,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  MediaQuery.sizeOf(context).width < 370 ? 13 : 16,
                  14,
                  MediaQuery.sizeOf(context).width < 370 ? 13 : 16,
                  12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (data != null)
                                Text(
                                  '${data.hijriDay} ${HijriMonthCatalog.monthName(data.hijriMonthNumber, contentLangFor(t.lang))}${t.lang == 'ar' ? '' : ' (${data.hijriMonthAr})'} ${data.hijriYear} ${t.hijriEraShort}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: cs.onSurfaceVariant,
                                  ),
                                )
                              else
                                Text(
                                  t.nextPrayerLabel,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                              const SizedBox(height: 2),
                              Text(
                                nextInfo?.name ?? t.actionPrayer,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize:
                                      MediaQuery.sizeOf(context).width < 370
                                          ? 20
                                          : 23,
                                  fontWeight: FontWeight.w900,
                                  color: accentColor,
                                  height: 1.12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (nextInfo != null)
                          Text(
                            DailyPrayerData.format12Hour(
                              nextInfo.time,
                              am: t.amLabel,
                              pm: t.pmLabel,
                            ),
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: MediaQuery.sizeOf(context).width < 370
                                  ? 20
                                  : 23,
                              fontWeight: FontWeight.w800,
                              color: cs.onSurface,
                              height: 1.2,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          Icons.location_on_rounded,
                          size: 14,
                          color: cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            settings.displayLocationLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (nextInfo != null) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            flex: 0,
                            child: Text(
                              t.remainingLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: MediaQuery.sizeOf(context).width < 370
                                    ? 11
                                    : 12,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            _formatCountdown(nextInfo.time.difference(_now)),
                            style: TextStyle(
                              fontSize: MediaQuery.sizeOf(context).width < 370
                                  ? 13.5
                                  : 14.5,
                              fontWeight: FontWeight.w800,
                              color: cs.onSurface,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (alarmState.autoSilentActiveNow) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: cs.primaryContainer.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          children: [
                            Icon(
                                settings.autoSilentMode == 'mute'
                                    ? Icons.volume_off_rounded
                                    : (settings.autoSilentMode == 'vibrate'
                                        ? Icons.vibration_rounded
                                        : (settings.autoSilentMode == 'dnd'
                                            ? Icons.do_not_disturb_on_rounded
                                            : Icons.notifications_off_rounded)),
                                size: 16,
                                color: accentColor),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                t.dndActiveNowBannerForMode(
                                    settings.autoSilentMode),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: accentColor,
                                ),
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                              ),
                              onPressed: () => ref
                                  .read(prayerAlarmProvider.notifier)
                                  .restoreNormalRingerNow(),
                              child: Text(
                                t.restoreSoundNowBtn,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (nextInfo != null)
                ClipRRect(
                  child: LinearProgressIndicator(
                    value: nextInfo.progress,
                    minHeight: 4,
                    backgroundColor:
                        cs.surfaceContainerHighest.withValues(alpha: 0.45),
                    valueColor: AlwaysStoppedAnimation<Color>(accentColor),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HomeSectionHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final Color accent;
  final ColorScheme cs;

  const _HomeSectionHeader({
    required this.icon,
    required this.title,
    required this.accent,
    required this.cs,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.13),
            borderRadius: BorderRadius.circular(8),
          ),
          alignment: Alignment.center,
          child: Icon(icon, size: 16, color: accent),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16.5,
              fontWeight: FontWeight.w800,
              color: cs.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}

class _DashboardActionGrid extends StatelessWidget {
  final List<_DashboardQuickAction> actions;
  final String appLanguage;
  final Color cardBg;
  final Color cardBorder;
  final ColorScheme cs;
  final bool isDark;
  final int crossAxisCount;
  final double mainAxisExtent;
  final bool showSubtitle;
  final bool arabicSubtitles;

  const _DashboardActionGrid({
    required this.actions,
    required this.appLanguage,
    required this.cardBg,
    required this.cardBorder,
    required this.cs,
    required this.isDark,
    this.crossAxisCount = 3,
    this.mainAxisExtent = 102,
    this.showSubtitle = false,
    this.arabicSubtitles = false,
  });

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context)
        .scale(1.0)
        .clamp(0.85, 2.2);
    final isCompactPhone = MediaQuery.sizeOf(context).width < 365;
    final double dynamicExtent = mainAxisExtent +
        math.max(0.0, textScale - 1.0) * (showSubtitle ? 52.0 : 48.0);

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        mainAxisSpacing: isCompactPhone ? 8 : 11,
        crossAxisSpacing: isCompactPhone ? 8 : 11,
        mainAxisExtent: dynamicExtent,
      ),
      itemCount: actions.length,
      itemBuilder: (_, idx) {
        final action = actions[idx];
        final iconTint = isDark && action.accent == cs.primary
            ? AppBranding.accentGold
            : action.accent;
        return Material(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: action.onTap,
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: isCompactPhone ? 6 : 8,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: cardBorder),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.035),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: showSubtitle ? 40 : 44,
                    height: showSubtitle ? 40 : 44,
                    decoration: BoxDecoration(
                      color: iconTint.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: iconTint.withValues(alpha: 0.22),
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      action.icon,
                      size: showSubtitle ? 22 : 24,
                      color: iconTint,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    action.titleFor(appLanguage),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: showSubtitle ? 12.0 : 12.2,
                      fontWeight: FontWeight.w700,
                      height: 1.18,
                    ),
                  ),
                  if (showSubtitle) ...[
                    const SizedBox(height: 2),
                    Directionality(
                      textDirection: arabicSubtitles
                          ? TextDirection.rtl
                          : Directionality.of(context),
                      child: Text(
                        action.subtitleFor(appLanguage),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: arabicSubtitles
                            ? TextStyle(
                                fontFamily: 'Amiri',
                                fontFamilyFallback: const ['NotoSansArabic'],
                                fontSize: 11.4,
                                fontWeight: FontWeight.w600,
                                height: 1.32,
                                color: cs.onSurfaceVariant,
                              )
                            : TextStyle(
                                fontSize: 10.0,
                                fontWeight: FontWeight.w500,
                                color: cs.onSurfaceVariant,
                              ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}


class _UniversalSearchSheet extends ConsumerStatefulWidget {
  final BuildContext parentContext;
  final AppStrings strings;
  final AppSettings settings;
  final List<SurahSummary> surahs;
  final List<DeepSearchToolItem> tools;
  final ({Color cardBg, Color cardBorder, Color headerBg}) palette;
  final void Function(int tabIndex, {int? subTab}) onNavigateTab;
  final Future<void> Function(String featureId) onOpenFeature;
  final void Function(
    int surahNo, {
    int? ayahNo,
    double? anchorOffsetPx,
    String? savedReadingMode,
  }) onOpenSurah;
  final VoidCallback onOpenTajweedGuide;
  final VoidCallback onOpenAutoSilent;

  const _UniversalSearchSheet({
    required this.parentContext,
    required this.strings,
    required this.settings,
    required this.surahs,
    required this.tools,
    required this.palette,
    required this.onNavigateTab,
    required this.onOpenFeature,
    required this.onOpenSurah,
    required this.onOpenTajweedGuide,
    required this.onOpenAutoSilent,
  });

  @override
  ConsumerState<_UniversalSearchSheet> createState() =>
      _UniversalSearchSheetState();
}

class _UniversalSearchSheetState extends ConsumerState<_UniversalSearchSheet> {
  final TextEditingController _textCtrl = TextEditingController();
  String _rawQuery = '';
  DeepSearchCategory _selectedCategory = DeepSearchCategory.all;
  IbadahSearchBundles _ibadah = const IbadahSearchBundles();
  List<QuranAyahSearchHit> _cachedHits = const [];
  List<QuranAyahSearchHit> _onlineHits = const [];
  bool _isSearchingOnline = false;
  bool _onlineFailed = false;
  Timer? _debounce;
  int _searchSeq = 0;

  @override
  void initState() {
    super.initState();
    IbadahSearchBundles.loadAll().then((loaded) {
      if (mounted) {
        setState(() => _ibadah = loaded);
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _textCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final seq = ++_searchSeq;
    final trimmed = value.trim();

    setState(() {
      _rawQuery = value;
      _onlineFailed = false;
      if (trimmed.length < 2) {
        _cachedHits = const [];
        _onlineHits = const [];
        _isSearchingOnline = false;
      }
    });

    if (trimmed.length < 2) return;

    // 1. Offline cached Surah / translation search immediately
    QuranApiService()
        .searchCachedAyahsOffline(
          trimmed,
          surahs: widget.surahs,
          maxResults: 14,
        )
        .then((hits) {
          if (!mounted || seq != _searchSeq) return;
          setState(() => _cachedHits = hits);
        });

    // 2. Debounced online Ayah search if not purely a direct surah:ayah reference
    final isPureRef =
        DeepSearchService.parseAyahReference(trimmed, widget.surahs) != null &&
            RegExp(r'^[\d\u0660-\u0669\u06F0-\u06F9:\s./]+$').hasMatch(trimmed);
    if (!isPureRef && trimmed.length >= 3) {
      setState(() => _isSearchingOnline = true);
      _debounce = Timer(const Duration(milliseconds: 420), () {
        _runOnlineSearch(seq, trimmed);
      });
    } else {
      setState(() {
        _onlineHits = const [];
        _isSearchingOnline = false;
      });
    }
  }

  Future<void> _runOnlineSearch(int seq, String query) async {
    final res = await QuranApiService().searchAyahsOnline(
      query,
      appLanguage: widget.settings.appLanguage,
      maxResults: 16,
    );
    if (!mounted || seq != _searchSeq) return;
    setState(() {
      _onlineHits = res.hits;
      _onlineFailed = res.offlineOrFailed;
      _isSearchingOnline = false;
    });
  }

  String _categoryLabel(DeepSearchCategory cat) {
    final t = widget.strings;
    switch (cat) {
      case DeepSearchCategory.all:
        return t.searchFilterAll;
      case DeepSearchCategory.quran:
        return t.searchFilterQuran;
      case DeepSearchCategory.ibadah:
        return t.searchFilterIbadah;
      case DeepSearchCategory.adhkar:
        return t.searchFilterAdhkar;
      case DeepSearchCategory.tajweed:
        return t.searchFilterTajweed;
      case DeepSearchCategory.namesAndTools:
        return t.searchFilterNamesTools;
    }
  }

  void _routeResult(DeepSearchResult result) {
    final navCtx = widget.parentContext;
    Navigator.of(context).pop();
    final target = result.target;
    switch (target) {
      case DeepSurahTarget(:final surahNumber):
        widget.onOpenSurah(surahNumber);
        break;
      case DeepAyahTarget(:final surahNumber, :final ayahNumber):
        widget.onOpenSurah(surahNumber, ayahNo: ayahNumber);
        break;
      case DeepIbadahTarget(:final section, :final itemIndex, :final anchorId):
        openIbadahTargetPage(
          navCtx,
          section: section,
          itemIndex: itemIndex,
          anchorId: anchorId,
          onOpenSurah: (s) => widget.onOpenSurah(s),
        );
        break;
      case DeepAdhkarTarget(
          :final kind,
          :final categoryKey,
          :final entryId,
        ):
        openAdhkarEntryDetail(
          navCtx,
          kind: kind,
          categoryKey: categoryKey,
          entryId: entryId,
        );
        break;
      case DeepTasbihTarget(:final presetId):
        Navigator.of(navCtx).push<void>(
          MaterialPageRoute(
            builder: (_) => StandaloneFeatureScreen(
              featureId: 'tasbih',
              initialTasbihPresetId: presetId,
              onOpenSurah: (s, {ayahNo}) =>
                  widget.onOpenSurah(s, ayahNo: ayahNo),
            ),
          ),
        );
        break;
      case DeepAsmaulHusnaTarget(:final nameNumber):
        Navigator.of(navCtx).push<void>(
          MaterialPageRoute(
            builder: (_) => StandaloneFeatureScreen(
              featureId: 'names_99',
              initialNameNumber: nameNumber,
              onOpenSurah: (s, {ayahNo}) =>
                  widget.onOpenSurah(s, ayahNo: ayahNo),
            ),
          ),
        );
        break;
      case DeepTajweedRuleTarget(:final rule):
        Navigator.of(navCtx).push<void>(
          MaterialPageRoute(
            builder: (_) => TajweedColorPaletteScreen(initialRule: rule),
          ),
        );
        break;
      case DeepTajweedPrimerTarget(:final chapterIndex, :final blockIndex):
        Navigator.of(navCtx).push<void>(
          MaterialPageRoute(
            builder: (_) => TajweedBriefGuideChapterScreen(
              initialIndex: chapterIndex,
              initialBlockIndex: blockIndex,
            ),
          ),
        );
        break;
      case DeepTtqLessonTarget(:final lessonId, :final blockIndex):
        Navigator.of(navCtx).push<void>(
          MaterialPageRoute(
            builder: (_) => TtqLessonScreen(
              lessonId: lessonId,
              initialBlockIndex: blockIndex,
            ),
          ),
        );
        break;
      case DeepTajweedChartTarget(:final tableId, :final rowIndex):
        Navigator.of(navCtx).push<void>(
          MaterialPageRoute(
            builder: (_) => TajweedChartScreen(
              initialTableId: tableId,
              initialRowIndex: rowIndex,
            ),
          ),
        );
        break;
      case DeepMakharijTarget(
          :final letterId,
          :final compareIdA,
          :final compareIdB,
        ):
        Navigator.of(navCtx).push<void>(
          MaterialPageRoute(
            builder: (_) => MakharijPhotoAtlasScreen(
              initialLetterId: letterId,
              initialCompareIdA: compareIdA,
              initialCompareIdB: compareIdB,
            ),
          ),
        );
        break;
      case DeepFeatureActionTarget(:final featureId):
        switch (featureId) {
          case 'read_quran':
            widget.onNavigateTab(1, subTab: 0);
            break;
          case 'settings':
            widget.onNavigateTab(2);
            break;
          case 'tajweed_guide':
            widget.onOpenTajweedGuide();
            break;
          case 'auto_silent':
            widget.onOpenAutoSilent();
            break;
          default:
            widget.onOpenFeature(featureId);
            break;
        }
        break;
      case DeepMajlisunnoorTarget(:final anchorId):
        Navigator.of(navCtx).push<void>(
          MaterialPageRoute(
            builder: (_) => MajlisunnoorScreen(initialAnchorId: anchorId),
          ),
        );
        break;
      case DeepHaddadTarget(:final anchorId):
        Navigator.of(navCtx).push<void>(
          MaterialPageRoute(
            builder: (_) => HaddadScreen(initialAnchorId: anchorId),
          ),
        );
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.strings;
    final settings = widget.settings;
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tasbihPresets = ref.watch(tasbihProvider).allPresets;
    final headingLang = settings.ibadahMalayalamHeadings
        ? 'ml'
        : contentLangFor(settings.appLanguage);
    final expLang = explanationLangFor(settings.appLanguage);

    final allResults = DeepSearchService.searchLocal(
      rawQuery: _rawQuery,
      strings: t,
      appLanguage: settings.appLanguage,
      headingLang: headingLang,
      expLang: expLang,
      isDark: isDark,
      surahs: widget.surahs,
      ibadah: _ibadah,
      tasbihPresets: tasbihPresets,
      tools: widget.tools,
      cachedAyahHits: _cachedHits,
      onlineAyahHits: _onlineHits,
    );

    final countsByCategory = <DeepSearchCategory, int>{
      for (final c in DeepSearchCategory.values) c: 0,
    };
    for (final r in allResults) {
      countsByCategory[r.category] = (countsByCategory[r.category] ?? 0) + 1;
    }

    final visibleResults = _selectedCategory == DeepSearchCategory.all
        ? allResults
        : allResults
            .where((r) => r.category == _selectedCategory)
            .toList(growable: false);

    return Directionality(
      textDirection: t.textDirection,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.86,
        minChildSize: 0.52,
        maxChildSize: 0.95,
        builder: (_, scrollCtrl) {
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: TextField(
                  controller: _textCtrl,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: t.dashboardSearchHint,
                    prefixIcon: const Icon(Icons.search_rounded, size: 21),
                    suffixIcon: _rawQuery.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _textCtrl.clear();
                              _onQueryChanged('');
                            },
                            icon: const Icon(Icons.close_rounded, size: 19),
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: widget.palette.cardBg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: widget.palette.cardBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: widget.palette.cardBorder),
                    ),
                  ),
                  onChanged: _onQueryChanged,
                ),
              ),
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    for (final cat in DeepSearchCategory.values)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 8),
                        child: ChoiceChip(
                          label: Text(
                            _rawQuery.trim().isNotEmpty &&
                                    cat != DeepSearchCategory.all &&
                                    (countsByCategory[cat] ?? 0) > 0
                                ? '${_categoryLabel(cat)} (${countsByCategory[cat]})'
                                : _categoryLabel(cat),
                            style: const TextStyle(
                              fontSize: 12.2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          selected: _selectedCategory == cat,
                          onSelected: (_) =>
                              setState(() => _selectedCategory = cat),
                        ),
                      ),
                  ],
                ),
              ),
              if (_isSearchingOnline) ...[
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const LinearProgressIndicator(minHeight: 2.5),
                      const SizedBox(height: 4),
                      Text(
                        t.searchingQuranAyahsLabel,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: cs.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (_onlineFailed && _rawQuery.trim().length >= 3) ...[
                const SizedBox(height: 6),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.cloud_off_rounded,
                          size: 15,
                          color: cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            t.offlineSearchNotice,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 6),
              Expanded(
                child: visibleResults.isEmpty
                    ? ListView(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                        children: [
                          Container(
                            padding: const EdgeInsets.all(22),
                            decoration: BoxDecoration(
                              color: widget.palette.cardBg,
                              borderRadius: BorderRadius.circular(16),
                              border:
                                  Border.all(color: widget.palette.cardBorder),
                            ),
                            child: Text(
                              t.noSearchResults,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: cs.onSurfaceVariant),
                            ),
                          ),
                        ],
                      )
                    : ListView.builder(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(16, 2, 16, 24),
                        itemCount: visibleResults.length,
                        itemBuilder: (_, idx) {
                          final item = visibleResults[idx];
                          return _SearchResultTile(
                            icon: item.icon,
                            accent: item.accent,
                            title: item.title,
                            arabicPreview: item.arabicPreview,
                            breadcrumb: item.breadcrumb,
                            snippet: item.snippet,
                            directBadgeLabel:
                                item.isDirectJump ? t.directJumpBadge : null,
                            cardBg: widget.palette.cardBg,
                            cardBorder: widget.palette.cardBorder,
                            onTap: () => _routeResult(item),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SearchResultTile extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String title;
  final String? arabicPreview;
  final String breadcrumb;
  final String? snippet;
  final String? directBadgeLabel;
  final Color cardBg;
  final Color cardBorder;
  final VoidCallback onTap;

  const _SearchResultTile({
    required this.icon,
    required this.accent,
    required this.title,
    this.arabicPreview,
    required this.breadcrumb,
    this.snippet,
    this.directBadgeLabel,
    required this.cardBg,
    required this.cardBorder,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasArabic = arabicPreview != null && arabicPreview!.trim().isNotEmpty;
    final hasSnippet = snippet != null && snippet!.trim().isNotEmpty;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: cardBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: cardBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  margin: const EdgeInsets.only(top: 2),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 19, color: accent),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13.8,
                                fontWeight: FontWeight.w800,
                                height: 1.28,
                              ),
                            ),
                          ),
                          if (hasArabic) ...[
                            const SizedBox(width: 8),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 130),
                              child: Directionality(
                                textDirection: TextDirection.rtl,
                                child: Text(
                                  arabicPreview!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.amiri(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    color: accent,
                                    height: 1.25,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              breadcrumb,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.4,
                                fontWeight: FontWeight.w600,
                                color: accent,
                              ),
                            ),
                          ),
                          if (directBadgeLabel != null) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1.5,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                directBadgeLabel!,
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: accent,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (hasSnippet) ...[
                        const SizedBox(height: 4),
                        Text(
                          snippet!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.38,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
