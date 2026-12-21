import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/prayer_duas_data.dart';
import '../widgets/ornate_marker_widgets.dart';
import 'export_service.dart';

/// High-DPI 9:16 mobile portrait PDF booklet & plain-text exporter for
/// Inside Salah, After Salah Adhkar, General Dua, and the 5 Daily Prayer Duas.
///
/// Renders via Flutter's Skia text shaper using bundled `Amiri`,
/// `NotoSansMalayalam`, and `PlusJakartaSans` fonts with amber-gold manuscript
/// borders and custom scalloped vector pause medallions (`۝`).
class PrayerDuasExportService {
  PrayerDuasExportService._();

  static const double _pageW = 396.0;
  static const double _pageH = 704.0;
  static const double _pixelRatio = 3.0;

  static const Rect _outerRect = Rect.fromLTWH(10, 12, _pageW - 20, _pageH - 28);
  static const Rect _contentRect = Rect.fromLTWH(22, 34, _pageW - 44, _pageH - 68);

  static const Color _borderGold = Color(0xFFD97706);
  static const Color _headingEmerald = Color(0xFF065F46);
  static const Color _headingCrimson = Color(0xFFB91C1C);
  static const Color _accentNavy = Color(0xFF1E3A8A);
  static const Color _inkBlack = Color(0xFF111827);
  static const Color _mutedInk = Color(0xFF475569);
  static const Color _dividerGray = Color(0xFFCBD5E1);
  static const Color _noteBg = Color(0xFFFEF3C7);

  static Future<Uint8List> buildPdfBytes({
    required List<PrayerDuaItem> items,
    required String bookletTitle,
    String? bookletSubtitle,
    required String lang,
    required bool includeRepeatedCommon,
    required bool includeMeanings,
    bool showCommonReferenceOnceWhenOmitted = false,
  }) async {
    final builder = _PrayerDuasPageBuilder(
      innerWidth: _contentRect.width,
      maxHeight: _contentRect.height,
    );

    try {
      // Cover / header block
      builder.addCentered(
        PrayerDuasCatalog.bookletTitleAr,
        const TextStyle(
          fontFamily: 'AmiriQuran',
          fontFamilyFallback: ['Amiri', 'NotoSansArabic'],
          fontSize: 22.5,
          fontWeight: FontWeight.w700,
          color: _headingEmerald,
          height: 1.38,
        ),
        textDirection: TextDirection.rtl,
        gapAfter: 2,
        reserveBelow: 44,
      );

      final isMl = lang == 'ml';
      builder.addCentered(
        bookletTitle,
        TextStyle(
          fontFamily: isMl ? 'NotoSansMalayalam' : 'PlusJakartaSans',
          fontSize: isMl ? 13.5 : 13.0,
          fontWeight: FontWeight.w700,
          color: _headingCrimson,
          height: 1.35,
        ),
        textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        gapAfter: bookletSubtitle != null ? 2 : 8,
        reserveBelow: 36,
      );

      if (bookletSubtitle != null && bookletSubtitle.trim().isNotEmpty) {
        builder.addCentered(
          bookletSubtitle,
          TextStyle(
            fontFamily: isMl ? 'NotoSansMalayalam' : 'PlusJakartaSans',
            fontSize: 9.8,
            fontWeight: FontWeight.w600,
            color: _mutedInk,
            height: 1.32,
          ),
          textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          gapAfter: 8,
        );
      }

      builder.addDivider(gapAfter: 10);

      // Optional single shared reference header when exporting multiple
      // 5-prayer duas with repeated blocks omitted.
      final hasMultipleFivePrayer = items
              .where((e) => e.section == PrayerDuaSection.fivePrayers)
              .length >
          1;
      if (!includeRepeatedCommon &&
          showCommonReferenceOnceWhenOmitted &&
          hasMultipleFivePrayer) {
        builder.addInfoNote(
          isMl
              ? 'കുറിപ്പ്: ആവർത്തിക്കുന്ന പൊതുവായ തുടക്കവും അവസാനവും ഓരോ നേരത്തിലും ചുരുക്കിയിരിക്കുന്നു. പൂർണ്ണ രൂപം "പൊതുവായ ദുആ" വിഭാഗത്തിൽ കാണാം.'
              : 'Note: Repeated common opening & closing blocks are omitted inside each daily prayer. See the "General Dua" section for the shared wording.',
          isMl: isMl,
          gapAfter: 10,
        );
      }

      PrayerDuaSection? activeSection;
      final showSectionHeaders =
          items.map((e) => e.section).toSet().length > 1;

      for (int idx = 0; idx < items.length; idx++) {
        final item = items[idx];

        if (showSectionHeaders && activeSection != item.section) {
          if (activeSection != null) {
            builder.startNewPage();
          }
          activeSection = item.section;
          builder.addSectionBanner(
            arabicTitle: PrayerDuasCatalog.sectionArabicTitle(item.section),
            label: PrayerDuasCatalog.sectionTitle(item.section, lang),
            isMl: isMl,
            gapAfter: 10,
          );
        }

        // Item heading
        final itemTitle = item.titleFor(lang);
        final countSuffix =
            item.targetCount > 1 ? '  (${PrayerDuasCatalog.toArabicDigits(item.targetCount)}×)' : '';

        builder.addCentered(
          '$itemTitle$countSuffix',
          TextStyle(
            fontFamily: lang == 'ar'
                ? 'Amiri'
                : (isMl ? 'NotoSansMalayalam' : 'PlusJakartaSans'),
            fontSize: lang == 'ar' ? 16.5 : 11.8,
            fontWeight: FontWeight.w700,
            color: _headingCrimson,
            height: 1.35,
          ),
          textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          gapAfter: 4,
          reserveBelow: 48,
        );

        // If 5-prayer item omits repeated opening/closing, show a subtle rubric tag
        if (!includeRepeatedCommon && item.supportsSharedParts) {
          builder.addCentered(
            isMl
                ? '(പൊതുവായ തുടക്കവും അവസാനവും ഒഴിവാക്കി)'
                : '(Unique prayer portion — common opening & closing omitted)',
            TextStyle(
              fontFamily: isMl ? 'NotoSansMalayalam' : 'PlusJakartaSans',
              fontSize: 8.6,
              fontWeight: FontWeight.w600,
              color: _mutedInk,
              height: 1.25,
            ),
            textDirection: TextDirection.ltr,
            gapAfter: 4,
            reserveBelow: 36,
          );
        }

        // Main vocalized Arabic body
        final arabicStyle = TextStyle(
          fontFamily: 'AmiriQuran',
          fontFamilyFallback: const ['Amiri', 'NotoSansArabic'],
          fontSize: 18.6,
          height: 1.92,
          color: item.section == PrayerDuaSection.afterSalah &&
                  item.targetCount > 1
              ? _accentNavy
              : _inkBlack,
        );

        if (includeRepeatedCommon && item.hasSharedOpening) {
          builder.addCentered(
            isMl ? '— തുടക്കം —' : '— Opening —',
            TextStyle(
              fontFamily: isMl ? 'NotoSansMalayalam' : 'PlusJakartaSans',
              fontSize: 8.4,
              fontWeight: FontWeight.w600,
              color: _mutedInk,
            ),
            gapAfter: 2,
          );
          _addPaginatedDuaArabic(
            builder,
            PrayerDuasCatalog.commonOpeningArabic,
            arabicStyle.copyWith(color: _mutedInk, fontSize: 17.2),
            badgeSize: 13.5,
            ringColor: _borderGold,
          );
          builder.addCentered(
            isMl ? '— പ്രത്യേക ദുആ —' : '— Specific Dua —',
            TextStyle(
              fontFamily: isMl ? 'NotoSansMalayalam' : 'PlusJakartaSans',
              fontSize: 8.4,
              fontWeight: FontWeight.w700,
              color: _headingEmerald,
            ),
            gapAfter: 2,
          );
        }

        _addPaginatedDuaArabic(
          builder,
          item.arabic,
          arabicStyle,
          badgeSize: 14.5,
          ringColor: _borderGold,
        );

        if (includeRepeatedCommon && item.hasSharedClosing) {
          builder.addCentered(
            isMl ? '— അവസാനം —' : '— Closing —',
            TextStyle(
              fontFamily: isMl ? 'NotoSansMalayalam' : 'PlusJakartaSans',
              fontSize: 8.4,
              fontWeight: FontWeight.w600,
              color: _mutedInk,
            ),
            gapAfter: 2,
          );
          _addPaginatedDuaArabic(
            builder,
            PrayerDuasCatalog.commonClosingArabic,
            arabicStyle.copyWith(color: _mutedInk, fontSize: 17.2),
            badgeSize: 13.5,
            ringColor: _borderGold,
          );
        }

        // Optional EN / ML meaning
        if (includeMeanings && lang != 'ar') {
          final meaning = item
              .fullMeaningFor(lang, includeCommon: includeRepeatedCommon)
              .trim();
          if (meaning.isNotEmpty) {
            final meaningStyle = TextStyle(
              fontFamily: isMl ? 'NotoSansMalayalam' : 'PlusJakartaSans',
              fontSize: isMl ? 9.8 : 9.6,
              height: isMl ? 1.56 : 1.48,
              color: _mutedInk,
            );
            _addPaginatedPlainParagraph(
              builder,
              meaning,
              meaningStyle,
              textDirection: TextDirection.ltr,
              gapAfter: 6,
            );
          }
        }

        if (item.reference.isNotEmpty) {
          builder.addCentered(
            item.reference,
            const TextStyle(
              fontFamily: 'PlusJakartaSans',
              fontSize: 8.2,
              fontWeight: FontWeight.w600,
              color: _headingEmerald,
              height: 1.25,
            ),
            gapAfter: 6,
          );
        }

        if (idx < items.length - 1 &&
            (!showSectionHeaders || items[idx + 1].section == item.section)) {
          builder.addDivider(gapAfter: 10);
        }
      }

      final pagePngs = <Uint8List>[];
      final pageSizes = <Size>[];
      for (int p = 0; p < builder.pages.length; p++) {
        final ops = builder.pages[p];
        final png = await _renderBookletPage(
          pageNumber: p + 1,
          totalPages: builder.pages.length,
          drawBody: (canvas, rect) {
            double y = rect.top;
            for (final op in ops) {
              op.paint(canvas, y);
              y += op.height;
            }
          },
        );
        pagePngs.add(png);
        pageSizes.add(const Size(_pageW, _pageH));
      }

      return await ExportService.buildPdfBytes(
        pagePngs: pagePngs,
        pageLogicalSizes: pageSizes,
      );
    } finally {
      builder.disposeAll();
    }
  }

  static Future<bool> downloadPdf({
    required List<PrayerDuaItem> items,
    required String bookletTitle,
    String? bookletSubtitle,
    required String baseFileName,
    required String lang,
    required bool includeRepeatedCommon,
    required bool includeMeanings,
    bool showCommonReferenceOnceWhenOmitted = false,
  }) async {
    final bytes = await buildPdfBytes(
      items: items,
      bookletTitle: bookletTitle,
      bookletSubtitle: bookletSubtitle,
      lang: lang,
      includeRepeatedCommon: includeRepeatedCommon,
      includeMeanings: includeMeanings,
      showCommonReferenceOnceWhenOmitted: showCommonReferenceOnceWhenOmitted,
    );
    return ExportService.savePdfBytes(
      bytes: bytes,
      baseName: baseFileName,
    );
  }

  static Future<bool> sharePdf({
    required List<PrayerDuaItem> items,
    required String bookletTitle,
    String? bookletSubtitle,
    required String baseFileName,
    required String lang,
    required bool includeRepeatedCommon,
    required bool includeMeanings,
    bool showCommonReferenceOnceWhenOmitted = false,
  }) async {
    final bytes = await buildPdfBytes(
      items: items,
      bookletTitle: bookletTitle,
      bookletSubtitle: bookletSubtitle,
      lang: lang,
      includeRepeatedCommon: includeRepeatedCommon,
      includeMeanings: includeMeanings,
      showCommonReferenceOnceWhenOmitted: showCommonReferenceOnceWhenOmitted,
    );
    return ExportService.sharePdfBytes(
      bytes: bytes,
      baseName: baseFileName,
      title: bookletTitle,
    );
  }

  static Future<bool> sharePlainText({
    required List<PrayerDuaItem> items,
    required String heading,
    required String lang,
    required bool includeRepeatedCommon,
    required bool includeMeanings,
  }) {
    final text = PrayerDuasCatalog.exportPlainText(
      items: items,
      heading: heading,
      lang: lang,
      includeCommon: includeRepeatedCommon,
      includeMeaning: includeMeanings,
    );
    return ExportService.shareText(text, subject: heading);
  }

  static void _addPaginatedDuaArabic(
    _PrayerDuasPageBuilder builder,
    String text,
    TextStyle bodyStyle, {
    required double badgeSize,
    required Color ringColor,
  }) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final rawClauses = _splitIntoDuaClauses(trimmed);
    int start = 0;

    while (start < rawClauses.length) {
      double budget = builder.remaining;
      if (budget < 58 && builder.hasContentOnCurrentPage) {
        builder.startNewPage();
        budget = builder.remaining;
      }

      // First try fitting everything remaining on the current page.
      final restText = rawClauses.sublist(start).join(' ');
      final fullAttempt = MeasuredPdfParagraph.fromDuaMarkerText(
        text: restText,
        bodyStyle: bodyStyle,
        maxWidth: _contentRect.width,
        badgeSize: badgeSize,
        ringColor: ringColor,
        textAlign: TextAlign.justify,
      );
      if (fullAttempt.height <= budget) {
        builder.addMeasuredParagraph(fullAttempt, gapAfter: 8);
        return;
      }
      fullAttempt.dispose();

      // Binary search max clauses that fit within current page budget.
      int lo = start + 1;
      int hi = rawClauses.length - 1;
      int bestEnd = start;
      MeasuredPdfParagraph? bestPara;

      while (lo <= hi) {
        final mid = (lo + hi) >> 1;
        final candidate = MeasuredPdfParagraph.fromDuaMarkerText(
          text: rawClauses.sublist(start, mid).join(' '),
          bodyStyle: bodyStyle,
          maxWidth: _contentRect.width,
          badgeSize: badgeSize,
          ringColor: ringColor,
          textAlign: TextAlign.justify,
        );
        if (candidate.height <= budget) {
          bestPara?.dispose();
          bestPara = candidate;
          bestEnd = mid;
          lo = mid + 1;
        } else {
          candidate.dispose();
          hi = mid - 1;
        }
      }

      if (bestPara != null) {
        builder.addMeasuredParagraph(bestPara, gapAfter: 6);
        start = bestEnd;
        if (start < rawClauses.length) {
          builder.startNewPage();
        }
        continue;
      }

      // Even a single clause didn't fit on current page: move to fresh page or
      // split that single clause by words so it never overflows.
      if (builder.hasContentOnCurrentPage) {
        builder.startNewPage();
        continue;
      }

      final words = rawClauses[start].split(RegExp(r'\s+'));
      if (words.length <= 1) {
        final single = MeasuredPdfParagraph.fromDuaMarkerText(
          text: rawClauses[start],
          bodyStyle: bodyStyle,
          maxWidth: _contentRect.width,
          badgeSize: badgeSize,
          ringColor: ringColor,
          textAlign: TextAlign.right,
        );
        builder.addMeasuredParagraph(single, gapAfter: 6);
        start += 1;
        continue;
      }

      rawClauses.replaceRange(start, start + 1, _splitWordsEvenly(words));
    }
  }

  static List<String> _splitIntoDuaClauses(String text) {
    final segments = <String>[];
    final parts = text.split('۝');
    for (int i = 0; i < parts.length; i++) {
      final chunk = parts[i].trim();
      if (chunk.isEmpty) continue;
      final suffix = i < parts.length - 1 ? ' ۝' : '';
      segments.add('$chunk$suffix');
    }
    return segments.isEmpty ? [text] : segments;
  }

  static List<String> _splitWordsEvenly(List<String> words) {
    final half = (words.length / 2).ceil();
    return [
      words.sublist(0, half).join(' '),
      words.sublist(half).join(' '),
    ];
  }

  static void _addPaginatedPlainParagraph(
    _PrayerDuasPageBuilder builder,
    String text,
    TextStyle style, {
    required TextDirection textDirection,
    double gapAfter = 8,
  }) {
    final paragraphs = text
        .split(RegExp(r'\n\s*\n'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);

    for (final para in paragraphs) {
      final words = para.split(RegExp(r'\s+'));
      int start = 0;
      while (start < words.length) {
        double budget = builder.remaining;
        if (budget < 36 && builder.hasContentOnCurrentPage) {
          builder.startNewPage();
          budget = builder.remaining;
        }

        final rest = words.sublist(start).join(' ');
        final fullTp = TextPainter(
          text: TextSpan(text: rest, style: style),
          textDirection: textDirection,
          textAlign: TextAlign.left,
        )..layout(maxWidth: _contentRect.width);

        if (fullTp.height <= budget) {
          builder.addTextPainter(
            fullTp,
            alignLeft: true,
            gapAfter: gapAfter,
          );
          break;
        }
        fullTp.dispose();

        int lo = start + 1;
        int hi = words.length - 1;
        int bestEnd = start;
        TextPainter? bestTp;

        while (lo <= hi) {
          final mid = (lo + hi) >> 1;
          final tp = TextPainter(
            text: TextSpan(
              text: words.sublist(start, mid).join(' '),
              style: style,
            ),
            textDirection: textDirection,
            textAlign: TextAlign.left,
          )..layout(maxWidth: _contentRect.width);
          if (tp.height <= budget) {
            bestTp?.dispose();
            bestTp = tp;
            bestEnd = mid;
            lo = mid + 1;
          } else {
            tp.dispose();
            hi = mid - 1;
          }
        }

        if (bestTp != null) {
          builder.addTextPainter(bestTp, alignLeft: true, gapAfter: 4);
          start = bestEnd;
          if (start < words.length) {
            builder.startNewPage();
          }
        } else if (builder.hasContentOnCurrentPage) {
          builder.startNewPage();
        } else {
          final forced = TextPainter(
            text: TextSpan(text: words[start], style: style),
            textDirection: textDirection,
            textAlign: TextAlign.left,
          )..layout(maxWidth: _contentRect.width);
          builder.addTextPainter(forced, alignLeft: true, gapAfter: 4);
          start += 1;
        }
      }
    }
  }

  static Future<Uint8List> _renderBookletPage({
    required int pageNumber,
    required int totalPages,
    required void Function(Canvas canvas, Rect innerRect) drawBody,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(_pixelRatio, _pixelRatio);

    canvas.drawRect(
      const Rect.fromLTWH(0, 0, _pageW, _pageH),
      Paint()..color = Colors.white,
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(_outerRect, const Radius.circular(12)),
      Paint()
        ..color = _borderGold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
    final innerFrame = _outerRect.deflate(5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(innerFrame, const Radius.circular(8)),
      Paint()
        ..color = _borderGold.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );

    // Top page-number pill (matching the SKSSF booklet layout)
    final pageLabel = totalPages > 1
        ? '${PrayerDuasCatalog.toArabicDigits(pageNumber)} / ${PrayerDuasCatalog.toArabicDigits(totalPages)}'
        : PrayerDuasCatalog.toArabicDigits(pageNumber);
    final numTp = TextPainter(
      text: TextSpan(
        text: pageLabel,
        style: const TextStyle(
          fontFamily: 'AmiriQuran',
          fontFamilyFallback: ['Amiri', 'NotoSansArabic'],
          fontSize: 11.8,
          fontWeight: FontWeight.w700,
          color: _inkBlack,
        ),
      ),
      textDirection: TextDirection.rtl,
    )..layout();
    final pillW = (numTp.width + 18).clamp(32.0, 96.0);
    final pillRect = RRect.fromRectAndRadius(
      Rect.fromLTWH((_pageW - pillW) / 2, 5, pillW, 20),
      const Radius.circular(7),
    );
    canvas.drawRRect(pillRect, Paint()..color = Colors.white);
    canvas.drawRRect(
      pillRect,
      Paint()
        ..color = _borderGold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    numTp.paint(
      canvas,
      Offset((_pageW - numTp.width) / 2, 5 + (20 - numTp.height) / 2),
    );
    numTp.dispose();

    // Footer pill
    final footerTp = TextPainter(
      text: const TextSpan(
        text: 'Ibadia • Prayer Duas & Adhkar',
        style: TextStyle(
          fontFamily: 'PlusJakartaSans',
          fontSize: 9.2,
          fontWeight: FontWeight.w700,
          color: _headingEmerald,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final fPillW = footerTp.width + 18;
    final fPillRect = RRect.fromRectAndRadius(
      Rect.fromLTWH((_pageW - fPillW) / 2, _pageH - 25, fPillW, 17),
      const Radius.circular(8.5),
    );
    canvas.drawRRect(fPillRect, Paint()..color = Colors.white);
    canvas.drawRRect(
      fPillRect,
      Paint()
        ..color = _borderGold.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85,
    );
    footerTp.paint(
      canvas,
      Offset(
        (_pageW - footerTp.width) / 2,
        _pageH - 25 + (17 - footerTp.height) / 2,
      ),
    );
    footerTp.dispose();

    drawBody(canvas, _contentRect);

    final picture = recorder.endRecording();
    final img = await picture.toImage(
      (_pageW * _pixelRatio).round(),
      (_pageH * _pixelRatio).round(),
    );
    picture.dispose();
    try {
      final bd = await img.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) {
        throw Exception('Failed to encode Prayer Duas page PNG');
      }
      return bd.buffer.asUint8List();
    } finally {
      img.dispose();
    }
  }
}

class _PrayerDuaPdfOp {
  final double height;
  final void Function(Canvas canvas, double y) paint;

  const _PrayerDuaPdfOp({required this.height, required this.paint});
}

class _PrayerDuasPageBuilder {
  final double innerWidth;
  final double maxHeight;
  final List<List<_PrayerDuaPdfOp>> pages = [[]];
  final List<VoidCallback> _disposers = [];
  double _usedH = 0;

  _PrayerDuasPageBuilder({
    required this.innerWidth,
    required this.maxHeight,
  });

  bool get hasContentOnCurrentPage => pages.last.isNotEmpty;
  double get remaining => (maxHeight - _usedH).clamp(0.0, maxHeight);

  void startNewPage() {
    if (pages.last.isNotEmpty) {
      pages.add([]);
      _usedH = 0;
    }
  }

  void addDivider({double gapAfter = 8}) {
    if (!hasContentOnCurrentPage) return;
    final h = 1.0 + gapAfter;
    if (_usedH + h > maxHeight) {
      startNewPage();
      return;
    }
    pages.last.add(
      _PrayerDuaPdfOp(
        height: h,
        paint: (canvas, y) {
          canvas.drawLine(
            Offset(PrayerDuasExportService._contentRect.left + 20, y + 0.5),
            Offset(PrayerDuasExportService._contentRect.right - 20, y + 0.5),
            Paint()
              ..color = PrayerDuasExportService._dividerGray
              ..strokeWidth = 0.85,
          );
        },
      ),
    );
    _usedH += h;
  }

  void addSectionBanner({
    required String arabicTitle,
    required String label,
    required bool isMl,
    double gapAfter = 8,
  }) {
    final arTp = TextPainter(
      text: TextSpan(
        text: arabicTitle,
        style: const TextStyle(
          fontFamily: 'AmiriQuran',
          fontFamilyFallback: ['Amiri', 'NotoSansArabic'],
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: PrayerDuasExportService._headingEmerald,
          height: 1.32,
        ),
      ),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
    )..layout(maxWidth: innerWidth - 20);
    _disposers.add(arTp.dispose);

    final lblTp = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          fontFamily: isMl ? 'NotoSansMalayalam' : 'PlusJakartaSans',
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: PrayerDuasExportService._headingCrimson,
          height: 1.25,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.center,
    )..layout(maxWidth: innerWidth - 20);
    _disposers.add(lblTp.dispose);

    final boxH = arTp.height + lblTp.height + 14;
    final totalH = boxH + gapAfter;
    if (hasContentOnCurrentPage && _usedH + totalH + 50 > maxHeight) {
      startNewPage();
    }

    pages.last.add(
      _PrayerDuaPdfOp(
        height: totalH,
        paint: (canvas, y) {
          final rect = RRect.fromRectAndRadius(
            Rect.fromLTWH(
              PrayerDuasExportService._contentRect.left,
              y,
              innerWidth,
              boxH,
            ),
            const Radius.circular(8),
          );
          canvas.drawRRect(
            rect,
            Paint()..color = const Color(0xFFECFDF5),
          );
          canvas.drawRRect(
            rect,
            Paint()
              ..color = PrayerDuasExportService._headingEmerald.withValues(alpha: 0.32)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 0.9,
          );
          arTp.paint(
            canvas,
            Offset(
              PrayerDuasExportService._contentRect.left +
                  (innerWidth - arTp.width) / 2,
              y + 6,
            ),
          );
          lblTp.paint(
            canvas,
            Offset(
              PrayerDuasExportService._contentRect.left +
                  (innerWidth - lblTp.width) / 2,
              y + 8 + arTp.height,
            ),
          );
        },
      ),
    );
    _usedH += totalH;
  }

  void addInfoNote(
    String note, {
    required bool isMl,
    double gapAfter = 8,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: note,
        style: TextStyle(
          fontFamily: isMl ? 'NotoSansMalayalam' : 'PlusJakartaSans',
          fontSize: 8.8,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF92400E),
          height: 1.4,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.left,
    )..layout(maxWidth: innerWidth - 16);
    _disposers.add(tp.dispose);

    final boxH = tp.height + 12;
    final totalH = boxH + gapAfter;
    if (hasContentOnCurrentPage && _usedH + totalH > maxHeight) {
      startNewPage();
    }
    pages.last.add(
      _PrayerDuaPdfOp(
        height: totalH,
        paint: (canvas, y) {
          final rect = RRect.fromRectAndRadius(
            Rect.fromLTWH(
              PrayerDuasExportService._contentRect.left,
              y,
              innerWidth,
              boxH,
            ),
            const Radius.circular(7),
          );
          canvas.drawRRect(
            rect,
            Paint()..color = PrayerDuasExportService._noteBg,
          );
          tp.paint(
            canvas,
            Offset(PrayerDuasExportService._contentRect.left + 8, y + 6),
          );
        },
      ),
    );
    _usedH += totalH;
  }

  void addCentered(
    String text,
    TextStyle style, {
    TextDirection textDirection = TextDirection.ltr,
    double gapAfter = 4,
    double reserveBelow = 0,
  }) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: textDirection,
      textAlign: TextAlign.center,
    )..layout(maxWidth: innerWidth);
    _disposers.add(tp.dispose);

    final h = tp.height + gapAfter;
    if (hasContentOnCurrentPage && _usedH + h + reserveBelow > maxHeight) {
      startNewPage();
    }
    pages.last.add(
      _PrayerDuaPdfOp(
        height: h,
        paint: (canvas, y) {
          tp.paint(
            canvas,
            Offset(
              PrayerDuasExportService._contentRect.left +
                  (innerWidth - tp.width) / 2,
              y,
            ),
          );
        },
      ),
    );
    _usedH += h;
  }

  void addTextPainter(
    TextPainter tp, {
    required bool alignLeft,
    double gapAfter = 6,
  }) {
    _disposers.add(tp.dispose);
    final h = tp.height + gapAfter;
    if (hasContentOnCurrentPage && _usedH + tp.height > maxHeight) {
      startNewPage();
    }
    pages.last.add(
      _PrayerDuaPdfOp(
        height: h,
        paint: (canvas, y) {
          final dx = alignLeft
              ? PrayerDuasExportService._contentRect.left
              : PrayerDuasExportService._contentRect.left +
                  (innerWidth - tp.width) / 2;
          tp.paint(canvas, Offset(dx, y));
        },
      ),
    );
    _usedH += h;
  }

  void addMeasuredParagraph(
    MeasuredPdfParagraph para, {
    double gapAfter = 8,
  }) {
    _disposers.add(para.dispose);
    final h = para.height + gapAfter;
    if (hasContentOnCurrentPage && _usedH + para.height > maxHeight) {
      startNewPage();
    }
    pages.last.add(
      _PrayerDuaPdfOp(
        height: h,
        paint: (canvas, y) {
          para.paint(
            canvas,
            Offset(PrayerDuasExportService._contentRect.left, y),
          );
        },
      ),
    );
    _usedH += h;
  }

  void disposeAll() {
    for (final fn in _disposers) {
      fn();
    }
    _disposers.clear();
  }
}
