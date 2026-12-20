import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../core/theme/app_typography.dart';
import '../core/theme/quran_fonts.dart';
import '../data/majlisunnoor_baith_data.dart';
import '../data/majlisunnoor_data.dart';
import '../providers/quran_providers.dart';
import '../services/export_service.dart';
import '../services/majlisunnoor_export_service.dart';
import '../services/storage_service.dart';
import '../widgets/ornate_marker_widgets.dart';
import '../widgets/tv_mode_widgets.dart';
import '../widgets/web_pwa_widgets.dart';

class MajlisunnoorScreen extends ConsumerStatefulWidget {
  final String? initialAnchorId;

  const MajlisunnoorScreen({
    super.key,
    this.initialAnchorId,
  });

  @override
  ConsumerState<MajlisunnoorScreen> createState() => _MajlisunnoorScreenState();
}

class _MajlisunnoorScreenState extends ConsumerState<MajlisunnoorScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  final Map<String, GlobalKey> _anchorKeys = <String, GlobalKey>{};
  final Map<String, int> _recitationCounts = <String, int>{};

  String? _highlightedAnchorId;
  Timer? _highlightTimer;
  bool _isExportingPdf = false;

  static const List<({String id, int target})> _countedUnits = [
    (id: 'surah_fatiha_7x', target: 7),
    (id: 'surah_ikhlas_open', target: 1),
    (id: 'surah_falaq_open', target: 1),
    (id: 'surah_nas_open', target: 1),
    (id: 'surah_fatiha_pre_yaseen', target: 1),
    (id: 'surah_yaseen', target: 1),
    (id: 'surah_ikhlas_3x', target: 3),
    (id: 'surah_falaq_close', target: 1),
    (id: 'surah_nas_close', target: 1),
  ];

  GlobalKey _keyFor(String anchorId) =>
      _anchorKeys.putIfAbsent(anchorId, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    if (widget.initialAnchorId != null &&
        widget.initialAnchorId!.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _jumpToAnchor(widget.initialAnchorId!.trim(), highlight: true);
      });
    }
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    _scrollCtrl.dispose();
    super.dispose();
  }

  int _countFor(String id) => _recitationCounts[id] ?? 0;

  int get _totalCompletedUnits {
    int sum = 0;
    for (final u in _countedUnits) {
      sum += _countFor(u.id).clamp(0, u.target);
    }
    return sum;
  }

  int get _totalTargetUnits =>
      _countedUnits.fold<int>(0, (prev, u) => prev + u.target);

  void _incrementCount(String id, int target) {
    final current = _countFor(id);
    if (target == 1) {
      HapticFeedback.selectionClick();
      setState(() {
        _recitationCounts[id] = current == 0 ? 1 : 0;
      });
      return;
    }

    if (current < target) {
      final next = current + 1;
      if (next >= target) {
        HapticFeedback.mediumImpact();
      } else {
        HapticFeedback.lightImpact();
      }
      setState(() {
        _recitationCounts[id] = next;
      });
    } else {
      HapticFeedback.selectionClick();
    }
  }

  void _decrementCount(String id) {
    final current = _countFor(id);
    if (current <= 0) return;
    HapticFeedback.selectionClick();
    setState(() {
      _recitationCounts[id] = current - 1;
    });
  }

  void _resetSingleCount(String id) {
    if (_countFor(id) == 0) return;
    HapticFeedback.selectionClick();
    setState(() {
      _recitationCounts.remove(id);
    });
  }

  void _resetAllCounts() {
    if (_recitationCounts.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _recitationCounts.clear();
    });
  }

  Future<void> _jumpToAnchor(String anchorId, {bool highlight = false}) async {
    if (!mounted) return;
    final ctx = _anchorKeys[anchorId]?.currentContext;
    if (ctx == null || !ctx.mounted) return;
    await Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      alignment: 0.08,
    );

    if (highlight && mounted) {
      _highlightTimer?.cancel();
      setState(() => _highlightedAnchorId = anchorId);
      _highlightTimer = Timer(const Duration(milliseconds: 2400), () {
        if (mounted) {
          setState(() => _highlightedAnchorId = null);
        }
      });
    }
  }

  Future<void> _copyText(String text, AppStrings t) async {
    await Clipboard.setData(ClipboardData(text: text));
    HapticFeedback.selectionClick();
    if (!mounted) return;
    showTopForegroundNotice(
      context,
      message: t.majlisCopiedNotice,
      textDirection: t.textDirection,
      icon: Icons.copy_rounded,
    );
  }

  String _resolvedExportArabicFont(AppSettings settings) {
    final opt = QuranFonts.resolve(settings.quranFontId);
    return opt.bundledFamily ?? 'Amiri';
  }

  Future<void> _downloadPdf(AppStrings t, AppSettings settings) async {
    if (_isExportingPdf) return;
    setState(() => _isExportingPdf = true);
    showTopForegroundNotice(
      context,
      message: t.majlisPreparingPdf,
      textDirection: t.textDirection,
      icon: Icons.picture_as_pdf_rounded,
    );

    try {
      final saved = await MajlisunnoorExportService.downloadPdf(
        arabicFontFamily: _resolvedExportArabicFont(settings),
      );
      if (!mounted) return;
      if (saved) {
        showTopForegroundNotice(
          context,
          message: t.majlisPdfSavedNotice,
          textDirection: t.textDirection,
          icon: Icons.download_done_rounded,
        );
      }
    } catch (_) {
      if (!mounted) return;
      showTopForegroundNotice(
        context,
        message: t.majlisPdfFailedNotice,
        textDirection: t.textDirection,
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _isExportingPdf = false);
      }
    }
  }

  Future<void> _sharePdf(AppStrings t, AppSettings settings) async {
    if (_isExportingPdf) return;
    setState(() => _isExportingPdf = true);
    showTopForegroundNotice(
      context,
      message: t.majlisPreparingPdf,
      textDirection: t.textDirection,
      icon: Icons.picture_as_pdf_rounded,
    );

    try {
      await MajlisunnoorExportService.sharePdf(
        arabicFontFamily: _resolvedExportArabicFont(settings),
        title: t.majlisunnoorTitle,
      );
    } catch (_) {
      if (!mounted) return;
      showTopForegroundNotice(
        context,
        message: t.majlisPdfFailedNotice,
        textDirection: t.textDirection,
        isError: true,
      );
    } finally {
      if (mounted) {
        setState(() => _isExportingPdf = false);
      }
    }
  }

  Future<void> _shareFullText(AppStrings t) async {
    await ExportService.shareText(
      MajlisunnoorCatalog.formatFullPlainText(),
      subject: t.majlisunnoorTitle,
    );
  }

  void _openShareSheet(AppStrings t, AppSettings settings) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) {
        return Directionality(
          textDirection: t.textDirection,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    minTileHeight: 54,
                    leading: const Icon(Icons.picture_as_pdf_rounded),
                    title: Text(t.majlisSharePdf),
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      _sharePdf(t, settings);
                    },
                  ),
                  ListTile(
                    minTileHeight: 54,
                    leading: const Icon(Icons.article_outlined),
                    title: Text(t.majlisShareText),
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      _shareFullText(t);
                    },
                  ),
                  ListTile(
                    minTileHeight: 54,
                    leading: const Icon(Icons.copy_all_rounded),
                    title: Text(t.majlisCopyAll),
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      _copyText(MajlisunnoorCatalog.formatFullPlainText(), t);
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = ref.watch(stringsProvider);
    final settings = ref.watch(settingsProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isSepia = settings.themeMode == 'sepia';

    final double arabicPx = AppTypography.readingArabicPx(settings);

    final Color headerBg =
        isDark ? AppBranding.darkEmerald : AppBranding.headerEmerald;
    final Color canvasBg = isDark
        ? const Color(0xFF0A0D0C)
        : (isSepia ? const Color(0xFFFBF6E9) : const Color(0xFFF3F6F4));
    final Color cardBg = isDark
        ? const Color(0xFF131916)
        : (isSepia ? const Color(0xFFFFFDF7) : Colors.white);
    final Color cardBorder = isDark
        ? const Color(0xFF24342C)
        : (isSepia ? const Color(0xFFE6DEC7) : const Color(0xFFBCE3D2));
    final Color inkColor = isDark
        ? const Color(0xFFF1F5F9)
        : (isSepia ? const Color(0xFF2B2118) : const Color(0xFF111827));
    final Color emeraldAccent =
        isDark ? const Color(0xFF34D399) : const Color(0xFF047857);
    final Color crimsonAccent =
        isDark ? const Color(0xFFF87171) : const Color(0xFFB91C1C);
    final Color basmalahBlue =
        isDark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8);
    final Color highlightBorder =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);

    final double hPad = responsivePageHorizontalPadding(
      context,
      tvModeEnabled: settings.tvModeEnabled,
      normalMaxWidth: 920,
      minPad: 12,
    );

    final int doneUnits = _totalCompletedUnits;
    final int targetUnits = _totalTargetUnits;

    return Directionality(
      textDirection: t.textDirection,
      child: Scaffold(
        backgroundColor: canvasBg,
        appBar: AppBar(
          backgroundColor: headerBg,
          foregroundColor: Colors.white,
          elevation: 0,
          titleSpacing: 4,
          title: Text(
            t.majlisunnoorTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 18,
            ),
          ),
          actions: [
            const AppBarFontSizeControls(),
            IconButton(
              tooltip: t.majlisCopyAll,
              icon: const Icon(Icons.copy_all_rounded),
              onPressed: () =>
                  _copyText(MajlisunnoorCatalog.formatFullPlainText(), t),
            ),
            IconButton(
              tooltip: t.majlisShareLabel,
              icon: const Icon(Icons.share_rounded),
              onPressed: _isExportingPdf
                  ? null
                  : () => _openShareSheet(t, settings),
            ),
            IconButton(
              tooltip: t.majlisDownloadPdf,
              icon: _isExportingPdf
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.download_rounded),
              onPressed:
                  _isExportingPdf ? null : () => _downloadPdf(t, settings),
            ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(38),
            child: Padding(
              padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 8),
              child: Row(
                children: [
                  Icon(
                    doneUnits >= targetUnits
                        ? Icons.verified_rounded
                        : Icons.track_changes_rounded,
                    size: 16,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    t.majlisOverallProgressLabel(doneUnits, targetUnits),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: targetUnits > 0 ? doneUnits / targetUnits : 0,
                        minHeight: 5.5,
                        backgroundColor: Colors.white.withValues(alpha: 0.24),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Colors.white,
                        ),
                      ),
                    ),
                  ),
                  if (_recitationCounts.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Tooltip(
                      message: t.majlisResetCounters,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: _resetAllCounts,
                        child: Container(
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 30,
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          alignment: Alignment.center,
                          child: const Icon(
                            Icons.refresh_rounded,
                            size: 18,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        body: NoTextScaling(
          child: SingleChildScrollView(
            controller: _scrollCtrl,
            padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Decorative Booklet Title Banner
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 16,
                  ),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: emeraldAccent.withValues(alpha: 0.65),
                      width: 1.8,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: emeraldAccent.withValues(alpha: 0.08),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Directionality(
                    textDirection: TextDirection.rtl,
                    child: Text(
                      MajlisunnoorCatalog.bookletTitleArabic,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'Amiri',
                        fontSize: (arabicPx * 1.48).clamp(28.0, 66.0),
                        fontWeight: FontWeight.w700,
                        color: emeraldAccent,
                        height: 1.35,
                      ),
                    ),
                  ),
                ),

                      const SizedBox(height: 16),

                      // Section 1: Opening Surahs (Fatiha 7x, Ikhlas, Falaq, Nas)
                      KeyedSubtree(
                        key: _keyFor('sec_opening_surahs'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildSurahCard(
                              block: MajlisunnoorCatalog.openingFatiha,
                              settings: settings,
                              t: t,
                              arabicPx: arabicPx,
                              cardBg: cardBg,
                              cardBorder: cardBorder,
                              highlightBorder: highlightBorder,
                              inkColor: inkColor,
                              emeraldAccent: emeraldAccent,
                              crimsonAccent: crimsonAccent,
                              basmalahBlue: basmalahBlue,
                              showTitle: true,
                            ),
                            const SizedBox(height: 14),
                            _buildSurahCard(
                              block: MajlisunnoorCatalog.openingIkhlas,
                              settings: settings,
                              t: t,
                              arabicPx: arabicPx,
                              cardBg: cardBg,
                              cardBorder: cardBorder,
                              highlightBorder: highlightBorder,
                              inkColor: inkColor,
                              emeraldAccent: emeraldAccent,
                              crimsonAccent: crimsonAccent,
                              basmalahBlue: basmalahBlue,
                              showTitle: false,
                            ),
                            const SizedBox(height: 14),
                            _buildSurahCard(
                              block: MajlisunnoorCatalog.openingFalaq,
                              settings: settings,
                              t: t,
                              arabicPx: arabicPx,
                              cardBg: cardBg,
                              cardBorder: cardBorder,
                              highlightBorder: highlightBorder,
                              inkColor: inkColor,
                              emeraldAccent: emeraldAccent,
                              crimsonAccent: crimsonAccent,
                              basmalahBlue: basmalahBlue,
                              showTitle: false,
                            ),
                            const SizedBox(height: 14),
                            _buildSurahCard(
                              block: MajlisunnoorCatalog.openingNas,
                              settings: settings,
                              t: t,
                              arabicPx: arabicPx,
                              cardBg: cardBg,
                              cardBorder: cardBorder,
                              highlightBorder: highlightBorder,
                              inkColor: inkColor,
                              emeraldAccent: emeraldAccent,
                              crimsonAccent: crimsonAccent,
                              basmalahBlue: basmalahBlue,
                              showTitle: false,
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 18),

                      // Section 2: Opening Dua (Page 2)
                      KeyedSubtree(
                        key: _keyFor('sec_opening_dua'),
                        child: _buildDuaCard(
                          dua: MajlisunnoorCatalog.openingDua,
                          t: t,
                          arabicPx: arabicPx,
                          cardBg: cardBg,
                          cardBorder: cardBorder,
                          highlightBorder: highlightBorder,
                          inkColor: inkColor,
                          emeraldAccent: emeraldAccent,
                          crimsonAccent: crimsonAccent,
                        ),
                      ),

                      const SizedBox(height: 18),

                      // Section 3: Badriyyeen Baith (Pages 3–13)
                      KeyedSubtree(
                        key: _keyFor('sec_badriyyeen_baith'),
                        child: _buildBadriyyeenBaithSection(
                          t: t,
                          arabicPx: arabicPx,
                          cardBg: cardBg,
                          cardBorder: cardBorder,
                          highlightBorder: highlightBorder,
                          inkColor: inkColor,
                          emeraldAccent: emeraldAccent,
                          crimsonAccent: crimsonAccent,
                          basmalahBlue: basmalahBlue,
                        ),
                      ),

                      const SizedBox(height: 18),

                      // Section 4: Pre-Yaseen Fatiha (1x) + Surah Yaseen (1–83)
                      KeyedSubtree(
                        key: _keyFor('sec_yaseen'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildSurahCard(
                              block: MajlisunnoorCatalog.preYaseenFatiha,
                              settings: settings,
                              t: t,
                              arabicPx: arabicPx,
                              cardBg: cardBg,
                              cardBorder: cardBorder,
                              highlightBorder: highlightBorder,
                              inkColor: inkColor,
                              emeraldAccent: emeraldAccent,
                              crimsonAccent: crimsonAccent,
                              basmalahBlue: basmalahBlue,
                              showTitle: true,
                            ),
                            const SizedBox(height: 14),
                            _buildSurahCard(
                              block: MajlisunnoorCatalog.surahYaseen,
                              settings: settings,
                              t: t,
                              arabicPx: arabicPx,
                              cardBg: cardBg,
                              cardBorder: cardBorder,
                              highlightBorder: highlightBorder,
                              inkColor: inkColor,
                              emeraldAccent: emeraldAccent,
                              crimsonAccent: crimsonAccent,
                              basmalahBlue: basmalahBlue,
                              showTitle: true,
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 18),

                      // Section 5: Concluding Surahs (Ikhlas 3x, Falaq, Nas)
                      KeyedSubtree(
                        key: _keyFor('sec_concluding_surahs'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildSurahCard(
                              block: MajlisunnoorCatalog.closingIkhlas,
                              settings: settings,
                              t: t,
                              arabicPx: arabicPx,
                              cardBg: cardBg,
                              cardBorder: cardBorder,
                              highlightBorder: highlightBorder,
                              inkColor: inkColor,
                              emeraldAccent: emeraldAccent,
                              crimsonAccent: crimsonAccent,
                              basmalahBlue: basmalahBlue,
                              showTitle: false,
                            ),
                            const SizedBox(height: 14),
                            _buildSurahCard(
                              block: MajlisunnoorCatalog.closingFalaq,
                              settings: settings,
                              t: t,
                              arabicPx: arabicPx,
                              cardBg: cardBg,
                              cardBorder: cardBorder,
                              highlightBorder: highlightBorder,
                              inkColor: inkColor,
                              emeraldAccent: emeraldAccent,
                              crimsonAccent: crimsonAccent,
                              basmalahBlue: basmalahBlue,
                              showTitle: false,
                            ),
                            const SizedBox(height: 14),
                            _buildSurahCard(
                              block: MajlisunnoorCatalog.closingNas,
                              settings: settings,
                              t: t,
                              arabicPx: arabicPx,
                              cardBg: cardBg,
                              cardBorder: cardBorder,
                              highlightBorder: highlightBorder,
                              inkColor: inkColor,
                              emeraldAccent: emeraldAccent,
                              crimsonAccent: crimsonAccent,
                              basmalahBlue: basmalahBlue,
                              showTitle: false,
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 18),

                      // Section 6: Closing Dua (Pages 21–22)
                      KeyedSubtree(
                        key: _keyFor('sec_closing_dua'),
                        child: _buildDuaCard(
                          dua: MajlisunnoorCatalog.closingDua,
                          t: t,
                          arabicPx: arabicPx,
                          cardBg: cardBg,
                          cardBorder: cardBorder,
                          highlightBorder: highlightBorder,
                          inkColor: inkColor,
                          emeraldAccent: emeraldAccent,
                          crimsonAccent: crimsonAccent,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildSurahCard({
    required MajlisSurahBlock block,
    required AppSettings settings,
    required AppStrings t,
    required double arabicPx,
    required Color cardBg,
    required Color cardBorder,
    required Color highlightBorder,
    required Color inkColor,
    required Color emeraldAccent,
    required Color crimsonAccent,
    required Color basmalahBlue,
    required bool showTitle,
  }) {
    final bool isHighlighted = _highlightedAnchorId == block.id;
    final int done = _countFor(block.id);
    final int target = block.repeatCount;
    final bool isCompleted = done >= target;

    final TextStyle verseStyle = QuranFonts.buildTextStyle(
      settings.quranFontId,
      fontSize: arabicPx,
      color: inkColor,
      height: 1.98,
    );
    final double badgeSize = (arabicPx * 0.96).clamp(18.0, 44.0);
    final List<InlineSpan> spans = buildQuranAyahUiSpans(
      ayahs: block.ayahs,
      transformText: (text) =>
          QuranFonts.shapeForFont(text, settings.quranFontId),
      verseStyle: verseStyle,
      badgeSize: badgeSize,
      ringColor: crimsonAccent,
      textColor: crimsonAccent,
      repeatLabelArabic: block.repeatLabelArabic,
      repeatLabelStyle: TextStyle(
        fontFamily: 'Amiri',
        fontSize: (arabicPx * 0.86).clamp(15.0, 48.0),
        fontWeight: FontWeight.w700,
        color: crimsonAccent,
        height: 1.98,
      ),
    );

    return KeyedSubtree(
      key: _keyFor(block.id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isHighlighted
                ? highlightBorder
                : (isCompleted
                    ? emeraldAccent.withValues(alpha: 0.7)
                    : cardBorder),
            width: isHighlighted ? 2.2 : 1.2,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showTitle) ...[
              Directionality(
                textDirection: TextDirection.rtl,
                child: Text(
                  block.repeatCount > 1
                      ? '${block.titleArabic} (${MajlisunnoorCatalog.toArabicDigits(block.repeatCount)})'
                      : block.titleArabic,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Amiri',
                    fontSize: (arabicPx * 1.10).clamp(20.0, 56.0),
                    fontWeight: FontWeight.w700,
                    color: crimsonAccent,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 6),
            ],
            if (block.basmalah != null && block.basmalah!.isNotEmpty) ...[
              Directionality(
                textDirection: TextDirection.rtl,
                child: Text(
                  block.basmalah!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Amiri',
                    fontSize: (arabicPx * 0.94).clamp(17.0, 48.0),
                    fontWeight: FontWeight.w700,
                    color: basmalahBlue,
                    height: 1.5,
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            Directionality(
              textDirection: TextDirection.rtl,
              child: SelectableText.rich(
                TextSpan(children: spans),
                textAlign: TextAlign.justify,
              ),
            ),
            const SizedBox(height: 12),
            if (target > 1)
              _buildRepeatCounterBar(
                id: block.id,
                done: done,
                target: target,
                t: t,
                emeraldAccent: emeraldAccent,
                inkColor: inkColor,
              )
            else
              Align(
                alignment: Alignment.centerRight,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Material(
                    color: isCompleted
                        ? emeraldAccent.withValues(alpha: 0.14)
                        : emeraldAccent.withValues(alpha: 0.06),
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: isCompleted
                            ? emeraldAccent
                            : emeraldAccent.withValues(alpha: 0.35),
                      ),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: () => _incrementCount(block.id, 1),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isCompleted
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              size: 18,
                              color: emeraldAccent,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${MajlisunnoorCatalog.toArabicDigits(done)} / ${MajlisunnoorCatalog.toArabicDigits(1)}',
                              style: TextStyle(
                                fontFamily: 'Amiri',
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: emeraldAccent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildRepeatCounterBar({
    required String id,
    required int done,
    required int target,
    required AppStrings t,
    required Color emeraldAccent,
    required Color inkColor,
  }) {
    final bool isCompleted = done >= target;
    final double progress = (done / target).clamp(0.0, 1.0);

    return Container(
      decoration: BoxDecoration(
        color: isCompleted
            ? emeraldAccent.withValues(alpha: 0.14)
            : emeraldAccent.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isCompleted
              ? emeraldAccent
              : emeraldAccent.withValues(alpha: 0.35),
          width: isCompleted ? 1.5 : 1.0,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              children: [
                if (done > 0) ...[
                  IconButton(
                    tooltip: t.undoLabel,
                    icon: Icon(
                      Icons.remove_circle_outline_rounded,
                      color: inkColor.withValues(alpha: 0.75),
                    ),
                    onPressed: () => _decrementCount(id),
                  ),
                  IconButton(
                    tooltip: t.majlisResetCounters,
                    icon: Icon(
                      Icons.refresh_rounded,
                      color: inkColor.withValues(alpha: 0.75),
                    ),
                    onPressed: () => _resetSingleCount(id),
                  ),
                ],
                Expanded(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => _incrementCount(id, target),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 54),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '${MajlisunnoorCatalog.toArabicDigits(done)} / ${MajlisunnoorCatalog.toArabicDigits(target)}',
                                      style: TextStyle(
                                        fontFamily: 'Amiri',
                                        fontSize: 20,
                                        fontWeight: FontWeight.w700,
                                        color: emeraldAccent,
                                        height: 1.15,
                                      ),
                                    ),
                                    Text(
                                      isCompleted
                                          ? t.majlisCompletedBadge
                                          : t.majlisTapToCountHint,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.end,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color:
                                            inkColor.withValues(alpha: 0.78),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              Container(
                                width: 38,
                                height: 38,
                                decoration: BoxDecoration(
                                  color: emeraldAccent,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  isCompleted
                                      ? Icons.check_rounded
                                      : Icons.add_rounded,
                                  color: Colors.white,
                                  size: 22,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 6,
                backgroundColor: emeraldAccent.withValues(alpha: 0.14),
                valueColor: AlwaysStoppedAnimation<Color>(emeraldAccent),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDuaCard({
    required MajlisDuaBlock dua,
    required AppStrings t,
    required double arabicPx,
    required Color cardBg,
    required Color cardBorder,
    required Color highlightBorder,
    required Color inkColor,
    required Color emeraldAccent,
    required Color crimsonAccent,
  }) {
    final bool isHighlighted = _highlightedAnchorId == dua.id;
    final TextStyle bodyStyle = TextStyle(
      fontFamily: 'Amiri',
      fontSize: (arabicPx * 0.96).clamp(17.0, 52.0),
      color: inkColor,
      height: 1.95,
    );
    final List<InlineSpan> spans = buildDuaPauseUiSpans(
      text: dua.text,
      bodyStyle: bodyStyle,
      badgeSize: (arabicPx * 0.88).clamp(17.0, 40.0),
      ringColor: emeraldAccent,
    );

    return KeyedSubtree(
      key: _keyFor(dua.id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isHighlighted ? highlightBorder : cardBorder,
            width: isHighlighted ? 2.2 : 1.2,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Directionality(
              textDirection: TextDirection.rtl,
              child: Text(
                dua.titleArabic,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Amiri',
                  fontSize: (arabicPx * 1.24).clamp(22.0, 60.0),
                  fontWeight: FontWeight.w700,
                  color: crimsonAccent,
                  height: 1.35,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Directionality(
              textDirection: TextDirection.rtl,
              child: SelectableText.rich(
                TextSpan(children: spans),
                textAlign: TextAlign.justify,
              ),
            ),
            if (dua.closingCalligraphyArabic != null &&
                dua.closingCalligraphyArabic!.isNotEmpty) ...[
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: emeraldAccent.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: emeraldAccent.withValues(alpha: 0.35),
                  ),
                ),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: SelectableText(
                    dua.closingCalligraphyArabic!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: 'Amiri',
                      fontSize: (arabicPx * 1.08).clamp(20.0, 56.0),
                      fontWeight: FontWeight.w700,
                      color: emeraldAccent,
                      height: 1.6,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBadriyyeenBaithSection({
    required AppStrings t,
    required double arabicPx,
    required Color cardBg,
    required Color cardBorder,
    required Color highlightBorder,
    required Color inkColor,
    required Color emeraldAccent,
    required Color crimsonAccent,
    required Color basmalahBlue,
  }) {
    final double baithFontSize = (arabicPx * 0.90).clamp(15.5, 50.0);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cardBorder, width: 1.2),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double availW = constraints.maxWidth;
          final double colW = ((availW - 22) / 2).clamp(80.0, 600.0);
          // Switch cleanly to stacked hemistich couplets if zoomed font size
          // makes side-by-side 2-column verses too cramped on narrow viewports.
          final bool useTwoColumns = colW >= baithFontSize * 9.2;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Directionality(
                textDirection: TextDirection.rtl,
                child: Text(
                  MajlisunnoorBaithCatalog.openingBasmalah,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Amiri',
                    fontSize: (arabicPx * 0.98).clamp(17.0, 50.0),
                    fontWeight: FontWeight.w700,
                    color: basmalahBlue,
                    height: 1.55,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Divider(height: 1, color: inkColor.withValues(alpha: 0.35)),
              const SizedBox(height: 3),
              Divider(height: 1, color: inkColor.withValues(alpha: 0.35)),
              const SizedBox(height: 8),

              // Opening Tahlil Banner (Page 3)
              _buildBaithLinesWidget(
                lines: MajlisunnoorBaithCatalog.tahlilBanner,
                fontSize: baithFontSize,
                inkColor: crimsonAccent,
                dividerColor: cardBorder,
                fontFamily: 'Amiri',
                useTwoColumns: useTwoColumns,
              ),

              const SizedBox(height: 6),
              Divider(height: 1, color: inkColor.withValues(alpha: 0.35)),
              const SizedBox(height: 3),
              Divider(height: 1, color: inkColor.withValues(alpha: 0.35)),

              // All 65 Badriyyeen Stanzas
              for (int i = 0; i < MajlisunnoorBaithCatalog.stanzas.length; i++)
                _buildSingleBaithStanza(
                  stanza: MajlisunnoorBaithCatalog.stanzas[i],
                  isLast: i == MajlisunnoorBaithCatalog.stanzas.length - 1,
                  fontSize: baithFontSize,
                  inkColor: inkColor,
                  crimsonAccent: crimsonAccent,
                  cardBorder: cardBorder,
                  highlightBorder: highlightBorder,
                  useTwoColumns: useTwoColumns,
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSingleBaithStanza({
    required MajlisBaithStanza stanza,
    required bool isLast,
    required double fontSize,
    required Color inkColor,
    required Color crimsonAccent,
    required Color cardBorder,
    required Color highlightBorder,
    required bool useTwoColumns,
  }) {
    final bool isHighlighted = _highlightedAnchorId == stanza.id;
    final Color stanzaInk = stanza.isRed ? crimsonAccent : inkColor;
    final String family = stanza.isArabiMalayalam
        ? 'IbadiaArabiMalayalam'
        : 'Amiri';

    return KeyedSubtree(
      key: _keyFor(stanza.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (stanza.hasTopRedDivider) ...[
            Divider(
              height: 1.6,
              thickness: 1.4,
              color: crimsonAccent.withValues(alpha: 0.8),
            ),
            const SizedBox(height: 4),
          ],
          AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            margin: const EdgeInsets.symmetric(vertical: 3),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            decoration: BoxDecoration(
              color: isHighlighted
                  ? highlightBorder.withValues(alpha: 0.12)
                  : (stanza.isRed
                      ? crimsonAccent.withValues(alpha: 0.04)
                      : Colors.transparent),
              borderRadius: BorderRadius.circular(10),
              border: isHighlighted
                  ? Border.all(color: highlightBorder, width: 1.8)
                  : null,
            ),
            child: _buildBaithLinesWidget(
              lines: stanza.lines,
              fontSize: fontSize,
              inkColor: stanzaInk,
              dividerColor: cardBorder,
              fontFamily: family,
              useTwoColumns: useTwoColumns,
            ),
          ),
          if (!isLast)
            Divider(
              height: stanza.isRed ? 4 : 1,
              thickness: stanza.isRed ? 1.2 : 0.8,
              color: stanza.isRed
                  ? crimsonAccent.withValues(alpha: 0.55)
                  : cardBorder,
            ),
        ],
      ),
    );
  }

  Widget _buildBaithLinesWidget({
    required List<MajlisBaithLine> lines,
    required double fontSize,
    required Color inkColor,
    required Color dividerColor,
    required String fontFamily,
    required bool useTwoColumns,
  }) {
    final TextStyle style = TextStyle(
      fontFamily: fontFamily,
      fontFamilyFallback: const ['Amiri', 'Noto Naskh Arabic'],
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      color: inkColor,
      height: 1.68,
    );

    if (!useTwoColumns) {
      return Directionality(
        textDirection: TextDirection.rtl,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final line in lines) ...[
              Text(
                line.right,
                textAlign: TextAlign.start,
                style: style,
              ),
              const SizedBox(height: 2),
              Text(
                line.left,
                textAlign: TextAlign.end,
                style: style,
              ),
              const SizedBox(height: 6),
            ],
          ],
        ),
      );
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int i = 0; i < lines.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        lines[i].right,
                        textAlign: TextAlign.center,
                        style: style,
                      ),
                    ),
                  ),
                  VerticalDivider(
                    width: 12,
                    thickness: 1.0,
                    color: dividerColor,
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        lines[i].left,
                        textAlign: TextAlign.center,
                        style: style,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
