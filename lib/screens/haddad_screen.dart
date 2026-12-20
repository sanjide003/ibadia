import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_branding.dart';
import '../core/l10n/app_strings.dart';
import '../core/theme/app_typography.dart';
import '../core/theme/quran_fonts.dart';
import '../data/haddad_data.dart';
import '../data/majlisunnoor_data.dart';
import '../providers/quran_providers.dart';
import '../services/export_service.dart';
import '../services/haddad_export_service.dart';
import '../services/storage_service.dart';
import '../widgets/ornate_marker_widgets.dart';
import '../widgets/tv_mode_widgets.dart';
import '../widgets/web_pwa_widgets.dart';

class HaddadScreen extends ConsumerStatefulWidget {
  final String? initialAnchorId;

  const HaddadScreen({
    super.key,
    this.initialAnchorId,
  });

  @override
  ConsumerState<HaddadScreen> createState() => _HaddadScreenState();
}

class _HaddadScreenState extends ConsumerState<HaddadScreen> {
  final ScrollController _scrollCtrl = ScrollController();
  final Map<String, GlobalKey> _anchorKeys = <String, GlobalKey>{};
  final Map<String, int> _recitationCounts = <String, int>{};

  String? _highlightedAnchorId;
  Timer? _highlightTimer;
  bool _isExportingPdf = false;
  bool _showInlineMuawwidhat = false;
  bool _showInlineFatiha = false;

  static final List<({String id, int target})> _countedUnits = [
    for (final d in HaddadCatalog.dhikrs) (id: d.id, target: d.repeatCount),
    const (id: 'hd_ikhlas_3x', target: 3),
    const (id: 'hd_falaq', target: 1),
    const (id: 'hd_nas', target: 1),
    for (final r in HaddadCatalog.closingDuaRefrains)
      (id: r.id, target: r.repeatCount),
    for (final b in HaddadCatalog.closingBaiths)
      (id: b.id, target: b.repeatCount),
    (
      id: HaddadCatalog.finalSalawat.id,
      target: HaddadCatalog.finalSalawat.repeatCount,
    ),
  ];

  GlobalKey _keyFor(String anchorId) =>
      _anchorKeys.putIfAbsent(anchorId, GlobalKey.new);

  @override
  void initState() {
    super.initState();
    final initial = widget.initialAnchorId?.trim();
    if (initial != null && initial.isNotEmpty) {
      if (initial == 'hd_ikhlas_3x' ||
          initial == 'hd_falaq' ||
          initial == 'hd_nas') {
        _showInlineMuawwidhat = true;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _jumpToAnchor(initial, highlight: true);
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
    if (anchorId == 'hd_ikhlas_3x' ||
        anchorId == 'hd_falaq' ||
        anchorId == 'hd_nas') {
      if (!_showInlineMuawwidhat) {
        setState(() => _showInlineMuawwidhat = true);
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
    }
    if (!mounted) return;

    final ctx = _anchorKeys[anchorId]?.currentContext;
    if (ctx == null || !ctx.mounted) return;
    await Scrollable.ensureVisible(
      ctx,
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOutCubic,
      alignment: 0.1,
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
      message: t.haddadCopiedNotice,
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
      message: t.haddadPreparingPdf,
      textDirection: t.textDirection,
      icon: Icons.picture_as_pdf_rounded,
    );

    try {
      final saved = await HaddadExportService.downloadPdf(
        arabicFontFamily: _resolvedExportArabicFont(settings),
      );
      if (!mounted) return;
      if (saved) {
        showTopForegroundNotice(
          context,
          message: t.haddadPdfSavedNotice,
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
      message: t.haddadPreparingPdf,
      textDirection: t.textDirection,
      icon: Icons.picture_as_pdf_rounded,
    );

    try {
      await HaddadExportService.sharePdf(
        arabicFontFamily: _resolvedExportArabicFont(settings),
        title: t.haddadTitle,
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
      HaddadCatalog.formatFullPlainText(),
      subject: t.haddadTitle,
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
                      _copyText(HaddadCatalog.formatFullPlainText(), t);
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
        : (isSepia ? const Color(0xFFFBF6E9) : const Color(0xFFFBF8F1));
    final Color cardBg = isDark
        ? const Color(0xFF141816)
        : (isSepia ? const Color(0xFFFFFDF7) : Colors.white);
    final Color goldAccent =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
    final Color maroonHeading =
        isDark ? const Color(0xFFFCA5A5) : const Color(0xFF7F1D1D);
    final Color cardBorder = isDark
        ? const Color(0xFF3A311E)
        : (isSepia ? const Color(0xFFE6DEC7) : const Color(0xFFF3D59B));
    final Color inkColor = isDark
        ? const Color(0xFFF1F5F9)
        : (isSepia ? const Color(0xFF2B2118) : const Color(0xFF111827));
    final Color emeraldAccent =
        isDark ? const Color(0xFF34D399) : const Color(0xFF047857);
    final Color crimsonAccent =
        isDark ? const Color(0xFFF87171) : const Color(0xFFB91C1C);
    final Color purpleAccent =
        isDark ? const Color(0xFFC084FC) : const Color(0xFF7E22CE);
    final Color basmalahBlue =
        isDark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8);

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
            t.haddadTitle,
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
                  _copyText(HaddadCatalog.formatFullPlainText(), t),
            ),
            IconButton(
              tooltip: t.majlisShareLabel,
              icon: const Icon(Icons.share_rounded),
              onPressed:
                  _isExportingPdf ? null : () => _openShareSheet(t, settings),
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
                // Decorative Manuscript Header Card
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 16,
                  ),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: goldAccent.withValues(alpha: 0.78),
                      width: 1.8,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: goldAccent.withValues(alpha: 0.10),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Directionality(
                        textDirection: TextDirection.rtl,
                        child: Text(
                          HaddadCatalog.bookletTitleArabic,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Amiri',
                            fontSize: (arabicPx * 1.48).clamp(28.0, 66.0),
                            fontWeight: FontWeight.w700,
                            color: maroonHeading,
                            height: 1.3,
                          ),
                        ),
                      ),
                      Directionality(
                        textDirection: TextDirection.rtl,
                        child: Text(
                          HaddadCatalog.bookletSubtitleArabic,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Amiri',
                            fontSize: (arabicPx * 0.78).clamp(15.0, 34.0),
                            fontWeight: FontWeight.w700,
                            color: maroonHeading,
                            height: 1.35,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Directionality(
                        textDirection: TextDirection.rtl,
                        child: Text(
                          HaddadCatalog.basmalah,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontFamily: 'Amiri',
                            fontSize: (arabicPx * 0.96).clamp(18.0, 48.0),
                            fontWeight: FontWeight.w700,
                            color: inkColor,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                      const SizedBox(height: 16),

                      // Section 1: Opening Fatiha & Quran Passages
                      KeyedSubtree(
                        key: _keyFor('sec_haddad_quran'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (int i = 0;
                                i < HaddadCatalog.openingQuranPassages.length;
                                i++) ...[
                              if (i > 0) const SizedBox(height: 12),
                              _buildQuranPassageCard(
                                passage: HaddadCatalog.openingQuranPassages[i],
                                settings: settings,
                                t: t,
                                arabicPx: arabicPx,
                                cardBg: cardBg,
                                cardBorder: cardBorder,
                                goldAccent: goldAccent,
                                inkColor: inkColor,
                                crimsonAccent: crimsonAccent,
                                basmalahBlue: basmalahBlue,
                              ),
                            ],
                          ],
                        ),
                      ),

                      const SizedBox(height: 18),

                      // Section 2: 18 Sequential Repeated Dhikrs
                      KeyedSubtree(
                        key: _keyFor('sec_haddad_dhikrs'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (int i = 0;
                                i < HaddadCatalog.dhikrs.length;
                                i++) ...[
                              if (i > 0) const SizedBox(height: 12),
                              _buildCountableDhikrCard(
                                item: HaddadCatalog.dhikrs[i],
                                t: t,
                                arabicPx: arabicPx,
                                cardBg: cardBg,
                                cardBorder: cardBorder,
                                goldAccent: goldAccent,
                                emeraldAccent: emeraldAccent,
                                crimsonAccent: crimsonAccent,
                                inkColor: inkColor,
                              ),
                            ],
                            const SizedBox(height: 14),
                            _buildAhlulBaytBlessingCard(
                              t: t,
                              arabicPx: arabicPx,
                              cardBg: cardBg,
                              cardBorder: cardBorder,
                              goldAccent: goldAccent,
                              inkColor: inkColor,
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 18),

                      // Section 3: Mu'awwidhat Rubric + Expandable Inline Surahs
                      KeyedSubtree(
                        key: _keyFor('sec_haddad_muawwidhat'),
                        child: _buildMuawwidhatSection(
                          settings: settings,
                          t: t,
                          arabicPx: arabicPx,
                          cardBg: cardBg,
                          cardBorder: cardBorder,
                          goldAccent: goldAccent,
                          emeraldAccent: emeraldAccent,
                          crimsonAccent: crimsonAccent,
                          purpleAccent: purpleAccent,
                          basmalahBlue: basmalahBlue,
                          inkColor: inkColor,
                        ),
                      ),

                      const SizedBox(height: 18),

                      // Section 4: Four Fatiha Dedications
                      KeyedSubtree(
                        key: _keyFor('sec_haddad_dedications'),
                        child: _buildDedicationsSection(
                          settings: settings,
                          t: t,
                          arabicPx: arabicPx,
                          cardBg: cardBg,
                          cardBorder: cardBorder,
                          goldAccent: goldAccent,
                          crimsonAccent: crimsonAccent,
                          inkColor: inkColor,
                        ),
                      ),

                      const SizedBox(height: 18),

                      // Section 5: Closing Dua, 3 Two-Column Baiths & Final Salawat (10x)
                      KeyedSubtree(
                        key: _keyFor('sec_haddad_closing'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _buildClosingDuaCard(
                              t: t,
                              arabicPx: arabicPx,
                              cardBg: cardBg,
                              cardBorder: cardBorder,
                              goldAccent: goldAccent,
                              emeraldAccent: emeraldAccent,
                              crimsonAccent: crimsonAccent,
                              inkColor: inkColor,
                            ),
                            const SizedBox(height: 14),
                            for (int i = 0;
                                i < HaddadCatalog.closingBaiths.length;
                                i++) ...[
                              if (i > 0) const SizedBox(height: 10),
                              _buildBaithCard(
                                baith: HaddadCatalog.closingBaiths[i],
                                t: t,
                                arabicPx: arabicPx,
                                cardBg: cardBg,
                                cardBorder: cardBorder,
                                goldAccent: goldAccent,
                                emeraldAccent: emeraldAccent,
                                crimsonAccent: crimsonAccent,
                                inkColor: inkColor,
                              ),
                            ],
                            const SizedBox(height: 14),
                            _buildCountableDhikrCard(
                              item: HaddadCatalog.finalSalawat,
                              t: t,
                              arabicPx: arabicPx,
                              cardBg: cardBg,
                              cardBorder: cardBorder,
                              goldAccent: goldAccent,
                              emeraldAccent: emeraldAccent,
                              crimsonAccent: crimsonAccent,
                              inkColor: inkColor,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildQuranPassageCard({
    required HaddadQuranPassage passage,
    required AppSettings settings,
    required AppStrings t,
    required double arabicPx,
    required Color cardBg,
    required Color cardBorder,
    required Color goldAccent,
    required Color inkColor,
    required Color crimsonAccent,
    required Color basmalahBlue,
  }) {
    final bool isHighlighted = _highlightedAnchorId == passage.id;
    final TextStyle verseStyle = QuranFonts.buildTextStyle(
      settings.quranFontId,
      fontSize: arabicPx,
      color: inkColor,
      height: 1.98,
    );
    final double badgeSize = (arabicPx * 0.96).clamp(18.0, 44.0);
    final List<InlineSpan> spans = passage.ayahs.isNotEmpty
        ? buildQuranAyahUiSpans(
            ayahs: passage.ayahs,
            transformText: (text) =>
                QuranFonts.shapeForFont(text, settings.quranFontId),
            verseStyle: verseStyle,
            badgeSize: badgeSize,
            ringColor: goldAccent,
            textColor: goldAccent,
          )
        : buildDuaPauseUiSpans(
            text: QuranFonts.shapeForFont(
              passage.arabicText,
              settings.quranFontId,
            ),
            bodyStyle: verseStyle,
            badgeSize: badgeSize,
            ringColor: goldAccent,
          );

    return KeyedSubtree(
      key: _keyFor(passage.id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isHighlighted ? goldAccent : cardBorder,
            width: isHighlighted ? 2.2 : 1.2,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (passage.leadDedication != null &&
                passage.leadDedication!.isNotEmpty) ...[
              Directionality(
                textDirection: TextDirection.rtl,
                child: RichText(
                  textAlign: TextAlign.center,
                  text: TextSpan(
                    children: [
                      TextSpan(
                        text: '${passage.leadDedication!} ',
                        style: TextStyle(
                          fontFamily: 'Amiri',
                          fontSize: (arabicPx * 0.96).clamp(17.0, 48.0),
                          fontWeight: FontWeight.w700,
                          color: inkColor,
                          height: 1.55,
                        ),
                      ),
                      if (passage.leadHighlightWord != null)
                        TextSpan(
                          text: passage.leadHighlightWord!,
                          style: TextStyle(
                            fontFamily: 'Amiri',
                            fontSize: (arabicPx * 0.98).clamp(17.0, 50.0),
                            fontWeight: FontWeight.w700,
                            color: crimsonAccent,
                            height: 1.55,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (passage.basmalah != null && passage.basmalah!.isNotEmpty) ...[
              Directionality(
                textDirection: TextDirection.rtl,
                child: Text(
                  passage.basmalah!,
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
              const SizedBox(height: 6),
            ],
            Directionality(
              textDirection: TextDirection.rtl,
              child: SelectableText.rich(
                TextSpan(children: spans),
                textAlign: TextAlign.justify,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCountableDhikrCard({
    required HaddadDhikrItem item,
    required AppStrings t,
    required double arabicPx,
    required Color cardBg,
    required Color cardBorder,
    required Color goldAccent,
    required Color emeraldAccent,
    required Color crimsonAccent,
    required Color inkColor,
  }) {
    final bool isHighlighted = _highlightedAnchorId == item.id;
    final int done = _countFor(item.id);
    final int target = item.repeatCount;
    final bool isCompleted = done >= target;

    return KeyedSubtree(
      key: _keyFor(item.id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isHighlighted
                ? goldAccent
                : (isCompleted
                    ? emeraldAccent.withValues(alpha: 0.75)
                    : cardBorder),
            width: isHighlighted ? 2.2 : 1.2,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Directionality(
              textDirection: TextDirection.rtl,
              child: SelectableText.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: item.arabicText,
                      style: TextStyle(
                        fontFamily: 'Amiri',
                        fontSize: (arabicPx * 0.98).clamp(17.0, 54.0),
                        fontWeight: FontWeight.w600,
                        color: inkColor,
                        height: 1.92,
                      ),
                    ),
                    TextSpan(
                      text:
                          ' (${HaddadCatalog.toArabicDigits(item.repeatCount)})',
                      style: TextStyle(
                        fontFamily: 'Amiri',
                        fontSize: (arabicPx * 0.92).clamp(16.0, 50.0),
                        fontWeight: FontWeight.w700,
                        color: crimsonAccent,
                        height: 1.92,
                      ),
                    ),
                  ],
                ),
                textAlign: TextAlign.justify,
              ),
            ),
            const SizedBox(height: 12),
            _buildRepeatCounterBar(
              id: item.id,
              done: done,
              target: target,
              t: t,
              accent: isCompleted ? emeraldAccent : goldAccent,
              inkColor: inkColor,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAhlulBaytBlessingCard({
    required AppStrings t,
    required double arabicPx,
    required Color cardBg,
    required Color cardBorder,
    required Color goldAccent,
    required Color inkColor,
  }) {
    final bool isHighlighted = _highlightedAnchorId == 'hd_ahlul_bayt';
    final bodyStyle = TextStyle(
      fontFamily: 'Amiri',
      fontSize: (arabicPx * 0.96).clamp(17.0, 52.0),
      fontWeight: FontWeight.w600,
      color: inkColor,
      height: 1.94,
    );

    return KeyedSubtree(
      key: _keyFor('hd_ahlul_bayt'),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isHighlighted ? goldAccent : cardBorder,
            width: isHighlighted ? 2.2 : 1.2,
          ),
        ),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: SelectableText.rich(
            TextSpan(
              children: buildDuaPauseUiSpans(
                text: HaddadCatalog.tahlilAndAhlulBaytBlessing,
                bodyStyle: bodyStyle,
                badgeSize: (arabicPx * 0.88).clamp(17.0, 40.0),
                ringColor: goldAccent,
              ),
            ),
            textAlign: TextAlign.justify,
          ),
        ),
      ),
    );
  }

  Widget _buildMuawwidhatSection({
    required AppSettings settings,
    required AppStrings t,
    required double arabicPx,
    required Color cardBg,
    required Color cardBorder,
    required Color goldAccent,
    required Color emeraldAccent,
    required Color crimsonAccent,
    required Color purpleAccent,
    required Color basmalahBlue,
    required Color inkColor,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cardBorder, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Directionality(
            textDirection: TextDirection.rtl,
            child: Text(
              HaddadCatalog.muawwidhatRubricArabic,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Amiri',
                fontSize: (arabicPx * 0.94).clamp(16.5, 48.0),
                fontWeight: FontWeight.w700,
                color: purpleAccent,
                height: 1.55,
              ),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(48, 48),
              side: BorderSide(color: purpleAccent.withValues(alpha: 0.5)),
            ),
            onPressed: () {
              setState(() => _showInlineMuawwidhat = !_showInlineMuawwidhat);
            },
            icon: Icon(
              _showInlineMuawwidhat
                  ? Icons.expand_less_rounded
                  : Icons.menu_book_rounded,
              color: purpleAccent,
            ),
            label: Text(
              _showInlineMuawwidhat
                  ? t.haddadHideSurahsBtn
                  : t.haddadShowSurahsBtn,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: purpleAccent,
              ),
            ),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 240),
            crossFadeState: _showInlineMuawwidhat
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: const SizedBox.shrink(),
            secondChild: Padding(
              padding: const EdgeInsets.only(top: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildInlineSurahCard(
                    counterId: 'hd_ikhlas_3x',
                    block: MajlisunnoorCatalog.closingIkhlas,
                    settings: settings,
                    t: t,
                    arabicPx: arabicPx,
                    cardBg: cardBg,
                    cardBorder: cardBorder,
                    goldAccent: goldAccent,
                    emeraldAccent: emeraldAccent,
                    crimsonAccent: crimsonAccent,
                    basmalahBlue: basmalahBlue,
                    inkColor: inkColor,
                  ),
                  const SizedBox(height: 12),
                  _buildInlineSurahCard(
                    counterId: 'hd_falaq',
                    block: MajlisunnoorCatalog.closingFalaq,
                    settings: settings,
                    t: t,
                    arabicPx: arabicPx,
                    cardBg: cardBg,
                    cardBorder: cardBorder,
                    goldAccent: goldAccent,
                    emeraldAccent: emeraldAccent,
                    crimsonAccent: crimsonAccent,
                    basmalahBlue: basmalahBlue,
                    inkColor: inkColor,
                  ),
                  const SizedBox(height: 12),
                  _buildInlineSurahCard(
                    counterId: 'hd_nas',
                    block: MajlisunnoorCatalog.closingNas,
                    settings: settings,
                    t: t,
                    arabicPx: arabicPx,
                    cardBg: cardBg,
                    cardBorder: cardBorder,
                    goldAccent: goldAccent,
                    emeraldAccent: emeraldAccent,
                    crimsonAccent: crimsonAccent,
                    basmalahBlue: basmalahBlue,
                    inkColor: inkColor,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInlineSurahCard({
    required String counterId,
    required MajlisSurahBlock block,
    required AppSettings settings,
    required AppStrings t,
    required double arabicPx,
    required Color cardBg,
    required Color cardBorder,
    required Color goldAccent,
    required Color emeraldAccent,
    required Color crimsonAccent,
    required Color basmalahBlue,
    required Color inkColor,
  }) {
    final bool isHighlighted = _highlightedAnchorId == counterId;
    final int done = _countFor(counterId);
    final int target = block.repeatCount;
    final bool isCompleted = done >= target;

    final verseStyle = QuranFonts.buildTextStyle(
      settings.quranFontId,
      fontSize: arabicPx,
      color: inkColor,
      height: 1.98,
    );
    final spans = buildQuranAyahUiSpans(
      ayahs: block.ayahs,
      transformText: (text) =>
          QuranFonts.shapeForFont(text, settings.quranFontId),
      verseStyle: verseStyle,
      badgeSize: (arabicPx * 0.96).clamp(18.0, 44.0),
      ringColor: crimsonAccent,
      textColor: crimsonAccent,
    );

    return KeyedSubtree(
      key: _keyFor(counterId),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isHighlighted
                ? goldAccent
                : (isCompleted
                    ? emeraldAccent.withValues(alpha: 0.72)
                    : cardBorder),
            width: isHighlighted ? 2.0 : 1.1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Directionality(
              textDirection: TextDirection.rtl,
              child: Text(
                block.repeatCount > 1
                    ? '${block.titleArabic} (${HaddadCatalog.toArabicDigits(block.repeatCount)})'
                    : block.titleArabic,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Amiri',
                  fontSize: (arabicPx * 1.04).clamp(18.0, 52.0),
                  fontWeight: FontWeight.w700,
                  color: crimsonAccent,
                  height: 1.4,
                ),
              ),
            ),
            if (block.basmalah != null && block.basmalah!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Directionality(
                textDirection: TextDirection.rtl,
                child: Text(
                  block.basmalah!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: 'Amiri',
                    fontSize: (arabicPx * 0.90).clamp(16.0, 44.0),
                    fontWeight: FontWeight.w700,
                    color: basmalahBlue,
                    height: 1.45,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 6),
            Directionality(
              textDirection: TextDirection.rtl,
              child: SelectableText.rich(
                TextSpan(children: spans),
                textAlign: TextAlign.justify,
              ),
            ),
            const SizedBox(height: 10),
            _buildRepeatCounterBar(
              id: counterId,
              done: done,
              target: target,
              t: t,
              accent: isCompleted ? emeraldAccent : goldAccent,
              inkColor: inkColor,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDedicationsSection({
    required AppSettings settings,
    required AppStrings t,
    required double arabicPx,
    required Color cardBg,
    required Color cardBorder,
    required Color goldAccent,
    required Color crimsonAccent,
    required Color inkColor,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: cardBorder, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int i = 0; i < HaddadCatalog.dedications.length; i++) ...[
            if (i > 0) ...[
              const SizedBox(height: 10),
              Divider(height: 1, color: cardBorder),
              const SizedBox(height: 10),
            ],
            KeyedSubtree(
              key: _keyFor(HaddadCatalog.dedications[i].id),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 240),
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: _highlightedAnchorId ==
                          HaddadCatalog.dedications[i].id
                      ? Border.all(color: goldAccent, width: 1.8)
                      : null,
                ),
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: SelectableText.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '${HaddadCatalog.dedications[i].text} ',
                          style: TextStyle(
                            fontFamily: 'Amiri',
                            fontSize: (arabicPx * 0.94).clamp(17.0, 50.0),
                            fontWeight: FontWeight.w600,
                            color: inkColor,
                            height: 1.9,
                          ),
                        ),
                        TextSpan(
                          text: HaddadCatalog.dedications[i].promptArabic,
                          style: TextStyle(
                            fontFamily: 'Amiri',
                            fontSize: (arabicPx * 0.94).clamp(17.0, 50.0),
                            fontWeight: FontWeight.w700,
                            color: crimsonAccent,
                            height: 1.9,
                          ),
                        ),
                      ],
                    ),
                    textAlign: TextAlign.justify,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(48, 48),
            ),
            onPressed: () {
              setState(() => _showInlineFatiha = !_showInlineFatiha);
            },
            icon: Icon(
              _showInlineFatiha
                  ? Icons.expand_less_rounded
                  : Icons.menu_book_rounded,
              size: 18,
            ),
            label: Text(t.haddadToggleFatihaHint),
          ),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 220),
            crossFadeState: _showInlineFatiha
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            firstChild: const SizedBox.shrink(),
            secondChild: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: SelectableText.rich(
                  TextSpan(
                    children: buildQuranAyahUiSpans(
                      ayahs: MajlisunnoorCatalog.openingFatiha.ayahs,
                      transformText: (text) => QuranFonts.shapeForFont(
                        text,
                        settings.quranFontId,
                      ),
                      verseStyle: QuranFonts.buildTextStyle(
                        settings.quranFontId,
                        fontSize: (arabicPx * 0.96).clamp(16.5, 50.0),
                        color: inkColor,
                        height: 1.95,
                      ),
                      badgeSize: (arabicPx * 0.92).clamp(17.0, 42.0),
                      ringColor: crimsonAccent,
                      textColor: crimsonAccent,
                    ),
                  ),
                  textAlign: TextAlign.justify,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildClosingDuaCard({
    required AppStrings t,
    required double arabicPx,
    required Color cardBg,
    required Color cardBorder,
    required Color goldAccent,
    required Color emeraldAccent,
    required Color crimsonAccent,
    required Color inkColor,
  }) {
    final bool isHighlighted = _highlightedAnchorId == 'hd_dua_closing';
    final bodyStyle = TextStyle(
      fontFamily: 'Amiri',
      fontSize: (arabicPx * 0.96).clamp(17.0, 52.0),
      color: inkColor,
      height: 1.95,
    );

    return KeyedSubtree(
      key: _keyFor('hd_dua_closing'),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isHighlighted ? goldAccent : cardBorder,
            width: isHighlighted ? 2.2 : 1.2,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Directionality(
              textDirection: TextDirection.rtl,
              child: Text(
                HaddadCatalog.closingDuaTitleArabic,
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
                TextSpan(
                  children: buildDuaPauseUiSpans(
                    text: HaddadCatalog.closingDuaBodyArabic,
                    bodyStyle: bodyStyle,
                    badgeSize: (arabicPx * 0.88).clamp(17.0, 40.0),
                    ringColor: goldAccent,
                  ),
                ),
                textAlign: TextAlign.justify,
              ),
            ),
            const SizedBox(height: 12),
            for (int i = 0; i < HaddadCatalog.closingDuaRefrains.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _buildCountableDhikrCard(
                item: HaddadCatalog.closingDuaRefrains[i],
                t: t,
                arabicPx: arabicPx,
                cardBg: cardBg,
                cardBorder: cardBorder,
                goldAccent: goldAccent,
                emeraldAccent: emeraldAccent,
                crimsonAccent: crimsonAccent,
                inkColor: inkColor,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBaithCard({
    required HaddadBaithItem baith,
    required AppStrings t,
    required double arabicPx,
    required Color cardBg,
    required Color cardBorder,
    required Color goldAccent,
    required Color emeraldAccent,
    required Color crimsonAccent,
    required Color inkColor,
  }) {
    final bool isHighlighted = _highlightedAnchorId == baith.id;
    final int done = _countFor(baith.id);
    final int target = baith.repeatCount;
    final bool isCompleted = done >= target;
    final double baithFontSize = (arabicPx * 0.90).clamp(15.5, 48.0);

    final TextStyle style = TextStyle(
      fontFamily: 'Amiri',
      fontSize: baithFontSize,
      fontWeight: FontWeight.w700,
      color: inkColor,
      height: 1.72,
    );

    return KeyedSubtree(
      key: _keyFor(baith.id),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isHighlighted
                ? goldAccent
                : (isCompleted
                    ? emeraldAccent.withValues(alpha: 0.72)
                    : cardBorder),
            width: isHighlighted ? 2.2 : 1.2,
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final double colW =
                ((constraints.maxWidth - 22) / 2).clamp(80.0, 600.0);
            final bool useTwoColumns = colW >= baithFontSize * 9.5;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Directionality(
                  textDirection: TextDirection.rtl,
                  child: useTwoColumns
                      ? IntrinsicHeight(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  child: Text(
                                    baith.right,
                                    textAlign: TextAlign.center,
                                    style: style,
                                  ),
                                ),
                              ),
                              VerticalDivider(
                                width: 12,
                                thickness: 1.0,
                                color: cardBorder,
                              ),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                  child: RichText(
                                    textAlign: TextAlign.center,
                                    text: TextSpan(
                                      children: [
                                        TextSpan(
                                          text: '${baith.left} ',
                                          style: style,
                                        ),
                                        TextSpan(
                                          text:
                                              '(${HaddadCatalog.toArabicDigits(target)})',
                                          style: style.copyWith(
                                            color: crimsonAccent,
                                            fontSize:
                                                (baithFontSize * 0.92).clamp(
                                              14.5,
                                              44.0,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              baith.right,
                              textAlign: TextAlign.start,
                              style: style,
                            ),
                            const SizedBox(height: 2),
                            RichText(
                              textAlign: TextAlign.end,
                              text: TextSpan(
                                children: [
                                  TextSpan(
                                    text: '${baith.left} ',
                                    style: style,
                                  ),
                                  TextSpan(
                                    text:
                                        '(${HaddadCatalog.toArabicDigits(target)})',
                                    style: style.copyWith(
                                      color: crimsonAccent,
                                      fontSize:
                                          (baithFontSize * 0.92).clamp(
                                        14.5,
                                        44.0,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                ),
                const SizedBox(height: 10),
                _buildRepeatCounterBar(
                  id: baith.id,
                  done: done,
                  target: target,
                  t: t,
                  accent: isCompleted ? emeraldAccent : goldAccent,
                  inkColor: inkColor,
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildRepeatCounterBar({
    required String id,
    required int done,
    required int target,
    required AppStrings t,
    required Color accent,
    required Color inkColor,
  }) {
    final bool isCompleted = done >= target;
    final double progress = (done / target).clamp(0.0, 1.0);

    return Container(
      decoration: BoxDecoration(
        color: isCompleted
            ? accent.withValues(alpha: 0.14)
            : accent.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isCompleted ? accent : accent.withValues(alpha: 0.38),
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
                        constraints: const BoxConstraints(minHeight: 52),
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
                                      '${HaddadCatalog.toArabicDigits(done)} / ${HaddadCatalog.toArabicDigits(target)}',
                                      style: TextStyle(
                                        fontFamily: 'Amiri',
                                        fontSize: 19,
                                        fontWeight: FontWeight.w700,
                                        color: accent,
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
                                        fontSize: 12,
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
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: accent,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  isCompleted
                                      ? Icons.check_rounded
                                      : Icons.add_rounded,
                                  color: Colors.white,
                                  size: 20,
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
                minHeight: 5.5,
                backgroundColor: accent.withValues(alpha: 0.14),
                valueColor: AlwaysStoppedAnimation<Color>(accent),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
